#include <syntax-tree/cpp/src/tree_sitter/parser.h>
#include <ksyntax_cpp.inc>
#include <syntax-tree/cpp/src/scanner.c>
void *ksyntax_cpp(void) { return (void *)tree_sitter_cpp(); }
