// Structural identity is independent of the C spelling. Looking up an
// existing type needs no name allocation, pointer formatting or string key.
enum TiShape {
    Normal,
    Slice,
    Soa,
    Blocked,
    Simd,
    Indexed
}

struct TiKey {
    kind, elem, argument, shape: int
}

struct TiEntry {
    name, code: string
    key, index, length, block: int
    owning, borrowed, soa, simd: bool
}

ti_types: map[TiKey, int]

@safe extern fun kc_ti_new(kind, name, code, elem, key, index, length, block: int, owning, borrowed, soa, simd, publish: bool) -> int

@safe extern fun kc_ti_field(type_id, name, field_type: int, visible: bool)

@safe extern fun kc_ti_signature(procedure, visible: int) -> int

fun ti_record(name, code: &string, owning: bool = false) -> int {
    return kc_ti_new(int(TcTypeKind.Struct), tc_native_text(name), tc_native_text(code), 0, 0, 0, 0, 0, owning, false, false, false, true)
}

fun ti_member(t: int, name: &string, field_type: int) {
    kc_ti_field(t, tc_native_text(name), field_type, true)
}

// The reflection intrinsics produce descriptors with immutable static text.
fun ti_reflect_field() -> int {
    if builtins.reflect_field == 0 {
        t := ti_record("reflect.Field", "k_ReflectField")
        ti_member(t, "name", builtins.text_view)
        ti_member(t, "type_name", builtins.text_view)
        ti_member(t, "offset", builtins.int_id)
        ti_member(t, "size", builtins.int_id)
        ti_member(t, "align", builtins.int_id)
        builtins.reflect_field = t
    }
    return builtins.reflect_field
}

fun ti_shader_program() -> int {
    if builtins.shader_program == 0 {
        t := ti_record("embed.Program", "k_ShaderProgram")
        ti_member(t, "vertex", builtins.text_view)
        ti_member(t, "fragment", builtins.text_view)
        ti_member(t, "compute", builtins.text_view)
        builtins.shader_program = t
    }
    return builtins.shader_program
}

fun ti_json_raw() -> int {
    if builtins.json_raw == 0 {
        t := ti_record("json.Raw", "k_JsonRaw", true)
        ti_member(t, "text", builtins.string_id)
        builtins.json_raw = t
    }
    return builtins.json_raw
}

fun ti_is_field(t: int) -> bool = t != 0 && t == builtins.reflect_field

fun ti_is_raw(t: int) -> bool = t != 0 && t == builtins.json_raw

fun ti_existing_option(t: int) -> int = ti_types.get(TiKey{kind: int(TcTypeKind.Option), elem: t}) or 0

fun ti_unview(t: int) -> int {
    if tc_kind(t) == TcTypeKind.View {
        return kc_tc_type(t, 1)
    }
    if tc_kind(t) == TcTypeKind.List && kc_tc_type(t, 17) != 0 {
        return ti_type(TcTypeKind.List, kc_tc_type(t, 1))
    }
    return t
}

fun ti_mask(t: int) -> int {
    lanes := kc_tc_type(t, 8)
    element := lanes == 2 ? builtins.u64_id : builtins.u32_id
    return ti_type(TcTypeKind.Array, element, lanes, TiShape.Simd)
}

fun ti_map(key, elem: int) -> int = ti_type(TcTypeKind.Map, elem, key)

fun ti_dimension(index, count: int) -> string {
    if index != 0 {
        return "[{tc_name(index)}]"
    }
    return "[{count}]"
}

fun ti_array(elem, argument: int, shape: TiShape) -> TiEntry {
    if shape == TiShape.Simd {
        name := tc_name(elem)
        return TiEntry{name: "simd {name}[{argument}]", code: "k_simd_{name}x{argument}", length: argument, simd: true}
    }
    a: TiEntry
    if shape == TiShape.Indexed {
        a.index = argument
        a.length = kc_tc_type(argument, 11)
        a.code = "Array_{ti_part(elem)}_E_{ti_part(argument)}"
    } else {
        a.length = argument
        a.code = "Array_{ti_part(elem)}_{argument}"
    }
    // Dimensions follow indexing order, including mixed enum and integer axes.
    dims := ti_dimension(a.index, a.length)
    base := elem
    for tc_kind(base) == TcTypeKind.Array {
        dims.push(ti_dimension(kc_tc_type(base, 9), kc_tc_type(base, 8)))
        base = kc_tc_type(base, 1)
    }
    name := tc_name(base)
    if name.len > 0 && name[0] == '*' {
        name = "({name})"
    }
    a.name = "{name}{dims}"
    a.owning = kc_tc_type(elem, 12) != 0
    return a
}

fun ti_list(elem, block: int, shape: TiShape) -> TiEntry {
    name := tc_name(elem)
    switch shape {
    case TiShape.Slice:
        plain := ti_type(TcTypeKind.List, elem)
        return TiEntry{name: "&list[{name}]", code: cp_type(plain), borrowed: true}
    case TiShape.Soa:
        return TiEntry{name: "soa list[{name}]", code: "Soa_{ti_part(elem)}", soa: true, owning: true}
    case TiShape.Blocked:
        return TiEntry{name: "aosoa[{block}] list[{name}]", code: "Aosoa_{block}_{ti_part(elem)}", soa: true, block: block, owning: true}
    default:
        return TiEntry{name: "list[{name}]", code: "List_{ti_part(elem)}", owning: true}
    }
}

