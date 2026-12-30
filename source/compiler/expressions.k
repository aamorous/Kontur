// Syntax. Token IDs are absolute within the current file. Tree handles
// start at one, with zero reserved for absent children. Publishing a node
// never exposes the storage of the parser or of any of its children.
// Checked calls share one classification throughout the compiler. The native tree
// only stores the ordinal. Keep existing ordinals stable for the serialized IR.
enum CallKind {
    Proc
    Convert
    TypeIs
    Print
    Debug
    TempFormat
    TempReset
    TempReserve
    TempUsed
    ListPush
    ListInsert
    ListSwap
    ListReserve
    ListPop
    ListRemove
    ListSwapRemove
    ListGet
    SetHas
    ListClear
    ListCopy
    ArenaReset
    ArenaUsed
    ArenaReserved
    ArenaPeak
    ArenaGrowths
    ArenaReserve
    ArenaReserveVirtual
    ArenaTrim
    Clone
    BoxNew
    ProcValue
    UnionGet
    UnionTake
    EnumParse
    Take
    StringPush
    StringClear
    StringReserve
    Len
    Panic
    Assert
    ErrorNew
    ResultOk
    ResultFail
    Addr
    SizeOf
    TempCstr
    ThreadRun
    TaskRun
    TaskChannel
    TaskAfter
    TaskStopping
    ChanSend
    ChanRecv
    ChanClose
    ChanTryRecv
    MapHas
    MapGet
    MapRemove
    MapClear
    MapReserve
    PoolAdd
    PoolHas
    PoolRemove
    PoolGet
    PoolClear
    EmbedProgram
    EmbedFile
    JsonEncode
    JsonPretty
    JsonDecode
    BinarySend
    BinaryBlob
    BinaryEncode
    BinaryDecode
    New
    Free
    ThreadWait
    MutexNew
    MutexHeld
    SharedNew
    AtomicNew
    AtomicOp
    FutureWait
    FutureReady
    ThreadCpus
}

enum ExprKind {
    Ident
    Integer
    Float
    String
    Boolean
    Binary
    Unary
    Call
    Field
    OptionalField
    Cast
    Index
    Literal
    Conditional
    Range
    Variadic
    Catch
    Fallback
    None
    Nil
    Group
    Unbox
    Procedure
    Switch
}

export fun kc_expression_limit() -> int = int(ExprKind.Switch)

struct Expression {
    kind: ExprKind
    token: int
    left, right, condition, type_id, block: int
}

@safe extern fun kc_cursor() -> int

@safe extern fun kc_token_kind(index: int) -> int

@safe extern fun kc_token_text(index: int) -> ptr[u8]

@safe extern fun kc_advance() -> int

@safe extern fun kc_syntax_error(token, message: int, suppress_followups: bool)

@safe extern fun kc_ast_expr(kind, token, left, right, condition, type_id, block: int) -> int

@safe extern fun kc_end_expr(expr: int)

@safe extern fun kc_add_argument(container, value, label: int)

@safe extern fun kc_float_digits(id, text: int)

// Spelling, operators and propagation are derived here. Storage writes
// receive the final values, including the return flag of a catch block.
fun syntax_payload(e: Expression, id: int) {
    node := kc_expr_node(id)
    part switch e.kind {
    case ExprKind.Ident, ExprKind.Field, ExprKind.OptionalField:
        name := kc_token_field(e.token, 2)
        if e.kind == ExprKind.Ident && e.type_id != 0 && LexKind(kc_token_kind(e.token)) != LexKind.Star {
            name = kc_tr_node(kc_parsed_type(e.type_id), 1, 0)
        }
        kc_tc_expr_set(node, 60, name)
    case ExprKind.Integer:
        if LexKind(kc_token_kind(e.token)) == LexKind.Char {
            kc_tc_expr_set(node, 17, kc_token_field(e.token, 3))
            kc_tc_expr_text(node, kc_token_field(e.token, 2))
        }
    case ExprKind.Float:
        raw := token_spelling(e.token)
        digits: string
        digits.reserve(raw.len)
        for i in 0..raw.len {
            if raw[i] != '_' {
                digits.push(raw[i])
            }
        }
        kc_float_digits(id, tc_native_text(&digits))
    case ExprKind.String:
        kc_tc_expr_text(node, kc_token_field(e.token, 2))
    case ExprKind.Boolean:
        kc_tc_expr_set(node, 31, LexKind(kc_token_kind(e.token)) == LexKind.KwTrue ? 1 : 0)
    case ExprKind.Range:
        kc_tc_expr_set(node, 40, LexKind(kc_token_kind(e.token)) == LexKind.DotDotEq ? 1 : 0)
    case ExprKind.Unary, ExprKind.Binary:
        op := LexKind(kc_token_kind(e.token))
        if e.kind == ExprKind.Unary && op == LexKind.Star {
            op = LexKind.Amp
        }
        kc_tc_expr_set(node, 1, int(op))
    case ExprKind.Switch:
        kc_sc_statement_set(kc_tc_expr(node, 16), 24, 1)
    case ExprKind.Catch:
        block := kc_tc_expr(node, 16)
        if block != 0 && kc_sc_statement(block, 18) != 0 {
            first := kc_sc_item(1, block, 0)
            if StmtKind(kc_sc_statement(first, 0)) == StmtKind.Return {
                kc_sc_extra_expr_set(node, 0, 1)
            }
        }
    }
}

