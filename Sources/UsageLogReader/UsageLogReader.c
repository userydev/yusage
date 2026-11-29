#include "UsageLogReader.h"
#include <zstd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHUNK (256 * 1024)
#define MAX_LINE (32 * 1024 * 1024)

static int contains(const uint8_t *bytes, size_t count, const char *needle) {
    return memmem(bytes, count, needle, strlen(needle)) != NULL;
}

static int relevant(YULogFormat format, const uint8_t *bytes, size_t count) {
    size_t head = count < 512 ? count : 512;
    switch (format) {
        case YUCodexLog:
            return contains(bytes, head, "\"token_usage_record\"") || contains(bytes, head, "\"token_count\"");
        case YUClaudeLog: return contains(bytes, count, "\"usage\"") && contains(bytes, count, "\"output_tokens\"");
        case YUAntigravityLog: return contains(bytes, count, "\"input_tokens\"");
        case YUKimiLog: return contains(bytes, count, "\"token_usage\"");
    }
    return 0;
}

struct Lines {
    uint8_t *pending;
    size_t used, capacity;
    int skipping;
    int64_t offset, complete;
    YULogFormat format;
    void *context;
    YUUsageLine callback;
};

static int accept(struct Lines *s, const uint8_t *bytes, size_t count) {
    while (count) {
        const uint8_t *end = memchr(bytes, '\n', count);
        size_t n = end ? (size_t)(end - bytes) : count;
        if (s->used + n > MAX_LINE) s->skipping = 1;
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
            if (!s->skipping && len && relevant(s->format, line, len) && !s->callback(s->context, line, len)) return 0;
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

int yu_read_usage(const char *path, int compressed, int64_t start, YULogFormat format,
                  void *context, YUUsageLine on_line, int64_t *consumed) {
    FILE *f = fopen(path, "rb");
    if (!f) return 0;
    uint8_t *input = malloc(CHUNK), *output = compressed ? malloc(CHUNK) : NULL;
    ZSTD_DCtx *decoder = compressed ? ZSTD_createDCtx() : NULL;
    struct Lines lines = {.offset = start, .complete = start, .format = format, .context = context, .callback = on_line};
    int ok = input && (!compressed || (output && decoder && start == 0)) && fseeko(f, start, SEEK_SET) == 0;
    size_t read, frameRemaining = 0;
    while (ok && (read = fread(input, 1, CHUNK, f)) != 0) {
        if (!compressed) { ok = accept(&lines, input, read); continue; }
        ZSTD_inBuffer in = {input, read, 0};
        int outputFull;
        do {
            ZSTD_outBuffer out = {output, CHUNK, 0};
            frameRemaining = ZSTD_decompressStream(decoder, &out, &in);
            ok = !ZSTD_isError(frameRemaining) && accept(&lines, output, out.pos);
            outputFull = out.pos == out.size && frameRemaining != 0;
        } while (ok && (in.pos < in.size || outputFull));
    }
    ok = ok && !ferror(f) && frameRemaining == 0;
    if (ok && !lines.skipping && lines.used && relevant(format, lines.pending, lines.used))
        ok = on_line(context, lines.pending, lines.used);
    *consumed = lines.complete;
    free(lines.pending); free(input); free(output);
    ZSTD_freeDCtx(decoder);
    fclose(f);
    return ok;
}
