#include "UsageLogReader.h"
#include <zstd.h>
#include <zstd_errors.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHUNK (256 * 1024)
#define MAX_LINE (32 * 1024 * 1024)

size_t yu_decode_zstd(const uint8_t *src, size_t count, uint8_t *dst, size_t capacity) {
    if (!src || !dst || !count || ZSTD_findFrameCompressedSize(src, count) != count) return 0;
    size_t size = ZSTD_decompress(dst, capacity, src, count);
    return ZSTD_isError(size) ? 0 : size;
}

static int contains(const uint8_t *bytes, size_t count, const char *needle) {
    return memmem(bytes, count, needle, strlen(needle)) != NULL;
}

static int relevant(YULogFormat format, const uint8_t *bytes, size_t count) {
    size_t head = count < 512 ? count : 512;
    switch (format) {
        case YUCodexLog:
            return contains(bytes, head, "\"token_usage_record\"") || contains(bytes, head, "\"token_count\"")
                || contains(bytes, head, "\"turn_context\"") || contains(bytes, head, "\"session_meta\"");
        case YUClaudeLog: return (contains(bytes, count, "\"usage\"") && (contains(bytes, count, "\"output_tokens\"") || contains(bytes, count, "\"total_tokens\"")))
                || contains(bytes, head, "\"custom-title\"") || contains(bytes, head, "\"ai-title\"")
                || contains(bytes, head, "\"summary\"") || contains(bytes, head, "\"auto-title\"")
                || contains(bytes, head, "\"user\"");
        case YUAntigravityLog: return contains(bytes, count, "\"input_tokens\"") || contains(bytes, count, "\"total_tokens\"");
        case YUValidateJSONLines: return 1;
        case YUKimiLog: return contains(bytes, count, "\"token_usage\"");
    }
    return 0;
}

struct Lines {
    uint8_t *pending;
    size_t used, capacity;
    int skipping;
    YUReadStatus failure;
    int64_t offset, complete;
    YULogFormat format;
    void *context;
    YUUsageLine callback, boundary;
    uint8_t *last;
    size_t last_size, last_capacity;
    int compressed, boundaries_only;
    int64_t last_offset;
};

static int dispatch(struct Lines *s, const uint8_t *line, size_t len) {
    if (s->boundaries_only || !relevant(s->format, line, len)) return 1;
    int status = s->callback(s->context, line, len);
    if (status > 0) return 1;
    s->failure = status < 0 ? YUReadCancelled : YUReadCorrupt;
    return 0;
}

// Decode envelope times only at file boundaries. Even a final attachment, tool result
// or completion event can extend the session beyond the last billable request.
static int visit(struct Lines *s, const uint8_t *line, size_t len) {
    if ((s->format == YUCodexLog || s->format == YUClaudeLog) && contains(line, len, "\"timestamp\"")) {
        if (s->boundaries_only || !s->last_size) {
            int status = s->boundary(s->context, line, len);
            if (status < 0) { s->failure = YUReadCancelled; return 0; }
            if (s->boundaries_only) return 1;
            if (!status) return dispatch(s, line, len);
        }
        if (s->compressed) {
            if (len > s->last_capacity) {
                uint8_t *larger = realloc(s->last, len);
                if (!larger) return 0;
                s->last = larger;
                s->last_capacity = len;
            }
            memcpy(s->last, line, len);
        } else {
            s->last_offset = s->complete;
        }
        s->last_size = len;
    }
    return dispatch(s, line, len);
}

static int accept(struct Lines *s, const uint8_t *bytes, size_t count) {
    while (count) {
        const uint8_t *end = memchr(bytes, '\n', count);
        size_t n = end ? (size_t)(end - bytes) : count;
        if (s->used + n > MAX_LINE) {
            if (s->format == YUValidateJSONLines) return 0;
            s->skipping = 1;
        }
        if (!s->skipping && (s->used || !end)) {
            size_t needed = s->used + n;
            if (needed > s->capacity) {
                size_t capacity = needed + needed / 2;
                uint8_t *larger = realloc(s->pending, capacity);
                if (!larger) return 0;
                s->pending = larger;
                s->capacity = capacity;
            }
            if (n) memcpy(s->pending + s->used, bytes, n);
            s->used += n;
        }
        if (end) {
            const uint8_t *line = s->used ? s->pending : bytes;
            size_t len = s->used ? s->used : n;
            if (!s->skipping && len && !visit(s, line, len)) return 0;
            s->used = 0;
            s->skipping = 0;
            s->complete = s->offset + (int64_t)n + 1;
        }
        size_t taken = n + (end != NULL);
        s->offset += (int64_t)taken;
        bytes += taken;
        count -= taken;
    }
    return 1;
}