fun ti_describe(kind: TcTypeKind, elem, arg: int, shape: TiShape) -> TiEntry {
    if kind == TcTypeKind.Array {
        return ti_array(elem, arg, shape)
    }
    if kind == TcTypeKind.List {
        return ti_list(elem, arg, shape)
    }
    name := tc_name(elem)
    switch kind {
    case TcTypeKind.Option:
        if tc_kind(elem) == TcTypeKind.Procedure {
            name = "({name})"
        }
        return TiEntry{name: "{name}?", code: "Opt_{ti_part(elem)}", owning: kc_tc_type(elem, 12) != 0}
    case TcTypeKind.Result:
        if tc_kind(elem) == TcTypeKind.Tuple || tc_kind(elem) == TcTypeKind.Result {
            name = "({name})"
        }
        return TiEntry{name: "{name} or {tc_name(arg)}", code: "Result_{ti_part(elem)}__{ti_part(arg)}",
            key: arg, owning: kc_tc_type(elem, 12) != 0 || kc_tc_type(arg, 12) != 0}
    case TcTypeKind.Pointer:
        // The brackets of ptr[T] already delimit an optional, result or function type.
        return TiEntry{name: "ptr[{name}]", code: "{cp_type(elem)} *"}
    case TcTypeKind.View:
        return TiEntry{name: "&{name}", code: "View_{ti_part(elem)}", borrowed: true}
    case TcTypeKind.Map:
        return TiEntry{name: "map[{tc_name(arg)}, {name}]", code: "Map_{ti_part(arg)}__{ti_part(elem)}", key: arg, owning: true}
    case TcTypeKind.Handle:
        return TiEntry{name: "handle[{name}]", code: "k_Handle"}
    case TcTypeKind.Set:
        return TiEntry{name: "set[{name}]", code: "u64"}
    case TcTypeKind.Pool:
        return TiEntry{name: "pool[{name}]", code: "Pool_{ti_part(elem)}", owning: true}
    case TcTypeKind.Box:
        return TiEntry{name: "box[{name}]", code: "Box_{ti_part(elem)}", owning: true}
    case TcTypeKind.Mutex:
        return TiEntry{name: "mutex[{name}]", code: "Mutex_{ti_part(elem)}", owning: true}
    case TcTypeKind.Atomic:
        return TiEntry{name: "atomic[{name}]", code: "Atomic_{ti_part(elem)}", owning: true}
    case TcTypeKind.Shared:
        return TiEntry{name: "shared[{name}]", code: "Shared_{ti_part(elem)}", owning: true}
    case TcTypeKind.Future:
        return TiEntry{name: "task[{name}]", code: "Task_{ti_part(elem)}", owning: true}
    case TcTypeKind.Thread:
        return TiEntry{name: "thread[{name}]", code: "Thread_{ti_part(elem)}", owning: true}
    case TcTypeKind.Channel:
        return TiEntry{name: "chan[{name}]", code: "Chan_{ti_part(elem)}", owning: true}
    default:
        assert(false)
        return TiEntry{}
    }
}

fun ti_type(kind: TcTypeKind, elem: int, argument: int = 0, shape: TiShape = TiShape.Normal) -> int {
    key := TiKey{int(kind), elem, argument, int(shape)}
    old := ti_types.get(key) or 0
    if old != 0 {
        return old
    }
    entry := ti_describe(kind, elem, argument, shape)
    publish := kind != TcTypeKind.Pointer && kind != TcTypeKind.Set && kind != TcTypeKind.Handle && shape != TiShape.Slice
    t := kc_ti_new(int(kind), tc_native_text(entry.name), tc_native_text(entry.code), elem, entry.key, entry.index,
        entry.length, entry.block, entry.owning, entry.borrowed, entry.soa, entry.simd, publish)
    ti_types[key] = t
    // pop, recv, get and take expose an option, even for an empty container.
    if (kind == TcTypeKind.List && publish) || kind == TcTypeKind.Channel || kind == TcTypeKind.Map || kind == TcTypeKind.Pool {
        _ = ti_type(TcTypeKind.Option, elem)
    }
    if kind == TcTypeKind.Pool {
        _ = ti_type(TcTypeKind.Handle, elem)
    }
    return t
}

// Intern each prefix by the actual component types. Joining C names with
// underscores alone would alias (A_B, C) with (A, B_C).
struct TiPair {
    prefix, element: int
}

ti_prefixes: map[TiPair, int]
ti_tuples: map[int, int]
ti_tuple_names: map[string, bool]

fun ti_tuple(types: &list[int]) -> int {
    prefix := 0
    for t in &types {
        pair := TiPair{prefix, t}
        prefix = ti_prefixes.get(pair) or 0
        if prefix == 0 {
            prefix = ti_prefixes.len + 1
            ti_prefixes[pair] = prefix
        }
    }
    old := ti_tuples.get(prefix) or 0
    if old != 0 {
        return old
    }
    name: string
    code: string = "Tuple"
    owning := false
    for t in &types {
        if name.len != 0 {
            name.push(", ")
        }
        name.push(tc_name(t))
        code.push("_{ti_part(t)}")
        owning = owning || kc_tc_type(t, 12) != 0
    }
    for ti_tuple_names.has(code) {
        code.push("_")
    }
    ti_tuple_names[code] = true
    tuple := kc_ti_new(int(TcTypeKind.Tuple), tc_native_text(&name), tc_native_text(&code), 0, 0, 0, 0, 0, owning, false, false, false, true)
    for i in 0..types.len {
        kc_ti_field(tuple, tc_native_text("_{i}"), types[i], false)
    }
    ti_tuples[prefix] = tuple
    return tuple
}
