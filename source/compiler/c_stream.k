fun cg_std_procedure(p: int, package_name, name: &string) -> bool {
    owner := kc_tc_proc(p, 4)
    return owner != 0 && kc_call_package(owner, 0, 0) != 0 && tc_text(10, owner) == package_name && tc_text(6, p) == name
}

fun cg_direct_call(e: int) -> bool = e != 0 && tc_expr_kind(e) == ExprKind.Call &&
tc_call_kind(e) == CallKind.Proc && kc_tc_expr(e, 7) != 0 && kc_bnd_expression(e, 1) == 0

fun cg_net_call(e: int, name: &string, count: int) -> bool {
    if !cg_direct_call(e) || kc_tc_expr(e, 37) != count || tc_expr_kind(cg_full(e, 0)) != ExprKind.Ident {
        return false
    }
    p := kc_tc_expr(e, 7)
    origin := kc_call_proc(p, 0, 0)
    return cg_std_procedure(origin != 0 ? origin : p, "net", name)
}

// The connection and destination must be plain names. No receiver or
// argument evaluation can move across another observable operation.
fun cg_recv_append(s: int) -> bool {
    if kb_kind(s) != StmtKind.Expression || kc_bnd_debug() || cg.frame || cp_flag(CpFlag.Hot) {
        return false
    }
    e := cg_transfer(s)
    if tc_expr_kind(e) != ExprKind.Call || tc_call_kind(e) != CallKind.StringPush || cg_args(e) != 1 {
        return false
    }
    recv := cg_arg(e, 0)
    dst := cg_left(cg_left(e))
    if !cg_net_call(recv, "recv", 1) || cg_type(recv) != builtins.string_id || tc_expr_kind(dst) != ExprKind.Ident ||
    cg_type(dst) != builtins.string_id || !cg_plain_local(cg_symbol(dst)) || kc_tc_symbol(cg_symbol(dst), 4) == 0 {
        return false
    }
    conn := cg_expr(cg_full(recv, 0))
    out := cg_address(dst)
    cg_flush()
    cg_line("k_net_recv_append(({conn}).id, {out});")
    return true
}

fun cg_numeric_comparison(op: LexKind) -> bool = op == LexKind.Lt || op == LexKind.Le || op == LexKind.Gt ||
op == LexKind.Ge || op == LexKind.Eq || op == LexKind.Ne

// A send hint may duplicate an inert condition, never a call. Keep the
// actual close in the original branch even when the hint is emitted.
fun cg_last_send(s, next: int) -> bool {
    if kb_kind(s) != StmtKind.Expression || kc_bnd_debug() || cg.frame ||
    cp_flag(CpFlag.Hot) || kc_cg_temporary(s, 0, 0) != 0 {
        return false
    }
    send := cg_transfer(s)
    if !cg_net_call(send, "send", 2) || cg_type(send) != builtins.bool_id ||
    !tc_string(kc_tc_parameter(kc_tc_expr(send, 7), 1, 0)) {
        return false
    }
    target := tc_text(13, 0)
    if target != "linux" && target != "android" {
        return false
    }
    conn := cg_full(send, 0)
    data := cg_full(send, 1)
    symbol := cg_symbol(conn)
    if symbol == 0 || cg_symbol_kind(symbol) != TcSymbolKind.Parameter && !cg_plain_local(symbol) ||
    cg_reference(symbol) || kc_tc_symbol(symbol, 3) != 0 || !tc_string(cg_type(data)) ||
    kc_expression_has_effect(data) || cg_hoists(data) {
        return false
    }
    cond := 0
    after := next
    if kb_kind(next) == StmtKind.If {
        then := kc_sc_statement(next, 3)
        if kb_s(next, 22) != 0 || kb_s(next, 29) != 0 || cg_count(then) == 0 {
            return false
        }
        cond = cg_transfer(next)
        x := cond
        if tc_expr_kind(cond) == ExprKind.Binary && tc_expr_kind(cg_right(cond)) == ExprKind.Integer &&
        tc_integer(cg_type(cg_left(cond))) && cg_numeric_comparison(cg_op(cond)) {
            x = cg_left(cond)
        }
        if tc_expr_kind(x) != ExprKind.Ident || !cg_plain_local(cg_symbol(x)) {
            return false
        }
        after = cg_child(then, 0)
    }
    if kb_kind(after) != StmtKind.Expression || !cg_net_call(cg_transfer(after), "close", 1) ||
    cg_symbol(cg_full(cg_transfer(after), 0)) != symbol {
        return false
    }
    id := cg_expr(conn)
    bytes := cg_value(data, builtins.text_view)
    last: string = "true"
    if cond != 0 {
        last = cg_expr(cond)
    }
    cg_flush()
    cg_line("(void)k_net_send_hint(({id}).id, {bytes}, {last});")
    return true
}

fun cg_plain_block(body: int) -> bool = body != 0 && kb_s(body, 17) == 0 && kb_s(body, 18) == 0 && kb_s(body, 5) == 0

