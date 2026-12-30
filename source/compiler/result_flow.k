// Tagged-result obligations and their aliases are compiler policy on Kontur.
// Native accessors expose checked AST fields and own its arena storage only.
@safe extern fun kc_ep_source_append(symbol, expression: int)

struct EfExpr {
    kind: ExprKind
    type_id, left, right, condition, block, symbol: int
    call: CallKind
    op: LexKind
    args, full_args, parameters, field: int
    callee: int
    boolean, catch_error: bool
}

struct EfStmt {
    kind: StmtKind
    expression, iterator, body, yes, no, constant, binding, value, target: int
    statements, symbols, lhs, values, results, cases: int
    complete, on_error, bound: bool
}

struct EfPending {
    owner, received, aliases: int
}

struct EfFlow {
    pending: list[EfPending]
    defers: list[int]
    // 1 = ok, 2 = fail. Absence means either tag is possible.
    result_tags: map[int, int]
    reachable: bool
}

struct EfLoop {
    statement, parent, defer_depth: int
    breaks, continues: EfFlow
}

struct EfContext {
    expressions: map[int, EfExpr]
    statements: map[int, EfStmt]
    track_outcome: bool
    parts: map[string, int]
    reported: map[string, bool]
    aliases: list[list[int]]
    loops: list[EfLoop]
    error_type: int
}

fun ef_expr(c: *EfContext, node: int) -> EfExpr {
    if cached := c.expressions.get(node) {
        return cached
    }
    if node == 0 {
        return EfExpr{}
    }
    procedure := kc_tc_expr(node, 7)
    e := EfExpr{
        kind: tc_expr_kind(node), type_id: kc_tc_expr(node, 2), call: tc_call_kind(node),
        left: kc_tc_expr(node, 3), right: kc_tc_expr(node, 4), condition: kc_tc_expr(node, 5),
        block: kc_tc_expr(node, 16), symbol: kc_tc_expr(node, 8),
        args: kc_tc_expr(node, 12), full_args: kc_tc_expr(node, 37),
        parameters: kc_tc_proc(procedure, 6), callee: procedure, op: LexKind(kc_tc_expr(node, 1)),
        boolean: kc_tc_expr(node, 31) != 0, catch_error: kc_sc_extra_expr(node, 1) != 0,
        field: kc_tc_expr(node, 26)
    }
    c.expressions[node] = e
    return e
}

fun ef_stmt(c: *EfContext, node: int) -> EfStmt {
    if cached := c.statements.get(node) {
        return cached
    }
    s := EfStmt{
        kind: StmtKind(kc_sc_statement(node, 0)), expression: kc_sc_statement(node, 1),
        iterator: kc_sc_statement(node, 47), body: kc_sc_statement(node, 2), yes: kc_sc_statement(node, 3),
        no: kc_sc_statement(node, 4), constant: kc_sc_statement(node, 11), binding: kc_sc_statement(node, 5),
        value: kc_sc_statement(node, 48), target: kc_sc_statement(node, 13), complete: kc_sc_statement(node, 25) != 0,
        on_error: kc_sc_statement(node, 10) != 0, bound: kc_sc_statement(node, 29) != 0,
        statements: kc_sc_statement(node, 18), symbols: kc_sc_statement(node, 49), lhs: kc_sc_statement(node, 36),
        values: kc_sc_statement(node, 37), results: kc_sc_statement(node, 9), cases: kc_sc_statement(node, 19)
    }
    c.statements[node] = s
    return s
}

fun ef_has(c: &EfContext, aliases, slot: int) -> bool {
    for value in &c.aliases[aliases] {
        if value == slot {
            return true
        }
    }
    return false
}

fun ef_covers(c: &EfContext, a, b: EfPending) -> bool {
    if a.received != b.received || c.aliases[a.aliases].len > c.aliases[b.aliases].len {
        return false
    }
    for slot in &c.aliases[a.aliases] {
        if !ef_has(c, b.aliases, slot) {
            return false
        }
    }
    return true
}

fun ef_contains(c: &EfContext, f: &EfFlow, p: EfPending) -> bool {
    for old in &f.pending {
        if c.aliases[old.aliases].len == c.aliases[p.aliases].len && ef_covers(c, old, p) {
            return true
        }
    }
    return false
}

fun ef_unique(c: &EfContext, f: *EfFlow) {
    next: list[EfPending]
    for p in &f.pending {
        duplicate := false
        for old in &next {
            if ef_covers(c, old, p) {
                duplicate = true
                break
            }
        }
        if duplicate {
            continue
        }
        keep := 0
        for old_index in 0..next.len {
            old := next[old_index]
            if !ef_covers(c, p, old) {
                next[keep] = old
                keep += 1
            }
        }
        for next.len > keep {
            next.remove(next.len - 1)
        }
        next.push(p)
    }
    f.pending = next.take()
}

