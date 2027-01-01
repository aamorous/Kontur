#ifndef KSYNTAX_NATIVE_H
#define KSYNTAX_NATIVE_H
#include <stdbool.h>
#include <stdint.h>
typedef struct ksyntax_node {
    const char *kind;
    uint32_t begin, end, first, last;
} ksyntax_node;
void *ksyntax_open(void *language, const void *source, uint32_t bytes);
bool ksyntax_next(void *context, ksyntax_node *out);
void ksyntax_close(void *context);
#endif
