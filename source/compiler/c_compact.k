// Forward compaction requires a private input. Read the current element
// into a local before the only possible push, even on an unfiltered pass.
struct CgCompaction {
    src, index, dst, field, read: int
    pushed: bool
}

fun cg_compact_destination(target: int, plan: &CgCompaction) -> bool {
    if plan.field == 0 {
        return tc_expr_kind(target) == ExprKind.Ident && cg_symbol(target) == plan.dst
    }
    return tc_expr_kind(target) == ExprKind.Field && kc_tc_expr(target, 26) == kc_tc_expr(plan.field, 26) &&
    tc_expr_kind(cg_left(target)) == ExprKind.Ident && cg_symbol(cg_left(target)) == plan.dst
}

fun cg_compact_body(plan: *CgCompaction, s: int) -> bool {
    if !cg_plain_block(s) || kb_s(s, 9) != 0 {
        return false
    }
    kind := kb_kind(s)
    if kind == StmtKind.Block {
        for i in 0..cg_count(s) {
            if !cg_compact_body(*plan, cg_child(s, i)) {
                return false
            }
        }
        return true
    }
    input := KbKeep{list: plan.src, ok: true, absent: true, index: plan.index}
    output := KbKeep{list: plan.dst, ok: true, absent: true, independent_field: plan.field}
    e := cg_transfer(s)
    if kind == StmtKind.If {
        if kb_s(s, 23) != 0 || kc_sc_statement(s, 4) != 0 || e == 0 {
            return false
        }
        kb_keep_expression(*input, e, 0)
        kb_keep_expression(*output, e, 0)
        return input.ok && output.ok && cg_compact_body(*plan, kc_sc_statement(s, 3))
    }
    if kind == StmtKind.Variable && kb_s(s, 2) == 1 && kb_s(s, 3) == 1 && plan.read == 0 && !plan.pushed {
        value := cg_rhs(s, 0)
        x := cg_declaration(s, 0)
        if tc_expr_kind(value) == ExprKind.Index && tc_expr_kind(cg_left(value)) == ExprKind.Ident &&
        cg_symbol(cg_left(value)) == plan.src && tc_expr_kind(cg_right(value)) == ExprKind.Ident &&
        cg_symbol(cg_right(value)) == plan.index && cg_plain_local(x) && !cg_ignored(x) &&
        cg_symbol_type(x) == cg_elem(cg_symbol_type(plan.src)) && kc_cg_temporary(s, 0, 0) == 0 {
            plan.read = s
            return true
        }
    }
    if kind == StmtKind.Expression && tc_expr_kind(e) == ExprKind.Call && tc_call_kind(e) == CallKind.ListPush &&
    cg_args(e) == 1 && tc_expr_kind(cg_left(e)) == ExprKind.Field && cg_compact_destination(cg_left(cg_left(e)), plan) {
        if plan.read == 0 || plan.pushed {
            return false
        }
        plan.pushed = true
        kb_keep_expression(*input, cg_arg(e, 0), 0)
        kb_keep_expression(*output, cg_arg(e, 0), 0)
        return input.ok && output.ok
    }
    if kind != StmtKind.Variable && kind != StmtKind.Assign && kind != StmtKind.Expression {
        return false
    }
    kb_keep_statement(*input, s)
    kb_keep_statement(*output, s)
    return input.ok && output.ok
}

fun cg_heap_list(t: int) -> bool = tc_kind(t) == TcTypeKind.List && kc_tc_type(t, 18) == 0 &&
kc_tc_type(t, 17) == 0 && kc_tc_type(cg_elem(t), 12) == 0