fun ef_join(c: *EfContext, a, b: &EfFlow) -> EfFlow {
    if !a.reachable {
        return b.clone()
    }
    if !b.reachable {
        return a.clone()
    }
    result := a.clone()
    // A tag is known at a join only if both incoming paths agree.
    for slot, tag in &a.result_tags {
        if (b.result_tags.get(slot) or 0) != tag {
            result.result_tags.remove(slot)
        }
    }
    for p in &b.pending {
        if !ef_contains(c, &result, p) {
            result.pending.push(p)
        }
    }
    ef_unique(c, *result)
    i := 0
    for i < result.pending.len {
        received := result.pending[i].received
        count := 0
        for j in i..result.pending.len {
            if result.pending[j].received == received {
                count += 1
            }
        }
        if count > 128 {
            common: list[int]
            for slot in &c.aliases[result.pending[i].aliases] {
                all := true
                for j in i + 1..result.pending.len {
                    if result.pending[j].received == received && !ef_has(c, result.pending[j].aliases, slot) {
                        all = false
                        break
                    }
                }
                if all {
                    common.push(slot)
                }
            }
            result.pending[i].aliases = c.aliases.len
            c.aliases.push(common.take())
            next := i + 1
            for j in i + 1..result.pending.len {
                if result.pending[j].received != received {
                    result.pending[next] = result.pending[j]
                    next += 1
                }
            }
            for result.pending.len > next {
                result.pending.remove(result.pending.len - 1)
            }
        }
        i += 1
    }
    return result
}

fun ef_forget(c: &EfContext, f: *EfFlow, slot: int) {
    next := 0
    for pending_index in 0..f.pending.len {
        p := f.pending[pending_index]
        if !ef_has(c, p.aliases, slot) {
            f.pending[next] = p
            next += 1
        }
    }
    for f.pending.len > next {
        f.pending.remove(f.pending.len - 1)
    }
}

fun ef_report(c: *EfContext, p: EfPending) {
    key := "{p.owner}:{p.received}"
    if c.reported.has(key) {
        return
    }
    c.reported[key] = true
    e := ef_expr(*c, p.received)
    name := p.owner != 0 ? tc_text(4, p.owner) : tc_kind(e.type_id) == TcTypeKind.Result ? (kc_english() ? "call" : "вызова") : (kc_english() ? "in the result" : "в результате")
    text := tc_kind(e.type_id) == TcTypeKind.Result ? (kc_english() ? "unhandled result from {name}. Match ok/fail with switch, use or, pass it on, or explicitly discard it with _" : "результат {name} не обработан: используйте switch с ok/fail, or, передайте значение или явно отбросьте через _") : (kc_english() ? "unchecked error from {name}. Check each value, pass it on, or explicitly discard it with _" : "ошибка {name} не проверена: каждое полученное значение нужно проверить, передать или явно отбросить через _")
    tc_error(p.received, &text)
}

fun ef_drop(c: *EfContext, f: *EfFlow, slot: int) {
    if f.result_tags.len != 0 {
        f.result_tags.remove(slot)
    }
    next: list[EfPending]
    for old in &f.pending {
        p := old
        if ef_has(c, p.aliases, slot) {
            aliases: list[int]
            for alias in &c.aliases[p.aliases] {
                if alias != slot {
                    aliases.push(alias)
                }
            }
            if aliases.len == 0 {
                ef_report(*c, p)
                continue
            }
            p.aliases = c.aliases.len
            c.aliases.push(aliases.take())
        }
        next.push(p)
    }
    f.pending = next.take()
    ef_unique(c, *f)
}

fun ef_alias(c: *EfContext, f: *EfFlow, from, to: int) {
    if f.result_tags.len != 0 {
        if tag := f.result_tags.get(from) {
            f.result_tags[to] = tag
        } else {
            f.result_tags.remove(to)
        }
    }
    for i in 0..f.pending.len {
        old := f.pending[i].aliases
        if !ef_has(c, old, from) || ef_has(c, old, to) {
            continue
        }
        aliases := c.aliases[old].clone()
        aliases.push(to)
        f.pending[i].aliases = c.aliases.len
        c.aliases.push(aliases.take())
    }
    ef_unique(c, *f)
}

fun ef_part(c: *EfContext, site, part, type_id, origin, origin_kind: int) -> int {
    key := "{site}:{part}"
    if old := c.parts.get(key) {
        return old
    }
    position := origin_kind != 0 ? ast_symbol_at(origin) : ast_expression_at(origin)
    result := ast_expression(ExprKind.Ident, position, type_id)
    c.parts[key] = result
    return result
}

