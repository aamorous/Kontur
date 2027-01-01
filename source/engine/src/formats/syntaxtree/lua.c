#include <syntax-tree/lua/src/tree_sitter/parser.h>
#include <ksyntax_lua.inc>
#include <syntax-tree/lua/src/scanner.c>
void *ksyntax_lua(void) { return (void *)tree_sitter_lua(); }
