#ifndef YUSAGE_LOG_READER_H
#define YUSAGE_LOG_READER_H
#include <stddef.h>
#include <stdint.h>

typedef int (*YUUsageLine)(void *, const uint8_t *, size_t);
typedef enum { YUCodexLog, YUClaudeLog, YUAntigravityLog, YUKimiLog, YUValidateJSONLines } YULogFormat;
typedef enum { YUReadOK, YUReadUnavailable, YUReadMissing, YUReadCorrupt, YUReadCancelled } YUReadStatus;
// Line callbacks return -1 to cancel, 0 for invalid content, 1 to continue.
// Boundary callback returns 1 for a parsed timestamp, 0 for an invalid envelope, -1 to cancel.
// Offsets refer to complete lines. Compressed inputs are read from their beginning.
YUReadStatus yu_read_usage(const char *path, int compressed, int64_t start, YULogFormat format,
                  void *context, YUUsageLine on_line, YUUsageLine on_boundary, int64_t *consumed);
// Single bounded frame. Returns zero for corrupt, oversized or empty input.
size_t yu_decode_zstd(const uint8_t *src, size_t count, uint8_t *dst, size_t capacity);
#endif
