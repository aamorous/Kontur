// Statement nodes carry lexical children explicitly. An 'if' initializer
// and its branches belong to one enclosing scope, including all cleanups.
enum StmtKind {
    Block
    Variable
    Assign
    Expression
    Assembly
    If
    Range
    While
    Switch
    Select
    Return
    Break
    Continue
    Defer
}

struct Statement {
    kind: StmtKind
    token: int
    value, body, other: int
}

export fun kc_statement_limit() -> int = int(StmtKind.Defer)

@safe extern fun kc_ast_statement(kind, token: int) -> int

@safe extern fun kc_stmt_node(id: int) -> int

@safe extern fun kc_statement_kind(stmt: int) -> int

@safe extern fun kc_begin_scope()

@safe extern fun kc_end_scope(block, closing: int)

@safe extern fun kc_scope_span(block, child: int)

@safe extern fun kc_append_child(block, child: int)

@safe extern fun kc_error_count() -> int

@safe extern fun kc_stmt_value(stmt, expr: int)

@safe extern fun kc_stmt_result(stmt, expr: int)

@safe extern fun kc_stmt_target(stmt, expr: int)

@safe extern fun kc_stmt_name(stmt, token: int)

@safe extern fun kc_stmt_assignment(stmt, token: int)

@safe extern fun kc_stmt_type(stmt, type_id, arena_id: int)

@safe extern fun kc_stmt_label(stmt, label: int)

@safe extern fun kc_stmt_binding(stmt, token: int, by_ref, borrowed, with_position: bool)

@safe extern fun kc_loop_binding(stmt, key, value: int, by_ref, shared: bool)

@safe extern fun kc_unsafe_block(block: int)

@safe extern fun kc_view_statement(stmt: int)

@safe extern fun kc_mark_parallel(stmt: int)

@safe extern fun kc_lock_block(block, expr, binding: int, reading: bool)

@safe extern fun kc_spawning_call(call: int)

@safe extern fun kc_range_origin(range, lo: int)

@safe extern fun kc_variable_target(stmt, value: int)

@safe extern fun kc_stmt_name_count(stmt: int) -> int

@safe extern fun kc_stmt_value_count(stmt: int) -> int

fun syntax_view(stmt, at: int) {
    message := (kc_english() ? "a borrow binds one name to one value, as in part := &source" : "view: одно имя и значение — part := &source")
    if stmt == 0 {
        syntax_error(at, message)
        return
    }
    if StmtKind(kc_statement_kind(stmt)) != StmtKind.Variable || kc_stmt_name_count(stmt) != 1 || kc_stmt_value_count(stmt) > 1 {
        syntax_report(SyntaxSite.Statement, stmt, message)
    }
    kc_view_statement(stmt)
}

fun syntax_variable_target(stmt, value: int) {
    if tc_expr_kind(kc_expr_node(value)) != ExprKind.Ident {
        syntax_report(SyntaxSite.Expression, value, (kc_english() ? "only names can appear to the left of ':='" : "слева от «:=» — только имена"))
        return
    }
    kc_variable_target(stmt, value)
}

@safe extern fun kc_if_initializer() -> bool

fun statement(node: Statement) -> int {
    id := kc_ast_statement(int(node.kind), node.token)
    if node.kind == StmtKind.Assembly {
        kc_asm_begin(id)
    }
    if node.value == 0 && node.body == 0 && node.kind != StmtKind.Defer && node.kind != StmtKind.If {
        return id
    }
    stmt := kc_stmt_node(id)
    if node.value != 0 {
        kc_sc_statement_set(stmt, node.kind == StmtKind.Range ? 47 : 1, kc_expr_node(node.value))
    }
    if node.kind == StmtKind.If {
        kc_sc_statement_set(stmt, 3, kc_stmt_node(node.body))
        if node.other != 0 {
            kc_sc_statement_set(stmt, 4, kc_stmt_node(node.other))
        }
        kc_scope_span(id, node.other != 0 ? node.other : node.body)
    } else if node.body != 0 {
        kc_sc_statement_set(stmt, 2, kc_stmt_node(node.body))
    }
    if node.kind == StmtKind.Defer && LexKind(kc_token_kind(node.token)) == LexKind.KwErrdefer {
        kc_sc_statement_set(stmt, 10, 1)
    }
    return id
}

