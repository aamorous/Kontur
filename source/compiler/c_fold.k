// A fold is visible only after the entire chain has been checked. Handles
// are one-based indices, never addresses into this growing list.
struct CgFold {
    reader, item, dst, term, next, row_loop, sum, guard: int
}

cg_folds: list[CgFold]

fun cg_plain_integer(t: int) -> bool = t != 0 && tc_integer(t) && kc_tc_type(t, 13) == 0

fun cg_cast_input(e: int) -> int {
    kind := tc_expr_kind(e)
    if kind == ExprKind.Cast {
        return cg_left(e)
    }
    if kind == ExprKind.Call && tc_call_kind(e) == CallKind.Convert && cg_args(e) == 1 {
        return cg_arg(e, 0)
    }
    return 0
}

fun cg_integer_operand(e: int) -> int {
    if e == 0 || !cg_plain_integer(cg_type(e)) || kc_lane_expr_checked(e) {
        return 0
    }
    x := cg_cast_input(e)
    return x != 0 && cg_plain_integer(cg_type(x)) ? x : 0
}

// Only total, side-effect-free operations can move into the producer.
fun cg_fold_term(e, item: int) -> bool {
    if e == 0 || !cg_plain_integer(cg_type(e)) || kc_lane_expr_checked(e) {
        return false
    }
    switch tc_expr_kind(e) {
    case ExprKind.Ident:
        return cg_symbol(e) == item
    case ExprKind.Integer:
        return true
    case ExprKind.Binary:
        switch cg_op(e) {
        case LexKind.Plus, LexKind.Minus, LexKind.Star, LexKind.PlusWrap, LexKind.MinusWrap, LexKind.StarWrap,
            LexKind.Amp, LexKind.Pipe, LexKind.Caret:
            return cg_fold_term(cg_left(e), item) && cg_fold_term(cg_right(e), item)
        default:
            return false
        }
    default:
        x := cg_integer_operand(e)
        return x != 0 && cg_fold_term(x, item)
    }
}

// Only a comparison of the current element and total integer expressions
// may move to an earlier pass. In particular, no capture of a changing limit.
fun cg_fold_guard(e, item: int) -> bool {
    if e == 0 || tc_expr_kind(e) != ExprKind.Binary || cg_type(e) != builtins.bool_id {
        return false
    }
    switch cg_op(e) {
    case LexKind.Eq, LexKind.Ne, LexKind.Lt, LexKind.Le, LexKind.Gt, LexKind.Ge:
        return cg_fold_term(cg_left(e), item) && cg_fold_term(cg_right(e), item)
    default:
        return false
    }
}

fun cg_labeled(s: int) -> bool = kb_s(s, 27) != 0 || kb_s(s, 28) != 0

fun cg_plain_range(s: int) -> bool = s != 0 && kb_kind(s) == StmtKind.Range && kb_s(s, 9) == 0 &&
kb_s(s, 20) == 0 && !cg_labeled(s)

fun cg_can_fold(frame: bool) -> bool = !kc_bnd_debug() && !kc_gg_checked_math() && !frame && !kc_task_give_on()

fun cg_fold_producer(s, symbol: int) -> bool {
    if !cg_plain_range(s) {
        return false
    }
    if kb_counted_fill(s, symbol) {
        return true
    }
    if cg_count(cg_inner(s)) != 1 || !kb_expression_free(cg_iterator(s), symbol) {
        return false
    }
    push := cg_child(cg_inner(s), 0)
    if kb_kind(push) == StmtKind.If && kb_s(push, 23) == 0 && kc_sc_statement(push, 4) == 0 &&
    cg_count(kc_sc_statement(push, 3)) == 1 && kb_expression_free(cg_transfer(push), symbol) {
        push = cg_child(kc_sc_statement(push, 3), 0)
    }
    return kb_push_target(push) == symbol && kb_expression_free(cg_arg(cg_transfer(push), 0), symbol)
}

fun cg_bound_by(symbol, loop: int) -> bool = symbol == cg_iterator_value(loop) || symbol == cg_iterator_key(loop)

fun cg_unaliased(symbol: int) -> bool = !cg_reference(symbol) && kc_tc_symbol(symbol, 3) == 0 && !kb_alias(symbol)

fun cg_sum_target(add, each, loop: int) -> int {
    if kb_kind(add) != StmtKind.Assign || LexKind(kb_s(add, 16)) != LexKind.PlusAssign ||
    kb_s(add, 4) != 1 || kb_s(add, 2) != 1 || tc_expr_kind(cg_lhs(add, 0)) != ExprKind.Ident {
        return 0
    }
    dst := cg_symbol(cg_lhs(add, 0))
    if dst == 0 || cg_symbol_kind(dst) != TcSymbolKind.Variable || !cg_unaliased(dst) ||
    !cg_plain_integer(cg_symbol_type(dst)) || cg_bound_by(dst, each) || cg_bound_by(dst, loop) {
        return 0
    }
    return dst
}

