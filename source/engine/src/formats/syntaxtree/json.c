#include <syntax-tree/json/src/tree_sitter/parser.h>
#include <ksyntax_json.inc>
void *ksyntax_json(void) { return (void *)tree_sitter_json(); }
