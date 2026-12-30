fun tc_json_skip(type_id, index: int) -> bool = kc_ts_actual(type_id, index, 1) != 0

// Keep an ordered list for reproducible output. The membership table is
// keyed by the checked type handle, without formatting pointers as text.
struct CodecTypes {
    seen: map[int, bool]
    types: list[int]
}

struct BinarySchema {
    api: string
    from: int
    decode, compact, emit: bool
    checked: map[int, bool]
}

json_encode: CodecTypes
json_decode: CodecTypes
binary_encode: CodecTypes
binary_decode: CodecTypes
compact_encode: CodecTypes
compact_decode: CodecTypes
binary_send: CodecTypes
binary_append: CodecTypes
binary_owner: int
json_used: bool

fun tc_codec_add(codecs: *CodecTypes, type_id: int) {
    if !codecs.seen.has(type_id) {
        codecs.seen[type_id] = true
        codecs.types.push(type_id)
    }
}

fun tc_binary_codec(type_id: int, compact, decode: bool) {
    if compact {
        if decode {
            tc_codec_add(*compact_decode, type_id)
        } else {
            tc_codec_add(*compact_encode, type_id)
        }
    } else if decode {
        tc_codec_add(*binary_decode, type_id)
    } else {
        tc_codec_add(*binary_encode, type_id)
    }
}

fun tc_json_construction(type_id, origin: int, seen: *map[int, bool]) {
    if type_id == 0 || seen.has(type_id) {
        return
    }
    seen[type_id] = true
    kind := tc_kind(type_id)
    if kind == TcTypeKind.Struct {
        for index in 0..kc_tc_type(type_id, 23) {
            if tc_json_skip(type_id, index) {
                continue
            }
            owner := kc_tc_type(type_id, 24)
            if !kc_typecheck_seen(owner, kc_tc_field(type_id, index, 1) != 0, tc_context(12)) {
                package_name := owner != 0 ? tc_text(10, owner) : ""
                tc_error(origin, (kc_english() ? "json.decode: {tc_name(type_id)} has private fields. Decode it in package {package_name}" : "json.decode: у {tc_name(type_id)} есть закрытые поля; декодирование выполняет пакет {package_name}"))
                break
            }
            tc_json_construction(kc_tc_field(type_id, index, 0), origin, *seen)
        }
    } else if kind == TcTypeKind.List || kind == TcTypeKind.Map || kind == TcTypeKind.Option {
        element := kc_tc_type(type_id, 1)
        kc_typecheck_require_empty(origin, element, tc_native_text((kc_english() ? "json.decode constructs an element" : "json.decode создаёт элемент")))
        tc_json_construction(element, origin, *seen)
    } else if kind == TcTypeKind.Array {
        tc_json_construction(kc_tc_type(type_id, 1), origin, *seen)
    }
}

fun tc_json_type(type_id, origin: int, decode: bool, what: &string, codecs: *CodecTypes) -> bool {
    kind := tc_kind(type_id)
    if kind == TcTypeKind.List && kc_tc_type(type_id, 17) != 0 && decode {
        tc_error(origin, (kc_english() ? "{what}: decoding requires an owned list" : "{what}: в вид на чужой список не прочитать: нужен свой list"))
        return false
    }
    if codecs.seen.has(type_id) {
        return true
    }
    codecs.seen[type_id] = true
    accepted := true
    switch kind {
    case TcTypeKind.Int, TcTypeKind.Float, TcTypeKind.Bool, TcTypeKind.String, TcTypeKind.Enum, TcTypeKind.Set:
    case TcTypeKind.Str:
        if decode {
            tc_error(origin, (kc_english() ? "{what}: decoding JSON requires an owned string" : "{what}: вид на чужую строку не заполнить из json: string"))
            accepted = false
        }
    case TcTypeKind.Struct:
        for index in 0..kc_tc_type(type_id, 23) {
            if !accepted {
                break
            }
            field_type := kc_tc_field(type_id, index, 0)
            if tc_json_skip(type_id, index) || (decode && kc_tc_field(type_id, index, 2) != 0 && field_type == builtins.text_view) {
                continue
            }
            accepted = tc_json_type(field_type, origin, decode, (kc_english() ? "{what}, field {tc_text(15, type_id, index)}" : "{what}, поле {tc_text(15, type_id, index)}"), *codecs)
        }
    case TcTypeKind.List, TcTypeKind.Array, TcTypeKind.Option:
        accepted = tc_json_type(kc_tc_type(type_id, 1), origin, decode, what, *codecs)
    case TcTypeKind.Map:
        if kc_tc_type(type_id, 2) != builtins.string_id {
            tc_error(origin, (kc_english() ? "{what}: JSON keys must be strings. Expected map[string, V], got {tc_name(type_id)}" : "{what}: у json ключи — строки: map[string, V], а здесь {tc_name(type_id)}"))
            accepted = false
        } else {
            accepted = tc_json_type(kc_tc_type(type_id, 1), origin, decode, what, *codecs)
        }
    default:
        tc_error(origin, (kc_english() ? "{what}: cannot encode {tc_name(type_id)} as JSON. Supported types are numbers, bool, strings, enums, structs, lists, arrays, map[string, V] and T?" : "{what}: {tc_name(type_id)} так не переводится в json (числа, bool, строки, перечисления, структуры, списки, массивы, map[string, V], T?)"))
        accepted = false
    }
    if accepted {
        codecs.types.push(type_id)
    }
    return accepted
}

