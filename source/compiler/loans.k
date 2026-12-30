// Assignment-sensitive loan validation. The graph and its scratch storage
// live for one procedure. Only AST and provenance records cross the ABI.
@safe extern fun kc_bf_text_equal(a, b: int) -> bool

@safe extern fun kc_bf_root_path(root: int) -> int

struct BfNode {
    kind, index: int
    previous: list[int]
}

struct BfLoop {
    statement, stop, again: int
}

struct BfEvent {
    kind, index, order, previous: int
}

struct BfBuild {
    nodes: list[BfNode]
    loops: list[BfLoop]
    uses, mutations, rewinds: list[int]
    events: list[BfEvent]
    head, origins: map[int, int]
    variables, generation: int
    visits: list[u32]
    ast: EfContext
}

struct BfWork {
    node, variable: int
    changed: bool
}

fun borrow_node(g: *BfBuild, kind, index: int) -> int {
    id := g.nodes.len
    g.nodes.push(BfNode{kind: kind, index: index})
    return id
}

fun borrow_edge(g: *BfBuild, from, to: int) {
    g.nodes[to].previous.push(from)
}

// Keep the newest event at the head. Building these chains once lets each
// statement visit only its own events, including when lowering a loop twice.
fun borrow_index_event(g: *BfBuild, kind, index, statement, order: int) {
    older := g.head.get(statement) or 0
    newer := 0
    for older != 0 && g.events[older - 1].order > order {
        newer = older
        older = g.events[older - 1].previous
    }
    g.events.push(BfEvent{kind: kind, index: index, order: order, previous: older})
    if newer == 0 {
        g.head[statement] = g.events.len
    } else {
        g.events[newer - 1].previous = g.events.len
    }
}

fun borrow_index_events(g: *BfBuild) {
    for index, definition in &loan_tables[loan_frame].definitions {
        borrow_index_event(*g, 1, index, definition.statement, definition.order)
    }
    for index, use in &loan_tables[loan_frame].uses {
        borrow_index_event(*g, 2, index, use.statement, use.order)
    }
    for index, mutation in &loan_tables[loan_frame].mutations {
        borrow_index_event(*g, 3, index, mutation.statement, mutation.order)
    }
}

fun borrow_prefix(g: *BfBuild, statement, next: int) -> int {
    result := next
    at := g.head.get(statement) or 0
    for at != 0 {
        e := g.events[at - 1]
        at = e.previous
        id := borrow_node(*g, e.kind, e.index)
        if e.kind == 2 {
            g.uses[e.index] = id
        }
        if e.kind == 3 {
            g.mutations[e.index] = id
        }
        borrow_edge(*g, id, result)
        result = id
    }
    return result
}

fun borrow_list(g: *BfBuild, statement: int, clause: bool, count, next: int) -> int {
    result := next
    at := count
    for at > 0 {
        at -= 1
        child := clause ? ast_case_statement(statement, at) : ast_statement(statement, at)
        result = borrow_statement(*g, child, result)
    }
    return result
}