fun cg_fold_of(symbol: int) -> int = cg_storage_field(cg_storage(symbol), CgStorage.Fold)

// Require one producer and one reader in the declaring block. Preserve the
// point at which the user-visible sum changes, including intervening writes.
fun cg_plan_fold(decl, symbol, required, depth: int, probe: bool = false) -> int {
    t := cg_symbol_type(symbol)
    if (!probe && !cg_can_fold(cg.frame)) || kb_s(decl, 3) != 1 || kb_s(decl, 2) != 0 || kc_bnd_symbol(symbol, 3) != 0 ||
    kc_tc_symbol(symbol, 4) == 0 || kb_alias(symbol) || tc_kind(t) != TcTypeKind.List ||
    kc_tc_type(t, 18) != 0 || kc_tc_type(t, 17) != 0 {
        return 0
    }
    inner := cg_elem(t)
    rows := tc_kind(inner) == TcTypeKind.List && kc_tc_type(inner, 18) == 0 && kc_tc_type(inner, 17) == 0
    elem := rows ? cg_elem(inner) : inner
    if !cg_plain_integer(elem) {
        return 0
    }
    fill, read := 0, 0
    for i in 0..kb_s(decl, 25) {
        use := kb_following(decl, i)
        if kb_statement_free(use, symbol) {
            continue
        }
        if fill == 0 {
            fill = use
        } else if read == 0 {
            read = use
        } else {
            return 0
        }
    }
    if !cg_plain_range(read) || !cg_fold_producer(fill, symbol) || kb_s(read, 26) != 0 ||
    kc_sc_statement(read, 41) != 0 || required != 0 && required != fill {
        return 0
    }
    if !probe && required == 0 && tc_expr_kind(cg_iterator(fill)) == ExprKind.Ident {
        prior := cg_fold_of(cg_symbol(cg_iterator(fill)))
        if prior != 0 && cg_folds[prior - 1].reader == fill && cg_folds[prior - 1].next != 0 {
            return cg_folds[prior - 1].next
        }
    }
    row_loop, each := 0, read
    if rows {
        if !kb_counted_fill(fill, symbol) {
            return 0
        }
        body := cg_inner(fill)
        arg := cg_arg(cg_transfer(cg_child(body, cg_count(body) - 1)), 0)
        procedure := kc_tc_expr(arg, 7)
        current := probe ? hir_owner : cg.procedure
        if cg_type(arg) != inner || procedure == 0 || current == 0 || kc_tc_proc(procedure, 4) != kc_tc_proc(current, 4) {
            return 0
        }
        row_loop = kb_row_factory(arg)
        if row_loop == 0 {
            return 0
        }
        each = kb_private_row(read, symbol)
    } else if !kb_value_iteration(read, symbol) {
        return 0
    }
    if each == 0 || cg_count(cg_inner(each)) != 1 || cg_labeled(each) {
        return 0
    }
    item := cg_iterator_value(each)
    if cg_symbol_type(item) != elem || cg_reference(item) {
        return 0
    }
    add := cg_child(cg_inner(each), 0)
    guard := 0
    if kb_kind(add) == StmtKind.If {
        yes := kc_sc_statement(add, 3)
        guard = cg_transfer(add)
        if kb_s(add, 23) != 0 || kc_sc_statement(add, 4) != 0 || cg_count(yes) != 1 ||
        !cg_fold_guard(guard, item) {
            return 0
        }
        add = cg_child(yes, 0)
    }
    mapped := kb_push_target(add)
    if mapped != 0 && !rows && depth < 8 && cg_fold_term(cg_arg(cg_transfer(add), 0), item) {
        for i in 0..kb_s(decl, 25) {
            following := kb_following(decl, i)
            if following == read {
                break
            }
            if kb_kind(following) != StmtKind.Variable || kb_s(following, 3) != 1 || cg_declaration(following, 0) != mapped {
                continue
            }
            next := cg_plan_fold(following, mapped, read, depth + 1, probe)
            if next == 0 {
                return 0
            }
            if probe {
                return 1
            }
            cg_folds.push(CgFold{reader: read, item: item, dst: mapped, guard: guard, term: cg_arg(cg_transfer(add), 0), next: next})
            return cg_folds.len
        }
        return 0
    }
    dst := cg_sum_target(add, each, read)
    if dst == 0 || !cg_fold_term(cg_rhs(add, 0), item) {
        return 0
    }
    if probe {
        return 1
    }
    cg_folds.push(CgFold{reader: read, item: item, dst: dst, guard: guard, term: cg_rhs(add, 0), row_loop: row_loop})
    return cg_folds.len
}