fun ef_union_case(type_id, value_type: int) -> bool {
    for i in 0..kc_tc_type(type_id, 19) {
        if kc_tc_item(6, type_id, i) == value_type {
            return true
        }
    }
    if tc_kind(value_type) == TcTypeKind.Str {
        for i in 0..kc_tc_type(type_id, 19) {
            if tc_kind(kc_tc_item(6, type_id, i)) == TcTypeKind.String {
                return true
            }
        }
    }
    return false
}

fun ef_error_kind(c: *EfContext, node, error_type: int) -> int {
    if node == 0 {
        return 1
    }
    e := ef_expr(*c, node)
    if tc_kind(error_type) == TcTypeKind.Union && e.type_id != 0 && e.type_id != error_type && ef_union_case(error_type, e.type_id) {
        return 2
    }
    if e.kind == ExprKind.Nil {
        return 1
    }
    if e.kind == ExprKind.Literal && e.type_id == error_type && e.args == 0 && tc_kind(error_type) == TcTypeKind.Error {
        return 1
    }
    if e.kind == ExprKind.Conditional {
        condition := ce_bool(e.condition, true)
        if condition != 0 {
            return ef_error_kind(*c, condition == 2 ? e.left : e.right, error_type)
        }
        a := ef_error_kind(*c, e.left, error_type)
        return a | ef_error_kind(*c, e.right, error_type)
    }
    if e.kind == ExprKind.Call && e.call == CallKind.ErrorNew {
        return 2
    }
    if e.kind == ExprKind.Call && (e.call == CallKind.Clone || e.call == CallKind.Take) && e.type_id == error_type && e.left != 0 {
        source := ef_expr(*c, e.left)
        if source.left != 0 {
            return ef_error_kind(*c, source.left, error_type)
        }
    }
    if e.kind == ExprKind.Call && e.call == CallKind.Convert && e.args == 1 && e.type_id == error_type {
        value_id := ast_argument(node, 0)
        value := ef_expr(*c, value_id)
        if value.type_id == error_type {
            return ef_error_kind(*c, value_id, error_type)
        }
        if tc_kind(error_type) == TcTypeKind.Union && ef_union_case(error_type, value.type_id) {
            return 2
        }
    }
    return 3
}

fun ef_unwind(c: *EfContext, f: *EfFlow, depth, loop: int, error_return: bool) {
    for f.reachable && f.defers.len > depth {
        id := f.defers[f.defers.len - 1]
        f.defers.remove(f.defers.len - 1)
        s := ef_stmt(*c, id)
        if !s.on_error || error_return {
            ef_walk_stmt(*c, *f, s.body, loop)
        }
    }
}

fun ef_exit_path(c: *EfContext, f: *EfFlow, loop: int, error_return: bool) {
    ef_unwind(*c, *f, 0, loop, error_return)
    if !f.reachable {
        return
    }
    for p in &f.pending {
        ef_report(*c, p)
    }
    f.reachable = false
}

fun ef_exit(c: *EfContext, f: *EfFlow, loop, kind: int) {
    if kind == 3 {
        failed := f.clone()
        ef_exit_path(*c, *failed, loop, true)
        ef_exit_path(*c, *f, loop, false)
    } else {
        ef_exit_path(*c, *f, loop, kind == 2)
    }
}

fun ef_take_replacement(c: *EfContext, f: *EfFlow, node, loop: int) {
    e := ef_expr(*c, node)
    if e.args == 0 {
        return
    }
    receiver := ef_expr(*c, e.left)
    source := ef_expr(*c, receiver.left)
    replacement_id := ast_argument(node, 0)
    replacement := ef_expr(*c, replacement_id)
    target := source.kind == ExprKind.Ident ? source.symbol : 0
    kind := tc_kind(replacement.type_id)
    ef_value(*c, *f, replacement_id, replacement_id, target, kind == TcTypeKind.Error || kind == TcTypeKind.Result, loop)
    if target != 0 {
        ef_drop(*c, *f, target)
        ef_alias(*c, *f, replacement_id, target)
    } else {
        ef_forget(c, *f, replacement_id)
    }
    ef_drop(*c, *f, replacement_id)
}