fun borrow_statement(g: *BfBuild, node, next: int) -> int {
    if node == 0 {
        return next
    }
    s := ef_stmt(*g.ast, node)
    part switch s.kind {
    case StmtKind.Block:
        continuation := borrow_list(*g, node, false, s.statements, next)
        return borrow_prefix(*g, node, continuation)
    case StmtKind.If:
        join := borrow_node(*g, 0, 0)
        if s.constant != 1 {
            branch := borrow_statement(*g, s.yes, next)
            borrow_edge(*g, join, branch)
        }
        if s.constant != 2 {
            branch := borrow_statement(*g, s.no, next)
            borrow_edge(*g, join, branch)
        }
        return borrow_prefix(*g, node, join)
    case StmtKind.Range, StmtKind.While:
        join := borrow_node(*g, 0, 0)
        entry := borrow_prefix(*g, node, join)
        g.loops.push(BfLoop{statement: node, stop: next, again: entry})
        body := borrow_statement(*g, s.body, entry)
        g.loops.remove(g.loops.len - 1)
        loop_index := -1
        for i in 0..loan_tables[loan_frame].loop_statements.len {
            if loan_tables[loan_frame].loop_statements[i] == node {
                loop_index = i
            }
        }
        rewind := borrow_node(*g, 4, loop_index)
        if loop_index >= 0 {
            g.rewinds[loop_index] = rewind
        }
        borrow_edge(*g, rewind, body)
        borrow_edge(*g, join, rewind)
        if s.kind != StmtKind.While || s.expression != 0 {
            borrow_edge(*g, join, next)
        }
        return entry
    case StmtKind.Switch, StmtKind.Select:
        join := borrow_node(*g, 0, 0)
        fallback := false
        for i in 0..s.cases {
            clause := ast_case(node, i)
            branch := borrow_list(*g, clause, true, kc_sc_count(2, clause), next)
            borrow_edge(*g, join, branch)
            if kc_sc_case(clause, 5) == 0 && kc_sc_case(clause, 9) == 0 {
                fallback = true
            }
        }
        if !fallback && s.kind == StmtKind.Switch && !s.complete {
            borrow_edge(*g, join, next)
        }
        return borrow_prefix(*g, node, join)
    case StmtKind.Break, StmtKind.Continue:
        at := g.loops.len
        for at > 0 {
            at -= 1
            loop := g.loops[at]
            if s.target == 0 || s.target == loop.statement {
                return borrow_prefix(*g, node, s.kind == StmtKind.Break ? loop.stop : loop.again)
            }
        }
        return borrow_prefix(*g, node, next)
    case StmtKind.Return:
        return borrow_prefix(*g, node, 0)
    case StmtKind.Defer:
        return next
    }
    return borrow_prefix(*g, node, next)
}

fun borrow_flow_build(g: *BfBuild) {
    // A deferred use or disjoint path can be decided without any CFG.
    // The entry node also marks an already built graph with zero variables.
    if g.nodes.len != 0 {
        return
    }
    borrow_index_events(*g)
    for _ in 0..loan_tables[loan_frame].uses.len {
        g.uses.push(-1)
    }
    for _ in 0..loan_tables[loan_frame].mutations.len {
        g.mutations.push(-1)
    }
    for _ in 0..loan_tables[loan_frame].loop_statements.len {
        g.rewinds.push(-1)
    }
    _ = borrow_node(*g, 0, 0)
    body := kc_tc_proc(ob_context(8), 17)
    if body != 0 {
        _ = borrow_statement(*g, body, 0)
    }
    // Retain the conservative answer for deferred code and oversized graphs.
    // Check the bound before multiplication and touch only visited pages.
    variables := loan_tables[loan_frame].symbols.len
    if variables > 0 && g.nodes.len <= 4000000 / variables {
        g.variables = variables
        for i in 0..variables {
            symbol := loan_tables[loan_frame].symbols[i]
            if !g.origins.has(symbol) {
                g.origins[symbol] = i + 1
            }
        }
    }
}

fun borrow_paths_overlap(a, b: int) -> bool {
    if kc_ep_read(0, a, 0) != kc_ep_read(0, b, 0) {
        return false
    }
    n := kc_ep_read(0, a, 1)
    other := kc_ep_read(0, b, 1)
    if other < n {
        n = other
    }
    for i in 0..n {
        if !kc_bf_text_equal(kc_ep_item(0, a, i), kc_ep_item(0, b, i)) {
            return false
        }
    }
    return true
}

