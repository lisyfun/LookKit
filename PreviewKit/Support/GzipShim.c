#include "GzipShim.h"

#include <stdlib.h>
#include <string.h>
#include <zlib.h>

#define LOOKKIT_GZIP_MAX_OUTPUT (256ull * 1024ull * 1024ull)

int lookkit_gzip_decompress(const uint8_t *src, size_t src_len,
                            uint8_t **out, size_t *out_len) {
    if (!src || !out || !out_len) {
        return -1;
    }
    *out = NULL;
    *out_len = 0;

    z_stream stream;
    memset(&stream, 0, sizeof(stream));

    // 15 = 32K window, +32 = 自动识别 gzip 或 zlib 头
    if (inflateInit2(&stream, 15 + 32) != Z_OK) {
        return -2;
    }

    size_t capacity = src_len * 3;
    if (capacity < 64 * 1024) {
        capacity = 64 * 1024;
    }
    if (capacity > LOOKKIT_GZIP_MAX_OUTPUT) {
        capacity = LOOKKIT_GZIP_MAX_OUTPUT;
    }

    uint8_t *buffer = malloc(capacity);
    if (!buffer) {
        inflateEnd(&stream);
        return -3;
    }

    stream.next_in = (Bytef *)src;
    stream.avail_in = (uInt)src_len;
    size_t produced = 0;
    int status = Z_OK;

    while (1) {
        if (produced == capacity) {
            if (capacity >= LOOKKIT_GZIP_MAX_OUTPUT) {
                free(buffer);
                inflateEnd(&stream);
                return -6;
            }
            size_t next = capacity * 2;
            if (next > LOOKKIT_GZIP_MAX_OUTPUT) {
                next = LOOKKIT_GZIP_MAX_OUTPUT;
            }
            uint8_t *grown = realloc(buffer, next);
            if (!grown) {
                free(buffer);
                inflateEnd(&stream);
                return -3;
            }
            buffer = grown;
            capacity = next;
        }

        stream.next_out = buffer + produced;
        stream.avail_out = (uInt)(capacity - produced);

        status = inflate(&stream, Z_NO_FLUSH);
        produced = capacity - stream.avail_out;

        if (status == Z_STREAM_END) {
            break;
        }
        if (status == Z_OK) {
            continue;
        }
        if (status == Z_BUF_ERROR && stream.avail_in == 0) {
            free(buffer);
            inflateEnd(&stream);
            return -4;
        }

        free(buffer);
        inflateEnd(&stream);
        return -5;
    }

    inflateEnd(&stream);
    *out = buffer;
    *out_len = produced;
    return 0;
}

void lookkit_gzip_free(void *ptr) {
    free(ptr);
}
