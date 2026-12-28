// Only source-level names participate in lookup and suggestions. Borrowed
// strings, raw C strings and the error marker are compiler-only types.
struct TiBuiltins {
    void_id, bool_id, int_id, text_view, string_id, error_id, rune_id, cstr_id, arena_id: int
    u8_id, i32_id, u32_id, i64_id, u64_id, f16_id, f32_id, f64_id: int
    reflect_field, shader_program, json_raw: int
    vec, ivec: int[5]
}

builtins: TiBuiltins
ti_names: map[string, int]
ti_named_types: list[int]

@safe extern fun kc_ti_primitive(kind, name, code, bits, elem: int, signed, owned, resolved: bool) -> int

fun ti_create(kind: TcTypeKind, name, code: &string, resolved: bool = true) -> int {
    return kc_ti_primitive(int(kind), tc_native_text(name), tc_native_text(code), 0, 0, false, false, resolved)
}

@safe extern fun kc_ti_axes(t, elem, rows, columns: int, quat: bool)

@safe extern fun kc_ti_core(v, b, i, text_view, str, f32_id, f64_id, error_id, rune_id, u8_id, f16_id, cstr, arena_id: int)

@safe extern fun kc_ti_vec(width, type_id: int)

fun ti_builtin(kind: TcTypeKind, name, code: &string, bits: int = 0, signed: bool = false,
    owned: bool = false, visible: bool = true, elem: int = 0) -> int {
    id := kc_ti_primitive(int(kind), tc_native_text(name), tc_native_text(code), bits, elem, signed, owned, elem == 0)
    if visible {
        ti_names[name] = id
        ti_named_types.push(id)
    }
    return id
}

fun ti_algebra(name: &string, width, field: int, matrix, quaternion: bool) -> int {
    id := ti_builtin(TcTypeKind.Struct, name, "k_{name}")
    if matrix {
        kc_ti_axes(id, 0, 0, width, false)
    } else if quaternion {
        kc_ti_axes(id, 0, 0, 0, true)
    } else {
        kc_ti_axes(id, field, width, 0, false)
    }
    for i, axis in {
        "x", "y", "z", "w"
    } {
        if i == width {
            break
        }
        kc_ti_field(id, tc_native_text(&axis), field, false)
    }
    return id
}

export fun kc_ti_initialize() {
    ce_initializers.clear()
    builtins.void_id = ti_builtin(TcTypeKind.Void, "void", "void")
    builtins.bool_id = ti_builtin(TcTypeKind.Bool, "bool", "bool")
    builtins.int_id = ti_builtin(TcTypeKind.Int, "int", "k_int", 64, true)
    _ = ti_builtin(TcTypeKind.Int, "i8", "i8", 8, true)
    _ = ti_builtin(TcTypeKind.Int, "i16", "i16", 16, true)
    builtins.i32_id = ti_builtin(TcTypeKind.Int, "i32", "i32", 32, true)
    builtins.i64_id = ti_builtin(TcTypeKind.Int, "i64", "i64", 64, true)
    builtins.u8_id = ti_builtin(TcTypeKind.Int, "u8", "u8", 8)
    _ = ti_builtin(TcTypeKind.Int, "u16", "u16", 16)
    builtins.u32_id = ti_builtin(TcTypeKind.Int, "u32", "u32", 32)
    builtins.u64_id = ti_builtin(TcTypeKind.Int, "u64", "u64", 64)
    builtins.f32_id = ti_builtin(TcTypeKind.Float, "f32", "f32", 32)
    builtins.f64_id = ti_builtin(TcTypeKind.Float, "f64", "f64", 64)
    builtins.rune_id = ti_builtin(TcTypeKind.Int, "rune", "k_rune", 32, true)
    builtins.text_view = ti_builtin(TcTypeKind.Str, "&string", "k_str", 0, false, false, false)
    builtins.string_id = ti_builtin(TcTypeKind.String, "string", "k_String", 0, false, true)
    builtins.error_id = ti_builtin(TcTypeKind.Error, "err", "k_Error", 0, false, true, false)
    for n in 2..5 {
        builtins.vec[n] = ti_algebra("vec{n}", n, builtins.f32_id, false, false)
        builtins.ivec[n] = ti_algebra("ivec{n}", n, builtins.i32_id, false, false)
        kc_ti_vec(n, builtins.vec[n])
    }
    builtins.f16_id = ti_builtin(TcTypeKind.Float, "f16", "k_f16", 16, true)
    for n in 2..5 {
        _ = ti_algebra("mat{n}", n, builtins.vec[n], true, false)
    }
    _ = ti_algebra("quat", 4, builtins.f32_id, false, true)
    builtins.cstr_id = ti_builtin(TcTypeKind.Pointer, "ptr[u8]", "const char *", 0, false, false, false, builtins.u8_id)
    builtins.arena_id = ti_builtin(TcTypeKind.Arena, "arena", "k_Arena", 0, false, true)
    kc_ti_core(builtins.void_id, builtins.bool_id, builtins.int_id, builtins.text_view, builtins.string_id,
        builtins.f32_id, builtins.f64_id, builtins.error_id, builtins.rune_id, builtins.u8_id, builtins.f16_id,
        builtins.cstr_id, builtins.arena_id)
}

fun ti_lookup(name: &string) -> int = ti_names.get(name) or 0

fun ti_vector(width: int, integer: bool) -> int = integer ? builtins.ivec[width] : builtins.vec[width]

export fun kc_ti_lookup(name: int) -> int = ti_lookup(tr_text(name))

