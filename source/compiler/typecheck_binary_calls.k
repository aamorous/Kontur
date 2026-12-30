fun tc_binary_call(expression, owner: int, name: &string) -> int {
    decode := name.len >= 6 && name[..6] == "decode"
    compact := name.len >= 8 && name[name.len - 8..] == "_compact"
    result := decode ? ti_type(TcTypeKind.Result, builtins.void_id, builtins.string_id) : builtins.string_id
    tc_set_call_kind(expression, decode ? CallKind.BinaryDecode : CallKind.BinaryEncode)
    kc_tc_expr_set(expression, 17, compact ? 1 : 0)
    binary_owner = owner
    count := kc_tc_expr(expression, 12)
    if (!decode && count != 1) || (decode && count != 2 && count != 3) {
        tc_error(expression, decode ? (kc_english() ? "binary.{name}(bytes, *destination, max_alloc: limit)" : "binary.{name}(байты, *куда, max_alloc: лимит)") : (kc_english() ? "binary.{name}(value) expects one value" : "binary.{name}(значение): одно значение"))
        for index in 0..count {
            _ = kc_typecheck_expr(kc_tc_item(0, expression, index), 0)
        }
        return result
    }
    for index in 0..kc_tc_expr(expression, 35) {
        argument_name := tc_text(18, expression, index)
        if argument_name.len != 0 && (index != 2 || argument_name != "max_alloc") {
            tc_error(kc_tc_item(0, expression, index), (kc_english() ? "std:binary supports named arguments only for the third parameter, max_alloc" : "std:binary: именованный аргумент поддерживается у третьего параметра max_alloc"))
        }
    }
    current := tc_context(12)
    transport := tc_binary_transport_package(current) || (current != 0 && kc_call_package(current, 0, 0) != 0 && tc_text(10, current) == "db")
    check := BinarySchema{api: "binary", from: transport ? 0 : current, decode: decode, compact: compact, emit: true}
    first := kc_tc_item(0, expression, 0)
    type_id := kc_typecheck_expr(first, decode ? builtins.text_view : 0)
    if !decode && tc_kind(type_id) == TcTypeKind.View {
        type_id = tc_unbox(first)
    }
    tc_used(first)
    if !decode {
        if tc_soa_whole(first) {
            tc_error(first, (kc_english() ? "binary.encode: store the soa list element in a regular variable first" : "binary.encode: сначала сохраните элемент soa list в обычную переменную"))
        }
        _ = tc_binary_type(type_id, first, *check)
        return result
    }
    if !tc_string(type_id) {
        tc_error(first, (kc_english() ? "binary.decode: expected bytes in a string first, got {tc_name(type_id)}" : "binary.decode: сначала байты в string, а здесь {tc_name(type_id)}"))
    }
    destination := kc_tc_item(0, expression, 1)
    if tc_expr_kind(destination) != ExprKind.Unary || LexKind(kc_tc_expr(destination, 1)) != LexKind.Amp {
        tc_error(destination, (kc_english() ? "binary.decode modifies the destination. Use binary.decode(bytes, *destination)" : "binary.decode меняет значение: binary.decode(байты, *куда)"))
        _ = kc_typecheck_expr(destination, 0)
        return result
    }
    place := kc_tc_expr(destination, 3)
    limit_effect := count == 3 && kc_expression_has_effect(kc_tc_item(0, expression, 2))
    source_loan := kc_expression_has_effect(place) || limit_effect ? kc_borrow_call_argument(first) : 0
    type_id = kc_typecheck_expr(place, 0)
    kc_tc_expr_set(destination, 2, type_id)
    if tc_soa_whole(place) {
        tc_error(destination, (kc_english() ? "binary.decode cannot write a soa list element through a reference" : "binary.decode: элемент soa list нельзя заполнить через ссылку"))
    }
    symbol := kc_tc_expr(place, 8)
    if vc_arena_field(place) >= 0 || (tc_expr_kind(place) == ExprKind.Ident && symbol != 0 && kc_da_read(2, symbol, 0) != 0) {
        tc_error(destination, (kc_english() ? "binary.decode requires a destination that owns its memory" : "binary.decode: назначение должно владеть своей памятью"))
    }
    _ = tc_binary_type(type_id, destination, *check)
    destination_loan := limit_effect ? kc_borrow_address_argument(place) : 0
    mutable_args := kc_ca_vector_new()
    read_args := kc_ca_vector_new()
    kc_ca_vector_push(mutable_args, place)
    kc_ca_vector_push(read_args, first)
    if count == 3 {
        limit := kc_tc_item(0, expression, 2)
        _ = kc_typecheck_expr(limit, builtins.int_id)
        tc_expect_assignable(limit, builtins.int_id)
        tc_used(limit)
        kc_ca_vector_push(read_args, limit)
    }
    kc_check_call_exclusive(expression, "binary.decode", mutable_args, read_args)
    if source_loan != 0 {
        kc_view_used(source_loan, kc_sc_position(4, expression))
    }
    if destination_loan != 0 {
        kc_view_used(destination_loan, kc_sc_position(4, expression))
    }
    kc_typecheck_mutable_receiver(place)
    kc_typecheck_note_resize(place, "binary.decode")
    kc_finish_argument_mutation(place)
    return result
}

