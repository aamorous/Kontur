#ifndef KE_STB_ALLOC_H
#define KE_STB_ALLOC_H
#include <stdlib.h>

// PNG scratch buffers can have padding that is never written by the decoder.
#define STBI_MALLOC(n) calloc(1, (n))
#define STBI_FREE(p) free(p)
static inline void *ke_stbi_resize(void *p, size_t before, size_t after) {
    if (!p) return calloc(1, after);
    if (before == after) return p;
    return realloc(p, after);
}
#define STBI_REALLOC_SIZED(p, old_size, new_size) ke_stbi_resize(p, old_size, new_size)
#endif
