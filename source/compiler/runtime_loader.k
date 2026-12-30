// Runtime inclusion is a compiler decision; the bridge exposes the lexer
// tokens already owned by each parsed file and constructs package requests.
@safe extern fun kc_rt_internal(request: int) -> bool

@safe extern fun kc_rt_standard(request: int) -> bool

@safe extern fun kc_rt_name(request: int) -> int

@safe extern fun kc_rt_declaration(request, file, declaration: int) -> int

@safe extern fun kc_rt_tokens(request, file: int) -> int

@safe extern fun kc_rt_kind(request, file, token: int) -> int

@safe extern fun kc_rt_word(request, file, token: int) -> ptr[u8]

@safe extern fun kc_rt_mark(request: int)

fun runtime_word(request, file, token: int, word: &string) -> bool {
    unsafe {
        return string(kc_rt_word(request, file, token)) == word
    }
}

fun runtime_needed(request: int) -> bool {
    if tc_text(13, 0) == "web" || cp_flag(CpFlag.Hot) || kc_rt_internal(request) {
        return false
    }
    if kc_rt_standard(request) {
        name := tr_text(kc_rt_name(request))
        if name == "net" {
            return true
        }
    }
    for file in 0..kc_package_files(request) {
        count := kc_rt_tokens(request, file)
        for token in 0..count {
            kind := LexKind(kc_rt_kind(request, file, token))
            if kind == LexKind.KwSelect {
                return true
            }
            if kind != LexKind.Ident {
                continue
            }
            next := LexKind(kc_rt_kind(request, file, token + 1))
            if next == LexKind.LBracket &&
            (runtime_word(request, file, token, "chan") || runtime_word(request, file, token, "mutex")) {
                return true
            }
            if (next == LexKind.Ident || next == LexKind.Dot) &&
            (runtime_word(request, file, token, "task") || runtime_word(request, file, token, "go") ||
                runtime_word(request, file, token, "thread")) {
                return true
            }
        }
    }
    return false
}

fun runtime_validate(request: int) -> bool {
    if !kc_rt_internal(request) {
        return true
    }
    valid := true
    for file in 0..kc_package_files(request) {
        for declaration in 0..kc_package_declarations(request, file) {
            kind := DeclKind(kc_rt_declaration(request, file, declaration))
            if kind == DeclKind.Value || kind == DeclKind.Import {
                sp_error(kc_package_import(request, file, declaration, 2), (kc_english() ? "internal runtime: globals and imports are forbidden" : "внутренний runtime: глобальные значения и импорты запрещены"))
                valid = false
            }
        }
    }
    return valid
}

// Typed metadata is native storage; every proof/planning decision stays here.
enum KbFactKind {
    Upper
    FieldUpper
    Lower
    Length
    LengthAtLeast
}

struct KbFact {
    kind: KbFactKind
    index, list, k, shorter: int
}

struct KbRegion {
    statement, expression, block, first, count, native_sequence: int
}

struct KbAffine {
    symbol, offset: int
    valid: bool
}

struct KbBound {
    list, offset: int
    valid: bool
}

struct KbKeep {
    list, index, shorter: int
    ok, local_buffer, saw_push, absent, string_part, borrow_input, length_only: bool
    build_depth, independent_field, bound_field: int
    final_length: bool
}

@safe extern fun kc_bnd_statement(statement, field: int) -> int

@safe extern fun kc_bnd_item(kind, owner, index: int) -> int

@safe extern fun kc_ob_following(statement, statements, index: int)

@safe extern fun kc_bnd_expression(expression, field: int) -> int

@safe extern fun kc_bnd_symbol(symbol, field: int) -> int

@safe extern fun kc_bnd_procedure(procedure, field: int) -> int

@safe extern fun kc_bnd_unchecked(expression: int)

@safe extern fun kc_bnd_storage_clear(symbol: int)

@safe extern fun kc_bnd_storage_new(symbol: int) -> int

@safe extern fun kc_bnd_storage_write(storage, field, value: int)

@safe extern fun kc_bnd_type_c(type: int) -> int

@safe extern fun kc_bnd_debug() -> bool

@safe extern fun kc_bnd_region_item(sequence, index, count: int) -> int

fun kb_s(statement, field: int) -> int = kc_bnd_statement(statement, field)

fun kb_kind(statement: int) -> StmtKind = StmtKind(kb_s(statement, 0))

fun kb_ref(symbol: int) -> bool = kc_bnd_symbol(symbol, 0) != 0

fun kb_alias(symbol: int) -> bool = kc_bnd_symbol(symbol, 1) != 0

fun kb_looks(symbol: int) -> bool = kc_bnd_symbol(symbol, 2) != 0

fun kb_constant(expression: int) -> int? = ce_integer(expression, 0)

fun kb_list_symbol(symbol: int) -> bool {
    if symbol == 0 {
        return false
    }
    kind := TcSymbolKind(kc_tc_symbol(symbol, 0))
    return kind == TcSymbolKind.Variable || kind == TcSymbolKind.Parameter
}

fun kb_contains(text, needle: &string) -> bool {
    if needle.len > text.len {
        return false
    }
    for start in 0..text.len - needle.len + 1 {
        equal := true
        for index in 0..needle.len {
            if text[start + index] != needle[index] {
                equal = false
                break
            }
        }
        if equal {
            return true
        }
    }
    return false
}

fun kb_body(statement: int) -> int = kb_s(statement, 8)

fun kb_type(expression: int) -> int = kc_tc_expr(expression, 2)

fun kb_symbol(expression: int) -> int = kc_tc_expr(expression, 8)

fun kb_left(expression: int) -> int = kc_tc_expr(expression, 3)

fun kb_right(expression: int) -> int = kc_tc_expr(expression, 4)

fun kb_arg(expression, index: int) -> int = kc_tc_item(0, expression, index)

fun kb_numeric_bool(type: int) -> bool = tc_numeric(type) || type == builtins.bool_id

fun kb_integer_bool(type: int) -> bool = tc_integer(type) || type == builtins.bool_id

fun kb_block_item(statement, index: int) -> int = kc_bnd_item(6, statement, index)

fun kb_value(statement, index: int) -> int = kc_bnd_item(3, statement, index)

fun kb_lhs(statement, index: int) -> int = kc_bnd_item(4, statement, index)

fun kb_local(statement, index: int) -> int = kc_bnd_item(2, statement, index)

fun kb_following(statement, index: int) -> int = kc_bnd_item(10, statement, index)

fun kb_field_root(expression: int) -> int {
    if expression == 0 || tc_expr_kind(expression) != ExprKind.Field || kc_tc_expr(expression, 26) < 0 || kb_type(expression) == 0 || tc_kind(kb_type(expression)) != TcTypeKind.List {
        return 0
    }
    left := kb_left(expression)
    if tc_expr_kind(left) != ExprKind.Ident || kb_type(left) == 0 || tc_kind(kb_type(left)) != TcTypeKind.Struct {
        return 0
    }
    symbol := kb_symbol(left)
    return kb_list_symbol(symbol) && !kb_ref(symbol) && !kb_alias(symbol) && (kc_tc_symbol(symbol, 4) != 0 || TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Parameter) ? symbol : 0
}

fun kb_length_symbol(expression: int) -> int {
    if expression != 0 && tc_expr_kind(expression) == ExprKind.Field && kc_tc_expr(expression, 26) < 0 && tc_text(0, expression) == "len" {
        left := kb_left(expression)
        if kb_type(left) != 0 && tc_kind(kb_type(left)) == TcTypeKind.List && tc_expr_kind(left) == ExprKind.Ident && kb_list_symbol(kb_symbol(left)) {
            return kb_symbol(left)
        }
    }
    return 0
}