fun borrow_conflict_at(g: *BfBuild, mutation_node, mutation_path, use, rewind_loop: int) -> bool {
    use_node := g.uses[use]
    if g.variables == 0 || mutation_node < 0 || use_node < 0 || loan_tables[loan_frame].uses[use].defer_id != 0 || kc_vs_read(4, loan_tables[loan_frame].uses[use].position, 1) >= (1 << 30) {
        return true
    }
    variable := (g.origins.get(loan_tables[loan_frame].uses[use].symbol) or 0) - 1
    if variable < 0 {
        return true
    }
    g.generation = (g.generation + 1) & 4294967295
    if g.generation == 0 {
        g.visits.clear()
        g.generation = 1
    }
    if g.visits.len == 0 {
        g.visits.reserve(g.nodes.len * g.variables * 2)
    }
    generation := u32(g.generation)
    work: list[BfWork] = {{node: use_node, variable: variable}}
    for work.len != 0 {
        current := work[work.len - 1]
        work.remove(work.len - 1)
        key := (current.node * g.variables + current.variable) * 2 + (current.changed ? 1 : 0)
        for g.visits.len <= key {
            g.visits.push(0)
        }
        if g.visits[key] == generation {
            continue
        }
        g.visits[key] = generation
        if current.node == mutation_node {
            current.changed = true
        }
        kind := g.nodes[current.node].kind
        index := g.nodes[current.node].index
        previous := g.nodes[current.node].previous.len
        if kind == 1 && loan_tables[loan_frame].definitions[index].symbol == loan_tables[loan_frame].symbols[current.variable] {
            definition := loan_tables[loan_frame].definitions[index]
            for i in 0..kc_vc_read(2, definition.origin, 0) {
                path := kc_vc_item(2, definition.origin, i)
                from := (g.origins.get(kc_ep_read(0, path, 0)) or 0) - 1
                if from < 0 {
                    allocated_inside := rewind_loop == 0 || borrow_inside(definition.loop_id, rewind_loop)
                    if current.changed && allocated_inside && borrow_paths_overlap(path, mutation_path) {
                        return true
                    }
                } else {
                    for j in 0..previous {
                        work.push(BfWork{node: g.nodes[current.node].previous[j], variable: from, changed: current.changed})
                    }
                }
            }
            if definition.whole {
                continue
            }
        }
        for j in 0..previous {
            work.push(BfWork{node: g.nodes[current.node].previous[j], variable: current.variable, changed: current.changed})
        }
    }
    return false
}

fun borrow_flow_conflict(g: *BfBuild, mutation, use: int) -> bool {
    if loan_tables[loan_frame].mutations[mutation].defer_id != 0 {
        return true
    }
    borrow_flow_build(*g)
    return borrow_conflict_at(*g, g.mutations[mutation], loan_tables[loan_frame].mutations[mutation].path, use, 0)
}

fun borrow_flow_rewind(g: *BfBuild) {
    ast: EfContext
    for i in 0..loan_tables[loan_frame].loop_statements.len {
        node := loan_tables[loan_frame].loop_statements[i]
        s := ef_stmt(*ast, node)
        iterator := ef_expr(*ast, s.iterator)
        if kc_lc_read(2, node, 1) != 0 || s.kind != StmtKind.Range || s.iterator == 0 || iterator.kind != ExprKind.Range || kc_sc_statement(node, 42) == 0 || kc_sc_statement(node, 43) == 0 {
            continue
        }
        safe := true
        temp_symbol := loan_temp
        temp_path := kc_bf_root_path(temp_symbol)
        for j in 0..loan_tables[loan_frame].uses.len {
            if !safe {
                break
            }
            symbol := loan_tables[loan_frame].uses[j].symbol
            origin := kc_vc_origin_of(symbol)
            if origin == 0 {
                continue
            }
            from_temp := false
            for k in 0..kc_vc_read(2, origin, 0) {
                if kc_ep_read(0, kc_vc_item(2, origin, k), 0) == temp_symbol {
                    from_temp = true
                }
            }
            if from_temp {
                borrow_flow_build(*g)
                if borrow_conflict_at(*g, g.rewinds[i], temp_path, j, kc_lc_read(2, node, 4)) {
                    safe = false
                }
            }
        }
        kc_sc_statement_set(node, 41, safe ? 1 : 0)
    }
}

@safe extern fun kc_borrow_notes() -> bool

@safe extern fun kc_bo_note(symbol, label, text: int)

fun borrow_site_before(left, right: DiagnosticSite) -> bool {
    return left.line < right.line || (left.line == right.line && left.column < right.column)
}

fun borrow_pos_before(a, b: int) -> bool = borrow_site_before(diagnostic_site(a), diagnostic_site(b))

fun borrow_expression_first(ast: *EfContext, expression: int, excerpt: bool = false) -> int {
    root := expression
    for {
        if excerpt && kc_tc_expr(root, 66) != 0 {
            return root
        }
        e := ef_expr(*ast, root)
        if e.kind == ExprKind.Conditional && e.condition != 0 {
            root = e.condition
        }
        else if (e.kind == ExprKind.Index || e.kind == ExprKind.Field || e.kind == ExprKind.Call || e.kind == ExprKind.OptionalField || e.kind == ExprKind.Fallback || e.kind == ExprKind.Catch || e.kind == ExprKind.Binary || e.kind == ExprKind.Cast) && e.left != 0 {
            root = e.left
        }
        else {
            return root
        }
    }
}

