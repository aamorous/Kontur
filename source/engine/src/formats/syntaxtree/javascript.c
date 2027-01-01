#include <syntax-tree/javascript/src/tree_sitter/parser.h>
#include <ksyntax_javascript.inc>
#include <syntax-tree/javascript/src/scanner.c>
void *ksyntax_javascript(void) { return (void *)tree_sitter_javascript(); }