fun syntax_identifier(token: int, name: &string) -> int {
    id := kc_ast_expr(int(ExprKind.Ident), token, 0, 0, 0, 0, 0)
    kc_tc_expr_set(kc_expr_node(id), 60, tc_native_text(name))
    return id
}

fun syntax_task_target(token: int, name: &string = "") -> int {
    module := syntax_identifier(token, "task")
    id := kc_ast_expr(int(ExprKind.Field), token, module, 0, 0, 0, 0)
    kc_tc_expr_set(kc_expr_node(id), 60, name.len != 0 ? tc_native_text(name) : kc_token_field(token, 2))
    return id
}

@safe extern fun kc_expr_node(id: int) -> int

@safe extern fun kc_expr_loan(id: int, value: bool)

fun record(e: Expression) -> int {
    if e.kind == ExprKind.Unary && LexKind(kc_token_kind(e.token)) == LexKind.Amp {
        place := kc_expr_node(e.left)
        if kc_tc_expr(place, 65) != 0 || (tc_expr_kind(place) == ExprKind.Unary && LexKind(kc_tc_expr(place, 1)) == LexKind.Amp) {
            syntax_error(e.token, (kc_english() ? "choose one access mode, &x or *x" : "укажите один режим доступа: &x или *x"))
        }
        kc_expr_loan(e.left, true)
        return e.left
    }
    id := kc_ast_expr(int(e.kind), e.token, e.left, e.right, e.condition, e.type_id, e.block)
    syntax_payload(e, id)
    if (e.kind == ExprKind.Catch || e.kind == ExprKind.Fallback) && e.left != 0 && kc_tc_expr(kc_expr_node(e.left), 65) != 0 {
        kc_expr_loan(id, true)
        kc_expr_loan(e.left, false)
    }
    return id
}

fun finish(e: Expression) -> int {
    id := record(e)
    kc_end_expr(id)
    return id
}

fun peek(offset: int = 0) -> LexKind = LexKind(kc_token_kind(kc_cursor() + offset))

fun consume(kind: LexKind) -> bool {
    if peek() != kind {
        return false
    }
    _ = kc_advance()
    return true
}

fun word_is(token: int, word: &string) -> bool {
    unsafe {
        return string(kc_token_text(token)) == word
    }
}

fun syntax_error(token: int, message: &string, suppress_followups: bool = false) {
    kc_syntax_error(token, tc_native_text(message), suppress_followups)
}

fun kc_skip_lines() {
    for peek() == LexKind.Semi && word_is(kc_cursor(), "\n") {
        _ = kc_advance()
    }
}

fun token_description(token: int) -> string {
    part switch LexKind(kc_token_kind(token)) {
    case LexKind.EOF:
        return (kc_english() ? "end of file" : "конец файла").clone()
    case LexKind.Semi:
        return word_is(token, "\n") ? (kc_english() ? "end of line" : "конец строки") : "«;»"
    case LexKind.String:
        return (kc_english() ? "a string" : "строка").clone()
    case LexKind.Tag:
        return (kc_english() ? "a tag in \x60…\x60" : "тег в \x60…\x60").clone()
    }
    return token_spelling(token)
}

fun keyword_problem(token: int) {
    syntax_error(token, (kc_english() ? "{token_spelling(token)} is a keyword. Choose another name" : "{token_spelling(token)} — ключевое слово, выберите другое имя"))
}

fun open_interpolation(text: &string) -> bool {
    i, depth := 0, 0
    for i < text.len {
        c := text[i]
        i += 1
        if (c == '{' || c == '}') && i < text.len && text[i] == c {
            i += 1
        } else if c == '{' {
            depth += 1
        } else if c == '}' && depth > 0 {
            depth -= 1
        }
    }
    return depth != 0
}