fun newline_before(next: LexKind) -> bool {
    return peek() == LexKind.Semi && peek(1) == next && word_is(kc_cursor(), "\n")
}

fun at_brace() -> bool {
    if newline_before(LexKind.LBrace) {
        _ = kc_advance()
    }
    return peek() == LexKind.LBrace
}

fun open_block() -> int {
    _ = at_brace()
    return expect(LexKind.LBrace, "«{{»")
}

fun end_block() -> bool = peek() == LexKind.RBrace || peek() == LexKind.EOF

fun recover_statement() {
    depth := 0
    for peek() != LexKind.EOF {
        kind := peek()
        if depth == 0 && (kind == LexKind.Semi || kind == LexKind.RBrace) {
            break
        }
        if kind == LexKind.LBrace || kind == LexKind.LParen || kind == LexKind.LBracket {
            depth += 1
        } else if depth > 0 && (kind == LexKind.RBrace || kind == LexKind.RParen || kind == LexKind.RBracket) {
            depth -= 1
        }
        _ = kc_advance()
    }
}

fun parse_block() -> int {
    token := open_block()
    block := statement(Statement{kind: StmtKind.Block, token: token})
    kc_begin_scope()
    for !end_block() {
        if consume(LexKind.Semi) {
            continue
        }
        errors := kc_error_count()
        item := 0
        if peek() == LexKind.LBrace && kc_parser_final_literal() {
            at := kc_cursor()
            value := parse_expression()
            item = statement(Statement{kind: StmtKind.Expression, token: at, value: value})
        } else {
            item = parse_statement()
        }
        if item != 0 {
            kc_append_child(block, item)
        }
        if kc_error_count() > errors {
            recover_statement()
        } else if !end_block() {
            _ = expect(LexKind.Semi, (kc_english() ? "end of line" : "конец строки"))
        }
    }
    closing := expect(LexKind.RBrace, "«}}»")
    kc_end_scope(block, closing)
    return block
}

fun parse_values(stmt: int) {
    kc_stmt_value(stmt, parse_expression())
    for consume(LexKind.Comma) {
        kc_stmt_value(stmt, parse_expression())
    }
}

fun assignment(kind: LexKind) -> bool {
    return kind == LexKind.Assign || (int(kind) >= int(LexKind.PlusAssign) && int(kind) <= int(LexKind.StarWrapAssign))
}

fun simple_statement() -> int {
    at := kc_cursor()
    first := parse_expression()
    rest: list[int]
    for consume(LexKind.Comma) {
        rest.push(parse_expression())
    }
    if consume(LexKind.Define) {
        stmt := statement(Statement{kind: StmtKind.Variable, token: at})
        syntax_variable_target(stmt, first)
        for value in &rest {
            syntax_variable_target(stmt, value)
        }
        parse_values(stmt)
        return stmt
    }
    if assignment(peek()) {
        stmt := statement(Statement{kind: StmtKind.Assign, token: at})
        kc_stmt_assignment(stmt, kc_advance())
        kc_stmt_target(stmt, first)
        for value in &rest {
            kc_stmt_target(stmt, value)
        }
        parse_values(stmt)
        return stmt
    }
    if rest.len != 0 {
        syntax_report(SyntaxSite.Expression, rest[0], (kc_english() ? "comma-separated expressions do not form a statement" : "несколько выражений через запятую — это не оператор"))
    }
    return statement(Statement{kind: StmtKind.Expression, token: at, value: first})
}

fun condition() -> int {
    saved := kc_no_literal()
    kc_set_no_literal(true)
    value := parse_expression()
    kc_set_no_literal(saved)
    return value
}

fun skip_to_block() {
    for peek() != LexKind.EOF && peek() != LexKind.LBrace {
        _ = kc_advance()
    }
}