fun kb_index_form(expression: int) -> KbAffine {
    identity := 0
    offset := 0
    kind := tc_expr_kind(expression)
    operation := LexKind(kc_tc_expr(expression, 1))
    if kind == ExprKind.Ident {
        identity = expression
    }
    else if kind == ExprKind.Binary && (operation == LexKind.Plus || operation == LexKind.Minus) {
        left, right := kb_left(expression), kb_right(expression)
        if tc_expr_kind(left) == ExprKind.Ident {
            if constant := kb_constant(right) {
                if operation == LexKind.Minus && constant == -9223372036854775808 {
                    return KbAffine{}
                }
                identity = left
                offset = operation == LexKind.Plus ? constant : -constant
            }
        }
        if identity == 0 && operation == LexKind.Plus && tc_expr_kind(right) == ExprKind.Ident {
            if constant := kb_constant(left) {
                identity = right
                offset = constant
            }
        }
    }
    symbol := kb_symbol(identity)
    if identity == 0 || symbol == 0 || kb_type(identity) == 0 || !tc_integer(kb_type(identity)) || kb_ref(symbol) || !kb_list_symbol(symbol) {
        return KbAffine{}
    }
    type := kb_type(identity)
    if offset != 0 && (kc_tc_type(type, 14) != 64 || kc_tc_type(type, 7) == 0 || offset > 1099511627776 || offset < -1099511627776) {
        return KbAffine{}
    }
    return KbAffine{symbol: symbol, offset: offset, valid: true}
}

fun kb_bound_form(expression: int) -> KbBound {
    if constant := kb_constant(expression) {
        return KbBound{offset: constant, valid: constant <= 1099511627776 && constant >= -1099511627776}
    }
    kind := tc_expr_kind(expression)
    if kind == ExprKind.Field && kc_tc_expr(expression, 26) < 0 && tc_text(0, expression) == "len" && kb_type(kb_left(expression)) != 0 {
        if tc_kind(kb_type(kb_left(expression))) == TcTypeKind.Array {
            return KbBound{offset: kc_tc_type(kb_type(kb_left(expression)), 8), valid: true}
        }
        symbol := kb_length_symbol(expression)
        return KbBound{list: symbol, valid: symbol != 0}
    }
    operation := LexKind(kc_tc_expr(expression, 1))
    if kind == ExprKind.Binary && (operation == LexKind.Plus || operation == LexKind.Minus) {
        if constant := kb_constant(kb_right(expression)) {
            if constant <= 1099511627776 && constant >= -1099511627776 {
                bound := kb_bound_form(kb_left(expression))
                if bound.valid {
                    bound.offset = bound.offset +% (operation == LexKind.Plus ? constant : -constant)
                    return bound
                }
            }
        }
    }
    return KbBound{}
}

fun kb_negated(operation: LexKind) -> LexKind {
    switch operation {
    case LexKind.Lt:
        return LexKind.Ge
    case LexKind.Le:
        return LexKind.Gt
    case LexKind.Gt:
        return LexKind.Le
    case LexKind.Ge:
        return LexKind.Lt
    case LexKind.Eq:
        return LexKind.Ne
    case LexKind.Ne:
        return LexKind.Eq
    default:
        return operation
    }
}

fun kb_mirrored(operation: LexKind) -> LexKind {
    switch operation {
    case LexKind.Lt:
        return LexKind.Gt
    case LexKind.Le:
        return LexKind.Ge
    case LexKind.Gt:
        return LexKind.Lt
    case LexKind.Ge:
        return LexKind.Le
    default:
        return operation
    }
}

fun kb_has_fact(environment: &list[KbFact], kind: KbFactKind, index: int) -> bool {
    for fact in &environment {
        if fact.kind == kind && fact.index == index {
            return true
        }
    }
    return false
}

fun kb_collect(condition: int, negative: bool, environment: &list[KbFact], found: *list[KbFact]) {
    if condition == 0 {
        return
    }
    kind := tc_expr_kind(condition)
    operation := LexKind(kc_tc_expr(condition, 1))
    if kind == ExprKind.Unary && operation == LexKind.Bang {
        kb_collect(kb_left(condition), !negative, environment, *found)
        return
    }
    if kind != ExprKind.Binary || kb_left(condition) == 0 || kb_right(condition) == 0 {
        return
    }
    if operation == (negative ? LexKind.OrOr : LexKind.AndAnd) {
        kb_collect(kb_left(condition), negative, environment, *found)
        kb_collect(kb_right(condition), negative, environment, *found)
        return
    }
    if operation != LexKind.Lt && operation != LexKind.Le && operation != LexKind.Gt && operation != LexKind.Ge && operation != LexKind.Eq && operation != LexKind.Ne {
        return
    }
    if negative {
        operation = kb_negated(operation)
    }
    left, right := kb_left(condition), kb_right(condition)
    first := kb_index_form(left)
    if !first.valid && kb_index_form(right).valid {
        left, right = right, left
        operation = kb_mirrored(operation)
    }
    index := kb_index_form(left)
    if index.valid {
        bound := kb_bound_form(right)
        if !bound.valid || (index.offset > 0 && !kb_has_fact(environment, KbFactKind.Upper, index.symbol)) || (index.offset < 0 && !kb_has_fact(environment, KbFactKind.Lower, index.symbol)) {
            return
        }
        offset := bound.offset -% index.offset
        if operation == LexKind.Lt {
            found.push(KbFact{kind: KbFactKind.Upper, index: index.symbol, list: bound.list, k: offset})
        }
        else if operation == LexKind.Le {
            found.push(KbFact{kind: KbFactKind.Upper, index: index.symbol, list: bound.list, k: offset +% 1})
        }
        else if operation == LexKind.Gt && bound.list == 0 {
            found.push(KbFact{kind: KbFactKind.Lower, index: index.symbol, k: offset +% 1})
        }
        else if operation == LexKind.Ge && bound.list == 0 {
            found.push(KbFact{kind: KbFactKind.Lower, index: index.symbol, k: offset})
        }
        else if operation == LexKind.Eq && bound.list == 0 {
            found.push(KbFact{kind: KbFactKind.Lower, index: index.symbol, k: offset})
            found.push(KbFact{kind: KbFactKind.Upper, index: index.symbol, k: offset +% 1})
        }
        return
    }
    a, b := kb_length_symbol(left), kb_length_symbol(right)
    if a != 0 && b != 0 {
        if a == b || kb_alias(a) || kb_alias(b) || kb_looks(a) || kb_looks(b) {
            return
        }
        if operation == LexKind.Eq || operation == LexKind.Lt || operation == LexKind.Le {
            found.push(KbFact{kind: KbFactKind.LengthAtLeast, list: b, shorter: a})
        }
        if operation == LexKind.Eq || operation == LexKind.Gt || operation == LexKind.Ge {
            found.push(KbFact{kind: KbFactKind.LengthAtLeast, list: a, shorter: b})
        }
        return
    }
    a_bound, b_bound := kb_bound_form(left), kb_bound_form(right)
    if !a_bound.valid || !b_bound.valid || (a_bound.list != 0) == (b_bound.list != 0) {
        return
    }
    list := b_bound.list
    value, offset := a_bound.offset, b_bound.offset
    if a_bound.list != 0 {
        operation = kb_mirrored(operation)
        list = a_bound.list
        offset = a_bound.offset
        value = b_bound.offset
    }
    difference := value -% offset
    if operation == LexKind.Lt {
        found.push(KbFact{kind: KbFactKind.Length, list: list, k: difference +% 1})
    }
    else if operation == LexKind.Le || operation == LexKind.Eq {
        found.push(KbFact{kind: KbFactKind.Length, list: list, k: difference})
    }
    else if operation == LexKind.Ne && difference == 0 {
        found.push(KbFact{kind: KbFactKind.Length, list: list, k: 1})
    }
}

fun kb_region_keeps(region: &KbRegion, fact: KbFact) -> bool {
    scan := KbKeep{list: fact.list, index: fact.index, shorter: fact.shorter, ok: true, bound_field: fact.kind == KbFactKind.FieldUpper ? fact.k + 1 : 0}
    kb_keep_statement(*scan, region.statement)
    kb_keep_expression(*scan, region.expression, 0)
    for index in 0..region.count {
        statement := region.native_sequence != 0 ? kc_bnd_region_item(region.native_sequence, index, region.count) : kb_block_item(region.block, region.first + index)
        kb_keep_statement(*scan, statement)
    }
    return scan.ok
}

fun kb_push(environment: *list[KbFact], fact: KbFact, region: &KbRegion) {
    if kb_region_keeps(region, fact) {
        environment.push(fact)
    }
}

fun kb_add(environment: *list[KbFact], condition: int, negative: bool, region: &KbRegion) {
    found: list[KbFact]
    kb_collect(condition, negative, environment, *found)
    check := found.len != 0 && region.expression != condition && kc_expression_has_effect(condition)
    for index in 0..found.len {
        if check && index == 32 {
            break
        }
        fact := found[index]
        if (check || fact.shorter != 0) && !kb_region_keeps(KbRegion{expression: condition}, fact) {
            continue
        }
        kb_push(*environment, fact, region)
    }
}