// f()?(x) can be a valid call. Suggest a spaced ternary only after a colon
// appears where the statement should have ended.
fun ternary_hint(at: int) -> bool {
    if at == 0 || peek(-1) != LexKind.RParen {
        return false
    }
    depth := 1
    i := at - 2
    for i > 0 {
        kind := LexKind(kc_token_kind(i))
        if kind == LexKind.RParen {
            depth += 1
        } else if kind == LexKind.LParen {
            depth -= 1
            if depth == 0 {
                if LexKind(kc_token_kind(i - 1)) == LexKind.Question {
                    syntax_error(i - 1, (kc_english() ? "add a space before the ternary '?', as in condition ? (a) : b" : "перед тернарным «?» нужен пробел. Пишите «условие ? (а) : б»"))
                    return true
                }
                return false
            }
        }
        i -= 1
    }
    return false
}

fun syntax_expected(kind: LexKind, what: &string) -> int {
    at := kc_cursor()
    actual := peek()
    if kind == LexKind.Semi && actual == LexKind.Colon && ternary_hint(at) {
        return kc_advance()
    }
    if kind == LexKind.Ident && parser_keyword(actual) {
        keyword_problem(at)
    } else {
        hint: string
        for back in 1..4 {
            if at >= back && peek(-back) == LexKind.String && open_interpolation(token_spelling(at - back)) {
                hint = (kc_english() ? " (quotes inside {{…}} end the string. Move the value to a variable)" : " (внутри {{…}} в строке кавычки нельзя: строка кончилась на них; вынесите значение в переменную)").clone()
                break
            }
        }
        syntax_error(at, (kc_english() ? "expected {what}, found {token_description(at)}{hint}" : "ожидалось {what}, а здесь {token_description(at)}{hint}"), true)
    }
    if actual != LexKind.EOF {
        _ = kc_advance()
    }
    return at
}

fun expect(kind: LexKind, what: &string) -> int {
    if peek() == kind {
        return kc_advance()
    }
    return syntax_expected(kind, what)
}

fun unary(kind: LexKind) -> bool {
    part switch kind {
    case LexKind.Minus, LexKind.Bang, LexKind.Tilde, LexKind.Amp, LexKind.Star, LexKind.Plus:
        return true
    }
    return false
}

fun precedence(kind: LexKind) -> int {
    switch kind {
    case LexKind.OrOr:
        return 1
    case LexKind.AndAnd:
        return 2
    case LexKind.Eq, LexKind.Ne, LexKind.Lt, LexKind.Le, LexKind.Gt, LexKind.Ge, LexKind.KwIn:
        return 3
    case LexKind.Plus, LexKind.Minus, LexKind.Pipe, LexKind.Caret, LexKind.PlusWrap, LexKind.MinusWrap:
        return 4
    case LexKind.Star, LexKind.Slash, LexKind.Percent, LexKind.Shl, LexKind.Shr, LexKind.Amp, LexKind.StarWrap:
        return 5
    default:
        return 0
    }
}

fun parse_unary() -> int {
    // Unary chains do not consume one native stack frame per operator.
    ops: list[int]
    for {
        kind := peek()
        if kind == LexKind.KwTry {
            syntax_error(kc_advance(), (kc_english() ? "try was removed. Use value := f()? in a function returning T or E" : "try больше нет: value := f()?; результат процедуры — T or E"))
        } else if unary(kind) {
            ops.push(kc_advance())
        } else {
            break
        }
    }
    expr := parse_postfix()
    for {
        op := ops.pop() or break
        expr = finish(Expression{kind: ExprKind.Unary, token: op, left: expr})
    }
    return expr
}

fun type_start(kind: LexKind) -> bool {
    return kind == LexKind.Ident || kind == LexKind.KwFun || kind == LexKind.LParen || kind == LexKind.Star || kind == LexKind.Amp
}

fun type_test(token, expr: int) -> int {
    target := 0
    kind := peek()
    if type_start(kind) {
        target = type_atom(false)
    } else {
        syntax_error(kc_cursor(), (kc_english() ? "expected a type after is, as in value is int or value is list[int]" : "после is нужен тип: value is int или value is list[int]"))
        target = kc_new_syntax_type(tc_native_text("int"), kc_cursor(), 0, 0, false)
        if kind != LexKind.EOF && kind != LexKind.Semi && kind != LexKind.RBrace &&
        kind != LexKind.RParen && kind != LexKind.RBracket {
            _ = kc_advance()
        }
    }
    call := record(Expression{kind: ExprKind.Call, token: token, left: syntax_identifier(token, "#is"), type_id: target})
    kc_add_argument(call, expr, -1)
    kc_end_expr(call)
    return call
}