fun parse_if() -> int {
    token := expect(LexKind.KwIf, "if")
    initial := 0
    if kc_if_initializer() {
        saved := kc_no_literal()
        kc_set_no_literal(true)
        initial = parse_statement()
        kc_set_no_literal(saved)
        if initial != 0 {
            kind := StmtKind(kc_statement_kind(initial))
            if kind != StmtKind.Variable && kind != StmtKind.Assign && kind != StmtKind.Expression {
                syntax_report(SyntaxSite.Statement, initial, (kc_english() ? "expected a declaration, assignment or call before the separator in if" : "перед ; в if — объявление, присваивание или вызов"))
            }
        }
        _ = expect(LexKind.Semi, (kc_english() ? "';' after the if initializer" : "«;» после инициализации if"))
    }
    name := -1
    borrowed, by_ref := false, false
    if peek() == LexKind.Ident && peek(1) == LexKind.Define {
        name = kc_advance()
        _ = kc_advance()
        borrowed = consume(LexKind.Amp)
        by_ref = !borrowed && consume(LexKind.Star)
    }
    value := condition()
    if peek() == LexKind.Assign {
        syntax_error(kc_cursor(), (kc_english() ? "use == for comparison in if, as in if x == 5 {{ }}. A single = assigns a value" : "в условии if сравнивают через ==, а = — присваивание: if x == 5 {{ }}"))
        skip_to_block()
    }
    yes := parse_block()
    no := 0
    if newline_before(LexKind.KwElse) {
        _ = kc_advance()
    }
    if consume(LexKind.KwElse) {
        no = peek() == LexKind.KwIf ? parse_if() : parse_block()
    }
    branch := statement(Statement{kind: StmtKind.If, token: token, value: value, body: yes, other: no})
    if name >= 0 {
        kc_stmt_binding(branch, name, by_ref, borrowed, false)
    }
    if initial == 0 {
        return branch
    }
    scope := statement(Statement{kind: StmtKind.Block, token: token})
    kc_append_child(scope, initial)
    kc_append_child(scope, branch)
    kc_scope_span(scope, branch)
    return scope
}

fun range_header() -> bool {
    k := peek() == LexKind.Amp ? 1 : 0
    if peek(k) != LexKind.Ident {
        return false
    }
    return peek(k + 1) == LexKind.KwIn ||
    (peek(k + 1) == LexKind.Comma && peek(k + 2) == LexKind.Ident && peek(k + 3) == LexKind.KwIn) ||
    (peek(k + 1) == LexKind.Comma && peek(k + 2) == LexKind.Amp && peek(k + 3) == LexKind.Ident && peek(k + 4) == LexKind.KwIn)
}

fun range_value(loop: bool) -> int {
    lo := parse_expression()
    if peek() != LexKind.DotDot && peek() != LexKind.DotDotEq {
        return lo
    }
    token := kc_advance()
    hi := parse_expression()
    range := record(Expression{kind: ExprKind.Range, token: token, left: lo, right: hi})
    if loop {
        kc_range_origin(range, lo)
    }
    return range
}

fun parse_for() -> int {
    token := expect(LexKind.KwFor, "for")
    if at_brace() {
        return statement(Statement{kind: StmtKind.While, token: token, body: parse_block()})
    }
    if !range_header() {
        predicate := 0
        if peek() == LexKind.Ident && peek(1) == LexKind.Define {
            name := token_spelling(kc_cursor())
            syntax_error(kc_cursor(), (kc_english() ? "three-part loops are unsupported. Use for {name} in 0..n for 0 through n-1, a..=b to include b, for x in xs for values, or for i, x in xs for indices and values" : "for с тремя частями (i := 0; i < n; i++) в Kontur нет: for {name} in 0..n — от 0 до n-1 (a..=b — с концом, по списку — for x in xs, с номером — for i, x in xs)"))
            skip_to_block()
        } else {
            predicate = condition()
        }
        return statement(Statement{kind: StmtKind.While, token: token, value: predicate, body: parse_block()})
    }
    saved := kc_no_literal()
    kc_set_no_literal(true)
    by_ref := consume(LexKind.Amp)
    if by_ref {
        syntax_error(kc_cursor(), (kc_english() ? "put the access mode after in, as in for item in &items or for item in *items" : "укажите режим после in: for item in &items или for item in *items"))
    }
    value := expect(LexKind.Ident, (kc_english() ? "a name" : "имя"))
    key := -1
    if consume(LexKind.Comma) {
        key = value
        if by_ref {
            syntax_error(value, (kc_english() ? "the index cannot be borrowed. Use for i, item in *items" : "индекс нельзя брать по ссылке: for i, item in *items"))
            by_ref = false
        }
        if consume(LexKind.Amp) {
            syntax_error(kc_cursor(), (kc_english() ? "put the access mode after in, as in for i, item in *items" : "укажите режим после in: for i, item in *items"))
            by_ref = true
        }
        value = expect(LexKind.Ident, (kc_english() ? "a name" : "имя"))
    }
    _ = expect(LexKind.KwIn, "in")
    shared := consume(LexKind.Amp)
    if !shared && consume(LexKind.Star) {
        by_ref = true
    }
    if (shared && by_ref) || peek() == LexKind.Amp || peek() == LexKind.Star {
        syntax_error(value, (kc_english() ? "choose one iteration mode, in &items or in *items" : "укажите один режим обхода: in &items или in *items"))
    }
    iter := range_value(true)
    kc_set_no_literal(saved)
    loop := statement(Statement{kind: StmtKind.Range, token: token, value: iter, body: parse_block()})
    kc_loop_binding(loop, key, value, by_ref, shared)
    kc_set_no_literal(saved)
    return loop
}