fun cg_match_read(e: int) -> bool {
    if e == 0 || kc_tc_expr(e, 16) != 0 || kc_tc_expr(e, 9) != 0 {
        return false
    }
    switch tc_expr_kind(e) {
    case ExprKind.Ident, ExprKind.Integer, ExprKind.Float:
        return true
    case ExprKind.Field:
        return cg_match_read(cg_left(e))
    case ExprKind.Index:
        return tc_kind(cg_type(cg_left(e))) == TcTypeKind.List && cg_match_read(cg_left(e)) && cg_match_read(cg_right(e))
    case ExprKind.Binary, ExprKind.Fallback:
        return cg_match_read(cg_left(e)) && cg_match_read(cg_right(e))
    case ExprKind.Call:
        return tc_call_kind(e) == CallKind.Proc && cg_std_procedure(kc_tc_expr(e, 7), "strings", "parse_int") &&
        kc_tc_expr(e, 37) == 1 && cg_match_read(cg_full(e, 0))
    default:
        return false
    }
}

// Fuse a private find_all result and its sole complete reader. Only .len
// can be observed later, and no match or group can escape the loop.
fun cg_match_stream(decl, loop: int) -> bool {
    if !cg_plain_range(loop) || cg_iterator_key(loop) != 0 || cg_iterator(loop) == 0 ||
    tc_expr_kind(cg_iterator(loop)) != ExprKind.Ident || kc_bnd_debug() || cg.frame ||
    cp_flag(CpFlag.Threads) || cp_flag(CpFlag.Tasks) || !cg_reference(cg_iterator_value(loop)) ||
    !cg_plain_block(cg_inner(loop)) || kb_s(decl, 3) != 1 || kb_s(decl, 2) != 1 ||
    kb_s(decl, 25) < 1 || kb_following(decl, 0) != loop {
        return false
    }
    xs := cg_declaration(decl, 0)
    call := cg_rhs(decl, 0)
    if cg_symbol(cg_iterator(loop)) != xs || !cg_plain_local(xs) || kc_tc_symbol(xs, 4) == 0 ||
    tc_expr_kind(call) != ExprKind.Call || tc_call_kind(call) != CallKind.Proc ||
    !cg_std_procedure(kc_tc_expr(call, 7), "regex", "find_all") || kc_tc_expr(call, 37) != 2 {
        return false
    }
    re := cg_full(call, 0)
    text := cg_full(call, 1)
    body := cg_inner(loop)
    if re == 0 || text == 0 || tc_expr_kind(re) != ExprKind.Ident || tc_expr_kind(text) != ExprKind.Ident ||
    !cg_plain_local(cg_symbol(re)) || !cg_plain_local(cg_symbol(text)) || !kb_statement_free(body, xs) {
        return false
    }
    for i in 0..cg_count(body) {
        a := cg_child(body, i)
        if !cg_single_update(a) || tc_expr_kind(cg_lhs(a, 0)) != ExprKind.Ident ||
        !cg_plain_local(cg_symbol(cg_lhs(a, 0))) || !tc_numeric(cg_type(cg_lhs(a, 0))) || !cg_match_read(cg_rhs(a, 0)) {
            return false
        }
    }
    scan := KbKeep{list: xs, ok: true, length_only: true}
    for i in 1..kb_s(decl, 25) {
        kb_keep_statement(*scan, kb_following(decl, i))
        if !scan.ok {
            return false
        }
    }
    owner := kc_tc_proc(kc_tc_expr(call, 7), 4)
    symbol := kc_tc_name(0, tc_native_text("find_next"), kc_tc_package_scope(owner), 0)
    if symbol == 0 || kc_tc_symbol(symbol, 7) != 1 {
        return false
    }
    next := kc_tc_item(2, symbol, 0)
    result := kc_tc_proc(next, 1)
    item := cg_iterator_value(loop)
    match := cg_symbol_type(item)
    if kc_tc_proc(next, 6) != 4 || result == 0 || tc_kind(result) != TcTypeKind.Option || cg_elem(result) != match {
        return false
    }
    state := kc_tc_parameter(next, 2, 0)
    vm := kc_tc_parameter(next, 3, 0)
    it := cg_fresh("matches")
    work := cg_fresh("match_vm")
    m := cg_fresh("match")
    cg_line("struct {{ k_int len; }} {cg_name(xs)} = {{0}};")
    cg_line("{cp_type(state)} {it} = {{0}};")
    cg_line("{cp_type(vm)} {work} = {{0}};")
    cg_line("for (;;) {{")
    cg_indent(1)
    cg_line("{cp_type(result)} {m} = {cp_name(CpName.Procedure, next)}({cg_address(re)}, {cg_view(text)}, &{it}, &{work});")
    cg_line("if (!{m}.ok) break;")
    cg_line("{cg_name(xs)}.len++;")
    if !cg_ignored(item) {
        cg_line("{cp_type(match)} *{cg_name(item)} = &{m}.value;")
    }
    cg_block(body)
    cg_line("{cp_drop(match)}(&{m}.value);")
    cg_close()
    cg_line("{cp_drop(vm)}(&{work});")
    return true
}
