#include <syntax-tree/python/src/tree_sitter/parser.h>
#include <ksyntax_python.inc>
#include <syntax-tree/python/src/scanner.c>
void *ksyntax_python(void) { return (void *)tree_sitter_python(); }