fun ef_walk_expr(c: *EfContext, f: *EfFlow, node, loop: int, consume: bool = true) {
    if node == 0 || !f.reachable {
        return
    }
    e := ef_expr(*c, node)
    if e.kind == ExprKind.Procedure {
        return
    }
    if !consume && tc_kind(e.type_id) == TcTypeKind.Result && (e.kind == ExprKind.Call || e.kind == ExprKind.Catch || e.kind == ExprKind.Fallback) {
        ef_value(*c, *f, node, node, 0, true, loop)
        return
    }
    if e.kind == ExprKind.Call && e.call == CallKind.Take && e.args > 0 && e.left != 0 {
        receiver := ef_expr(*c, e.left)
        if receiver.left != 0 {
            ef_walk_expr(*c, *f, receiver.left, loop)
            ef_take_replacement(*c, *f, node, loop)
            return
        }
    }
    if e.kind == ExprKind.Call && e.call == CallKind.Assert && e.args > 0 {
        ef_condition(*c, *f, ast_argument(node, 0), true, loop)
        return
    }
    if e.kind == ExprKind.Call && e.call == CallKind.TypeIs {
        ef_walk_expr(*c, *f, ast_argument(node, 0), loop, false)
        return
    }
    if e.kind == ExprKind.Call && e.call == CallKind.Panic {
        f.reachable = false
        return
    }
    if e.kind == ExprKind.Ident && e.symbol != 0 {
        if consume || tc_kind(e.type_id) != TcTypeKind.Result {
            ef_forget(c, *f, e.symbol)
        }
        return
    }
    if e.kind == ExprKind.Switch {
        ef_walk_stmt(*c, *f, e.block, loop)
        if consume {
            ef_forget(c, *f, e.symbol)
        }
        return
    }
    if e.kind == ExprKind.Conditional {
        a := f.clone()
        b := f.clone()
        ef_condition(*c, *a, e.condition, true, loop)
        ef_condition(*c, *b, e.condition, false, loop)
        ef_walk_expr(*c, *a, e.left, loop, consume)
        ef_walk_expr(*c, *b, e.right, loop, consume)
        f = ef_join(*c, &a, &b)
        return
    }
    if e.kind == ExprKind.Binary && (e.op == LexKind.AndAnd || e.op == LexKind.OrOr) {
        a := f.clone()
        b := f.clone()
        ef_condition(*c, *a, node, true, loop)
        ef_condition(*c, *b, node, false, loop)
        f = ef_join(*c, &a, &b)
        return
    }
    if e.kind == ExprKind.Binary {
        ef_walk_expr(*c, *f, e.left, loop, false)
        ef_walk_expr(*c, *f, e.right, loop, false)
        return
    }
    if e.kind == ExprKind.Call && (e.call == CallKind.Clone || e.call == CallKind.Take) && e.left != 0 {
        receiver := ef_expr(*c, e.left)
        if receiver.left != 0 {
            ef_walk_expr(*c, *f, receiver.left, loop, consume)
            for i in 0..e.args {
                ef_walk_expr(*c, *f, ast_argument(node, i), loop)
            }
            return
        }
    }
    if e.kind == ExprKind.Call && e.callee != 0 && e.full_args > 0 {
        ef_walk_expr(*c, *f, e.left, loop)
        for i in 0..e.full_args {
            mode := i >= e.parameters ? ParameterMode.Own : ast_parameter_mode(e.callee, i)
            argument := ast_full_argument(node, i)
            ef_walk_expr(*c, *f, argument, loop, mode == ParameterMode.Own)
            if mode == ParameterMode.Mutate && f.result_tags.len != 0 {
                f.result_tags.remove(ef_place_root(*c, argument))
            }
        }
        return
    }
    ef_walk_expr(*c, *f, e.left, loop)
    if e.kind == ExprKind.Catch || e.kind == ExprKind.Fallback {
        branch := f.clone()
        ef_walk_expr(*c, *branch, e.right, loop)
        if e.catch_error {
            ef_exit(*c, *branch, loop, 2)
        } else {
            ef_walk_stmt(*c, *branch, e.block, loop)
        }
        before := f.clone()
        f = ef_join(*c, &before, &branch)
        return
    }
    ef_walk_expr(*c, *f, e.right, loop)
    ef_walk_expr(*c, *f, e.condition, loop)
    for i in 0..e.args {
        ef_walk_expr(*c, *f, ast_argument(node, i), loop)
    }
    if e.kind == ExprKind.Group {
        ef_walk_stmt(*c, *f, e.block, loop)
    }
}

fun ef_condition(c: *EfContext, f: *EfFlow, node: int, truth: bool, loop: int) {
    if node == 0 || !f.reachable {
        return
    }
    e := ef_expr(*c, node)
    if e.kind == ExprKind.Boolean {
        if e.boolean != truth {
            f.reachable = false
        }
        return
    }
    if e.kind == ExprKind.Unary && e.op == LexKind.Bang {
        ef_condition(*c, *f, e.left, !truth, loop)
        return
    }
    if e.kind == ExprKind.Binary && (e.op == LexKind.AndAnd || e.op == LexKind.OrOr) {
        if (e.op == LexKind.AndAnd) == truth {
            ef_condition(*c, *f, e.left, truth, loop)
            ef_condition(*c, *f, e.right, truth, loop)
        } else {
            short_path := f.clone()
            full_path := f.clone()
            ef_condition(*c, *short_path, e.left, truth, loop)
            ef_condition(*c, *full_path, e.left, !truth, loop)
            ef_condition(*c, *full_path, e.right, truth, loop)
            f = ef_join(*c, &short_path, &full_path)
        }
        return
    }
    ef_walk_expr(*c, *f, node, loop)
}

