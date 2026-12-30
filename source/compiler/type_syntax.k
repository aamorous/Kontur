// Type syntax. Wrappers inherit the source position of the wrapped type.
// Generic argument expressions and layout extents keep their own AST IDs.
enum TypeForm {
    Name
    Pointer
    Array
    Optional
    Result
    Tuple
    Procedure
    Dimension
    Integer
}

enum ParameterMode {
    Read
    Mutate
    Own
}

export fun kc_parameter_limit() -> int = int(ParameterMode.Own)

@safe extern fun kc_new_syntax_type(name, token, origin, size: int, procedure: bool) -> int

fun syntax_type_spelling(form: TypeForm, token: int) -> int {
    switch form {
    case TypeForm.Name:
        return kc_token_field(token, 2)
    case TypeForm.Pointer:
        return tc_native_text("ptr")
    case TypeForm.Array:
        return tc_native_text("[]")
    case TypeForm.Optional:
        return tc_native_text("?")
    case TypeForm.Result:
        return tc_native_text("or")
    case TypeForm.Tuple:
        return tc_native_text(",")
    case TypeForm.Procedure:
        return tc_native_text("fun")
    case TypeForm.Dimension:
        return tc_native_text("")
    case TypeForm.Integer:
        return tc_native_text("#{token_spelling(token)}")
    }
}

fun syntax_new_type(form: TypeForm, token: int, origin: int = 0, size: int = 0) -> int {
    return kc_new_syntax_type(syntax_type_spelling(form, token), token, origin, size, form == TypeForm.Procedure)
}

@safe extern fun kc_type_arg(type_id, argument: int)

@safe extern fun kc_parameter_mode(type_id, mode: int)

@safe extern fun kc_add_result(type_id, item: int, borrowed, inner: bool)

@safe extern fun kc_view_type(type_id: int)

@safe extern fun kc_layout_size(type_id, size: int)

@safe extern fun kc_qualified_type(type_id, name: int)

@safe extern fun kc_take_dimension(type_id: int) -> int

@safe extern fun kc_parsed_type(type_id: int) -> int

fun syntax_type_name(type_id: int) -> string = tr_text(kc_tr_node(kc_parsed_type(type_id), 1, 0))

fun syntax_dimension(type_id: int) -> int {
    node := kc_parsed_type(type_id)
    if kc_tr_node(node, 3, 0) != 1 {
        return 0
    }
    first := kc_tr_node(node, 5, 0)
    if kc_tr_node(first, 4, 0) == 0 && !tc_instance_starts(tr_text(kc_tr_node(first, 1, 0)), "#") {
        return 0
    }
    return kc_take_dimension(type_id)
}

fun syntax_result(signature, item: int, borrowed: bool) {
    inner := false
    if borrowed {
        node := kc_parsed_type(item)
        inner = kc_tr_node(node, 3, 0) == 2 && tr_text(kc_tr_node(node, 1, 0)) == "or"
    }
    kc_add_result(signature, item, borrowed, inner)
}

fun make_type(form: TypeForm, token: int) -> int = syntax_new_type(form, token)

fun dimension(size: int) -> int = syntax_new_type(TypeForm.Dimension, 0, 0, size)

fun wrap_type(form: TypeForm, inner: int, extra: int = 0) -> int {
    result := syntax_new_type(form, 0, inner)
    kc_type_arg(result, inner)
    if extra != 0 {
        kc_type_arg(result, extra)
    }
    return result
}

fun view_prefix() -> bool {
    return peek() == LexKind.Ident && word_is(kc_cursor(), "view") && peek(1) != LexKind.Dot && peek(1) != LexKind.LBracket
}

fun parse_results(signature: int) {
    arrow := consume(LexKind.Arrow)
    if !arrow {
        if !type_start(peek()) {
            return
        }
        syntax_error(kc_cursor(), (kc_english() ? "put -> before the return type, as in fun name(...) -> T" : "перед типом результата нужна ->: fun name(...) -> T"))
    }
    if !type_start(peek()) {
        syntax_error(kc_cursor(), (kc_english() ? "expected a return type after ->" : "после -> нужен тип результата"))
        return
    }
    for peek() != LexKind.EOF {
        begin := kc_cursor()
        if view_prefix() {
            syntax_error(kc_advance(), (kc_english() ? "use -> &T to return a borrow" : "для заимствованного результата укажите -> &T"))
        }
        borrowed := peek() == LexKind.Amp
        if borrowed {
            _ = kc_advance()
        }
        item := parse_type()
        syntax_result(signature, item, borrowed)
        if begin == kc_cursor() || peek() != LexKind.Comma {
            break
        }
        // A callback result list ends before the next named parameter.
        if peek(1) == LexKind.Ident && peek(2) == LexKind.Colon {
            break
        }
        _ = kc_advance()
    }
}

