#include <syntax-tree/rust/src/tree_sitter/parser.h>
#include <ksyntax_rust.inc>
#include <syntax-tree/rust/src/scanner.c>
void *ksyntax_rust(void) { return (void *)tree_sitter_rust(); }