fun parse_binary(minimum: int) -> int {
    left := parse_unary()
    for peek() == LexKind.Ident && word_is(kc_cursor(), "as") && peek(1) == LexKind.Ident {
        token := kc_advance()
        target := parse_type()
        left = finish(Expression{kind: ExprKind.Cast, token: token, left: left, type_id: target})
    }
    for {
        kind := peek()
        test := kind == LexKind.Ident && word_is(kc_cursor(), "is")
        rank := precedence(test ? LexKind.Eq : kind)
        if rank < minimum {
            return left
        }
        token := kc_advance()
        kc_skip_lines()
        if test {
            left = type_test(token, left)
        } else {
            right := parse_binary(rank + 1)
            left = finish(Expression{kind: ExprKind.Binary, token: token, left: left, right: right})
        }
    }
}

fun expression_end(kind: LexKind) -> bool {
    return kind == LexKind.Semi || kind == LexKind.EOF || kind == LexKind.RParen ||
    kind == LexKind.RBracket || kind == LexKind.RBrace || kind == LexKind.Comma
}

fun parse_conditional() -> int {
    value := parse_binary(1)
    if peek() != LexKind.Question {
        return value
    }
    token := kc_advance()
    if expression_end(peek()) {
        syntax_error(token, (kc_english() ? "expected an expression after '?' in condition ? a : b. To propagate an error or none, use f()? without a space" : "после «?» ожидается выражение в «условие ? а : б». Для передачи ошибки или none пишите «f()?» без пробела"))
        return value
    }
    yes := parse_conditional()
    _ = expect(LexKind.Colon, (kc_english() ? "':' in condition ? a : b" : "«:» в «условие ? а : б»"))
    no := parse_conditional()
    return finish(Expression{kind: ExprKind.Conditional, token: token, left: yes, right: no, condition: value})
}

// Only identifiers can form the argument list of a short lambda.
// Look ahead without consuming a parenthesized expression.
fun arrow_ahead() -> bool {
    if peek() == LexKind.Ident {
        return peek(1) == LexKind.Arrow
    }
    if peek() != LexKind.LParen {
        return false
    }
    i := 1
    if peek(i) == LexKind.Ident {
        i += 1
        for peek(i) == LexKind.Comma && peek(i + 1) == LexKind.Ident {
            i += 2
        }
    }
    return peek(i) == LexKind.RParen && peek(i + 1) == LexKind.Arrow
}

@safe extern fun kc_arrow(token: int) -> int

fun parse_arrow() -> int {
    id := kc_arrow(kc_cursor())
    parens := consume(LexKind.LParen)
    if !parens || peek() != LexKind.RParen {
        for {
            kc_parameter(id, kc_advance(), int(ParameterMode.Read), 0, 0, false, false)
            if !parens || !consume(LexKind.Comma) {
                break
            }
        }
    }
    if parens {
        _ = kc_advance()
    }
    _ = kc_advance()
    if peek() == LexKind.LBrace {
        kc_start_body(migrating_returns && rl_returns_value(kc_parsed_procedure(id), true))
        kc_finish_body(id, parse_block())
    } else {
        at := kc_cursor()
        first := parse_expression()
        block := statement(Statement{kind: StmtKind.Block, token: at})
        if assignment(peek()) {
            edit := statement(Statement{kind: StmtKind.Assign, token: at})
            kc_stmt_assignment(edit, kc_advance())
            kc_stmt_target(edit, first)
            kc_stmt_value(edit, parse_expression())
            kc_append_child(block, edit)
            kc_expression_body(id, block, 0)
        } else {
            ret := statement(Statement{kind: StmtKind.Return, token: at})
            kc_stmt_result(ret, first)
            kc_append_child(block, ret)
            kc_expression_body(id, block, ret)
        }
    }
    return kc_anonymous(id, int(ExprKind.Procedure), false)
}