fun kb_length_at_least(environment: &list[KbFact], list, shorter: int) -> bool {
    if list == shorter {
        return true
    }
    if shorter == 0 {
        return false
    }
    for fact in &environment {
        if fact.kind == KbFactKind.LengthAtLeast && fact.list == list && fact.shorter == shorter {
            return true
        }
    }
    return false
}

fun kb_kept(scan: &KbKeep, symbol: int) -> bool = symbol != 0 && (symbol == scan.list || symbol == scan.shorter)

fun kb_keep_statement(scan: *KbKeep, statement: int) {
    if statement == 0 || !scan.ok {
        return
    }
    kind := kb_kind(statement)
    unsafe_scope := kb_s(statement, 17) != 0
    parallel := kb_s(statement, 9) != 0
    if kind == StmtKind.Assembly || ((scan.shorter != 0 || scan.bound_field != 0) && unsafe_scope) || ((scan.absent || scan.string_part || scan.local_buffer || scan.length_only) && (unsafe_scope || (parallel && !scan.final_length))) || (scan.build_depth != 0 && kind == StmtKind.Defer) {
        scan.ok = false
        return
    }
    if scan.borrow_input {
        if kb_s(statement, 18) != 0 || kb_s(statement, 5) != 0 || kind == StmtKind.Defer || kind == StmtKind.Select {
            scan.borrow_input = false
        }
        for index in 0..kb_s(statement, 3) {
            symbol := kb_local(statement, index)
            if symbol != 0 && kc_tc_symbol(symbol, 1) != 0 && kc_tc_type(kc_tc_symbol(symbol, 1), 12) != 0 {
                scan.borrow_input = false
            }
        }
        for index in 0..kb_s(statement, 4) {
            left := kb_lhs(statement, index)
            symbol := kb_symbol(left)
            if tc_expr_kind(left) != ExprKind.Ident || symbol == 0 || TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Variable || kb_ref(symbol) || !kb_numeric_bool(kb_type(left)) {
                scan.borrow_input = false
            }
        }
    }
    if scan.index != 0 {
        for index in 0..kb_s(statement, 4) {
            left := kb_lhs(statement, index)
            if tc_expr_kind(left) == ExprKind.Ident && kb_symbol(left) == scan.index {
                scan.ok = false
            }
        }
    }
    for index in 0..kb_s(statement, 11) {
        kb_keep_statement(*scan, kb_block_item(statement, index))
    }
    for index in 0..kb_s(statement, 2) {
        kb_keep_expression(*scan, kb_value(statement, index), 0)
    }
    for index in 0..kb_s(statement, 4) {
        kb_keep_expression(*scan, kb_lhs(statement, index), 0)
    }
    for index in 0..kb_s(statement, 10) {
        kb_keep_expression(*scan, kc_bnd_item(5, statement, index), 0)
    }
    kb_keep_expression(*scan, kb_s(statement, 5), 0)
    kb_keep_expression(*scan, kb_s(statement, 1), 0)
    iterator := kb_s(statement, 7)
    if !(scan.local_buffer && kind == StmtKind.Range && kb_s(statement, 20) == 0 && iterator != 0 && tc_expr_kind(iterator) == ExprKind.Ident && kb_symbol(iterator) == scan.list) {
        kb_keep_expression(*scan, iterator, 0)
    }
    kb_keep_statement(*scan, kb_s(statement, 12))
    kb_keep_statement(*scan, kb_s(statement, 13))
    kb_keep_statement(*scan, kb_body(statement))
    for index in 0..kb_s(statement, 6) {
        clause := kc_bnd_item(7, statement, index)
        for choice in 0..kc_bnd_expression(clause, 10) {
            kb_keep_expression(*scan, kc_bnd_item(8, clause, choice), 0)
        }
        kb_keep_expression(*scan, kc_bnd_expression(clause, 11), 0)
        for child in 0..kc_bnd_expression(clause, 12) {
            kb_keep_statement(*scan, kc_bnd_item(9, clause, child))
        }
    }
}

