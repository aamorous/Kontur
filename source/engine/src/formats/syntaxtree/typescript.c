#include <syntax-tree/typescript/typescript/src/tree_sitter/parser.h>
#include <ksyntax_typescript.inc>
#include <syntax-tree/typescript/typescript/src/scanner.c>
void *ksyntax_typescript(void) { return (void *)tree_sitter_typescript(); }
