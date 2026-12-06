#ifndef LOOKKIT_LIBARCHIVE_SHIM_H
#define LOOKKIT_LIBARCHIVE_SHIM_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// kind: 0 普通文件、1 目录、2 符号链接、3 其他
typedef struct {
    char *path;
    int64_t size;
    int64_t mtime;
    int32_t kind;
} lk_archive_entry;

/// 返回 0 成功、-1 参数错误、-2 无法打开/不支持的格式、-3 内存不足、-4 读取错误。
int lk_archive_list(const char *path, lk_archive_entry **out, size_t *out_count,
                    int32_t max_entries);

void lk_archive_list_free(lk_archive_entry *entries, size_t count);

#ifdef __cplusplus
}
#endif

#endif