fun cg_fold_decl(s, symbol: int) -> bool {
    fold := cg_plan_fold(s, symbol, 0, 0)
    if fold == 0 {
        return false
    }
    storage := kc_bnd_storage_new(symbol)
    cg_storage_set(storage, CgStorage.Fold, fold)
    cg_storage_set(storage, CgStorage.RowLoop, cg_folds[fold - 1].row_loop)
    if cg_folds[fold - 1].sum == 0 {
        sum := cg_fresh("fused_sum")
        name := tc_native_text(&sum)
        step := fold
        for step != 0 {
            cg_folds[step - 1].sum = name
            step = cg_folds[step - 1].next
        }
        cg_line("u64 {sum} = 0;")
    }
    return true
}

fun cg_fold_item(fold: int, value: &string) {
    step := cg_folds[fold - 1]
    item := step.item
    saved := cg_name(item)
    name := cg_fresh("fused_item")
    cg_line("{cp_type(cg_symbol_type(item))} {name} = {value};")
    cg_rename(item, &name)
    if step.guard != 0 {
        condition := cg_expr(step.guard)
        cg_flush()
        cg_line("if ({condition}) {{")
        cg_indent(1)
    }
    dst := cg_symbol_type(step.dst)
    term := cg_value(step.term, step.next != 0 ? cg_elem(dst) : dst)
    cg_rename(item, &saved)
    cg_flush()
    cg_line("(void){name};")
    if step.next != 0 {
        cg_fold_item(step.next, &term)
    } else {
        cg_line("{tr_text(step.sum)} += (u64)({term});")
    }
    if step.guard != 0 {
        cg_close()
    }
}

// A chain can be collapsed only if *all* callbacks are total. A captured
// variable, user method, checked operation, call, or different representation
// keeps the normal calls, their evaluation order and ownership boundaries.
fun cg_list_terminal(e: int) -> bool {
    if tc_expr_kind(e) != ExprKind.Call || tc_context(25) == 0 || tc_call_kind(e) != CallKind.Proc ||
    cg_type(e) != builtins.int_id {
        return false
    }
    p := kc_tc_expr(e, 7)
    return p != 0 && kc_tc_proc(p, 4) == tc_context(25) && tc_text(6, p) == "sum"
}

fun cg_list_chain(e: int) -> string {
    if !cg_list_terminal(e) || !cg_can_fold(cg.frame) {
        return ""
    }
    stages: list[int]
    source := e
    for tc_expr_kind(source) == ExprKind.Call {
        p := kc_tc_expr(source, 7)
        if p == 0 || kc_tc_proc(p, 4) != tc_context(25) || cg_full_count(source) != 2 ||
        stages.len >= 8 || tc_call_kind(source) != CallKind.Proc {
            return ""
        }
        method := tc_text(6, p)
        if stages.len != 0 && method != "map" && method != "where" {
            return ""
        }
        callback := cg_full(source, 1)
        if !tc_retain_integer_arrow(callback, false) {
            return ""
        }
        f := kc_tc_expr(callback, 7)
        if kc_tc_proc(f, 2) != 0 || kc_tc_proc(f, 6) != 1 || kc_cp_indirect(f, 0) ||
        kc_tc_parameter(f, 0, 0) != builtins.int_id ||
        kc_tc_proc(f, 1) != (method == "where" ? builtins.bool_id : builtins.int_id) {
            return ""
        }
        stages.push(source)
        source = tc_generic_place(cg_full(source, 0))
        t := cg_type(source)
        if tc_kind(t) != TcTypeKind.List || cg_elem(t) != builtins.int_id ||
        kc_tc_type(t, 17) != 0 || kc_tc_type(t, 18) != 0 {
            return ""
        }
    }
    if stages.len < 2 || tc_expr_kind(source) != ExprKind.Ident || cg_symbol(source) == 0 {
        return ""
    }
    seq := cg_save(cp_type(cg_type(source)), cg_expr(source))
    sum := cg_fresh("chain_sum")
    j := cg_fresh("chain_index")
    item := cg_fresh("chain_item")
    cg_line("u64 {sum} = 0;")
    cg_line("for (k_int {j} = 0; {j} < {seq}.len; ++{j}) {{")
    cg_indent(1)
    cg_line("k_int {item} = {seq}.data[{j}];")
    for offset in 0..stages.len {
        stage := stages[stages.len - 1 - offset]
        call := cg_entry(kc_tc_expr(cg_full(stage, 1), 7))
        if stage == e {
            cg_line("{sum} += (u64){call}({item});")
        } else if tc_text(6, kc_tc_expr(stage, 7)) == "where" {
            cg_line("if (!{call}({item})) continue;")
        } else {
            cg_line("{item} = {call}({item});")
        }
    }
    cg_close()
    return "((k_int){sum})"
}