fun parameter_mode() -> ParameterMode {
    if consume(LexKind.Star) {
        return ParameterMode.Mutate
    }
    if consume(LexKind.Amp) {
        return ParameterMode.Read
    }
    if view_prefix() {
        syntax_error(kc_advance(), (kc_english() ? "use &T for read access. The view T syntax was removed" : "для чтения укажите &T вместо view T"))
        return ParameterMode.Read
    }
    if peek() == LexKind.Ident && word_is(kc_cursor(), "own") && type_start(peek(1)) {
        syntax_error(kc_advance(), (kc_english() ? "own was removed. T passes a value and &T borrows it" : "own больше не используется: T передаёт значение, &T заимствует"))
    }
    return ParameterMode.Own
}

fun callback_type() -> int {
    signature := make_type(TypeForm.Procedure, kc_cursor())
    _ = consume(LexKind.KwFun)
    _ = expect(LexKind.LParen, "«(»")
    for peek() != LexKind.RParen && peek() != LexKind.EOF {
        if peek() == LexKind.Ident && peek(1) == LexKind.Colon {
            _ = kc_advance()
            _ = kc_advance()
        }
        mode := parameter_mode()
        argument := parse_type()
        kc_parameter_mode(argument, int(mode))
        kc_type_arg(signature, argument)
        if !consume(LexKind.Comma) {
            break
        }
    }
    _ = expect(LexKind.RParen, "«)»")
    parse_results(signature)
    return signature
}

fun arrow_type_ahead() -> bool {
    if peek() != LexKind.LParen {
        return false
    }
    depth := 0
    offset := 0
    for {
        kind := peek(offset)
        if kind == LexKind.EOF || kind == LexKind.Semi {
            return false
        }
        if kind == LexKind.LParen {
            depth += 1
        } else if kind == LexKind.RParen {
            depth -= 1
            if depth == 0 {
                return peek(offset + 1) == LexKind.Arrow
            }
        }
        offset += 1
    }
}

fun has_size_expression() -> bool {
    if peek() != LexKind.Ident {
        return false
    }
    offset := 1
    if peek(offset) == LexKind.Dot && peek(offset + 1) == LexKind.Ident {
        offset += 2
    }
    part switch peek(offset) {
    case LexKind.Plus, LexKind.Minus, LexKind.Star, LexKind.Slash, LexKind.Percent,
        LexKind.Shl, LexKind.Shr, LexKind.Amp, LexKind.Pipe, LexKind.Caret:
        return true
    }
    if peek(offset) == LexKind.LBracket {
        depth := 0
        for {
            kind := peek(offset)
            if kind == LexKind.EOF || kind == LexKind.Semi {
                return false
            }
            if kind == LexKind.LBracket {
                depth += 1
            } else if kind == LexKind.RBracket {
                depth -= 1
            }
            offset += 1
            if depth == 0 {
                break
            }
        }
    }
    return peek(offset) == LexKind.LParen
}

fun type_argument() -> int {
    kind := peek()
    next := peek(1)
    if kind == LexKind.Int && (next == LexKind.RBracket || next == LexKind.Comma) {
        return make_type(TypeForm.Integer, kc_advance())
    }
    if kind == LexKind.Int || kind == LexKind.Float || kind == LexKind.KwTrue || kind == LexKind.KwFalse ||
    kind == LexKind.String || has_size_expression() || kind == LexKind.Minus || kind == LexKind.Plus ||
    (kind == LexKind.LParen && next != LexKind.KwFun && next != LexKind.LParen && next != LexKind.Star && !arrow_type_ahead()) {
        return dimension(parse_expression())
    }
    return parse_type()
}

// T[N][M] is N arrays of M elements. Build the innermost type first.
fun array_suffix(type_id: int, grouped: bool) -> int {
    sizes: list[int]
    if !grouped {
        first := syntax_dimension(type_id)
        if first != 0 {
            sizes.push(first)
        }
    }
    for consume(LexKind.LBracket) {
        if !grouped && peek() == LexKind.Int && peek(1) == LexKind.RBracket {
            sizes.push(make_type(TypeForm.Integer, kc_advance()))
        } else {
            sizes.push(dimension(parse_expression()))
        }
        _ = expect(LexKind.RBracket, grouped ? (kc_english() ? "']' after the array size" : "«]» после размера массива") : "«]»")
    }
    result := type_id
    for {
        size := sizes.pop() or break
        result = wrap_type(TypeForm.Array, result, size)
    }
    return result
}