fun kc_expr_first(expression: int) -> int {
    ast: EfContext
    return borrow_expression_first(*ast, expression)
}

fun borrow_expression_source(ast: *EfContext, expression: int) -> string {
    first := borrow_expression_first(*ast, expression, true)
    start := diagnostic_site(kc_tc_expr(first, 54))
    end := diagnostic_site(kc_vs_read(3, expression, 0))
    if start.line <= 0 || start.line != end.line || start.file != end.file {
        return tc_expr_name(expression)
    }
    group_column := kc_tc_expr(first, 66)
    if group_column != 0 {
        start.column = group_column
    } else if tc_expr_kind(first) == ExprKind.Ident {
        qualifier := tc_text(1, first)
        if qualifier.len != 0 {
            start.column -= source_width(&qualifier) + 1
        }
    }
    row := tr_text(kc_source_line(start.file, start.line - 1))
    span := source_columns(&row, start.column, end.column)
    if !span.complete || span.end <= span.first {
        return tc_expr_name(expression)
    }
    return row[span.first..span.end].clone()
}

fun expression_source_text(expression: int) -> string {
    ast: EfContext
    return borrow_expression_source(*ast, expression)
}

fun borrow_clone_source(ast: *EfContext, expression: int) -> string {
    text := borrow_expression_source(*ast, expression)
    e := ef_expr(*ast, expression)
    if kc_tc_expr(expression, 66) > 0 {
        return text
    }
    if e.kind == ExprKind.Fallback || e.kind == ExprKind.Binary || e.kind == ExprKind.Conditional || e.kind == ExprKind.Catch || e.kind == ExprKind.Cast {
        return "({text})"
    }
    return text
}

fun kc_clone_source(expression: int) -> int {
    ast: EfContext
    return tc_native_text(borrow_clone_source(*ast, expression))
}

fun kc_contains_view(type_id: int) -> bool {
    if type_id == 0 || type_id == builtins.reflect_field {
        return false
    }
    part switch tc_kind(type_id) {
    case TcTypeKind.Str, TcTypeKind.View:
        return true
    case TcTypeKind.List:
        return kc_tc_type(type_id, 17) != 0
    case TcTypeKind.Array, TcTypeKind.Option:
        return kc_contains_view(kc_tc_type(type_id, 1))
    case TcTypeKind.Result:
        return kc_contains_view(kc_tc_type(type_id, 1)) || kc_contains_view(kc_tc_type(type_id, 2))
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        for i in 0..kc_tc_type(type_id, 23) {
            if kc_tc_field(type_id, i, 2) == 0 && kc_contains_view(kc_tc_field(type_id, i, 0)) {
                return true
            }
        }
    }
    return false
}

fun kc_shares_memory(type_id: int) -> bool {
    return type_id != 0 && (kc_tc_type(type_id, 12) != 0 || kc_contains_view(type_id))
}

fun borrow_path_text(path: int) -> string {
    out := tc_text(4, kc_ep_read(0, path, 0))
    for i in 0..kc_ep_read(0, path, 1) {
        part := tr_text(kc_ep_item(0, path, i))
        if part == "[]" {
            out.push("[...]")
        } else {
            out.push(".{part}")
        }
    }
    return out
}

fun borrow_via_through(via, symbol: int) -> bool {
    current := via
    for current != 0 {
        if current == symbol {
            return true
        }
        current = kc_vs_read(1, current, 7)
    }
    return false
}

fun borrow_type_name(type_id: int) -> string = type_id == 0 ? "" : tc_name(type_id)

fun borrow_copy_hint(ast: *EfContext, symbol: int) -> string {
    name := tc_text(4, symbol)
    type_id := kc_tc_symbol(symbol, 1)
    looks := kc_tc_symbol(symbol, 31) != 0
    slice := tc_kind(type_id) == TcTypeKind.List && kc_tc_type(type_id, 17) != 0
    if looks || slice || type_id == builtins.text_view {
        value := kc_vs_read(1, symbol, 4)
        if value != 0 {
            return "{name} := {borrow_clone_source(*ast, value)}.clone()"
        }
        if slice && !looks {
            return "{name} := xs[a..b].clone()"
        }
        return "{name} := (...).clone()"
    }
    return "{name}: {borrow_type_name(type_id)} = ..."
}