fun kb_keep_expression(scan: *KbKeep, expression, parent: int) {
    if expression == 0 || !scan.ok {
        return
    }
    kind := tc_expr_kind(expression)
    left := kb_left(expression)
    symbol := kb_symbol(expression)
    procedure := kc_tc_expr(expression, 7)
    if scan.bound_field != 0 {
        if kind == ExprKind.Field && kc_tc_expr(expression, 26) >= 0 && tc_expr_kind(left) == ExprKind.Ident && kb_symbol(left) == scan.list {
            if kc_tc_expr(expression, 26) + 1 == scan.bound_field {
                scan.ok = parent != 0 && kb_left(parent) == expression && (tc_expr_kind(parent) == ExprKind.Index || (tc_expr_kind(parent) == ExprKind.Field && kc_tc_expr(parent, 26) < 0 && tc_text(0, parent) == "len"))
            }
            return
        }
        if (kind == ExprKind.Ident && symbol == scan.list) || kind == ExprKind.Procedure || kc_tc_expr(expression, 9) != 0 {
            scan.ok = false
            return
        }
    }
    call := tc_call_kind(expression)
    if scan.build_depth != 0 && kind == ExprKind.Call {
        if (call == CallKind.ListPush || call == CallKind.ListReserve) && tc_expr_kind(left) == ExprKind.Field && tc_expr_kind(kb_left(left)) == ExprKind.Ident && kb_symbol(kb_left(left)) == scan.list {
            for index in 0..kc_tc_expr(expression, 12) {
                kb_keep_expression(*scan, kb_arg(expression, index), expression)
            }
            return
        }
        if call == CallKind.Proc && kc_bnd_expression(expression, 1) == 0 && procedure != 0 && kc_tc_proc(procedure, 5) == 0 && kc_tc_proc(procedure, 17) != 0 && kc_tc_proc(procedure, 7) == 0 && kc_tc_expr(expression, 37) == kc_tc_proc(procedure, 6) && scan.build_depth > 1 {
            for index in 0..kc_tc_expr(expression, 37) {
                if !scan.ok {
                    break
                }
                argument := kc_tc_item(1, expression, index)
                parameter := kc_tc_item(4, procedure, index)
                if argument != 0 && tc_expr_kind(argument) == ExprKind.Unary && LexKind(kc_tc_expr(argument, 1)) == LexKind.Amp && tc_expr_kind(kb_left(argument)) == ExprKind.Ident && kb_symbol(kb_left(argument)) == scan.list && ParameterMode(kc_tc_parameter(procedure, index, 1)) == ParameterMode.Mutate && parameter != 0 && kc_tc_parameter(procedure, index, 0) == kc_tc_symbol(scan.list, 1) {
                    fill := KbKeep{list: parameter, ok: true, length_only: true, build_depth: scan.build_depth - 1}
                    kb_keep_statement(*fill, kc_tc_proc(procedure, 17))
                    scan.ok = fill.ok
                } else {
                    kb_keep_expression(*scan, argument, expression)
                }
            }
            return
        }
    }
    if scan.independent_field != 0 && kind == ExprKind.Field && kc_tc_expr(expression, 26) >= 0 && kc_tc_expr(expression, 26) != kc_tc_expr(scan.independent_field, 26) && tc_expr_kind(left) == ExprKind.Ident && kb_symbol(left) == scan.list {
        return
    }
    if scan.borrow_input && kind == ExprKind.Ident && symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Global {
        scan.borrow_input = false
    }
    if scan.borrow_input && kind == ExprKind.Call {
        owner := kc_tc_proc(procedure, 4)
        name := procedure != 0 ? tc_text(6, procedure) : ""
        string_scan := call == CallKind.Proc && procedure != 0 && owner != 0 && kc_call_package(owner, 0, 0) != 0 && tc_text(10, owner) == "strings" && (name == "parse_int" || name == "each_line" || name == "each_field" || name == "each_split")
        first := kc_tc_expr(expression, 12) == 1 ? kb_arg(expression, 0) : 0
        append := call == CallKind.ListPush && first != 0 && kb_type(first) != 0 && tc_kind(kb_type(first)) == TcTypeKind.Struct && kc_tc_type(kb_type(first), 12) == 0
        if !string_scan && !append && call != CallKind.Convert && call != CallKind.Panic && call != CallKind.Assert {
            scan.borrow_input = false
        }
    }
    if (scan.length_only && kind == ExprKind.Procedure) || (scan.string_part && (kind == ExprKind.Procedure || kc_tc_expr(expression, 9) != 0)) {
        scan.ok = false
        return
    }
    if scan.absent && ((kind == ExprKind.Ident && symbol == scan.list) || kind == ExprKind.Procedure || (kc_tc_expr(expression, 9) != 0 && kc_tc_expr(expression, 18) != 0 && kb_contains(tc_text(2, expression), tc_text(4, scan.list)))) {
        scan.ok = false
        return
    }
    if scan.local_buffer && kind == ExprKind.Unary && LexKind(kc_tc_expr(expression, 1)) == LexKind.Amp && tc_expr_kind(left) == ExprKind.Index && tc_expr_kind(kb_left(left)) == ExprKind.Ident && kb_symbol(kb_left(left)) == scan.list {
        scan.ok = false
        return
    }
    // These builtins never retain a pointer to the list. Values passed to
    // them must still be checked independently for escaping references.
    if scan.local_buffer && kind == ExprKind.Call && tc_expr_kind(left) == ExprKind.Field &&
    tc_expr_kind(kb_left(left)) == ExprKind.Ident && kb_symbol(kb_left(left)) == scan.list &&
    (call == CallKind.ListPush || call == CallKind.ListClear || call == CallKind.ListPop ||
        call == CallKind.ListSwap || call == CallKind.ListReserve) {
        if call == CallKind.ListReserve {
            if kc_tc_expr(expression, 12) != 1 {
                scan.ok = false
                return
            }
            count := kb_constant(kb_arg(expression, 0)) or -1
            if count < 0 || count > 8 {
                scan.ok = false
                return
            }
        }
        if call == CallKind.ListPush {
            scan.saw_push = true
        }
        for index in 0..kc_tc_expr(expression, 12) {
            kb_keep_expression(*scan, kb_arg(expression, index), expression)
        }
        return
    }
    if kind == ExprKind.Ident && kb_kept(scan, symbol) {
        in_index := parent != 0 && tc_expr_kind(parent) == ExprKind.Index && kb_left(parent) == expression && (!scan.local_buffer || (kb_right(parent) != 0 && tc_expr_kind(kb_right(parent)) != ExprKind.Range))
        in_length := parent != 0 && tc_expr_kind(parent) == ExprKind.Field && kb_left(parent) == expression && kc_tc_expr(parent, 26) < 0 && tc_text(0, parent) == "len"
        if scan.string_part && parent != 0 {
            parent_kind := tc_expr_kind(parent)
            operation := LexKind(kc_tc_expr(parent, 1))
            if parent_kind == ExprKind.Binary && (operation == LexKind.Eq || operation == LexKind.Ne) {
                return
            }
            callee := kc_tc_expr(parent, 7)
            owner := kc_tc_proc(callee, 4)
            if parent_kind == ExprKind.Call && tc_call_kind(parent) == CallKind.Proc && callee != 0 && owner != 0 && kc_call_package(owner, 0, 0) != 0 && tc_text(10, owner) == "strings" {
                for index in 0..kc_tc_expr(parent, 37) {
                    if index >= kc_tc_proc(callee, 6) {
                        break
                    }
                    if kc_tc_item(1, parent, index) == expression && kc_tc_parameter(callee, index, 0) == builtins.text_view {
                        return
                    }
                }
            }
            if in_index && (kb_right(parent) == 0 || tc_expr_kind(kb_right(parent)) == ExprKind.Range) {
                in_index = false
            }
        }
        if (!in_index || scan.length_only) && !in_length {
            scan.ok = false
        }
    }
    for index in 0..kc_bnd_expression(expression, 3) {
        if kb_kept(scan, kc_bnd_item(11, expression, index)) {
            scan.ok = false
        }
    }
    if scan.index != 0 && kind == ExprKind.Unary && LexKind(kc_tc_expr(expression, 1)) == LexKind.Amp && left != 0 && tc_expr_kind(left) == ExprKind.Ident && kb_symbol(left) == scan.index {
        scan.ok = false
    }
    kb_keep_expression(*scan, left, expression)
    kb_keep_expression(*scan, kb_right(expression), expression)
    kb_keep_expression(*scan, kc_tc_expr(expression, 5), expression)
    kb_keep_expression(*scan, kc_bnd_expression(expression, 2), expression)
    for index in 0..kc_tc_expr(expression, 12) {
        kb_keep_expression(*scan, kb_arg(expression, index), expression)
    }
    for index in 0..kc_tc_expr(expression, 37) {
        argument := kc_tc_item(1, expression, index)
        seen := false
        for explicit in 0..kc_tc_expr(expression, 12) {
            if seen {
                break
            }
            seen = argument == kb_arg(expression, explicit)
        }
        if !seen {
            kb_keep_expression(*scan, argument, expression)
        }
    }
    kb_keep_statement(*scan, kc_tc_expr(expression, 16))
}

fun kb_local_buffer(declaration, symbol: int, record: bool) -> bool {
    type := kc_tc_symbol(symbol, 1)
    if kb_s(declaration, 2) != 0 || kc_bnd_symbol(symbol, 3) != 0 || tc_kind(type) != TcTypeKind.List || kc_tc_type(type, 18) != 0 || kc_tc_type(type, 17) != 0 || (!record && !tc_numeric(kc_tc_type(type, 1)) && kc_tc_type(type, 1) != builtins.bool_id) {
        return false
    }
    scan := KbKeep{list: symbol, ok: true, local_buffer: true}
    for index in 0..kb_s(declaration, 25) {
        if !scan.ok {
            break
        }
        kb_keep_statement(*scan, kb_following(declaration, index))
    }
    return scan.ok && scan.saw_push
}

fun kb_push_target(statement: int) -> int {
    expression := statement != 0 && kb_kind(statement) == StmtKind.Expression ? kb_s(statement, 1) : 0
    if expression == 0 || tc_expr_kind(expression) != ExprKind.Call || tc_call_kind(expression) != CallKind.ListPush || kc_tc_expr(expression, 12) != 1 || tc_expr_kind(kb_left(expression)) != ExprKind.Field || tc_expr_kind(kb_left(kb_left(expression))) != ExprKind.Ident {
        return 0
    }
    return kb_symbol(kb_left(kb_left(expression)))
}

fun kb_expression_free(expression, symbol: int) -> bool {
    scan := KbKeep{list: symbol, ok: true, absent: true}
    kb_keep_expression(*scan, expression, 0)
    return scan.ok
}

fun kb_statement_free(statement, symbol: int) -> bool {
    scan := KbKeep{list: symbol, ok: true, absent: true}
    kb_keep_statement(*scan, statement)
    return scan.ok
}

fun kb_fill_scalar(expression: int) -> bool {
    if expression == 0 || !kb_numeric_bool(kb_type(expression)) {
        return false
    }
    switch tc_expr_kind(expression) {
    case ExprKind.Ident, ExprKind.Integer, ExprKind.Float, ExprKind.Boolean:
        return true
    case ExprKind.Cast, ExprKind.Unary:
        return kb_fill_scalar(kb_left(expression))
    case ExprKind.Binary:
        return kb_fill_scalar(kb_left(expression)) && kb_fill_scalar(kb_right(expression))
    case ExprKind.Conditional:
        return kb_fill_scalar(kc_tc_expr(expression, 5)) && kb_fill_scalar(kb_left(expression)) && kb_fill_scalar(kb_right(expression))
    case ExprKind.Call:
        if tc_call_kind(expression) == CallKind.Convert && kc_tc_expr(expression, 12) == 1 {
            return kb_fill_scalar(kb_arg(expression, 0))
        }
        procedure := kc_tc_expr(expression, 7)
        if tc_call_kind(expression) != CallKind.Proc || procedure == 0 || kc_bnd_expression(expression, 1) != 0 || kc_tc_proc(procedure, 7) != 0 {
            return false
        }
        for index in 0..kc_tc_proc(procedure, 6) {
            if ParameterMode(kc_tc_parameter(procedure, index, 1)) == ParameterMode.Mutate || !tc_numeric(kc_tc_parameter(procedure, index, 0)) {
                return false
            }
        }
        for index in 0..kc_tc_expr(expression, 37) {
            if !kb_fill_scalar(kc_tc_item(1, expression, index)) {
                return false
            }
        }
        return true
    default:
        return false
    }
}