fun cg_compact_consumer(p: int) -> bool {
    if kc_tc_proc(p, 22) != 0 {
        return true
    }
    body := kc_tc_proc(p, 17)
    count := cg_count(body)
    if count < 4 || kb_kind(cg_child(body, count - 1)) != StmtKind.Return {
        return false
    }
    init := cg_child(body, count - 4)
    reserve := cg_child(body, count - 3)
    loop := cg_child(body, count - 2)
    src := kc_tc_item(4, p, 0)
    if src == 0 || cg_reference(src) || !cg_heap_list(cg_symbol_type(src)) ||
    kc_tc_type(cg_elem(cg_symbol_type(src)), 26) != 0 || kb_kind(init) != StmtKind.Variable ||
    kb_s(init, 3) != 1 || kb_s(init, 2) != 0 || kb_s(init, 5) != 0 || !cg_plain_local(cg_declaration(init, 0)) {
        return false
    }
    e := cg_transfer(reserve)
    it := cg_iterator(loop)
    if kb_kind(reserve) != StmtKind.Expression || tc_expr_kind(e) != ExprKind.Call || tc_call_kind(e) != CallKind.ListReserve ||
    tc_expr_kind(cg_left(e)) != ExprKind.Field || cg_args(e) != 1 || kb_kind(loop) != StmtKind.Range || kb_s(loop, 9) != 0 ||
    cg_iterator_key(loop) != 0 || cg_iterator_value(loop) == 0 || tc_expr_kind(it) != ExprKind.Range ||
    kc_tc_expr(it, 40) != 0 || cg_type(it) != builtins.int_id || tc_expr_kind(cg_left(it)) != ExprKind.Integer ||
    kc_tc_expr(cg_left(it), 17) != 0 {
        return false
    }
    dest := cg_left(cg_left(e))
    field := tc_expr_kind(dest) == ExprKind.Field ? dest : 0
    root := field != 0 ? cg_left(dest) : dest
    dst := cg_declaration(init, 0)
    if tc_expr_kind(root) != ExprKind.Ident || cg_symbol(root) != dst || cg_symbol_type(dst) != kc_tc_proc(p, 1) {
        return false
    }
    if field != 0 && (kc_tc_expr(field, 26) < 0 || tc_kind(cg_type(root)) != TcTypeKind.Struct ||
        kc_tc_type(cg_type(root), 26) != 0 || vc_arena_field(field) >= 0 || tc_unaligned(field)) {
        return false
    }
    elem := cg_elem(cg_type(dest))
    if !cg_heap_list(cg_type(dest)) || !tc_numeric(elem) || kc_tc_type(elem, 26) != 0 ||
    kc_da_type_bytes(elem) != kc_da_type_bytes(cg_elem(cg_symbol_type(src))) {
        return false
    }
    n := cg_arg(e, 0)
    end := cg_right(it)
    if !(kb_length_symbol(n) == src && kb_length_symbol(end) == src) &&
    !(tc_expr_kind(n) == ExprKind.Ident && tc_expr_kind(end) == ExprKind.Ident && cg_symbol(n) == cg_symbol(end) &&
        cg_plain_local(cg_symbol(n)) && cg_type(n) == builtins.int_id) {
        return false
    }
    other := KbKeep{list: src, length_only: true, ok: true}
    for i in 0..count {
        s := cg_child(body, i)
        if s != loop {
            kb_keep_statement(*other, s)
        }
    }
    plan := CgCompaction{src: src, index: cg_iterator_value(loop), dst: dst, field: field}
    if !other.ok || !cg_compact_body(*plan, cg_inner(loop)) || !plan.pushed {
        return false
    }
    kc_tc_proc_set(p, 23, plan.read)
    kc_tc_proc_set(p, 22, reserve)
    return true
}

