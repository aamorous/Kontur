@safe extern fun kc_rf_text(type_id, index: int, field_name: bool) -> int

@safe extern fun kc_rf_full_alias(expression: int)

@safe extern fun kc_rf_static(expression: int, value: bool)

fun tc_reflect_text(origin, text: int) -> int {
    expression := ast_like(ExprKind.String, origin)
    kc_tc_expr_text(expression, text)
    kc_tc_expr_set(expression, 43, 1)
    kc_tc_expr_set(expression, 2, builtins.text_view)
    return expression
}

// Lower reflection to typed literals. No runtime registry is required.
fun tc_check_reflect(expression: int, name: &string, argument: int) -> int {
    if name != "fields" && name != "name" && name != "size" && name != "align" && name != "uniform_layout" && name != "uniform_identity" {
        tc_error(expression, (kc_english() ? "reflect provides fields[T](), name[T](), size[T](), align[T](), uniform_layout[T]() and uniform_identity[T]()" : "в reflect есть fields[T](), name[T](), size[T](), align[T]() uniform_layout[T]() и uniform_identity[T]()"))
        return builtins.int_id
    }
    if argument == 0 || kc_tc_expr(expression, 12) != 0 {
        tc_error(expression, (kc_english() ? "reflect.{name}[T]() expects one type in brackets and no arguments" : "reflect.{name}[T](): один тип в [ ], без аргументов"))
        return builtins.int_id
    }
    node := tc_type_of_expr(argument)
    type_id := node != 0 ? kc_typecheck_resolve_type(node) : 0
    if type_id == 0 || type_id == builtins.void_id || kc_tc_type(type_id, 31) != 0 || kc_tr_type(type_id, 0) != 0 || kc_tc_type(type_id, 30) != 0 || kc_tc_type(type_id, 16) == 0 || !tc_constant_layout(type_id) {
        tc_error(argument, (kc_english() ? "reflect.{name} requires an accessible type with a known Kontur layout" : "reflect.{name}: нужен разрешённый тип с известной раскладкой Kontur"))
        return builtins.int_id
    }
    if name == "uniform_layout" || name == "uniform_identity" {
        layout := sh_uniform_layout(type_id, argument)
        if name == "uniform_identity" && layout.len > 0 {
            owner := kc_tc_type(type_id, 24)
            if owner != 0 {
                layout.push(tr_text(kc_sp_package(owner, 5)))
            }
            layout.push("{tc_name(type_id)}:")
            for i in 0..kc_tc_type(type_id, 23) {
                layout.push("{tc_text(15, type_id, i)};")
            }
        }
        kc_call_replace(expression, tc_reflect_text(expression, tc_native_text(&layout)))
        return builtins.text_view
    }
    if name == "name" {
        kc_call_replace(expression, tc_reflect_text(expression, kc_rf_text(type_id, 0, false)))
        return builtins.text_view
    }
    layout := ce_layout(type_id)
    size := layout.size
    if size == 2147483647 {
        tc_error(argument, (kc_english() ? "reflect.{name}: the layout of {tc_name(type_id)} is too large" : "reflect.{name}: раскладка {tc_name(type_id)} слишком велика"))
        return builtins.int_id
    }
    if name == "size" || name == "align" {
        kc_call_replace(expression, ast_integer(ast_expression_at(expression), name == "size" ? size : layout.align))
        return builtins.int_id
    }
    if tc_kind(type_id) != TcTypeKind.Struct {
        tc_error(argument, (kc_english() ? "reflect.fields[T]() requires a struct type, got {tc_name(type_id)}" : "reflect.fields[T](): нужен тип структуры, а здесь {tc_name(type_id)}"))
        return builtins.int_id
    }
    array := ast_like(ExprKind.Literal, expression)
    kc_rf_static(array, true)
    cursor := 0
    for index in 0..kc_tc_type(type_id, 23) {
        member := ce_member(type_id, index, cursor)
        cursor = ce_after(&member)
        if !tc_algebra(type_id) && !kc_typecheck_seen(kc_tc_type(type_id, 24), kc_tc_field(type_id, index, 1) != 0, tc_context(12)) {
            continue
        }
        field_type := kc_tc_field(type_id, index, 0)
        item := ast_like(ExprKind.Literal, expression)
        kc_rf_static(item, true)
        kc_tc_expr_set(item, 2, ti_reflect_field())
        empty := tc_native_text("")
        kc_ga_push_named(item, tc_reflect_text(expression, kc_rf_text(type_id, index, true)), empty)
        kc_ga_push_named(item, tc_reflect_text(expression, kc_rf_text(field_type, 0, false)), empty)
        kc_ga_push_named(item, ast_integer(ast_expression_at(expression), member.offset), empty)
        kc_ga_push_named(item, ast_integer(ast_expression_at(expression), member.size), empty)
        kc_ga_push_named(item, ast_integer(ast_expression_at(expression), member.align), empty)
        kc_rf_full_alias(item)
        kc_ga_push_named(array, item, empty)
    }
    result := ti_type(TcTypeKind.Array, ti_reflect_field(), kc_tc_expr(array, 12))
    kc_tc_expr_set(array, 2, result)
    kc_call_replace(expression, array)
    return result
}

fun kc_typecheck_shader_layout(argument: int) -> int {
    node := tc_type_of_expr(argument)
    left := kc_tc_expr(argument, 3)
    if tc_expr_kind(argument) == ExprKind.Field && tc_expr_kind(left) == ExprKind.Ident {
        node = kc_call_qualified_type(argument)
    }
    type_id := node != 0 ? kc_typecheck_resolve_type(node) : 0
    if type_id == 0 || tc_kind(type_id) != TcTypeKind.Struct || tc_algebra(type_id) || kc_tc_type(type_id, 12) != 0 || kc_tc_type(type_id, 30) != 0 {
        tc_error(argument, (kc_english() ? "embed.shader requires a Kontur layout struct without owned data" : "embed.shader: раскладка — структура Kontur без владения памятью"))
        return 0
    }
    kc_typecheck_resolve_struct(type_id)
    if kc_tc_type(type_id, 12) != 0 {
        tc_error(argument, (kc_english() ? "embed.shader: the struct must not own memory" : "embed.shader: структура не должна владеть памятью"))
        return 0
    }
    return type_id
}