fun ef_value(c: *EfContext, f: *EfFlow, node, slot, owner: int, received_error: bool, loop: int) {
    if node == 0 || !f.reachable {
        return
    }
    e := ef_expr(*c, node)
    if e.kind == ExprKind.Ident && e.symbol != 0 {
        ef_alias(*c, *f, e.symbol, slot)
        return
    }
    if e.kind == ExprKind.Switch {
        ef_walk_stmt(*c, *f, e.block, loop)
        ef_alias(*c, *f, e.symbol, slot)
        for i in 0..f.pending.len {
            if f.pending[i].owner == e.symbol && ef_has(c, f.pending[i].aliases, slot) {
                f.pending[i].owner = owner
            }
        }
        ef_drop(*c, *f, e.symbol)
        return
    }
    if e.kind == ExprKind.Conditional {
        a := f.clone()
        b := f.clone()
        ef_condition(*c, *a, e.condition, true, loop)
        ef_condition(*c, *b, e.condition, false, loop)
        ef_value(*c, *a, e.left, slot, owner, received_error, loop)
        ef_value(*c, *b, e.right, slot, owner, received_error, loop)
        f = ef_join(*c, &a, &b)
        return
    }
    if e.kind == ExprKind.Call && (e.call == CallKind.Clone || e.call == CallKind.Take) && e.left != 0 {
        receiver := ef_expr(*c, e.left)
        if receiver.left != 0 {
            source := ef_expr(*c, receiver.left)
            ef_value(*c, *f, receiver.left, slot, owner, received_error, loop)
            if e.call == CallKind.Take {
                if e.args > 0 {
                    ef_take_replacement(*c, *f, node, loop)
                } else if source.kind == ExprKind.Ident {
                    ef_drop(*c, *f, source.symbol)
                }
            }
            return
        }
    }
    if e.kind == ExprKind.Call && e.call == CallKind.Convert && e.args == 1 && tc_kind(e.type_id) == TcTypeKind.Error {
        value_id := ast_argument(node, 0)
        value := ef_expr(*c, value_id)
        if tc_kind(value.type_id) == TcTypeKind.Error {
            ef_value(*c, *f, value_id, slot, owner, received_error, loop)
            return
        }
    }
    if e.kind == ExprKind.Cast && tc_kind(e.type_id) == TcTypeKind.Error {
        ef_value(*c, *f, e.left, slot, owner, received_error, loop)
        return
    }
    ef_walk_expr(*c, *f, node, loop)
    if c.track_outcome && e.kind == ExprKind.Call && (e.call == CallKind.ResultOk || e.call == CallKind.ResultFail) {
        f.result_tags[slot] = e.call == CallKind.ResultOk ? 1 : 2
    }
    if f.reachable && received_error && (tc_kind(e.type_id) == TcTypeKind.Result || ef_error_kind(*c, node, e.type_id) != 1) {
        for old in &f.pending {
            // The previous iteration may have moved this result into a
            // separate slot (e.g. take). Its last drop checks it there.
            if old.received == node && ef_has(c, old.aliases, slot) {
                ef_report(*c, old)
            }
        }
        aliases := c.aliases.len
        c.aliases.push({slot})
        f.pending.push(EfPending{owner: owner, received: node, aliases: aliases})
    }
}

fun ef_assignment_value(c: *EfContext, statement, index, count: int, tuple: bool) -> int {
    s := ef_stmt(*c, statement)
    if tuple {
        value_id := ast_value(statement, 0)
        value := ef_expr(*c, value_id)
        if index < kc_tc_type(value.type_id, 23) {
            return ef_part(*c, statement, index, kc_tc_field(value.type_id, index, 0), value_id, 0)
        }
        return 0
    }
    return index < s.values ? ast_value(statement, index) : 0
}

fun ef_assignment_owner(c: *EfContext, statement, index: int) -> int {
    s := ef_stmt(*c, statement)
    if s.kind == StmtKind.Variable {
        return ast_binding(statement, index)
    }
    left := ef_expr(*c, ast_target(statement, index))
    return left.kind == ExprKind.Ident ? left.symbol : 0
}