fun kb_fill_statement(statement: int) -> bool {
    if kb_s(statement, 2) != 1 || !kb_fill_scalar(kb_value(statement, 0)) {
        return false
    }
    if kb_kind(statement) == StmtKind.Variable {
        return kb_s(statement, 3) == 1 && tc_numeric(kc_tc_symbol(kb_local(statement, 0), 1)) && kb_s(statement, 19) == 0
    }
    return kb_kind(statement) == StmtKind.Assign && kb_s(statement, 4) == 1 && tc_expr_kind(kb_lhs(statement, 0)) == ExprKind.Ident && tc_numeric(kb_type(kb_lhs(statement, 0)))
}

fun kb_counted_fill(statement, symbol: int) -> bool {
    iterator := kb_s(statement, 7)
    body := kb_body(statement)
    if kb_kind(statement) != StmtKind.Range || kb_s(statement, 9) != 0 || tc_expr_kind(iterator) != ExprKind.Range || kc_tc_expr(iterator, 40) != 0 || kb_type(iterator) != builtins.int_id || tc_expr_kind(kb_left(iterator)) != ExprKind.Integer || kc_tc_expr(kb_left(iterator), 17) != 0 || !kb_fill_scalar(kb_right(iterator)) || body == 0 || kb_s(body, 11) == 0 {
        return false
    }
    count := kb_s(body, 11)
    push := kb_block_item(body, count - 1)
    if kb_push_target(push) != symbol {
        return false
    }
    argument := kb_arg(kb_s(push, 1), 0)
    if !kb_fill_scalar(argument) {
        if tc_expr_kind(argument) != ExprKind.Call || tc_call_kind(argument) != CallKind.Proc || kc_tc_expr(argument, 7) == 0 || kc_bnd_expression(argument, 1) != 0 || tc_kind(kb_type(argument)) != TcTypeKind.List {
            return false
        }
        for index in 0..kc_tc_expr(argument, 37) {
            if !kb_fill_scalar(kc_tc_item(1, argument, index)) {
                return false
            }
        }
    }
    for index in 0..count - 1 {
        child := kb_block_item(body, index)
        if !kb_fill_statement(child) || (kb_kind(child) == StmtKind.Assign && kb_symbol(kb_lhs(child, 0)) == kb_s(statement, 30)) {
            return false
        }
    }
    return true
}

fun kb_one_bit(expression: int) -> bool {
    if kb_type(expression) == builtins.bool_id {
        return true
    }
    if !tc_integer(kb_type(expression)) {
        return false
    }
    kind := tc_expr_kind(expression)
    if kind == ExprKind.Integer {
        return kc_tc_expr(expression, 17) == 0 || kc_tc_expr(expression, 17) == 1
    }
    if kind == ExprKind.Binary && LexKind(kc_tc_expr(expression, 1)) == LexKind.Amp {
        return kb_one_bit(kb_left(expression)) || kb_one_bit(kb_right(expression))
    }
    if kind == ExprKind.Conditional {
        return kb_one_bit(kb_left(expression)) && kb_one_bit(kb_right(expression))
    }
    if kind == ExprKind.Cast {
        return kb_one_bit(kb_left(expression))
    }
    return kind == ExprKind.Call && tc_call_kind(expression) == CallKind.Convert && kc_tc_expr(expression, 12) == 1 ? kb_one_bit(kb_arg(expression, 0)) : false
}

// A counted fill has exactly one push and an unchanged, nonnegative
// iterator. Never infer the sign of arbitrary signed remainders. A call
// taking a mutable argument or a write through an alias rejects the fill.
fun kb_fill_index(expression, fill: int) -> bool {
    return fill != 0 && tc_expr_kind(expression) == ExprKind.Ident && kb_symbol(expression) != 0 &&
    kb_symbol(expression) == kb_s(fill, 30) && kb_type(expression) == builtins.int_id
}

fun kb_fill_modulus(expression, fill: int) -> int {
    if tc_expr_kind(expression) != ExprKind.Binary || LexKind(kc_tc_expr(expression, 1)) != LexKind.Percent {
        return 0
    }
    x, n := kb_left(expression), kb_right(expression)
    if tc_expr_kind(n) != ExprKind.Integer || !tc_integer(kb_type(x)) ||
    (!kb_fill_index(x, fill) && kc_tc_type(kb_type(x), 7) != 0) {
        return 0
    }
    divisor := kc_tc_expr(n, 17)
    return divisor >= 1 && divisor <= 65536 ? divisor : 0
}

fun kb_compact_bits(expression, fill: int) -> int {
    if expression == 0 || !tc_integer(kb_type(expression)) {
        return 0
    }
    type := kb_type(expression)
    width := kc_tc_type(type, 14)
    unsigned := kc_tc_type(type, 7) == 0
    if unsigned && (width == 8 || width == 16) {
        return width
    }
    kind := tc_expr_kind(expression)
    if (kind == ExprKind.Call && tc_call_kind(expression) == CallKind.Convert && kc_tc_expr(expression, 12) == 1) || kind == ExprKind.Cast {
        bits := kb_compact_bits(kind == ExprKind.Cast ? kb_left(expression) : kb_arg(expression, 0), fill)
        return bits != 0 && (bits < width || (bits == width && unsigned)) ? bits : 0
    }
    if kb_fill_index(expression, fill) {
        end := kb_right(kb_s(fill, 7))
        if tc_expr_kind(end) == ExprKind.Integer {
            count := kc_tc_expr(end, 17)
            return count <= 0 || count > 65536 ? 0 : count <= 256 ? 8 : 16
        }
    }
    if kind == ExprKind.Conditional ||
    kind == ExprKind.Binary && (LexKind(kc_tc_expr(expression, 1)) == LexKind.Pipe ||
        LexKind(kc_tc_expr(expression, 1)) == LexKind.Caret) {
        a := kb_compact_bits(kb_left(expression), fill)
        b := kb_compact_bits(kb_right(expression), fill)
        bits := a > b ? a : b
        return a != 0 && b != 0 && (bits < width || bits == width && unsigned) ? bits : 0
    }
    modulus := kb_fill_modulus(expression, fill)
    if modulus != 0 {
        bits := modulus <= 256 ? 8 : 16
        return bits < width || bits == width && unsigned ? bits : 0
    }
    value := expression
    if kind == ExprKind.Binary && LexKind(kc_tc_expr(expression, 1)) == LexKind.Amp {
        value = tc_expr_kind(kb_right(expression)) == ExprKind.Integer ? kb_right(expression) : kb_left(expression)
        if tc_expr_kind(value) != ExprKind.Integer {
            return 0
        }
    }
    if tc_expr_kind(value) != ExprKind.Integer || kc_tc_expr(value, 17) < 0 || kc_tc_expr(value, 17) > 65535 {
        return 0
    }
    bits := kc_tc_expr(value, 17) <= 255 ? 8 : 16
    return bits < width || unsigned ? bits : 0
}

fun kb_row_factory(call: int) -> int {
    procedure := kc_tc_expr(call, 7)
    body := kc_tc_proc(procedure, 17)
    if procedure == 0 || kc_tc_proc(procedure, 7) != 0 || kc_bnd_procedure(procedure, 0) != 0 || body == 0 || kb_s(body, 11) < 3 || kc_tc_proc(procedure, 6) != 1 || ParameterMode(kc_tc_parameter(procedure, 0, 1)) == ParameterMode.Mutate || kb_ref(kc_tc_item(4, procedure, 0)) || !tc_numeric(kc_tc_parameter(procedure, 0, 0)) || kc_tc_expr(call, 12) != 1 || kc_tc_expr(call, 37) != 1 || !kb_fill_scalar(kc_tc_item(1, call, 0)) {
        return 0
    }
    count := kb_s(body, 11)
    declaration, loop, returned := kb_block_item(body, count - 3), kb_block_item(body, count - 2), kb_block_item(body, count - 1)
    if kb_kind(declaration) != StmtKind.Variable || kb_s(declaration, 2) != 0 || kb_s(declaration, 5) != 0 || kb_s(declaration, 3) != 1 || kc_tc_symbol(kb_local(declaration, 0), 1) != kb_type(call) || kb_kind(returned) != StmtKind.Return || kb_s(returned, 10) != 1 || tc_expr_kind(kc_bnd_item(5, returned, 0)) != ExprKind.Ident || kb_symbol(kc_bnd_item(5, returned, 0)) != kb_local(declaration, 0) || !kb_counted_fill(loop, kb_local(declaration, 0)) {
        return 0
    }
    for index in 0..count - 3 {
        child := kb_block_item(body, index)
        if kb_kind(child) != StmtKind.Variable || !kb_fill_statement(child) {
            return 0
        }
    }
    return loop
}

