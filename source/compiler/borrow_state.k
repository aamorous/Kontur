// A call site can be revisited after the callee's effects reach a fixed
// point. Keep procedure and loop indices stable across nested body checks.
// Paths, symbols and syntax nodes live in the checker arena.
struct LoanDefinition {
    symbol, origin, statement, order, loop_id: int
    whole: bool
}

struct LoanUse {
    symbol, position, statement, order, loop_id, defer_id: int
}

struct LoanMutation {
    path, position, statement, order, loop_id, defer_id, via: int
    deferred: bool
}

struct LoanLock {
    path, symbol, line, type_id: int
    variant, from_get, from_call: bool
}

struct LoanCall {
    expression, statement, order, mutation_order, loop_id, defer_id: int
    guard_start, guard_end: int
    deferred, parallel, locked: bool
}

// Changes inside the expression that creates a view precede the loan.
// Keep those source intervals only for symbols that need them.
struct LoanSpan {
    start, end: DiagnosticSite
    previous: int
}

loan_spans: list[LoanSpan]
loan_span_heads: map[int, int]

struct LoanTable {
    origins: map[int, int]
    symbols, loop_statements: list[int]
    definitions: list[LoanDefinition]
    uses: list[LoanUse]
    mutations: list[LoanMutation]
    calls: list[LoanCall]
    guards: list[LoanLock]
    order, loop_id: int
}

loan_tables: list[LoanTable]
loan_frame: int
loan_temp: int
loan_guards: list[LoanLock]

// A parent link replaces a copy of every enclosing loop at each event.
// Index zero is the outermost scope and never denotes a loop.
loan_parents: list[int]

fun borrow_reset(temporary: int) {
    // Slot zero is an empty summary for procedures without a body. Slot
    // one handles package initializers before the first procedure.
    loan_tables = {{}, {}}
    loan_frame = 1
    loan_parents = {0}
    loan_guards = {}
    loan_spans = {}
    loan_span_heads = {}
    loan_temp = temporary
}

fun borrow_table(procedure: int) -> int = kc_ep_read(11, procedure, 0)

fun borrow_inside(active, id: int) -> bool {
    current := active
    for current > id {
        current = loan_parents[current]
    }
    return current == id && id != 0
}

// Parent indices precede their children. The innermost shared loop is
// enough: if the declaration is inside it, it is inside all its ancestors.
fun borrow_common_loop(left, right: int) -> int {
    a, b := left, right
    for a != b {
        if a > b {
            a = loan_parents[a]
        } else {
            b = loan_parents[b]
        }
    }
    return a
}

fun borrow_position(at: int) -> int {
    return kc_sp_make_position(kc_vs_read(4, at, 1), kc_vs_read(4, at, 2), kc_vs_read(4, at, 0))
}

fun borrow_path_snapshot(path: int) -> int {
    saved := ep_new_path()
    kc_ep_path_copy(saved, path)
    return saved
}

fun borrow_define(symbol, origin, statement: int, whole: bool) {
    order := vs_next_order()
    loan_tables[loan_frame].definitions.push(LoanDefinition{
        symbol: symbol, origin: origin, statement: statement, order: order,
        whole: whole, loop_id: loan_tables[loan_frame].loop_id
    })
}

fun borrow_use(symbol, at, deferred: int) {
    order := vs_next_order()
    loan_tables[loan_frame].uses.push(LoanUse{
        symbol: symbol, position: borrow_position(at), statement: kc_sc_context(0, 0, false),
        order: order, loop_id: loan_tables[loan_frame].loop_id, defer_id: deferred
    })
}

fun borrow_set_site(site: LoanCall) {
    loan_tables[loan_frame].loop_id = site.loop_id
    loan_tables[loan_frame].guards.clear()
    for i in site.guard_start..site.guard_end {
        loan_tables[loan_frame].guards.push(loan_guards[i])
    }
}

fun borrow_guard(path, position, symbol: int, variant, from_call: bool, type_id: int) {
    loan_tables[loan_frame].guards.push(LoanLock{
        path: borrow_path_snapshot(path), symbol: symbol, line: kc_vs_read(4, position, 1),
        type_id: type_id, variant: variant, from_call: from_call
    })
}
