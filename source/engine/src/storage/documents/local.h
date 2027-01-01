#ifndef KENGINE_DOCUMENTS_LOCAL_H
#define KENGINE_DOCUMENTS_LOCAL_H

#include <stdint.h>

typedef struct ke_local_metadata {
    int kind;
    int writable;
    int64_t size;
    int64_t modified;
} ke_local_metadata;

int ke_local_stat(const char *path, ke_local_metadata *out);
int ke_local_real(const char *path, char *result, int capacity);
int ke_local_mkdir(const char *path);

#endif