fun parse_expression() -> int {
    if arrow_ahead() {
        return parse_arrow()
    }
    value := parse_conditional()
    if peek() == LexKind.KwCatch {
        syntax_error(kc_advance(), (kc_english() ? "catch was removed. Use switch value in f() {{ case ok: ... case fail: ... }}" : "catch больше нет: switch value in f() {{ case ok: ... case fail: ... }}"))
        _ = consume(LexKind.Ident)
        if peek() == LexKind.LBrace {
            _ = parse_block()
        }
    }
    if peek() != LexKind.KwOr {
        return value
    }
    token := kc_advance()
    kind := peek()
    if kind == LexKind.KwBreak || kind == LexKind.KwContinue || kind == LexKind.KwReturn {
        exit_token := kc_advance()
        returns := kind == LexKind.KwReturn
        label := !returns && peek() == LexKind.Ident ? kc_advance() : -1
        exit_kind := returns ? StmtKind.Return : kind == LexKind.KwBreak ? StmtKind.Break : StmtKind.Continue
        leave := statement(Statement{kind: exit_kind, token: exit_token})
        if label >= 0 {
            kc_stmt_label(leave, label)
        }
        block := statement(Statement{kind: StmtKind.Block, token: exit_token})
        kc_append_child(block, leave)
        if returns {
            if expression_end(peek()) {
                syntax_error(token, (kc_english() ? "bare or return was removed. Use value? to propagate or value or return replacement" : "or return без значения удалён: используйте value?; свой результат — value or return значение"))
            } else {
                kc_stmt_result(leave, parse_expression())
                for consume(LexKind.Comma) {
                    kc_stmt_result(leave, parse_expression())
                }
            }
        }
        return finish(Expression{kind: ExprKind.Catch, token: token, left: value, block: block})
    }
    right := parse_expression()
    return finish(Expression{kind: ExprKind.Fallback, token: token, left: value, right: right})
}

enum SyntaxSite {
    Expression
    Statement
    Type
    Procedure
    End
}

@safe extern fun kc_node_error(site, id, message: int)

fun syntax_report(site: SyntaxSite, id: int, message: &string) {
    kc_node_error(int(site), id, tc_native_text(message))
}

fun syntax_task(call, value: int, name: &string) -> bool {
    if tc_expr_kind(kc_expr_node(value)) != ExprKind.Call {
        syntax_report(SyntaxSite.Expression, value, (kc_english() ? "{name} f(x): expected a call after {name}" : "{name} f(x): после {name} — вызов процедуры"))
        return false
    }
    kc_task_arguments(call, value)
    return true
}

export fun kc_parse_embedded() -> int {
    value := parse_expression()
    for consume(LexKind.Semi) {
    }
    if peek() != LexKind.EOF {
        syntax_error(kc_cursor(), (kc_english() ? "expected one expression inside {{...}}" : "в {{...}} — одно выражение"))
    }
    return value
}

export fun kc_parse_block() -> int = parse_block()

@safe extern fun kc_no_literal() -> bool

@safe extern fun kc_set_no_literal(value: bool)

@safe extern fun kc_mark_argument(expr, from: int, spread: bool)

@safe extern fun kc_adjacent(token: int) -> bool

@safe extern fun kc_import_state(expr: int) -> int

@safe extern fun kc_qualify(expr, name: int)

fun syntax_qualify(expr, name: int) -> bool {
    node := kc_expr_node(expr)
    if tc_expr_kind(node) != ExprKind.Ident || kc_import_state(expr) != 1 || tc_text(1, node) != "" {
        return false
    }
    kc_qualify(expr, name)
    return true
}

@safe extern fun kc_extra_index(index, argument: int)

@safe extern fun kc_record_type(node: int) -> int

fun syntax_literal_target(expr: int) -> int {
    node := kc_expr_node(expr)
    if kc_no_literal() && !tc_builtin_type_literal(node) {
        return 0
    }
    return kc_record_type(tc_type_of_expr(node))
}

@safe extern fun kc_literal_origin(literal, target: int)

fun arguments(container: int, call: bool) {
    saved := kc_no_literal()
    kc_set_no_literal(false)
    closing := call ? LexKind.RParen : LexKind.RBrace
    kc_skip_lines()
    for peek() != closing && peek() != LexKind.EOF {
        label := -1
        if peek() == LexKind.Ident && peek(1) == LexKind.Colon {
            label = kc_advance()
            _ = kc_advance()
        }
        start := kc_cursor()
        spread := call && consume(LexKind.DotDot)
        value := parse_expression()
        if call {
            kc_mark_argument(value, start, spread)
        }
        kc_add_argument(container, value, label)
        kc_skip_lines()
        if !consume(LexKind.Comma) {
            break
        }
        kc_skip_lines()
    }
    _ = expect(closing, call ? "«)»" : "«}}»")
    kc_set_no_literal(saved)
}

