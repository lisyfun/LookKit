// 调用系统自带的 libarchive（与 bsdtar 同源），补齐 7z / RAR / xz / bzip2 等格式。
// SDK 里没有 archive.h，这里只声明用到的稳定 C 接口，避免依赖私有头文件。

#include "LibarchiveShim.h"

#include <stdlib.h>
#include <string.h>

typedef struct archive lk_archive;
typedef struct archive_entry lk_entry;

extern lk_archive *archive_read_new(void);
extern int archive_read_support_filter_all(lk_archive *);
extern int archive_read_support_format_all(lk_archive *);
extern int archive_read_open_filename(lk_archive *, const char *, size_t);
extern int archive_read_next_header(lk_archive *, lk_entry **);
extern int archive_read_free(lk_archive *);

extern const char *archive_entry_pathname(lk_entry *);
extern long long archive_entry_size(lk_entry *);
extern long archive_entry_mtime(lk_entry *);
extern unsigned short archive_entry_filetype(lk_entry *);

#define LK_IFMT   0170000
#define LK_IFREG  0100000
#define LK_IFDIR  0040000
#define LK_IFLNK  0120000

static void lk_free_list(lk_archive_entry *list, size_t count) {
    if (!list) {
        return;
    }
    for (size_t i = 0; i < count; i++) {
        free(list[i].path);
    }
    free(list);
}

int lk_archive_list(const char *path, lk_archive_entry **out, size_t *out_count,
                    int32_t max_entries) {
    if (!path || !out || !out_count) {
        return -1;
    }
    *out = NULL;
    *out_count = 0;

    lk_archive *archive = archive_read_new();
    if (!archive) {
        return -3;
    }
    archive_read_support_filter_all(archive);
    archive_read_support_format_all(archive);

    if (archive_read_open_filename(archive, path, 1024 * 1024) != 0) {
        archive_read_free(archive);
        return -2;
    }

    size_t capacity = 64;
    size_t count = 0;
    lk_archive_entry *list = calloc(capacity, sizeof(lk_archive_entry));
    if (!list) {
        archive_read_free(archive);
        return -3;
    }

    lk_entry *entry = NULL;
    int status = 0;

    while ((status = archive_read_next_header(archive, &entry)) == 0) {
        if (max_entries > 0 && count >= (size_t)max_entries) {
            break;
        }

        const char *name = archive_entry_pathname(entry);
        if (!name || !*name) {
            continue;
        }

        if (count == capacity) {
            size_t next = capacity * 2;
            lk_archive_entry *grown = realloc(list, next * sizeof(lk_archive_entry));
            if (!grown) {
                lk_free_list(list, count);
                archive_read_free(archive);
                return -3;
            }
            memset(grown + capacity, 0, (next - capacity) * sizeof(lk_archive_entry));
            list = grown;
            capacity = next;
        }

        size_t length = strlen(name);
        char *copy = malloc(length + 1);
        if (!copy) {
            continue;
        }
        memcpy(copy, name, length + 1);

        unsigned short type = archive_entry_filetype(entry);
        int32_t kind = 0;
        switch (type & LK_IFMT) {
            case LK_IFDIR: kind = 1; break;
            case LK_IFLNK: kind = 2; break;
            case LK_IFREG: kind = 0; break;
            default: kind = 3; break;
        }

        list[count].path = copy;
        list[count].size = (int64_t)archive_entry_size(entry);
        list[count].mtime = (int64_t)archive_entry_mtime(entry);
        list[count].kind = kind;
        count++;
    }

    archive_read_free(archive);

    if (count == 0 && status < 0) {
        lk_free_list(list, count);
        return -4;
    }

    *out = list;
    *out_count = count;
    return 0;
}

void lk_archive_list_free(lk_archive_entry *entries, size_t count) {
    lk_free_list(entries, count);
}