fun ef_walk_stmt(c: *EfContext, f: *EfFlow, node, loop: int) {
    if node == 0 || !f.reachable {
        return
    }
    s := ef_stmt(*c, node)
    part switch s.kind {
    case StmtKind.Block:
        depth := f.defers.len
        for i in 0..s.statements {
            ef_walk_stmt(*c, *f, ast_statement(node, i), loop)
        }
        if f.reachable {
            ef_unwind(*c, *f, depth, loop, false)
        }
        if f.reachable {
            for i in 0..s.statements {
                local_id := ast_statement(node, i)
                local := ef_stmt(*c, local_id)
                if local.kind == StmtKind.Variable {
                    for j in 0..local.symbols {
                        ef_drop(*c, *f, ast_binding(local_id, j))
                    }
                }
            }
        }
    case StmtKind.Variable, StmtKind.Assign:
        if s.kind == StmtKind.Assign {
            for i in 0..s.lhs {
                left := ef_expr(*c, ast_target(node, i))
                if left.kind != ExprKind.Ident {
                    ef_walk_expr(*c, *f, left.left, loop)
                    ef_walk_expr(*c, *f, left.right, loop)
                }
            }
        }
        count := s.kind == StmtKind.Variable ? s.symbols : s.lhs
        first := s.values != 0 ? ast_value(node, 0) : 0
        first_expr := ef_expr(*c, first)
        tuple := s.values == 1 && count > 1 && tc_kind(first_expr.type_id) == TcTypeKind.Tuple
        if tuple {
            ef_walk_expr(*c, *f, first, loop)
        }
        for i in 0..count {
            owner := ef_assignment_owner(*c, node, i)
            value_id := ef_assignment_value(*c, node, i, count, tuple)
            if value_id != 0 {
                value := ef_expr(*c, value_id)
                kind := tc_kind(value.type_id)
                obligation := kind == TcTypeKind.Result || kind == TcTypeKind.Error || (tuple && i == count - 1 && tc_kind(first_expr.type_id) == TcTypeKind.Result)
                ef_value(*c, *f, value_id, value_id, owner, obligation, loop)
            }
        }
        for i in 0..count {
            owner := ef_assignment_owner(*c, node, i)
            value_id := ef_assignment_value(*c, node, i, count, tuple)
            value := ef_expr(*c, value_id)
            owner_type := kc_tc_symbol(owner, 1)
            if owner != 0 && tc_text(4, owner) != "_" && !(value_id != 0 && tc_kind(value.type_id) == TcTypeKind.Result && tc_kind(owner_type) != TcTypeKind.Result) {
                ef_drop(*c, *f, owner)
                if value_id != 0 {
                    ef_alias(*c, *f, value_id, owner)
                }
            } else if value_id != 0 {
                ef_forget(c, *f, value_id)
            }
        }
        if tuple {
            for i in 0..count {
                if i >= kc_tc_type(first_expr.type_id, 23) {
                    break
                }
                ef_drop(*c, *f, ef_assignment_value(*c, node, i, count, true))
            }
        }
        for i in 0..s.values {
            ef_drop(*c, *f, ast_value(node, i))
        }
    case StmtKind.If:
        if s.constant != 0 {
            ef_walk_expr(*c, *f, s.expression, loop)
            ef_walk_stmt(*c, *f, s.constant == 2 ? s.yes : s.no, loop)
            return
        }
        a := f.clone()
        b := f.clone()
        if s.bound {
            ef_walk_expr(*c, *a, s.expression, loop)
            ef_walk_expr(*c, *b, s.expression, loop)
            type_id := kc_tc_symbol(s.binding, 1)
            if s.binding != 0 && tc_kind(type_id) == TcTypeKind.Result {
                value := ef_part(*c, node, 0, type_id, s.binding, 1)
                ef_value(*c, *a, value, s.binding, s.binding, true, loop)
            }
        } else {
            ef_condition(*c, *a, s.expression, true, loop)
            ef_condition(*c, *b, s.expression, false, loop)
        }
        ef_walk_stmt(*c, *a, s.yes, loop)
        ef_walk_stmt(*c, *b, s.no, loop)
        f = ef_join(*c, &a, &b)
    case StmtKind.Range, StmtKind.While:
        ef_walk_expr(*c, *f, s.iterator, loop)
        here := c.loops.len
        c.loops.push(EfLoop{statement: node, parent: loop, defer_depth: f.defers.len})
        header := f.clone()
        for {
            body := header.clone()
            if s.expression != 0 {
                ef_condition(*c, *body, s.expression, true, here)
            }
            type_id := kc_tc_symbol(s.value, 1)
            if s.value != 0 && tc_kind(type_id) == TcTypeKind.Result {
                value := ef_part(*c, node, 0, type_id, s.value, 1)
                ef_value(*c, *body, value, s.value, s.value, true, here)
            }
            ef_walk_stmt(*c, *body, s.body, here)
            if body.reachable && s.value != 0 {
                ef_drop(*c, *body, s.value)
            }
            continues := c.loops[here].continues.clone()
            back := ef_join(*c, &body, &continues)
            next := ef_join(*c, &header, &back)
            // Joining with the previous header can only remove known tags.
            stable := next.pending.len == header.pending.len && next.result_tags.len == header.result_tags.len
            if stable {
                for p in &next.pending {
                    if !ef_contains(c, &header, p) {
                        stable = false
                        break
                    }
                }
            }
            header = next.take()
            if stable {
                break
            }
        }
        if s.expression != 0 {
            ef_condition(*c, *header, s.expression, false, here)
        }
        if s.kind == StmtKind.While && s.expression == 0 {
            header.reachable = false
        }
        breaks := c.loops[here].breaks.clone()
        f = ef_join(*c, &header, &breaks)
    case StmtKind.Switch, StmtKind.Select:
        ef_walk_expr(*c, *f, s.expression, loop)
        result: EfFlow
        complete := s.complete
        for i in 0..s.cases {
            clause := ast_case(node, i)
            selected := kc_sc_case(clause, 9)
            binding := kc_sc_case(clause, 2)
            if kc_sc_case(clause, 5) == 0 && kc_sc_case(clause, 8) == 0 && kc_sc_case(clause, 7) == 0 && selected == 0 && kc_sc_case(clause, 0) == 0 {
                complete = true
            }
            branch := f.clone()
            depth := branch.defers.len
            ef_walk_expr(*c, *branch, selected, loop)
            type_id := kc_tc_symbol(binding, 1)
            if binding != 0 && tc_kind(type_id) == TcTypeKind.Result {
                value := ef_part(*c, clause, 0, type_id, binding, 1)
                ef_value(*c, *branch, value, binding, binding, true, loop)
            }
            for j in 0..kc_sc_count(2, clause) {
                ef_walk_stmt(*c, *branch, ast_case_statement(clause, j), loop)
            }
            if branch.reachable {
                ef_unwind(*c, *branch, depth, loop, false)
            }
            if branch.reachable && binding != 0 {
                ef_drop(*c, *branch, binding)
            }
            result = ef_join(*c, &result, &branch)
        }
        if !complete {
            before := f.clone()
            result = ef_join(*c, &result, &before)
        }
        f = result.take()
    case StmtKind.Return:
        kind := 1
        for i in 0..s.results {
            id := ast_result(node, i)
            if !c.track_outcome || i + 1 != s.results {
                ef_walk_expr(*c, *f, id, loop)
                continue
            }
            last := ef_expr(*c, id)
            if tc_kind(last.type_id) == TcTypeKind.Result {
                // Preserve the returned tag across take(replacement) and
                // multiple assignment. The receiver may already have changed.
                ef_value(*c, *f, id, id, 0, false, loop)
                kind = f.result_tags.get(id) or 3
                ef_forget(c, *f, id)
            } else {
                ef_walk_expr(*c, *f, id, loop)
                kind = tc_kind(last.type_id) == TcTypeKind.Tuple ? 3 : ef_error_kind(*c, id, c.error_type)
            }
        }
        ef_exit(*c, *f, loop, kind)
    case StmtKind.Break, StmtKind.Continue:
        target := loop
        for target != 0 && s.target != 0 && c.loops[target].statement != s.target {
            target = c.loops[target].parent
        }
        if target != 0 {
            depth := c.loops[target].defer_depth
            ef_unwind(*c, *f, depth, loop, false)
            before := s.kind == StmtKind.Break ? c.loops[target].breaks.clone() : c.loops[target].continues.clone()
            joined := ef_join(*c, &before, f)
            if s.kind == StmtKind.Break {
                c.loops[target].breaks = joined.take()
            } else {
                c.loops[target].continues = joined.take()
            }
        }
        f.reachable = false
    case StmtKind.Defer:
        f.defers.push(node)
    case StmtKind.Assembly:
        return
    case StmtKind.Expression:
        ef_walk_expr(*c, *f, s.expression, loop)
    }
}