fun parse_literal(target, type_id: int) -> int {
    token := expect(LexKind.LBrace, "«{{»")
    literal := record(Expression{kind: ExprKind.Literal, token: token, type_id: type_id})
    arguments(literal, false)
    if target != 0 {
        kc_literal_origin(literal, target)
    }
    return literal
}

fun parse_field(left: int, optional: bool) -> int {
    _ = kc_advance()
    name := peek() == LexKind.KwSelect ? kc_advance() : expect(LexKind.Ident, (kc_english() ? "a field name" : "имя поля"))
    if !optional && syntax_qualify(left, name) {
        return left
    }
    kind := optional ? ExprKind.OptionalField : ExprKind.Field
    return record(Expression{kind: kind, token: name, left: left})
}

fun parse_index(left: int) -> int {
    token := kc_advance()
    lo := 0
    if peek() != LexKind.DotDot && peek() != LexKind.DotDotEq {
        lo = parse_expression()
    }
    if peek() == LexKind.DotDot || peek() == LexKind.DotDotEq {
        dots := kc_advance()
        hi := peek() != LexKind.RBracket ? parse_expression() : 0
        range := record(Expression{kind: ExprKind.Range, token: dots, left: lo, right: hi})
        _ = expect(LexKind.RBracket, "«]»")
        return record(Expression{kind: ExprKind.Index, token: token, left: left, right: range})
    }
    index := record(Expression{kind: ExprKind.Index, token: token, left: left, right: lo})
    for lo != 0 && consume(LexKind.Comma) {
        kc_extra_index(index, parse_expression())
    }
    _ = expect(LexKind.RBracket, "«]»")
    return index
}

fun value_token(kind: LexKind) -> bool {
    part switch kind {
    case LexKind.Ident, LexKind.Int, LexKind.Float, LexKind.String, LexKind.Char, LexKind.KwTrue, LexKind.KwFalse, LexKind.KwNone:
        return true
    }
    return false
}

fun parse_postfix() -> int {
    expr := parse_primary()
    for {
        switch peek() {
        case LexKind.LParen:
            call := record(Expression{kind: ExprKind.Call, token: kc_advance(), left: expr})
            arguments(call, true)
            expr = call
        case LexKind.Question:
            // A separated question mark starts a conditional. A suffix
            // propagates an error or absence, except for field access.
            if peek(1) == LexKind.Dot {
                _ = kc_advance()
                expr = parse_field(expr, true)
            } else {
                if !kc_adjacent(kc_cursor()) {
                    break
                }
                if value_token(peek(1)) {
                    syntax_error(kc_cursor(), (kc_english() ? "add a space before '?' in condition ? a : b. Use value? to propagate an error" : "тернарное выражение пишется с пробелом перед ?: условие ? а : б; передача ошибки — value?"))
                    break
                }
                token := kc_advance()
                block := statement(Statement{kind: StmtKind.Block, token: token})
                kc_append_child(block, statement(Statement{kind: StmtKind.Return, token: token}))
                expr = finish(Expression{kind: ExprKind.Catch, token: token, left: expr, block: block})
            }
        case LexKind.Dot:
            expr = parse_field(expr, false)
        case LexKind.LBracket:
            expr = parse_index(expr)
        case LexKind.LBrace:
            target := syntax_literal_target(expr)
            if target == 0 {
                break
            }
            expr = parse_literal(expr, target)
        default:
            break
        }
    }
    kc_end_expr(expr)
    return expr
}

@safe extern fun kc_has_gap(first, second: int) -> bool

@safe extern fun kc_suppress_prefix(value: bool) -> bool

@safe extern fun kc_cached_expression() -> int

@safe extern fun kc_cache_expression(begin, expr: int)

@safe extern fun kc_save_position() -> int

@safe extern fun kc_restore_position(index: int)

@safe extern fun kc_mark_prefix(expr, fallback: int)

@safe extern fun kc_anonymous(id, kind: int, add: bool) -> int

@safe extern fun kc_generic_count(id: int) -> int

fun syntax_anonymous(id: int) -> int {
    if kc_generic_count(id) != 0 {
        syntax_report(SyntaxSite.Procedure, id, (kc_english() ? "generic functions need a name before [T]" : "fun[T](...) {{ }} без имени не бывает: обобщённой нужно имя"))
    }
    can_register := kc_parser_state(3) != 0
    if !can_register {
        syntax_report(SyntaxSite.Procedure, id, (kc_english() ? "assign fun(...) {{ }} to a variable first" : "fun(...) {{ }} здесь нельзя: вынесите в переменную"))
    }
    return kc_anonymous(id, int(ExprKind.Procedure), can_register)
}