fun kb_value_iteration(statement, symbol: int) -> bool {
    iterator := kb_s(statement, 7)
    return kb_kind(statement) == StmtKind.Range && kb_s(statement, 9) == 0 && kb_s(statement, 20) == 0 && kc_sc_iteration_info(statement, 11) == 0 && !kb_ref(kb_s(statement, 30)) && tc_expr_kind(iterator) == ExprKind.Ident && kb_symbol(iterator) == symbol && kb_statement_free(kb_body(statement), symbol)
}

fun kb_private_row(statement, symbol: int) -> int {
    iterator := kb_s(statement, 7)
    body := kb_body(statement)
    if kb_kind(statement) != StmtKind.Range || kb_s(statement, 9) != 0 || tc_kind(kc_tc_type(kc_tc_symbol(symbol, 1), 1)) != TcTypeKind.List || tc_expr_kind(iterator) != ExprKind.Range || kc_tc_expr(iterator, 40) != 0 || kb_left(iterator) == 0 || kb_right(iterator) == 0 || tc_expr_kind(kb_left(iterator)) != ExprKind.Integer || kc_tc_expr(kb_left(iterator), 17) != 0 || kb_length_symbol(kb_right(iterator)) != symbol || kb_s(body, 11) != 2 {
        return 0
    }
    view, each := kb_block_item(body, 0), kb_block_item(body, 1)
    if kb_kind(view) != StmtKind.Variable || kb_s(view, 19) == 0 || kb_s(view, 3) != 1 || kb_s(view, 2) != 1 {
        return 0
    }
    index := kb_value(view, 0)
    return tc_expr_kind(index) == ExprKind.Index && kc_bnd_expression(index, 0) != 0 && tc_expr_kind(kb_left(index)) == ExprKind.Ident && kb_symbol(kb_left(index)) == symbol && tc_expr_kind(kb_right(index)) == ExprKind.Ident && kb_symbol(kb_right(index)) == kb_s(statement, 30) && kb_value_iteration(each, kb_local(view, 0)) && kb_statement_free(each, symbol) ? each : 0
}

fun kb_bit_rvalue(expression, symbol: int) -> bool {
    if kb_expression_free(expression, symbol) {
        return true
    }
    if expression == 0 || !kb_integer_bool(kb_type(expression)) {
        return false
    }
    if kb_length_symbol(expression) == symbol {
        return true
    }
    kind := tc_expr_kind(expression)
    if kind == ExprKind.Index && tc_expr_kind(kb_left(expression)) == ExprKind.Ident && kb_symbol(kb_left(expression)) == symbol {
        return tc_integer(kb_type(kb_right(expression))) && kb_expression_free(kb_right(expression), symbol)
    }
    if kind == ExprKind.Binary {
        return kb_bit_rvalue(kb_left(expression), symbol) && kb_bit_rvalue(kb_right(expression), symbol)
    }
    if kind == ExprKind.Cast {
        return kb_bit_rvalue(kb_left(expression), symbol)
    }
    return kind == ExprKind.Call && tc_call_kind(expression) == CallKind.Convert && kc_tc_expr(expression, 12) == 1 ? kb_bit_rvalue(kb_arg(expression, 0), symbol) : false
}

fun kb_reads_private(statement, symbol: int, bits: bool) -> bool {
    if kb_statement_free(statement, symbol) {
        return true
    }
    kind := kb_kind(statement)
    if kind == StmtKind.Block && kb_s(statement, 17) == 0 && kb_s(statement, 18) == 0 {
        for index in 0..kb_s(statement, 11) {
            if !kb_reads_private(kb_block_item(statement, index), symbol, bits) {
                return false
            }
        }
        return true
    }
    if bits && kb_s(statement, 17) == 0 && kb_s(statement, 9) == 0 {
        expression := kb_s(statement, 1)
        if kind == StmtKind.If && kb_s(statement, 23) == 0 && kb_s(statement, 29) == 0 && !kc_expression_has_effect(expression) {
            return kb_bit_rvalue(expression, symbol) && kb_reads_private(kb_s(statement, 12), symbol, true) && (kb_s(statement, 13) == 0 || kb_reads_private(kb_s(statement, 13), symbol, true))
        }
        if kind == StmtKind.While && !kc_expression_has_effect(expression) {
            return kb_bit_rvalue(expression, symbol) && kb_reads_private(kb_body(statement), symbol, true)
        }
        if kind == StmtKind.Return && kb_s(statement, 10) == 1 {
            return kb_bit_rvalue(kc_bnd_item(5, statement, 0), symbol)
        }
        if kind == StmtKind.Variable && kb_s(statement, 19) == 0 && kb_s(statement, 5) == 0 && kb_s(statement, 3) == 1 && kb_s(statement, 2) == 1 && kb_integer_bool(kc_tc_symbol(kb_local(statement, 0), 1)) {
            return kb_bit_rvalue(kb_value(statement, 0), symbol)
        }
        if kind == StmtKind.Assign && kb_s(statement, 4) == 1 && kb_s(statement, 2) == 1 {
            destination, value := kb_lhs(statement, 0), kb_value(statement, 0)
            if tc_expr_kind(destination) == ExprKind.Ident && kb_integer_bool(kb_type(destination)) {
                return kb_bit_rvalue(value, symbol)
            }
            if LexKind(kb_s(statement, 16)) == LexKind.Assign && tc_expr_kind(destination) == ExprKind.Index && tc_expr_kind(kb_left(destination)) == ExprKind.Ident && kb_symbol(kb_left(destination)) == symbol {
                return tc_integer(kb_type(kb_right(destination))) && kb_expression_free(kb_right(destination), symbol) && kb_fill_scalar(value) && kb_one_bit(value)
            }
        }
        iterator := kb_s(statement, 7)
        if kind == StmtKind.Range && tc_expr_kind(iterator) == ExprKind.Range && kb_left(iterator) != 0 && kb_right(iterator) != 0 && kb_bit_rvalue(kb_left(iterator), symbol) && kb_bit_rvalue(kb_right(iterator), symbol) {
            return kb_reads_private(kb_body(statement), symbol, true)
        }
    }
    if kind != StmtKind.Range || kb_s(statement, 9) != 0 {
        return false
    }
    if tc_kind(kc_tc_type(kc_tc_symbol(symbol, 1), 1)) != TcTypeKind.List && kb_value_iteration(statement, symbol) {
        return true
    }
    if kb_expression_free(kb_s(statement, 7), symbol) {
        return kb_reads_private(kb_body(statement), symbol, bits)
    }
    return kb_private_row(statement, symbol) != 0
}