fun ef_add_source(symbol, expression: int) -> bool {
    if symbol == 0 || expression == 0 {
        return false
    }
    for i in 0..kc_ep_read(3, symbol, 0) {
        if kc_ep_item(3, symbol, i) == expression {
            return false
        }
    }
    kc_ep_source_append(symbol, expression)
    return true
}

fun ef_place_root(c: *EfContext, node: int) -> int {
    if node == 0 {
        return 0
    }
    e := ef_expr(*c, node)
    if e.kind == ExprKind.Ident {
        if e.symbol == 0 {
            return 0
        }
        alias := ast_alias_root(e.symbol)
        return alias != 0 ? alias : ast_storage(e.symbol) ? e.symbol : 0
    }
    if e.kind == ExprKind.Field {
        return e.field >= 0 || e.field == -2 ? ef_place_root(*c, e.left) : 0
    }
    if e.kind == ExprKind.Index {
        left := ef_expr(*c, e.left)
        kind := tc_kind(left.type_id)
        if kind != TcTypeKind.List && kind != TcTypeKind.Array && kind != TcTypeKind.Map && kind != TcTypeKind.Pool {
            return 0
        }
        return ef_place_root(*c, e.left)
    }
    if e.kind == ExprKind.Unbox || (e.kind == ExprKind.Unary && e.op == LexKind.Amp) {
        return ef_place_root(*c, e.left)
    }
    return 0
}