static YUReadStatus read_pass(const char *path, int compressed, int64_t start, YULogFormat format,
                  void *context, YUUsageLine on_line, YUUsageLine on_boundary, int64_t *consumed, int boundaries_only) {
    FILE *f = fopen(path, "rb");
    if (!f) return errno == ENOENT || errno == ENOTDIR ? YUReadMissing : YUReadUnavailable;
    uint8_t *input = malloc(CHUNK), *output = compressed ? malloc(CHUNK) : NULL;
    ZSTD_DCtx *decoder = compressed ? ZSTD_createDCtx() : NULL;
    struct Lines lines = {.failure = YUReadUnavailable, .offset = start, .complete = start, .format = format, .context = context, .callback = on_line, .boundary = on_boundary, .compressed = compressed, .boundaries_only = boundaries_only};
    int ok = input && (!compressed || (output && decoder && start == 0)) && fseeko(f, start, SEEK_SET) == 0;
    size_t read, frameRemaining = 0;
    while (ok && (read = fread(input, 1, CHUNK, f)) != 0) {
        if (!compressed) { ok = accept(&lines, input, read); continue; }
        ZSTD_inBuffer in = {input, read, 0};
        int outputFull;
        do {
            ZSTD_outBuffer out = {output, CHUNK, 0};
            frameRemaining = ZSTD_decompressStream(decoder, &out, &in);
            if (ZSTD_isError(frameRemaining)) {
                ZSTD_ErrorCode code = ZSTD_getErrorCode(frameRemaining);
                if (code == ZSTD_error_prefix_unknown || code == ZSTD_error_corruption_detected ||
                    code == ZSTD_error_checksum_wrong || code == ZSTD_error_literals_headerWrong) lines.failure = YUReadCorrupt;
                ok = 0;
            } else { ok = accept(&lines, output, out.pos); }
            outputFull = out.pos == out.size && frameRemaining != 0;
        } while (ok && (in.pos < in.size || outputFull));
    }
    if (ok && !ferror(f) && frameRemaining != 0) lines.failure = YUReadCorrupt;
    ok = ok && !ferror(f) && frameRemaining == 0;
    if (ok && !lines.skipping && lines.used) {
        ok = visit(&lines, lines.pending, lines.used);
        // An open JSONL writer may not have finished the final record yet.
        if (!ok && format == YUValidateJSONLines && lines.failure == YUReadCorrupt && !compressed)
            lines.failure = YUReadUnavailable;
    }
    if (ok && lines.last_size && !compressed) {
        lines.last = malloc(lines.last_size);
        ok = lines.last && fseeko(f, lines.last_offset, SEEK_SET) == 0 &&
             fread(lines.last, 1, lines.last_size, f) == lines.last_size;
    }
    int retry = 0;
    if (ok && lines.last_size) {
        int status = on_boundary(context, lines.last, lines.last_size);
        if (status < 0) lines.failure = YUReadCancelled;
        ok = status >= 0;
        retry = status == 0;
    }
    *consumed = lines.complete;
    free(lines.last); free(lines.pending); free(input); free(output);
    ZSTD_freeDCtx(decoder);
    fclose(f);
    // The fast path decodes only the endpoints. A malformed tail needs a
    // boundary-only pass to recover the last valid envelope, including in zstd logs.
    if (ok && retry) {
        // Recovery only observes timestamps. Keep the billable pass's append checkpoint.
        int64_t ignored;
        return read_pass(path, compressed, start, format, context, on_line, on_boundary, &ignored, 1);
    }
    return ok ? YUReadOK : lines.failure;
}

YUReadStatus yu_read_usage(const char *path, int compressed, int64_t start, YULogFormat format,
                  void *context, YUUsageLine on_line, YUUsageLine on_boundary, int64_t *consumed) {
    return read_pass(path, compressed, start, format, context, on_line, on_boundary, consumed, 0);
}