// A select arm has exactly one channel operation. Switch arms can contain
// ranges, bare result tags or destructured payloads.
@safe extern fun kc_case(stmt, token: int) -> int

@safe extern fun kc_case_value(clause, expr: int, bare: bool)

@safe extern fun kc_case_statement(clause, stmt: int)

@safe extern fun kc_case_tag(clause: int, success: bool)

@safe extern fun kc_case_name(clause, token: int)

@safe extern fun kc_unpack_case(clause, stmt, kind, name: int)

@safe extern fun kc_case_select(clause, call: int)

@safe extern fun kc_seek(token: int)

@safe extern fun kc_partial(stmt: int)

fun payload_clause(clause, at: int) {
    kc_case_tag(clause, word_is(kc_advance(), "ok"))
    _ = kc_advance()
    names: list[int]
    if peek() != LexKind.RParen {
        for {
            names.push(expect(LexKind.Ident, (kc_english() ? "a name for the result value" : "имя значения результата")))
            if !consume(LexKind.Comma) {
                break
            }
        }
    }
    if names.len == 1 {
        kc_case_name(clause, names[0])
    } else if names.len > 1 {
        // A synthetic local receives the payload before ordinary tuple
        // unpacking. It follows exactly the same ownership rules as a let.
        unpack := statement(Statement{kind: StmtKind.Variable, token: at})
        for name in &names {
            kc_stmt_name(unpack, name)
        }
        kc_unpack_case(clause, unpack, int(ExprKind.Ident), tc_native_text("$result_payload"))
    }
    _ = expect(LexKind.RParen, (kc_english() ? "')' after the result binding" : "«)» после имени значения результата"))
}

fun switch_labels(clause, at: int) {
    tag := peek() == LexKind.Ident && (word_is(kc_cursor(), "ok") || word_is(kc_cursor(), "fail"))
    if tag && peek(1) == LexKind.Colon {
        label := record(Expression{kind: ExprKind.Ident, token: kc_advance()})
        kc_case_value(clause, label, true)
    } else if tag && peek(1) == LexKind.LParen {
        payload_clause(clause, at)
    } else {
        if peek() == LexKind.Ident || peek() == LexKind.Amp {
            start := kc_cursor()
            _ = consume(LexKind.Amp)
            if peek() == LexKind.Ident {
                type_id := parse_type()
                if peek() == LexKind.Ident && peek(1) == LexKind.Colon {
                    binding := kc_advance()
                    syntax_error(binding, (kc_english() ? "bind the name in the switch header: switch {token_spelling(binding)} in ... {{ case {tr_text(kc_type_spelling(type_id))}: ... }}" : "имя — у switch: switch {token_spelling(binding)} in ... {{ case {tr_text(kc_type_spelling(type_id))}: ... }}"))
                } else {
                    kc_seek(start)
                }
            } else {
                kc_seek(start)
            }
        }
        if peek() != LexKind.Colon {
            kc_case_value(clause, range_value(false), false)
            for consume(LexKind.Comma) {
                kc_case_value(clause, range_value(false), false)
            }
        }
    }
}