fun ef_sources_expr(c: *EfContext, node: int) {
    if node == 0 {
        return
    }
    e := ef_expr(*c, node)
    if e.kind == ExprKind.Procedure {
        return
    }
    if e.kind == ExprKind.Call && (e.call == CallKind.ThreadRun || e.call == CallKind.TaskRun) && e.right != 0 && e.callee != 0 {
        call := ef_expr(*c, e.right)
        for i in 0..e.parameters {
            if i >= call.full_args {
                break
            }
            _ = ef_add_source(ast_parameter_symbol(e.callee, i), ast_full_argument(e.right, i))
        }
    }
    if e.kind == ExprKind.Call && (e.call == CallKind.ListPush || e.call == CallKind.ListInsert || e.call == CallKind.ListCopy || e.call == CallKind.PoolAdd) && e.left != 0 {
        left := ef_expr(*c, e.left)
        if left.kind == ExprKind.Field {
            root := ef_place_root(*c, left.left)
            if root != 0 {
                for i in 0..e.args {
                    _ = ef_add_source(root, ast_argument(node, i))
                }
            }
        }
    }
    ef_sources_expr(*c, e.left)
    ef_sources_expr(*c, e.right)
    ef_sources_expr(*c, e.condition)
    for i in 0..e.args {
        ef_sources_expr(*c, ast_argument(node, i))
    }
    ef_sources_stmt(*c, e.block)
}

fun ef_sources_stmt(c: *EfContext, node: int) {
    if node == 0 {
        return
    }
    s := ef_stmt(*c, node)
    if c.error_type != 0 && s.kind == StmtKind.Defer && s.on_error {
        c.track_outcome = true
    }
    for i in 0..s.values {
        value := ast_value(node, i)
        if s.kind == StmtKind.Variable && i < s.symbols {
            _ = ef_add_source(ast_binding(node, i), value)
        }
        if s.kind == StmtKind.Assign && i < s.lhs {
            _ = ef_add_source(ef_place_root(*c, ast_target(node, i)), value)
        }
        ef_sources_expr(*c, value)
    }
    if s.binding != 0 {
        _ = ef_add_source(s.binding, s.expression)
    }
    if s.value != 0 && s.iterator != 0 {
        _ = ef_add_source(s.value, s.iterator)
    }
    for i in 0..s.lhs {
        ef_sources_expr(*c, ast_target(node, i))
    }
    for i in 0..s.results {
        ef_sources_expr(*c, ast_result(node, i))
    }
    ef_sources_expr(*c, s.expression)
    ef_sources_expr(*c, s.iterator)
    for i in 0..s.statements {
        ef_sources_stmt(*c, ast_statement(node, i))
    }
    ef_sources_stmt(*c, s.yes)
    ef_sources_stmt(*c, s.no)
    ef_sources_stmt(*c, s.body)
    for i in 0..s.cases {
        clause := ast_case(node, i)
        binding := kc_sc_case(clause, 2)
        if binding != 0 {
            _ = ef_add_source(binding, s.expression)
        }
        for j in 0..kc_sc_count(2, clause) {
            ef_sources_stmt(*c, ast_case_statement(clause, j))
        }
    }
}

fun kc_check_error_flow(procedure: int) {
    result_type := kc_tc_proc(procedure, 1)
    c := EfContext{error_type: tc_kind(result_type) == TcTypeKind.Result ? kc_tc_type(result_type, 2) : 0}
    c.loops.push(EfLoop{})
    body := kc_tc_proc(procedure, 17)
    ef_sources_stmt(*c, body)
    flow := EfFlow{reachable: true}
    for i in 0..kc_tc_proc(procedure, 6) {
        symbol := ast_parameter_symbol(procedure, i)
        type_id := kc_tc_parameter(procedure, i, 0)
        if symbol != 0 && ast_parameter_mode(procedure, i) == ParameterMode.Own && tc_kind(type_id) == TcTypeKind.Result {
            value := ef_part(*c, symbol, 0, type_id, symbol, 1)
            ef_value(*c, *flow, value, symbol, symbol, true, 0)
        }
    }
    ef_walk_stmt(*c, *flow, body, 0)
    if flow.reachable {
        ef_exit(*c, *flow, 0, 1)
    }
}

fun kc_effect_add_source(symbol, expression: int) -> bool {
    return ef_add_source(symbol, expression)
}

fun kc_effect_sources_statement(node: int) {
    c: EfContext
    ef_sources_stmt(*c, node)
}