// Visibility and arena restrictions depend on the call site. Never reuse
// the validation set just because another caller already emitted a codec.
fun tc_binary_type(type_id, origin: int, check: *BinarySchema) -> bool {
    if check.checked.has(type_id) {
        return true
    }
    check.checked[type_id] = true
    accepted := kc_tc_type(type_id, 30) == 0 && kc_tc_type(type_id, 20) == 0 && kc_tc_type(type_id, 26) == 0 && kc_tc_type(type_id, 27) == 0 && kc_tc_type(type_id, 5) == 0 && !ti_is_raw(type_id) && !ti_is_field(type_id) && type_id != builtins.shader_program
    decode := check.decode
    from := check.from
    switch tc_kind(type_id) {
    case TcTypeKind.Int, TcTypeKind.Float, TcTypeKind.Bool, TcTypeKind.String, TcTypeKind.Enum, TcTypeKind.Set:
    case TcTypeKind.Str:
        accepted = !decode
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        for index in 0..kc_tc_type(type_id, 23) {
            if !accepted {
                break
            }
            owner := kc_tc_type(type_id, 24)
            hidden := from != 0 && owner != 0 && from != owner && !kc_tc_binding_package(owner) && kc_tc_field(type_id, index, 1) == 0
            if kc_tc_field(type_id, index, 2) != 0 || hidden {
                tc_error(origin, (kc_english() ? "std:{check.api}: field {tc_name(type_id)}.{tc_text(15, type_id, index)} belongs to an arena or is inaccessible from this package" : "std:{check.api}: поле {tc_name(type_id)}.{tc_text(15, type_id, index)} привязано к арене или недоступно из этого пакета"))
                return false
            }
            if !tc_binary_type(kc_tc_field(type_id, index, 0), origin, *check) {
                return false
            }
        }
    case TcTypeKind.List:
        accepted = kc_tc_type(type_id, 18) == 0 && !(decode && kc_tc_type(type_id, 17) != 0)
        if accepted && !tc_binary_type(kc_tc_type(type_id, 1), origin, *check) {
            return false
        }
    case TcTypeKind.Array, TcTypeKind.Option:
        if accepted && !tc_binary_type(kc_tc_type(type_id, 1), origin, *check) {
            return false
        }
    case TcTypeKind.Map:
        accepted = kc_tc_type(type_id, 2) == builtins.string_id
        if accepted && (!tc_binary_type(kc_tc_type(type_id, 2), origin, *check) || !tc_binary_type(kc_tc_type(type_id, 1), origin, *check)) {
            return false
        }
    default:
        accepted = false
    }
    if !accepted {
        tc_error(origin, (kc_english() ? "std:{check.api}: unsupported type {tc_name(type_id)}" : "std:{check.api}: тип {tc_name(type_id)} не поддерживается"))
        return false
    }
    if check.emit {
        tc_binary_codec(type_id, check.compact, decode)
    }
    return true
}

fun tc_binary_transport_package(owner: int) -> bool {
    if owner == 0 || kc_call_package(owner, 0, 0) == 0 {
        return false
    }
    name := tc_text(10, owner)
    return name == "net" || name == "rpc"
}

fun tc_transport_value(procedure, type_id, origin: int, decode: bool) {
    from := kc_call_source(kc_tc_expr(origin, 42), 0)
    check := BinarySchema{decode: decode, from: tc_binary_transport_package(from) ? 0 : from, api: tc_text(10, kc_tc_proc(procedure, 4))}
    actual := !decode && tc_kind(type_id) == TcTypeKind.View ? kc_tc_type(type_id, 1) : type_id
    _ = tc_binary_type(actual, origin, *check)
}

fun kc_typecheck_transport_schema(procedure, bindings, origin: int) {
    owner := kc_tc_proc(procedure, 4)
    if !tc_binary_transport_package(owner) || kc_tc_proc(procedure, 3) == 0 {
        return
    }
    name := tc_text(6, procedure)
    if tc_text(10, owner) == "net" {
        type_id := kc_gu_bindings(bindings, 1, tc_native_text("T"), 0)
        if name == "exchange_value" || name == "exchange_values" {
            request := name == "exchange_values" ? kc_gu_bindings(bindings, 1, tc_native_text("Q"), 0) : type_id
            tc_transport_value(procedure, request, origin, false)
            tc_transport_value(procedure, kc_gu_bindings(bindings, 1, tc_native_text("R"), 0), origin, true)
        } else if name == "receive" {
            tc_transport_value(procedure, type_id, origin, true)
        } else if name == "send_value" || name == "append_tagged" || (name == "send" && !tc_string(ti_unview(type_id))) {
            tc_transport_value(procedure, type_id, origin, false)
        }
    } else if name == "request" || name == "local" || name == "pipeline" {
        tc_transport_value(procedure, kc_gu_bindings(bindings, 1, tc_native_text("Q"), 0), origin, name == "local")
        tc_transport_value(procedure, kc_gu_bindings(bindings, 1, tc_native_text("R"), 0), origin, true)
    } else if name == "decode" || name == "recv" || name == "send" || name == "reply" || name == "reply_many" {
        tc_transport_value(procedure, kc_gu_bindings(bindings, 1, tc_native_text("T"), 0), origin, name == "decode" || name == "recv")
    }
}