fun parse_cases(stmt: int, channel: bool, expression_form: bool = false) {
    _ = open_block()
    for !end_block() {
        if consume(LexKind.Semi) {
            continue
        }
        at := kc_cursor()
        clause := kc_case(stmt, at)
        if !consume(LexKind.KwDefault) {
            _ = expect(LexKind.KwCase, (kc_english() ? "case or default" : "case или default"))
            if channel {
                if peek() == LexKind.Ident && peek(1) == LexKind.Define {
                    kc_case_name(clause, kc_advance())
                    _ = kc_advance()
                }
                kc_case_select(clause, parse_expression())
            } else {
                switch_labels(clause, at)
            }
        }
        _ = expect(LexKind.Colon, "«:»")
        if expression_form {
            kc_skip_lines()
            value_at := kc_cursor()
            arm := statement(Statement{kind: StmtKind.Expression, token: value_at, value: parse_expression()})
            kc_case_statement(clause, arm)
            for consume(LexKind.Semi) {}
            if peek() != LexKind.KwCase && peek() != LexKind.KwDefault && !end_block() {
                syntax_error(kc_cursor(), (kc_english() ? "each arm of a switch expression must contain one expression" : "ветка switch-выражения содержит одно выражение"))
                for peek() != LexKind.KwCase && peek() != LexKind.KwDefault && !end_block() {
                    _ = kc_advance()
                }
            }
            continue
        }
        for peek() != LexKind.KwCase && peek() != LexKind.KwDefault && !end_block() {
            if consume(LexKind.Semi) {
                continue
            }
            child := parse_statement()
            if child != 0 {
                kc_case_statement(clause, child)
            }
            if peek() != LexKind.RBrace && peek() != LexKind.KwCase && peek() != LexKind.KwDefault {
                _ = expect(LexKind.Semi, (kc_english() ? "end of line" : "конец строки"))
            }
        }
    }
    _ = expect(LexKind.RBrace, "«}}»")
}

fun parse_switch(expression_form: bool = false) -> int {
    token := expect(LexKind.KwSwitch, "switch")
    name := -1
    by_ref := false
    if peek() == LexKind.Ident && peek(1) == LexKind.KwIn {
        name = kc_advance()
        _ = kc_advance()
        by_ref = consume(LexKind.Star)
    }
    value := condition()
    stmt := statement(Statement{kind: StmtKind.Switch, token: token, value: value})
    if name >= 0 {
        kc_stmt_binding(stmt, name, by_ref, false, true)
    }
    parse_cases(stmt, false, expression_form)
    return stmt
}

fun names_then_colon() -> bool {
    offset := 0
    for peek(offset) == LexKind.Ident {
        if peek(offset + 1) == LexKind.Colon {
            return true
        }
        if peek(offset + 1) != LexKind.Comma {
            break
        }
        offset += 2
    }
    return false
}

fun typed_local() -> int {
    at := kc_advance()
    stmt := statement(Statement{kind: StmtKind.Variable, token: at})
    kc_stmt_name(stmt, at)
    for consume(LexKind.Comma) {
        token := kc_advance()
        local_name(token)
        kc_stmt_name(stmt, token)
    }
    _ = expect(LexKind.Colon, "«:»")
    type_id := parse_type()
    arena_id := consume(LexKind.KwIn) ? parse_expression() : 0
    kc_stmt_type(stmt, type_id, arena_id)
    if consume(LexKind.Assign) {
        parse_values(stmt)
    }
    return stmt
}

fun task_statement() -> int {
    token := kc_advance()
    if word_is(token, "go") {
        syntax_error(token, (kc_english() ? "use task f(x) to start a task" : "go нет — задача запускается так: task f(x)"))
    }
    value := parse_expression()
    target := syntax_task_target(token, "#run")
    call := record(Expression{kind: ExprKind.Call, token: token, left: target})
    if !syntax_task(call, value, "task") {
        return 0
    }
    kc_spawning_call(call)
    return statement(Statement{kind: StmtKind.Expression, token: token, value: call})
}

fun lock_statement() -> int {
    _ = kc_advance()
    name := -1
    if peek() == LexKind.Ident && peek(1) == LexKind.Define {
        name = kc_advance()
        _ = kc_advance()
    }
    reading := consume(LexKind.Amp)
    if !reading {
        _ = expect(LexKind.Star, (kc_english() ? "* for write access or & for read access" : "* для записи или & для чтения"))
    }
    mutex := condition()
    block := parse_block()
    if name < 0 && tc_expr_kind(kc_expr_node(mutex)) != ExprKind.Ident {
        syntax_report(SyntaxSite.Expression, mutex, (kc_english() ? "use lock *m {{ ... }} for a variable. Bind a field to a name with lock s := *game.stats {{ s.hits += 1 }}" : "lock — у переменной: lock *m {{ ... }}; у поля — с именем: lock s := *game.stats {{ s.hits += 1 }}"))
    } else {
        kc_lock_block(block, mutex, name, reading)
    }
    return block
}

