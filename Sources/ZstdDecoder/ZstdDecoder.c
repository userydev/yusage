#include "ZstdDecoder.h"
#include <zstd.h>

size_t yu_decode_zstd(const uint8_t *src, size_t count, uint8_t *dst, size_t capacity) {
    if (!src || !dst || !count || ZSTD_findFrameCompressedSize(src, count) != count) return 0;
    size_t size = ZSTD_decompress(dst, capacity, src, count);
    return ZSTD_isError(size) ? 0 : size;
}