@safe extern fun kc_task_arguments(target, call: int)

@safe extern fun kc_integer(expr: int, value: u64)

fun token_spelling(token: int) -> string = copy_native_text(kc_token_text(token))

fun integer_literal(token: int) -> int {
    expr := record(Expression{kind: ExprKind.Integer, token: token})
    kc_integer(expr, syntax_integer(token, false))
    return expr
}

// 'ok (x)' can be a result constructor or a call of a shadowing name.
// Keep both only if they consume the same input. The checker resolves it.
fun grouped_payload() -> bool {
    begin := kc_cursor()
    if peek(1) != LexKind.LParen || !kc_has_gap(begin, begin + 1) ||
    peek(2) == LexKind.RParen || (peek(2) == LexKind.Ident && peek(3) == LexKind.Colon) {
        return false
    }
    depth := 0
    offset := 1
    for {
        kind := peek(offset)
        if kind == LexKind.EOF {
            break
        }
        if kind == LexKind.LParen || kind == LexKind.LBracket || kind == LexKind.LBrace {
            depth += 1
        } else if kind == LexKind.RParen || kind == LexKind.RBracket || kind == LexKind.RBrace {
            depth -= 1
            if depth == 0 {
                break
            }
        } else if depth == 1 && kind == LexKind.Comma {
            return false
        }
        offset += 1
    }
    return true
}

fun parse_prefix() -> int {
    after := peek(1)
    grouped := grouped_payload()
    if !value_token(after) && after != LexKind.KwNil && after != LexKind.KwFun && after != LexKind.KwSwitch &&
    !unary(after) && !grouped && !(after == LexKind.LBrace && !kc_no_literal()) {
        return 0
    }
    fallback := 0
    end := -1
    if grouped || after == LexKind.Minus || after == LexKind.Plus || after == LexKind.Amp || after == LexKind.Star || after == LexKind.LBrace {
        mark := kc_save_position()
        _ = kc_suppress_prefix(true)
        fallback = parse_expression()
        end = kc_cursor()
        kc_restore_position(mark)
    }
    token := kc_advance()
    name := record(Expression{kind: ExprKind.Ident, token: token})
    call := record(Expression{kind: ExprKind.Call, token: token, left: name})
    kc_add_argument(call, parse_expression(), -1)
    kc_end_expr(call)
    kc_mark_prefix(call, kc_cursor() == end ? fallback : 0)
    kc_cache_expression(token, call)
    return call
}

fun typed_constructor(token: int) -> int {
    type_id := parse_type()
    callee := 0
    what: string
    if word_is(token, "ptr") {
        if peek() != LexKind.LParen {
            return record(Expression{kind: ExprKind.Ident, token: token, type_id: type_id})
        }
        callee = record(Expression{kind: ExprKind.Ident, token: token})
        what = "«(»: ptr[T](p)"
    } else if word_is(token, "chan") {
        callee = syntax_task_target(token, "#channel")
        what = (kc_english() ? "'(' in chan[T](capacity)" : "«(»: chan[T](сколько места)").clone()
    } else {
        callee = syntax_task_target(token)
        if word_is(token, "mutex") {
            what = (kc_english() ? "'(' in mutex[T](value)" : "«(»: mutex[T](значение)").clone()
        } else if word_is(token, "shared") {
            what = (kc_english() ? "'(' in shared[T](value)" : "«(»: shared[T](значение)").clone()
        } else {
            what = "«(»: atomic[int](0)"
        }
    }
    call := record(Expression{kind: ExprKind.Call, token: token, left: callee, type_id: type_id})
    _ = expect(LexKind.LParen, &what)
    if peek() != LexKind.RParen {
        kc_add_argument(call, parse_expression(), -1)
    }
    _ = expect(LexKind.RParen, "«)»")
    return call
}

