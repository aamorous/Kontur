#ifndef KENGINE_LIBPACK_H
#define KENGINE_LIBPACK_H
#include <stddef.h>
size_t ke_kxz_size(const void *data, size_t length);
int ke_kxz_decode(const void *data, size_t length, void *output, size_t capacity);
const char *ke_library_path(const char *name);
#endif