fun kc_typecheck_binary_send(expression, owner: int, append: bool) -> int {
    count := kc_tc_expr(expression, 12)
    if count != 5 {
        kc_cli_fatal(tc_native_text("internal error: wrong frame arguments"))
    }
    binary_owner = owner
    tc_set_call_kind(expression, CallKind.BinarySend)
    kc_tc_expr_set(expression, 17, append ? 1 : 0)
    value := kc_tc_item(0, expression, 0)
    type_id := kc_typecheck_expr(value, 0)
    if tc_kind(type_id) == TcTypeKind.View {
        type_id = tc_unbox(value)
    }
    tc_used(value)
    check := BinarySchema{api: "net", compact: true, emit: true}
    if tc_binary_type(type_id, value, *check) {
        if append {
            tc_codec_add(*binary_append, type_id)
        } else {
            tc_codec_add(*binary_send, type_id)
        }
    }
    if append {
        destination := kc_tc_item(0, expression, 1)
        if tc_expr_kind(destination) != ExprKind.Unary || LexKind(kc_tc_expr(destination, 1)) != LexKind.Amp {
            kc_cli_fatal(tc_native_text("internal error: expected batch reference"))
        }
        place := kc_tc_expr(destination, 3)
        destination_type := kc_typecheck_expr(place, 0)
        kc_tc_expr_set(destination, 2, destination_type)
        if destination_type != builtins.string_id {
            kc_cli_fatal(tc_native_text("internal error: expected batch buffer"))
        }
        kc_typecheck_mutable_receiver(place)
        kc_typecheck_note_resize(place, "net.append_tagged")
        kc_finish_argument_mutation(place)
    }
    for index in (append ? 2 : 1)..count {
        argument := kc_tc_item(0, expression, index)
        _ = kc_typecheck_expr(argument, builtins.int_id)
        tc_expect_assignable(argument, builtins.int_id)
        tc_used(argument)
    }
    return builtins.bool_id
}

fun kc_typecheck_binary_blob(expression: int, transfer: bool) -> int {
    tc_set_call_kind(expression, CallKind.BinaryBlob)
    count := kc_tc_expr(expression, 12)
    if count != 1 + (transfer ? 1 : 0) {
        kc_cli_fatal(tc_native_text("internal error: wrong payload arguments"))
    }
    type_id := 0
    for index in 0..count {
        argument := kc_tc_item(0, expression, index)
        if tc_expr_kind(argument) != ExprKind.Unary || LexKind(kc_tc_expr(argument, 1)) != LexKind.Amp {
            kc_cli_fatal(tc_native_text("internal error: expected payload reference"))
        }
        place := kc_tc_expr(argument, 3)
        actual := kc_typecheck_expr(place, 0)
        kc_tc_expr_set(argument, 2, actual)
        if index == 0 {
            type_id = actual
        } else if actual != builtins.string_id {
            kc_cli_fatal(tc_native_text("internal error: expected payload bytes"))
        }
        if transfer {
            kc_typecheck_mutable_receiver(place)
            kc_typecheck_note_resize(place, "net.receive")
            kc_finish_argument_mutation(place)
        }
    }
    kind := tc_kind(type_id)
    blob := type_id == builtins.string_id || ((kind == TcTypeKind.Struct || kind == TcTypeKind.Tuple) && kc_tc_type(type_id, 23) == 1 && kc_tc_field(type_id, 0, 0) == builtins.string_id)
    kc_tc_expr_set(expression, 17, blob ? 1 : 0)
    return transfer ? builtins.void_id : builtins.bool_id
}