fun named_expression(token: int) -> int {
    after := peek(1)
    if word_is(token, "group") {
        timed := after == LexKind.LParen && peek(2) == LexKind.Ident && word_is(token + 2, "timeout") && peek(3) == LexKind.Colon
        if (!kc_no_literal() && after == LexKind.LBrace) || timed {
            _ = kc_advance()
            timeout := 0
            if timed {
                _ = kc_advance()
                _ = kc_advance()
                _ = kc_advance()
                timeout = parse_expression()
                _ = expect(LexKind.RParen, "«)»: group(timeout: 2.0) {{ }}")
            }
            block := parse_block()
            return record(Expression{kind: ExprKind.Group, token: token, left: timeout, block: block})
        }
    }
    if (after == LexKind.Ident && (word_is(token, "simd") || word_is(token, "soa"))) ||
    (after == LexKind.LBracket && word_is(token, "aosoa")) {
        type_id := parse_type()
        return record(Expression{kind: ExprKind.Ident, token: token, type_id: type_id})
    }
    if after == LexKind.LBracket && (word_is(token, "chan") || word_is(token, "ptr") ||
        word_is(token, "mutex") || word_is(token, "atomic") || word_is(token, "shared")) {
        return typed_constructor(token)
    }
    _ = kc_advance()
    if after == LexKind.Ident && (word_is(token, "task") || word_is(token, "thread")) {
        inner := parse_postfix()
        run := word_is(token, "task")
        callee := syntax_task_target(token, run ? "#run" : "#thread")
        call := record(Expression{kind: ExprKind.Call, token: token, left: callee})
        if !syntax_task(call, inner, run ? "task" : "thread") {
            return inner
        }
        return call
    }
    return record(Expression{kind: ExprKind.Ident, token: token})
}

fun parse_primary() -> int {
    token := kc_cursor()
    kind := peek()
    suppressed := kc_suppress_prefix(false)
    if !suppressed && (kind == LexKind.KwFun ||
        (kind == LexKind.Ident && (word_is(token, "ok") || word_is(token, "fail")))) {
        cached := kc_cached_expression()
        if cached != 0 {
            return cached
        }
        if kind == LexKind.Ident {
            call := parse_prefix()
            if call != 0 {
                return call
            }
        }
    }
    switch kind {
    case LexKind.KwSwitch:
        return finish(Expression{kind: ExprKind.Switch, token: token, block: parse_switch(true)})
    case LexKind.KwFun:
        proc_id := syntax_anonymous(parse_function(true))
        kc_cache_expression(token, proc_id)
        return proc_id
    case LexKind.Ident:
        return named_expression(token)
    case LexKind.Star:
        type_id := type_atom(true)
        return record(Expression{kind: ExprKind.Ident, token: token, type_id: type_id})
    case LexKind.Int:
        return integer_literal(kc_advance())
    case LexKind.Char:
        return record(Expression{kind: ExprKind.Integer, token: kc_advance()})
    case LexKind.Float:
        return record(Expression{kind: ExprKind.Float, token: kc_advance()})
    case LexKind.String:
        return record(Expression{kind: ExprKind.String, token: kc_advance()})
    case LexKind.KwTrue, LexKind.KwFalse:
        return record(Expression{kind: ExprKind.Boolean, token: kc_advance()})
    case LexKind.KwNone:
        return record(Expression{kind: ExprKind.None, token: kc_advance()})
    case LexKind.KwNil:
        syntax_error(token, (kc_english() ? "nil was removed. Use ok value for success, fail error for failure, or none for an empty T?" : "nil удалён: успех — ok значение, ошибка — fail ошибка, отсутствие значения — none у T?"))
        return record(Expression{kind: ExprKind.Nil, token: kc_advance()})
    case LexKind.LParen:
        _ = kc_advance()
        saved := kc_no_literal()
        kc_set_no_literal(false)
        inner := parse_expression()
        kc_set_no_literal(saved)
        _ = expect(LexKind.RParen, "«)»")
        // A group has no node of its own. Keep its opening delimiter for
        // source excerpts, without changing the position of the inner name.
        node := kc_expr_node(inner)
        opening := diagnostic_site(kc_token_field(token, 5))
        position := diagnostic_site(kc_tc_expr(node, 54))
        same := opening.file == position.file && opening.line == position.line
        kc_tc_expr_set(node, 66, same ? opening.column : -1)
        return inner
    case LexKind.LBrace:
        return parse_literal(0, 0)
    default:
        if kind == LexKind.LBracket {
            syntax_error(token, (kc_english() ? "expected an expression, found [. Write a list with braces, as in xs: list[int] = {{1, 2, 3}}" : "ожидалось выражение, а здесь [: список пишется в {{ }}, с типом — xs: list[int] = {{1, 2, 3}}"), true)
        } else {
            syntax_error(token, (kc_english() ? "expected an expression, found {token_description(token)}" : "ожидалось выражение, а здесь {token_description(token)}"), true)
        }
        if kind != LexKind.EOF && kind != LexKind.Semi && kind != LexKind.RBrace {
            _ = kc_advance()
        }
        return record(Expression{kind: ExprKind.Integer, token: token})
    }
}