fun cg_compact_input(p, call, body, at: int) -> bool {
    first := cg_full(call, 0)
    if first == 0 || tc_expr_kind(first) != ExprKind.Ident {
        return false
    }
    x := cg_symbol(first)
    if !cg_plain_local(x) || kc_tc_symbol(x, 4) == 0 || !cg_heap_list(cg_symbol_type(x)) ||
    cg_symbol_type(x) != kc_tc_parameter(p, 0, 0) {
        return false
    }
    for i in 1..kc_tc_proc(p, 6) {
        arg := cg_full(call, i)
        if arg == 0 || !tc_numeric(cg_type(arg)) || ParameterMode(kc_tc_parameter(p, i, 1)) == ParameterMode.Mutate ||
        tc_expr_kind(arg) != ExprKind.Ident && tc_expr_kind(arg) != ExprKind.Integer {
            return false
        }
    }
    k := at - 1
    for k >= 0 {
        decl := cg_child(body, k)
        if kb_kind(decl) == StmtKind.Variable && kb_s(decl, 3) == 1 && cg_declaration(decl, 0) == x {
            if kb_s(decl, 2) != 0 || kb_s(decl, 5) != 0 {
                return false
            }
            break
        }
        k -= 1
    }
    if k < 0 {
        return false
    }
    fill := KbKeep{list: x, ok: true, length_only: true, build_depth: 4}
    for i in k + 1..at {
        kb_keep_statement(*fill, cg_child(body, i))
        if !fill.ok {
            return false
        }
    }
    tail := KbKeep{list: x, ok: true, length_only: true, final_length: true}
    for i in at + 1..cg_count(body) {
        kb_keep_statement(*tail, cg_child(body, i))
        if !tail.ok {
            return false
        }
    }
    return true
}

fun cg_plan_reuse() {
    if kc_bnd_debug() || kc_gg_checked_math() || cp_flag(CpFlag.Hot) || cp_flag(CpFlag.Spawns) || tc_text(13, 0) == "web" {
        return
    }
    for i in 0..cp_count(CpTable.Procedures) {
        caller := cp_item(CpTable.Procedures, i)
        body := kc_tc_proc(caller, 17)
        owner := kc_tc_proc(caller, 4)
        if !cg_plain_block(body) || kc_tc_proc(caller, 5) != 0 || kc_tc_proc(caller, 7) != 0 ||
        owner == 0 || kc_call_package(owner, 0, 0) != 0 {
            continue
        }
        for j in 1..cg_count(body) {
            use := cg_child(body, j)
            if kb_kind(use) != StmtKind.Variable || kb_s(use, 2) != 1 || kb_s(use, 3) != 1 {
                continue
            }
            call := cg_rhs(use, 0)
            if !cg_direct_call(call) || kc_tc_expr(call, 37) == 0 {
                continue
            }
            p := kc_tc_expr(call, 7)
            result := kc_tc_proc(p, 1)
            if !cg_plain_block(kc_tc_proc(p, 17)) || kc_tc_proc(p, 5) != 0 || kc_tc_proc(p, 7) != 0 ||
            kc_ts_proc(p, 5, 0) != 0 || kc_tc_proc(p, 4) != owner || kc_tc_proc(p, 6) != kc_tc_expr(call, 37) ||
            ParameterMode(kc_tc_parameter(p, 0, 1)) != ParameterMode.Read || result == 0 ||
            tc_kind(result) != TcTypeKind.Struct && tc_kind(result) != TcTypeKind.List {
                continue
            }
            if cg_compact_input(p, call, body, j) && cg_compact_consumer(p) {
                kc_tc_expr_set(call, 57, 1)
            }
        }
    }
}

// The borrowed call ABI remains available. Transfer only storage with the
// exact capacity and layout that a fresh reservation would have produced.
fun cg_reuse_reserve(s: int) {
    e := cg_transfer(s)
    recv := cg_left(cg_left(e))
    dst := cg_fresh("compact")
    src := cp_parameter(cg.procedure, 0)
    n := cg_expr(cg_arg(e, 0))
    cg_flush()
    cg_line("{cp_type(cg_type(recv))} *{dst} = {cg_address(recv)};")
    cg_line("if (k_input_owner && !k_input_owner->in && k_input_owner->data && !{dst}->data && !{dst}->in && !{dst}->len &&")
    cg_line("    sizeof(*{dst}->data) == sizeof(*k_input_owner->data) && ({n}) == {src}.len && {src}.len > 0 &&")
    cg_line("    k_input_owner->cap == k_list_room(0, sizeof(*{dst}->data), {src}.len)) {{")
    cg_line("\t{dst}->data = (void *)k_input_owner->data;")
    cg_line("\t{dst}->cap = k_input_owner->cap;")
    cg_line("\tk_input_owner->data = NULL; k_input_owner->cap = 0;")
    cg_line("}}")
}