fun parse_statement() -> int {
    kc_parser_recover_keywords()
    at := kc_cursor()
    kind := peek()
    if kind == LexKind.Ident && kc_parser_assembly_ahead() {
        return parse_assembly()
    }
    if kind == LexKind.Ident && word_is(at, "view") && peek(1) == LexKind.Ident {
        syntax_error(kc_advance(), (kc_english() ? "use part := &source or part: &T for read access" : "для чтения используйте part := &source либо part: &T"))
        local := parse_statement()
        syntax_view(local, at)
        return local
    }
    local_name(at)
    part switch kind {
    case LexKind.LBrace:
        return parse_block()
    case LexKind.KwIf:
        return parse_if()
    case LexKind.KwFor:
        return parse_for()
    case LexKind.KwUnsafe:
        _ = kc_advance()
        block := parse_block()
        kc_unsafe_block(block)
        return block
    case LexKind.KwSwitch:
        return parse_switch()
    case LexKind.KwSelect:
        stmt := statement(Statement{kind: StmtKind.Select, token: kc_advance()})
        parse_cases(stmt, true)
        return stmt
    case LexKind.KwReturn:
        stmt := statement(Statement{kind: StmtKind.Return, token: kc_advance()})
        if peek() != LexKind.Semi && peek() != LexKind.RBrace {
            kc_stmt_result(stmt, parse_expression())
            for consume(LexKind.Comma) {
                kc_stmt_result(stmt, parse_expression())
            }
        }
        return stmt
    case LexKind.KwBreak, LexKind.KwContinue:
        jump := kind == LexKind.KwBreak ? StmtKind.Break : StmtKind.Continue
        stmt := statement(Statement{kind: jump, token: kc_advance()})
        if peek() == LexKind.Ident {
            kc_stmt_label(stmt, kc_advance())
        }
        return stmt
    case LexKind.KwDefer, LexKind.KwErrdefer:
        _ = kc_advance()
        body := parse_statement()
        return statement(Statement{kind: StmtKind.Defer, token: at, body: body})
    }
    if kind == LexKind.Ident {
        if peek(1) == LexKind.Colon && peek(2) == LexKind.KwFor {
            _ = kc_advance()
            _ = kc_advance()
            loop := parse_for()
            kc_stmt_label(loop, at)
            return loop
        }
        if peek(1) == LexKind.KwSwitch && (word_is(at, "part") || word_is(at, "partial")) {
            _ = kc_advance()
            if word_is(at, "partial") {
                syntax_error(at, (kc_english() ? "partial switch was renamed to part switch x {{ ... }} for intentionally incomplete matches" : "partial switch больше нет: part switch x {{ ... }} (не все значения — нарочно)"))
            }
            stmt := parse_switch()
            kc_partial(stmt)
            return stmt
        }
        if peek(1) == LexKind.KwFor && word_is(at, "parallel") {
            _ = kc_advance()
            loop := parse_for()
            if StmtKind(kc_statement_kind(loop)) == StmtKind.Range {
                kc_mark_parallel(loop)
            } else {
                syntax_report(SyntaxSite.Statement, loop, (kc_english() ? "parallel for expects a range, list or array, as in parallel for i in 0..n {{ }}" : "parallel for — по диапазону, списку или массиву: parallel for i in 0..n {{ }}"))
            }
            return loop
        }
        if peek(1) == LexKind.Ident && (word_is(at, "task") || word_is(at, "go")) {
            return task_statement()
        }
        if (peek(1) == LexKind.Ident || peek(1) == LexKind.Amp || peek(1) == LexKind.Star) && word_is(at, "lock") {
            return lock_statement()
        }
        if names_then_colon() {
            return typed_local()
        }
    }
    if kc_parser_old_declaration() {
        for peek() != LexKind.Semi && !end_block() {
            _ = kc_advance()
        }
        return 0
    }
    return simple_statement()
}

