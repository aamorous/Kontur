// Persist prefixes of normalized parameter lists. Parameter and result type
// identity, reference mode and the native ABI all participate in the key.
struct TiParameter {
    prefix, mode, type_id: int
}

struct TiSignature {
    parameters, result, callback: int
    native: bool
}

ti_parameters: map[TiParameter, int]
ti_signatures: map[TiSignature, int]
ti_callbacks: map[string, int]

@safe extern fun kc_ti_parameter(parameters, index: int) -> int

@safe extern fun kc_ti_callback(abi: int) -> int

@safe extern fun kc_ti_add_signature(type_id, result, abi, origins: int, native, borrowed: bool)

@safe extern fun kc_ti_add_parameter(type_id, source, mode, fallback: int)

fun ti_callback_id(abi: int) -> int {
    if abi == 0 {
        return 0
    }
    identity := tr_text(kc_ti_callback(abi))
    known := ti_callbacks.get(identity) or 0
    if known != 0 {
        return known
    }
    id := ti_callbacks.len + 1
    ti_callbacks[identity] = id
    return id
}

fun ti_grouped_name(type_id: int) -> string {
    if tc_kind(type_id) == TcTypeKind.Procedure {
        return "({tc_name(type_id)})"
    }
    return tc_name(type_id)
}

fun ti_signature_name(parameters, count, result: int, native: bool) -> string {
    out: string = native ? "C fun(" : "fun("
    for i in 0..count {
        param := kc_ti_parameter(parameters, i)
        mode := ParameterMode(kc_tr_parameter(param, 0))
        t := kc_tr_parameter(param, 1)
        if i > 0 {
            out.push(", ")
        }
        if mode == ParameterMode.Mutate {
            out.push("*")
        } else if mode == ParameterMode.Read {
            out.push("&")
        }
        if t == builtins.text_view {
            out.push("string")
        } else {
            out.push(ti_grouped_name(t))
        }
    }
    out.push(")")
    if result != builtins.void_id {
        out.push(" -> ")
        if tc_kind(result) == TcTypeKind.Tuple {
            for i in 0..kc_tc_type(result, 23) {
                if i > 0 {
                    out.push(", ")
                }
                out.push(ti_grouped_name(kc_tc_field(result, i, 0)))
            }
        } else {
            out.push(tc_name(result))
        }
    }
    return out
}

export fun kc_ti_proc(parameters, result: int, native: bool, abi: int) -> int {
    count := kc_ti_parameter(parameters, -1)
    preserve := tc_address_result(result)
    prefix := 0
    for i in 0..count {
        p := kc_ti_parameter(parameters, i)
        mode := preserve ? kc_tr_parameter(p, 0) : tc_signature_mode(p)
        part := TiParameter{prefix, mode, kc_tr_parameter(p, 1)}
        prefix = ti_parameters.get(part) or 0
        if prefix == 0 {
            prefix = ti_parameters.len + 1
            ti_parameters[part] = prefix
        }
    }
    key := TiSignature{prefix, result, ti_callback_id(abi), native}
    old := ti_signatures.get(key) or 0
    if old != 0 {
        return old
    }

    origins := 0
    for i in 0..count {
        if i >= 64 {
            break
        }
        p := kc_ti_parameter(parameters, i)
        if kc_tr_parameter(p, 0) != int(ParameterMode.Own) || kc_contains_view(kc_tr_parameter(p, 1)) {
            origins |= 1 << i
        }
    }
    name := ti_signature_name(parameters, count, result, native)
    code := "Proc_{ti_signatures.len + 1}"
    t := ti_create(TcTypeKind.Procedure, &name, &code)
    kc_ti_add_signature(t, result, abi, origins, native, kc_contains_view(result))
    for i in 0..count {
        p := kc_ti_parameter(parameters, i)
        mode := preserve ? kc_tr_parameter(p, 0) : tc_signature_mode(p)
        fallback := kc_tr_parameter(p, 2) == 0 ? tc_native_text("p{i + 1}") : 0
        kc_ti_add_parameter(t, p, mode, fallback)
    }
    ti_signatures[key] = t
    return t
}
