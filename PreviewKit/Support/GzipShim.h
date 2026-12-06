#ifndef LOOKKIT_GZIP_SHIM_H
#define LOOKKIT_GZIP_SHIM_H

#include <stddef.h>
#include <stdint.h>

/// 解压 gzip 流（自动识别 gzip/zlib 头）。
/// 成功返回 0，*out 由 lookkit_gzip_free 释放。
/// 失败返回负数；输出超过上限时返回 -6。
int lookkit_gzip_decompress(const uint8_t *src, size_t src_len,
                            uint8_t **out, size_t *out_len);

void lookkit_gzip_free(void *ptr);

#endif