fun kb_plan_storage(declaration, symbol: int, enabled: bool, owner: int) {
    kc_bnd_storage_clear(symbol)
    type := kc_tc_symbol(symbol, 1)
    if !enabled || kc_bnd_debug() || kb_s(declaration, 3) != 1 || kb_s(declaration, 2) != 0 || kb_s(declaration, 5) != 0 || kc_tc_symbol(symbol, 4) == 0 || tc_kind(type) != TcTypeKind.List || kc_tc_type(type, 18) != 0 || kc_tc_type(type, 17) != 0 || tc_text(4, symbol) == "_" {
        return
    }
    element := kc_tc_type(type, 1)
    for index in 0..kb_s(declaration, 25) {
        statement := kb_following(declaration, index)
        if !kb_counted_fill(statement, symbol) {
            if !kb_statement_free(statement, symbol) {
                return
            }
            continue
        }
        storage := kc_bnd_storage_new(symbol)
        kc_bnd_storage_write(storage, 0, statement)
        nested := tc_kind(element) == TcTypeKind.List && kc_tc_type(element, 18) == 0 && kc_tc_type(element, 17) == 0 && tc_numeric(kc_tc_type(element, 1))
        body := kb_body(statement)
        argument := kb_arg(kb_s(kb_block_item(body, kb_s(body, 11) - 1), 1), 0)
        bit_packed := kb_integer_bool(element) && kc_tc_type(element, 12) == 0 && kb_s(statement, 26) == 0 && kb_s(statement, 27) == 0 && kb_s(statement, 28) == 0 &&
        (kb_one_bit(argument) || tc_integer(element) && kb_fill_modulus(argument, statement) == 2)
        bits := bit_packed ? 1 : tc_integer(element) ? kb_compact_bits(argument, statement) : 0
        if !nested && !bit_packed && (bits == 0 || bits >= kc_tc_type(element, 14)) {
            return
        }
        for following in index + 1..kb_s(declaration, 25) {
            if !kb_reads_private(kb_following(declaration, following), symbol, bit_packed) {
                return
            }
        }
        if nested {
            if kb_type(argument) != element || kc_tc_expr(argument, 7) == 0 || kc_tc_proc(kc_tc_expr(argument, 7), 4) != owner {
                return
            }
            row_loop := kb_row_factory(argument)
            kc_bnd_storage_write(storage, 1, row_loop)
            if row_loop == 0 {
                return
            }
            items := kb_body(row_loop)
            row_bits := kb_compact_bits(kb_arg(kb_s(kb_block_item(items, kb_s(items, 11) - 1), 1), 0), row_loop)
            text := row_bits != 0 && row_bits < kc_tc_type(kc_tc_type(element, 1), 14) ? tc_native_text(row_bits == 8 ? "u8" : "u16") : kc_bnd_type_c(kc_tc_type(element, 1))
            kc_bnd_storage_write(storage, 2, text)
        }
        packed := tc_native_text(nested ? "k_int" : bit_packed ? "u64" : bits == 8 ? "u8" : "u16")
        kc_bnd_storage_write(storage, 3, bit_packed ? 1 : 0)
        kc_bnd_storage_write(storage, 4, packed)
        if !nested {
            kc_bnd_storage_write(storage, 5, packed)
        }
        return
    }
}

fun kb_restore(environment: *list[KbFact], count: int) {
    for environment.len > count {
        _ = environment.pop()
    }
}

fun kb_index(expression: int, environment: &list[KbFact]) {
    left, right := kb_left(expression), kb_right(expression)
    type := kb_type(left)
    if type == 0 || right == 0 || (tc_kind(type) != TcTypeKind.List && tc_kind(type) != TcTypeKind.Array) {
        return
    }
    list_symbol := tc_expr_kind(left) == ExprKind.Ident && kb_list_symbol(kb_symbol(left)) ? kb_symbol(left) : 0
    root := kb_field_root(left)
    if tc_kind(type) == TcTypeKind.List && list_symbol == 0 && root == 0 {
        return
    }
    index := kb_index_form(right)
    if index.valid {
        has_low := false
        low := 0
        for fact in &environment {
            if fact.kind == KbFactKind.Lower && fact.index == index.symbol && (!has_low || fact.k > low) {
                low = fact.k
                has_low = true
            }
        }
        if !has_low || low < -index.offset {
            return
        }
        for fact in &environment {
            if root != 0 {
                if fact.kind == KbFactKind.FieldUpper && fact.index == index.symbol && fact.list == root && fact.k == kc_tc_expr(left, 26) && index.offset <= 0 {
                    kc_bnd_unchecked(expression)
                }
                continue
            }
            if fact.kind != KbFactKind.Upper || fact.index != index.symbol {
                continue
            }
            if tc_kind(type) == TcTypeKind.List && fact.k +% index.offset <= 0 && kb_length_at_least(environment, list_symbol, fact.list) {
                kc_bnd_unchecked(expression)
            }
            if tc_kind(type) == TcTypeKind.Array && fact.list == 0 && fact.k +% index.offset <= kc_tc_type(type, 8) {
                kc_bnd_unchecked(expression)
            }
        }
        return
    }
    if list_symbol == 0 || tc_kind(type) != TcTypeKind.List {
        return
    }
    constant := 0
    if value := kb_constant(right) {
        constant = value
    } else {
        return
    }
    if constant < 0 {
        return
    }
    for fact in &environment {
        if fact.kind == KbFactKind.Length && fact.list == list_symbol && constant < fact.k {
            kc_bnd_unchecked(expression)
        }
        if fact.kind != KbFactKind.Upper || fact.list != list_symbol {
            continue
        }
        for lower in &environment {
            if lower.kind == KbFactKind.Lower && lower.index == fact.index && lower.k >= fact.k {
                // A negative mathematical distance must not wrap into a proof.
                distance := (lower.k as u64) -% (fact.k as u64)
                if distance <= u64(9223372036854775807) && (constant as u64) <= distance {
                    kc_bnd_unchecked(expression)
                }
            }
        }
    }
}

fun kb_walk_expression(expression: int, environment: *list[KbFact]) {
    if expression == 0 {
        return
    }
    kind := tc_expr_kind(expression)
    operation := LexKind(kc_tc_expr(expression, 1))
    if kind == ExprKind.Binary && (operation == LexKind.AndAnd || operation == LexKind.OrOr) {
        kb_walk_expression(kb_left(expression), *environment)
        saved := environment.len
        kb_add(*environment, kb_left(expression), operation == LexKind.OrOr, KbRegion{expression: kb_right(expression)})
        kb_walk_expression(kb_right(expression), *environment)
        kb_restore(*environment, saved)
        return
    }
    if kind == ExprKind.Index && kc_bnd_expression(expression, 0) == 0 {
        kb_index(expression, environment)
    }
    kb_walk_expression(kb_left(expression), *environment)
    kb_walk_expression(kb_right(expression), *environment)
    kb_walk_expression(kc_tc_expr(expression, 5), *environment)
    for index in 0..kc_tc_expr(expression, 12) {
        kb_walk_expression(kb_arg(expression, index), *environment)
    }
    for index in 0..kc_tc_expr(expression, 37) {
        kb_walk_expression(kc_tc_item(1, expression, index), *environment)
    }
    kb_walk_statement(kc_tc_expr(expression, 16), *environment)
}

enum KbIrOp {
    Forget
    Literal
    Join
}

struct KbIr {
    op: KbIrOp
    index, first, second: int
    keep_input: bool
}

struct KbRange {
    index, low, high: int
}

fun kb_ir_literal(expression: int) -> int? {
    if expression == 0 || kb_type(expression) != builtins.int_id {
        return none
    }
    if tc_expr_kind(expression) == ExprKind.Integer {
        return kc_tc_expr(expression, 17)
    }
    left := kb_left(expression)
    if tc_expr_kind(expression) == ExprKind.Unary && LexKind(kc_tc_expr(expression, 1)) == LexKind.Minus && tc_expr_kind(left) == ExprKind.Integer && kc_tc_expr(left, 17) >= 0 {
        return -kc_tc_expr(left, 17)
    }
    return none
}

fun kb_ir_arm(arm, index: int) -> int? {
    if kb_kind(arm) != StmtKind.Block || kb_s(arm, 17) != 0 || kb_s(arm, 18) != 0 || kb_s(arm, 11) != 1 {
        return none
    }
    statement := kb_block_item(arm, 0)
    if kb_kind(statement) == StmtKind.Assign && LexKind(kb_s(statement, 16)) == LexKind.Assign && kb_s(statement, 4) == 1 && kb_s(statement, 2) == 1 && tc_expr_kind(kb_lhs(statement, 0)) == ExprKind.Ident && kb_symbol(kb_lhs(statement, 0)) == index {
        return kb_ir_literal(kb_value(statement, 0))
    }
    return none
}

fun kb_ir_lower(statement, index: int) -> KbIr {
    kind := kb_kind(statement)
    if kind == StmtKind.Variable && kb_s(statement, 3) == 1 && kb_s(statement, 2) == 1 && kb_s(statement, 5) == 0 && kb_s(statement, 19) == 0 {
        local := kb_local(statement, 0)
        if local != 0 && TcSymbolKind(kc_tc_symbol(local, 0)) == TcSymbolKind.Variable && kc_tc_symbol(local, 1) == builtins.int_id && !kb_ref(local) && kc_tc_symbol(local, 3) == 0 && !kb_alias(local) {
            if first := kb_ir_literal(kb_value(statement, 0)) {
                return KbIr{op: KbIrOp.Literal, index: local, first: first}
            }
        }
    }
    expression := kb_s(statement, 1)
    if index != 0 && kind == StmtKind.If && kb_s(statement, 22) == 0 && expression != 0 && tc_expr_kind(expression) == ExprKind.Ident && kb_type(expression) == builtins.bool_id {
        if first := kb_ir_arm(kb_s(statement, 12), index) {
            other := kb_s(statement, 13)
            if other == 0 {
                return KbIr{op: KbIrOp.Join, index: index, first: first, keep_input: true}
            }
            if second := kb_ir_arm(other, index) {
                return KbIr{op: KbIrOp.Join, index: index, first: first, second: second}
            }
        }
    }
    return KbIr{}
}

