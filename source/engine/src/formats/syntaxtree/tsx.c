#include <syntax-tree/typescript/tsx/src/tree_sitter/parser.h>
#include <ksyntax_tsx.inc>
#include <syntax-tree/typescript/tsx/src/scanner.c>
void *ksyntax_tsx(void) { return (void *)tree_sitter_tsx(); }