fun borrow_end_note(symbol: int) {
    seen: list[string]
    origin := kc_vc_origin_of(symbol)
    for i in 0..kc_vc_read(2, origin, 0) {
        path := kc_vc_item(2, origin, i)
        text := kc_ep_read(0, path, 0) == loan_temp ? "temp" : borrow_path_text(path)
        found := false
        for previous in &seen {
            if previous == text {
                found = true
            }
        }
        if !found {
            seen.push(text.clone())
        }
    }
    target: string
    for text in &seen {
        if target.len != 0 {
            target.push(", ")
        }
        target.push(text)
    }
    if target.len == 0 {
        target = (kc_english() ? "literal" : "литерал").clone()
    }
    name := tc_text(4, symbol)
    explanation := seen.len != 0 ? (kc_english() ? "borrow without a copy: {name} refers to {target}. Keep {name} in scope only while {target} stays unchanged. Use .clone() for a copy" : "вид, без копии: {name} смотрит в {target} — пока {name} нужен, {target} не меняется; своя копия — .clone()") : (kc_english() ? "{name} borrows a literal without a copy" : "вид на литерал: {name} без копии")
    kc_bo_note(symbol, tc_native_text("→ {target}"), tc_native_text(explanation))
}

fun borrow_record_span(symbol, first, last: int) {
    old := loan_span_heads.get(symbol) or 0
    loan_spans.push(LoanSpan{start: diagnostic_site(first), end: diagnostic_site(last), previous: old})
    loan_span_heads[symbol] = loan_spans.len
}

fun borrow_making(symbol, position: int) -> bool {
    cursor := loan_span_heads.get(symbol) or 0
    if cursor == 0 {
        return false
    }
    at := diagnostic_site(position)
    for cursor != 0 {
        span := loan_spans[cursor - 1]
        if !borrow_site_before(at, span.start) && borrow_site_before(at, span.end) {
            return true
        }
        cursor = span.previous
    }
    return false
}

fun borrow_later_or_again(symbol, mutation, use: int) -> bool {
    changed := loan_tables[loan_frame].mutations[mutation]
    read := loan_tables[loan_frame].uses[use]
    m_defer := changed.defer_id
    u_defer := read.defer_id
    if kc_vs_read(1, symbol, 5) != 0 && changed.deferred && u_defer == 0 {
        return false
    }
    if u_defer != 0 && (kc_vs_read(1, symbol, 5) != 0 || kc_vs_read(1, symbol, 2) > kc_sc_defer(u_defer, 3)) && m_defer != u_defer {
        return false
    }
    later := borrow_pos_before(changed.position, read.position)
    if m_defer != 0 && u_defer != 0 && kc_sc_defer(m_defer, 1) == kc_sc_defer(u_defer, 1) {
        later = m_defer == u_defer ? changed.order < read.order : kc_sc_defer(m_defer, 2) > kc_sc_defer(u_defer, 2)
        if !later {
            return false
        }
    }
    if later {
        return true
    }
    shared := borrow_common_loop(changed.loop_id, read.loop_id)
    return shared != 0 && !borrow_inside(kc_vs_read(1, symbol, 6), shared)
}

// Walk candidate events in source order. The fallback for short lists
// shares the same overlap and lifetime checks and needs no extra storage.
struct BorrowIndex {
    first: map[int, int]
    next: list[int]
}

fun borrow_candidates(writes: bool) -> BorrowIndex {
    result: BorrowIndex
    count := writes ? loan_tables[loan_frame].mutations.len : loan_tables[loan_frame].uses.len
    if count < 16 || loan_tables[loan_frame].symbols.len == 0 || loan_tables[loan_frame].uses.len == 0 || loan_tables[loan_frame].mutations.len == 0 {
        return result
    }
    result.next.reserve(count)
    for _ in 0..count {
        result.next.push(0)
    }
    // Prepend from the end so the first conflict and its note stay stable.
    i := count
    for i > 0 {
        i -= 1
        key := writes ? kc_ep_read(0, loan_tables[loan_frame].mutations[i].path, 0) : loan_tables[loan_frame].uses[i].symbol
        result.next[i] = result.first.get(key) or count
        result.first[key] = i
    }
    return result
}