fun kb_ir_eval(instruction: KbIr, input: KbRange) -> KbRange {
    if instruction.op == KbIrOp.Literal {
        return KbRange{index: instruction.index, low: instruction.first, high: instruction.first}
    }
    if instruction.op == KbIrOp.Join {
        low := instruction.keep_input ? input.low : instruction.second
        high := instruction.keep_input ? input.high : instruction.second
        return KbRange{index: instruction.index, low: instruction.first < low ? instruction.first : low, high: instruction.first > high ? instruction.first : high}
    }
    return KbRange{}
}

fun kb_ir_access(statement: int, environment: &list[KbFact], range: KbRange) {
    if range.index == 0 || range.low < 0 {
        return
    }
    expression := 0
    if kb_kind(statement) == StmtKind.Return && kb_s(statement, 10) == 1 {
        expression = kc_bnd_item(5, statement, 0)
    }
    else if kb_kind(statement) == StmtKind.Variable && kb_s(statement, 2) == 1 && kb_s(statement, 5) == 0 {
        expression = kb_value(statement, 0)
    }
    if expression == 0 || tc_expr_kind(expression) != ExprKind.Index || kc_bnd_expression(expression, 0) != 0 || kb_type(kb_left(expression)) == 0 || tc_kind(kb_type(kb_left(expression))) != TcTypeKind.List || tc_expr_kind(kb_left(expression)) != ExprKind.Ident || !kb_list_symbol(kb_symbol(kb_left(expression))) || tc_expr_kind(kb_right(expression)) != ExprKind.Ident || kb_symbol(kb_right(expression)) != range.index {
        return
    }
    for fact in &environment {
        if fact.kind == KbFactKind.Length && fact.list == kb_symbol(kb_left(expression)) && range.high < fact.k {
            kc_bnd_unchecked(expression)
            return
        }
    }
}

// The checked tree is stable here. Keep a slice of the remaining statements
// for storage planning, without rescanning the block for each declared name.
fun kb_walk_child(statement, owner, index: int, clause: bool, environment: *list[KbFact]) {
    if kb_kind(statement) == StmtKind.Variable {
        kc_ob_following(statement, kc_ob_list(clause ? 1 : 0, owner), index)
    }
    kb_walk_statement(statement, *environment)
}

fun kb_walk_block(block: int, environment: *list[KbFact]) {
    saved := environment.len
    range: KbRange
    count := kb_s(block, 11)
    for index in 0..count {
        statement := kb_block_item(block, index)
        kb_walk_child(statement, block, index, false, *environment)
        kb_ir_access(statement, environment, range)
        range = kb_ir_eval(kb_ir_lower(statement, range.index), range)
        if kb_kind(statement) == StmtKind.If && kb_s(statement, 24) != 0 {
            kb_add(*environment, kb_s(statement, 1), true, KbRegion{block: block, first: index + 1, count: count - index - 1})
        }
    }
    kb_restore(*environment, saved)
}

fun kb_walk_statement(statement: int, environment: *list[KbFact]) {
    if statement == 0 {
        return
    }
    saved := environment.len
    kind := kb_kind(statement)
    switch kind {
    case StmtKind.Block:
        kb_walk_block(statement, *environment)
        return
    case StmtKind.If:
        expression := kb_s(statement, 1)
        kb_walk_expression(expression, *environment)
        if kb_s(statement, 22) == 0 {
            kb_add(*environment, expression, false, KbRegion{statement: kb_s(statement, 12)})
        }
        kb_walk_statement(kb_s(statement, 12), *environment)
        kb_restore(*environment, saved)
        if kb_s(statement, 13) != 0 {
            if kb_s(statement, 22) == 0 {
                kb_add(*environment, expression, true, KbRegion{statement: kb_s(statement, 13)})
            }
            kb_walk_statement(kb_s(statement, 13), *environment)
            kb_restore(*environment, saved)
        }
        return
    case StmtKind.Range:
        iterator := kb_s(statement, 7)
        kb_walk_expression(iterator, *environment)
        region := KbRegion{statement: kb_body(statement)}
        value, key := kb_s(statement, 30), kb_s(statement, 31)
        if tc_expr_kind(iterator) == ExprKind.Range && value != 0 && kb_left(iterator) != 0 && kb_right(iterator) != 0 {
            if lower := kb_constant(kb_left(iterator)) {
                environment.push(KbFact{kind: KbFactKind.Lower, index: value, k: lower})
            }
            upper := kb_bound_form(kb_right(iterator))
            inclusive := kc_tc_expr(iterator, 40) != 0
            if upper.valid && (!inclusive || upper.offset < 9223372036854775807) {
                kb_push(*environment, KbFact{kind: KbFactKind.Upper, index: value, list: upper.list, k: upper.offset +% (inclusive ? 1 : 0)}, region)
            }
            else if !inclusive && tc_expr_kind(kb_right(iterator)) == ExprKind.Field && kc_tc_expr(kb_right(iterator), 26) < 0 && tc_text(0, kb_right(iterator)) == "len" {
                field := kb_field_root(kb_left(kb_right(iterator)))
                if field != 0 {
                    kb_push(*environment, KbFact{kind: KbFactKind.FieldUpper, index: value, list: field, k: kc_tc_expr(kb_left(kb_right(iterator)), 26)}, region)
                }
            }
        } else if key != 0 && kb_type(iterator) != 0 && (tc_kind(kb_type(iterator)) == TcTypeKind.List || tc_kind(kb_type(iterator)) == TcTypeKind.Array) && kb_s(statement, 21) == 0 {
            kb_push(*environment, KbFact{kind: KbFactKind.Lower, index: key}, region)
            if tc_kind(kb_type(iterator)) == TcTypeKind.Array {
                kb_push(*environment, KbFact{kind: KbFactKind.Upper, index: key, k: kc_tc_type(kb_type(iterator), 8)}, region)
            }
            else if tc_expr_kind(iterator) == ExprKind.Ident && kb_list_symbol(kb_symbol(iterator)) {
                kb_push(*environment, KbFact{kind: KbFactKind.Upper, index: key, list: kb_symbol(iterator)}, region)
            }
            else {
                field := kb_field_root(iterator)
                if field != 0 {
                    kb_push(*environment, KbFact{kind: KbFactKind.FieldUpper, index: key, list: field, k: kc_tc_expr(iterator, 26)}, region)
                }
            }
        }
        kb_walk_statement(kb_body(statement), *environment)
        kb_restore(*environment, saved)
        return
    case StmtKind.While:
        expression := kb_s(statement, 1)
        kb_walk_expression(expression, *environment)
        if expression != 0 {
            kb_add(*environment, expression, false, KbRegion{statement: kb_body(statement), expression: expression})
        }
        kb_walk_statement(kb_body(statement), *environment)
        kb_restore(*environment, saved)
        return
    default:
    }
    for index in 0..kb_s(statement, 2) {
        kb_walk_expression(kb_value(statement, index), *environment)
    }
    for index in 0..kb_s(statement, 4) {
        kb_walk_expression(kb_lhs(statement, index), *environment)
    }
    for index in 0..kb_s(statement, 10) {
        kb_walk_expression(kc_bnd_item(5, statement, index), *environment)
    }
    kb_walk_expression(kb_s(statement, 1), *environment)
    kb_walk_expression(kb_s(statement, 7), *environment)
    kb_walk_statement(kb_s(statement, 12), *environment)
    kb_walk_statement(kb_s(statement, 13), *environment)
    kb_walk_statement(kb_body(statement), *environment)
    for index in 0..kb_s(statement, 6) {
        clause := kc_bnd_item(7, statement, index)
        for choice in 0..kc_bnd_expression(clause, 10) {
            kb_walk_expression(kc_bnd_item(8, clause, choice), *environment)
        }
        kb_walk_expression(kc_bnd_expression(clause, 11), *environment)
        for child in 0..kc_bnd_expression(clause, 12) {
            kb_walk_child(kc_bnd_item(9, clause, child), clause, child, true, *environment)
        }
    }
}

fun kc_bounds_mark_unchecked(body: int) {
    environment: list[KbFact]
    kb_walk_statement(body, *environment)
}

