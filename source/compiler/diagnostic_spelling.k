// Diagnostic spelling walks opaque AST handles. Native accessors expose data,
// while grouping, borrowing, generic and callable syntax are Kontur rules.
@safe extern fun kc_pretty_type_value(node, field: int) -> int

@safe extern fun kc_pretty_type_child(node, index: int, result: bool) -> int

@safe extern fun kc_pretty_type_byte(node, field, offset: int) -> u8

@safe extern fun kc_pretty_layout(node: int) -> int

@safe extern fun kc_pretty_expr_value(node, field: int) -> int

@safe extern fun kc_pretty_expr_byte(node, offset: int) -> u8

@safe extern fun kc_pretty_emit(value: u8)

fun pretty_type_word(node, field: int) -> string {
    text: string
    size := kc_pretty_type_value(node, field)
    text.reserve(size)
    for index in 0..size {
        text.push(u8(kc_pretty_type_byte(node, field, index)))
    }
    return text
}

fun pretty_expression(node: int) -> string {
    kind := ExprKind(kc_pretty_expr_value(node, 0))
    name: string
    if kind == ExprKind.Ident || kind == ExprKind.Field || kind == ExprKind.OptionalField {
        size := kc_pretty_expr_value(node, 1)
        name.reserve(size)
        for index in 0..size {
            name.push(u8(kc_pretty_expr_byte(node, index)))
        }
    }
    if kind == ExprKind.Ident {
        return name
    }
    if kind == ExprKind.Field {
        return "{pretty_expression(kc_pretty_expr_value(node, 2))}.{name}"
    }
    if kind == ExprKind.OptionalField {
        return "{pretty_expression(kc_pretty_expr_value(node, 2))}?.{name}"
    }
    if kind == ExprKind.Index {
        return "{pretty_expression(kc_pretty_expr_value(node, 2))}[...]"
    }
    if kind == ExprKind.Unbox {
        return pretty_expression(kc_pretty_expr_value(node, 2))
    }
    if kind == ExprKind.Call {
        return "{pretty_expression(kc_pretty_expr_value(node, 2))}(...)"
    }
    return (kc_english() ? "this is" : "это").clone()
}

fun pretty_type(node: int, plain: bool = false) -> string {
    if node == 0 {
        return "void"
    }
    if !plain && kc_pretty_type_value(node, 0) != 0 {
        return "&{pretty_type(node, true)}"
    }
    count := kc_pretty_type_value(node, 3)
    if kc_pretty_type_value(node, 1) != 0 {
        text: string = "fun("
        for index in 0..count {
            if index > 0 {
                text = "{text}, "
            }
            child := kc_pretty_type_child(node, index, false)
            mode := ParameterMode(kc_pretty_type_value(child, 2))
            if mode == ParameterMode.Mutate {
                text = "{text}*"
            }
            else if mode == ParameterMode.Read {
                text = "{text}&"
            }
            item := pretty_type(child)
            if kc_pretty_type_value(child, 1) != 0 {
                text = "{text}({item})"
            }
            else {
                text = "{text}{item}"
            }
        }
        text = "{text})"
        results := kc_pretty_type_value(node, 4)
        if results > 0 {
            text = "{text} -> "
        }
        for index in 0..results {
            if index > 0 {
                text = "{text}, "
            }
            child := kc_pretty_type_child(node, index, true)
            item := pretty_type(child)
            if kc_pretty_type_value(child, 1) != 0 && index + 1 < results {
                text = "{text}({item})"
            }
            else {
                text = "{text}{item}"
            }
        }
        return text
    }
    name := pretty_type_word(node, 6)
    if (name == "simd" || name == "soa") && count == 1 {
        return "{name} {pretty_type(kc_pretty_type_child(node, 0, false))}"
    }
    if name == "aosoa" && count == 1 {
        return "aosoa[{pretty_expression(kc_pretty_layout(node))}] {pretty_type(kc_pretty_type_child(node, 0, false))}"
    }
    if name == "or" && count == 2 {
        return "{pretty_type(kc_pretty_type_child(node, 0, false))} or {pretty_type(kc_pretty_type_child(node, 1, false))}"
    }
    if name == "," {
        text: string = "("
        for index in 0..count {
            if index > 0 {
                text = "{text}, "
            }
            text = "{text}{pretty_type(kc_pretty_type_child(node, index, false))}"
        }
        return "{text})"
    }
    if name == "?" && count == 1 {
        child := kc_pretty_type_child(node, 0, false)
        item := pretty_type(child)
        if kc_pretty_type_value(child, 1) != 0 {
            return "({item})?"
        }
        return "{item}?"
    }
    qualifier := pretty_type_word(node, 7)
    text: string
    if qualifier.len > 0 {
        text = "{qualifier}."
    }
    if kc_pretty_type_value(node, 5) != 0 {
        text = "{text}N"
    }
    else if name.len > 0 && name[0] == '#' {
        text = "{text}{name[1..]}"
    }
    else {
        text = "{text}{name}"
    }
    if count > 0 {
        text = "{text}["
        for index in 0..count {
            if index > 0 {
                text = "{text}, "
            }
            text = "{text}{pretty_type(kc_pretty_type_child(node, index, false))}"
        }
        text = "{text}]"
    }
    return text
}

export fun kc_render_type(node: int) {
    text := pretty_type(node)
    for index in 0..text.len {
        kc_pretty_emit(text[index])
    }
}

