#ifndef YUSAGE_ZSTD_DECODER_H
#define YUSAGE_ZSTD_DECODER_H
#include <stddef.h>
#include <stdint.h>

// Single bounded frame. Returns zero for corrupt, oversized or empty input.
size_t yu_decode_zstd(const uint8_t *src, size_t count, uint8_t *dst, size_t capacity);
#endif
