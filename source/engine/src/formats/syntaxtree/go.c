#include <syntax-tree/go/src/tree_sitter/parser.h>
#include <ksyntax_go.inc>
void *ksyntax_go(void) { return (void *)tree_sitter_go(); }
