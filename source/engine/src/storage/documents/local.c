#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif
#ifndef _XOPEN_SOURCE
#define _XOPEN_SOURCE 700
#endif

#include "local.h"

#if defined(__linux__) && !defined(__ANDROID__)
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

int ke_local_stat(const char *path, ke_local_metadata *out) {
    struct stat info;
    if (lstat(path, &info) != 0)
        return errno == ENOENT || errno == ENOTDIR ? 0 : -1;
    out->kind = S_ISDIR(info.st_mode) ? 2 : S_ISREG(info.st_mode) ? 1 : 0;
    out->writable = access(path, W_OK) == 0;
    out->size = info.st_size;
    out->modified = (int64_t)info.st_mtim.tv_sec * 1000 + info.st_mtim.tv_nsec / 1000000;
    return out->kind ? 1 : 0;
}

int ke_local_real(const char *path, char *result, int capacity) {
    char *resolved = realpath(path, NULL);
    if (!resolved) return 0;
    size_t size = strlen(resolved) + 1;
    int fits = capacity > 0 && size <= (size_t)capacity;
    if (fits) memcpy(result, resolved, size);
    free(resolved);
    return fits;
}

int ke_local_mkdir(const char *path) {
    if (mkdir(path, 0700) == 0) return 1;
    return errno == EEXIST ? 0 : -1;
}
#endif
