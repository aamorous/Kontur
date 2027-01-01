// Thin iterator over the native Tree-sitter API. Scope policy lives in Kontur.
#include "native.h"
#include <syntax-tree/core/lib/src/lib.c>
typedef struct ksyntax_context {
    TSParser *parser;
    TSTree *tree;
    TSTreeCursor cursor;
    bool started, done;
} ksyntax_context;
void *ksyntax_open(void *language, const void *source, uint32_t bytes) {
    if (!language) return NULL;
    ksyntax_context *ctx = calloc(1, sizeof(*ctx));
    if (!ctx) return NULL;
    ctx->parser = ts_parser_new();
    if (!ctx->parser || !ts_parser_set_language(ctx->parser, language)) {
        ksyntax_close(ctx); return NULL;
    }
    ctx->tree = ts_parser_parse_string(ctx->parser, NULL, source, bytes);
    if (!ctx->tree) { ksyntax_close(ctx); return NULL; }
    ctx->cursor = ts_tree_cursor_new(ts_tree_root_node(ctx->tree));
    return ctx;
}
bool ksyntax_next(void *context, ksyntax_node *out) {
    ksyntax_context *ctx = context;
    if (!ctx || ctx->done) return false;
    for (;;) {
        if (ctx->started) {
            if (!ts_tree_cursor_goto_first_child(&ctx->cursor)) {
                while (!ts_tree_cursor_goto_next_sibling(&ctx->cursor)) {
                    if (!ts_tree_cursor_goto_parent(&ctx->cursor)) {ctx->done = true; return false;}
                }
            }
        }
        ctx->started = true;
        TSNode node = ts_tree_cursor_current_node(&ctx->cursor);
        if (!ts_node_is_named(node)) continue;
        out->kind = ts_node_type(node);
        out->begin = ts_node_start_byte(node); out->end = ts_node_end_byte(node);
        out->first = ts_node_start_point(node).row; out->last = ts_node_end_point(node).row;
        return true;
    }
}
void ksyntax_close(void *context) {
    ksyntax_context *ctx = context;
    if (!ctx) return;
    if (ctx->tree) {ts_tree_cursor_delete(&ctx->cursor); ts_tree_delete(ctx->tree);}
    if (ctx->parser) ts_parser_delete(ctx->parser);
    free(ctx);
}