fun grouped_suffix(type_id: int, optional: bool) -> int {
    result := type_id
    for {
        if optional && consume(LexKind.Question) {
            result = wrap_type(TypeForm.Optional, result)
        } else if peek() == LexKind.LBracket {
            result = array_suffix(result, true)
        } else {
            return result
        }
    }
}

fun named_type(optional: bool) -> int {
    name := expect(LexKind.Ident, (kc_english() ? "a type" : "тип"))
    result := make_type(TypeForm.Name, name)
    if (word_is(name, "simd") || word_is(name, "soa")) && peek() == LexKind.Ident {
        kc_type_arg(result, parse_type())
        return result
    }
    if word_is(name, "aosoa") && consume(LexKind.LBracket) {
        kc_layout_size(result, parse_expression())
        _ = expect(LexKind.RBracket, "«]»: aosoa[16] list[T]")
        kc_type_arg(result, parse_type())
        return result
    }
    if peek() == LexKind.Dot && (kc_parser_imported(name) || word_is(name, "embed") || word_is(name, "json") || word_is(name, "reflect")) {
        _ = kc_advance()
        kc_qualified_type(result, expect(LexKind.Ident, (kc_english() ? "a type" : "тип")))
    }
    if consume(LexKind.LBracket) {
        for peek() != LexKind.RBracket && peek() != LexKind.EOF {
            kc_type_arg(result, type_argument())
            if !consume(LexKind.Comma) {
                break
            }
        }
        _ = expect(LexKind.RBracket, "«]»")
    }
    if peek() == LexKind.LBracket {
        result = array_suffix(result, false)
    }
    for {
        if peek() == LexKind.Bang {
            legacy_name := syntax_type_name(result)
            syntax_error(kc_advance(), (kc_english() ? "{legacy_name}! was removed. Use {legacy_name} or string, ok value for success and fail error for failure" : "«{legacy_name}!» больше нет: результат с ошибкой — {legacy_name} or string, успех — ok значение, ошибка — fail ошибка"))
            next := peek(1)
            if peek() == LexKind.Ident && next != LexKind.Comma && next != LexKind.RParen &&
            next != LexKind.Assign && next != LexKind.Semi {
                _ = parse_type()
            }
        } else if optional && consume(LexKind.Question) {
            result = wrap_type(TypeForm.Optional, result)
        } else {
            return result
        }
    }
}

fun uniform_prefix() -> bool = peek() == LexKind.Ident && word_is(kc_cursor(), "uniform") && type_start(peek(1))

fun type_atom(optional: bool) -> int {
    if uniform_prefix() {
        syntax_error(kc_advance(), (kc_english() ? "uniform is only valid on the second parameter of @vertex, @fragment or @compute" : "uniform допустим только вторым параметром @vertex, @fragment или @compute"))
    }
    if view_prefix() && type_start(peek(1)) {
        syntax_error(kc_advance(), (kc_english() ? "use &T for read access. The view T syntax was removed" : "для чтения укажите &T вместо view T"))
    }
    if peek() == LexKind.Amp {
        _ = kc_advance()
        borrowed := type_atom(optional)
        kc_view_type(borrowed)
        return borrowed
    }
    if peek() == LexKind.Star {
        syntax_error(kc_cursor(), (kc_english() ? "write raw pointers as ptr[T]. A *T parameter allows mutation" : "сырой указатель пишется ptr[T]. *T у параметра означает изменение"))
        pointer := make_type(TypeForm.Pointer, kc_advance())
        kc_type_arg(pointer, type_atom(false))
        return grouped_suffix(pointer, optional)
    }
    if arrow_type_ahead() {
        return grouped_suffix(callback_type(), optional)
    }
    if consume(LexKind.LParen) {
        result := parse_type()
        if consume(LexKind.Comma) {
            result = wrap_type(TypeForm.Tuple, result)
            for {
                kc_type_arg(result, parse_type())
                if !consume(LexKind.Comma) {
                    break
                }
            }
        }
        _ = expect(LexKind.RParen, (kc_english() ? "')' after the type" : "«)» после типа"))
        return grouped_suffix(result, optional)
    }
    if peek() == LexKind.KwFun {
        signature := callback_type()
        for optional && consume(LexKind.Question) {
            signature = wrap_type(TypeForm.Optional, signature)
        }
        return signature
    }
    return named_type(optional)
}

fun parse_type() -> int {
    value := type_atom(true)
    if consume(LexKind.KwOr) {
        return wrap_type(TypeForm.Result, value, parse_type())
    }
    return value
}