fun borrow_first(index: &BorrowIndex, key: int) -> int = index.next.len == 0 ? 0 : (index.first.get(key) or index.next.len)

fun borrow_next(index: &BorrowIndex, at: int) -> int = index.next.len == 0 ? at + 1 : index.next[at]

fun kc_borrow_end() {
    graph: BfBuild
    writes := borrow_candidates(true)
    reads := borrow_candidates(false)
    ast: EfContext
    for vi in 0..loan_tables[loan_frame].symbols.len {
        symbol := loan_tables[loan_frame].symbols[vi]
        value := kc_vs_read(1, symbol, 4)
        if kc_vs_read(1, symbol, 5) != 0 && value != 0 && kc_vm_read(2, value, 0) != 0 {
            continue
        }
        origin := kc_vc_origin_of(symbol)
        if kc_tc_symbol(symbol, 1) == builtins.text_view && ast_symbol_kind(symbol) == TcSymbolKind.Variable && kc_vc_read(2, origin, 0) == 0 && kc_vc_read(2, origin, 1) == 0 {
            kc_tc_symbol_set(symbol, 23, 1)
        }
        if kc_borrow_notes() && ast_symbol_kind(symbol) == TcSymbolKind.Variable && kc_tc_symbol(symbol, 30) == 0 && (kc_contains_view(kc_tc_symbol(symbol, 1)) || kc_tc_symbol(symbol, 31) != 0) {
            borrow_end_note(symbol)
        }
        if loan_tables[loan_frame].uses.len == 0 {
            continue
        }
        first := borrow_first(&reads, symbol)
        if first == loan_tables[loan_frame].uses.len {
            continue
        }
        for pi in 0..kc_vc_read(2, origin, 0) {
            path := kc_vc_item(2, origin, pi)
            write := borrow_first(&writes, kc_ep_read(0, path, 0))
            for write < loan_tables[loan_frame].mutations.len {
                mi := write
                write = borrow_next(&writes, mi)
                m_path := loan_tables[loan_frame].mutations[mi].path
                position := loan_tables[loan_frame].mutations[mi].position
                if !borrow_paths_overlap(path, m_path) || (kc_vs_read(1, symbol, 5) == 0 && borrow_pos_before(position, kc_tc_symbol(symbol, 35))) {
                    continue
                }
                if (kc_vs_read(1, symbol, 1) != 0 || kc_tc_symbol(symbol, 3) != 0) && borrow_via_through(kc_vc_read(1, m_path, 0), symbol) {
                    continue
                }
                if borrow_making(symbol, position) {
                    continue
                }
                read := first
                for read < loan_tables[loan_frame].uses.len {
                    ui := read
                    read = borrow_next(&reads, ui)
                    if loan_tables[loan_frame].uses[ui].symbol != symbol {
                        continue
                    }
                    if borrow_later_or_again(symbol, mi, ui) && borrow_flow_conflict(*graph, mi, ui) {
                        via: string
                        native_via := loan_tables[loan_frame].mutations[mi].via
                        if native_via != 0 {
                            via = (kc_english() ? " — {tr_text(native_via)}(...) releases it with temp.reset()" : " — {tr_text(native_via)}(...) её отпускает (в ней temp.reset())").clone()
                        }
                        name := tc_text(4, symbol)
                        declared := kc_vs_read(4, kc_tc_symbol(symbol, 35), 1)
                        used := kc_vs_read(4, loan_tables[loan_frame].uses[ui].position, 1)
                        text := (kc_english() ? "{borrow_path_text(m_path)} changes{via}, but {name} (line {declared}) borrows it and is used again on line {used}. Copy it with {borrow_copy_hint(*ast, symbol)} or finish using {name} first" : "{borrow_path_text(m_path)} меняется{via}, а {name} (строка {declared}) смотрит на неё и используется дальше (строка {used}); возьмите копию: {borrow_copy_hint(*ast, symbol)}, или закончите с {name} раньше")
                        vm_error(position, &text)
                        break
                    }
                }
            }
        }
    }
    borrow_flow_rewind(*graph)
}

fun kc_copy_hint(symbol: int) -> int {
    ast: EfContext
    return tc_native_text(borrow_copy_hint(*ast, symbol))
}

fun kc_via_through(via, symbol: int) -> bool {
    return borrow_via_through(via, symbol)
}

