@safe extern fun kc_tr_node_set(node, field, value: int)

@safe extern fun kc_tr_node_copy(node: int) -> int

@safe extern fun kc_tr_state(field, value: int, write: bool) -> int

@safe extern fun kc_tr_types_new() -> int

@safe extern fun kc_tr_types_push(vector, type_id: int)

@safe extern fun kc_tr_soa_use(node, type_id: int)

@safe extern fun kc_tr_instantiate_struct(node, base, arguments: int) -> int

@safe extern fun kc_tr_hash_set(type_id: int, value: bool)

@safe extern fun kc_tr_params_new() -> int

@safe extern fun kc_tr_params_push(parameters, node, type_id, mode: int)

@safe extern fun kc_tr_proc_type(parameters, result, node: int, c_abi: bool) -> int

@safe extern fun kc_tr_transfer_use(node, type_id, context: int)

fun tr_state(field: int) -> int = kc_tr_state(field, 0, false)

fun tr_set(field, value: int) {
    _ = kc_tr_state(field, value, true)
}

// Metadata strings are immutable, NUL-terminated compiler-arena storage.
// Clone across the native boundary once instead of one FFI call per byte.
fun tr_text(pointer: int) -> string {
    if pointer == 0 {
        return ""
    }
    unsafe {
        return string(ptr[u8](pointer)).clone()
    }
}

fun tr_name(node: int) -> string = tr_text(kc_tr_node(node, 1, 0))

fun tr_qual(node: int) -> string = tr_text(kc_tr_node(node, 2, 0))

fun tr_arg(node, index: int) -> int = kc_tr_node(node, 5, index)

fun tr_error(node: int, message: &string, suppress_followups: bool = false) {
    sp_error(tr_position(node), message, suppress_followups)
}

fun tr_contains_view(node, type_id: int) -> bool = kc_contains_view(type_id)

fun tr_hashable_inner(type_id: int, seen: &list[int]) -> bool {
    if type_id == 0 || kc_tc_type(type_id, 31) != 0 || kc_tc_type(type_id, 30) != 0 || kc_tc_type(type_id, 27) != 0 || kc_tc_type(type_id, 26) != 0 {
        return false
    }
    kind := tc_kind(type_id)
    if type_id == builtins.string_id || tc_numeric(type_id) || type_id == builtins.bool_id || kind == TcTypeKind.Enum || kind == TcTypeKind.Handle {
        return true
    }
    for previous in &seen {
        if previous == type_id {
            return false
        }
    }
    path := seen.clone()
    path.push(type_id)
    if kind == TcTypeKind.Array || kind == TcTypeKind.Option {
        return tr_hashable_inner(kc_tc_type(type_id, 1), &path)
    }
    if kind == TcTypeKind.Result {
        payload := kc_tc_type(type_id, 1)
        return (payload == builtins.void_id || tr_hashable_inner(payload, &path)) && tr_hashable_inner(kc_tc_type(type_id, 2), &path)
    }
    if kind == TcTypeKind.Struct || kind == TcTypeKind.Tuple {
        for index in 0..kc_tc_type(type_id, 23) {
            if !tr_hashable_inner(kc_tc_field(type_id, index, 0), &path) {
                return false
            }
        }
        return true
    }
    if kind == TcTypeKind.Union {
        for index in 0..kc_tc_type(type_id, 19) {
            if !tr_hashable_inner(kc_tc_item(6, type_id, index), &path) {
                return false
            }
        }
        return true
    }
    return false
}

fun tr_hashable(type_id: int) -> bool {
    seen: list[int]
    return tr_hashable_inner(type_id, &seen)
}

fun tr_hash_require(type_id: int) {
    tc_require_equality(type_id)
    if kc_tr_type(type_id, 4) != 0 || type_id == builtins.string_id || tc_plain_value(type_id) {
        return
    }
    kc_tr_hash_set(type_id, true)
    kind := tc_kind(type_id)
    if kind == TcTypeKind.Array || kind == TcTypeKind.Option {
        tr_hash_require(kc_tc_type(type_id, 1))
    }
    if kind == TcTypeKind.Result {
        if kc_tc_type(type_id, 1) != builtins.void_id {
            tr_hash_require(kc_tc_type(type_id, 1))
        }
        tr_hash_require(kc_tc_type(type_id, 2))
    }
    for index in 0..kc_tc_type(type_id, 23) {
        tr_hash_require(kc_tc_field(type_id, index, 0))
    }
    for index in 0..kc_tc_type(type_id, 19) {
        tr_hash_require(kc_tc_item(6, type_id, index))
    }
}

fun tr_results_type(nodes: &list[int]) -> int {
    if nodes.len == 0 {
        return builtins.void_id
    }
    if nodes.len == 1 {
        return kc_typecheck_resolve_type(nodes[0])
    }
    fields: list[int]
    for node in &nodes {
        fields.push(kc_typecheck_resolve_type(node))
    }
    return ti_tuple(&fields)
}

fun tr_proc_type(node: int) -> int {
    parameters := kc_tr_params_new()
    saved := tr_state(0)
    tr_set(0, saved + 1)
    for index in 0..kc_tr_node(node, 3, 0) {
        argument := tr_arg(node, index)
        mode := kc_tr_node(argument, 12, 0)
        type_id := kc_typecheck_resolve_type(argument)
        if type_id == builtins.string_id && mode == 0 {
            type_id = builtins.text_view
        }
        if type_id == builtins.void_id {
            tr_error(argument, (kc_english() ? "a parameter cannot have type void" : "у параметра не может быть типа void"))
        }
        kc_tr_params_push(parameters, argument, type_id, mode)
    }
    results: list[int]
    for index in 0..kc_tr_node(node, 9, 0) {
        results.push(kc_tr_node(node, 10, index))
    }
    result := tr_results_type(&results)
    tr_set(0, saved)
    owner := tc_context(12)
    return kc_tr_proc_type(parameters, result, node, owner != 0 && kc_tc_binding_package(owner))
}

fun tr_array(node, element, index, count: int) -> int {
    if count <= 0 {
        tr_error(node, (kc_english() ? "array length must be an integer from 1 to 2147483647" : "размер массива — целое число от 1 до 2147483647"))
        return element
    }
    if element == builtins.void_id {
        tr_error(node, (kc_english() ? "an array cannot store void. Specify a value type" : "массив не может хранить void: нужен тип значения"))
        return builtins.int_id
    }
    if tc_kind(element) == TcTypeKind.Struct {
        kc_typecheck_resolve_struct(element)
    }
    if tr_contains_view(node, element) {
        tr_error(node, (kc_english() ? "arrays own their elements, but {tc_name(element)} is borrowed. Store owners or explicit copies" : "массив хранит свои элементы, а {tc_name(element)} — заимствованный вид; сохраните владельцев или явные копии"))
    }
    return index != 0 ? ti_type(TcTypeKind.Array, element, index, TiShape.Indexed) : ti_type(TcTypeKind.Array, element, count)
}

fun kc_typecheck_resolve_type(node: int) -> int {
    if node == 0 {
        return builtins.void_id
    }
    if kc_tr_node(node, 8, 0) != 0 {
        plain := kc_tr_node_copy(node)
        kc_tr_node_set(plain, 0, 0)
        return tc_borrowed_result(kc_typecheck_resolve_type(plain), tr_origin(node))
    }
    if kc_tr_node(node, 6, 0) != 0 {
        return tr_proc_type(node)
    }
    name := tr_name(node)
    count := kc_tr_node(node, 3, 0)
    if name == "or" {
        value := kc_typecheck_resolve_type(tr_arg(node, 0))
        error_type := kc_typecheck_resolve_type(tr_arg(node, 1))
        if error_type == builtins.void_id {
            tr_error(tr_arg(node, 1), (kc_english() ? "expected an error type after or, found void" : "справа от or нужен тип ошибки, а не void"))
        }
        if tc_kind(value) == TcTypeKind.Struct && tr_state(0) == 0 {
            kc_typecheck_resolve_struct(value)
        }
        if tc_kind(error_type) == TcTypeKind.Struct && tr_state(0) == 0 {
            kc_typecheck_resolve_struct(error_type)
        }
        return ti_type(TcTypeKind.Result, value, error_type)
    }
    if name == "," {
        fields: list[int]
        for index in 0..count {
            argument := tr_arg(node, index)
            field_type := kc_typecheck_resolve_type(argument)
            if field_type == builtins.void_id {
                tr_error(argument, (kc_english() ? "void cannot be one of multiple return values" : "void не бывает частью нескольких значений"))
            }
            if tc_kind(field_type) == TcTypeKind.Struct && tr_state(0) == 0 {
                kc_typecheck_resolve_struct(field_type)
            }
            fields.push(field_type)
        }
        return ti_tuple(&fields)
    }
    if name == "[]" {
        dimensions: list[int]
        base := node
        for tr_name(base) == "[]" {
            dimensions.push(tr_arg(base, 1))
            base = tr_arg(base, 0)
        }
        base_node := base
        if kc_tr_node(base, 3, 0) == 1 && kc_tr_node(tr_arg(base, 0), 3, 0) == 0 {
            argument := tr_arg(base, 0)
            constant := tc_array_constant(argument)
            arg_name := tr_name(argument)
            if tc_array_index_type(argument) != 0 || (constant != 0 && TcSymbolKind(kc_tc_symbol(constant, 0)) == TcSymbolKind.Constant) || kc_tr_node(argument, 4, 0) != 0 || (arg_name.len != 0 && arg_name[0] == '#') {
                all: list[int] = {argument}
                for dimension in &dimensions {
                    all.push(dimension)
                }
                dimensions = all
                base_node = kc_tr_node_copy(base)
                kc_tr_node_set(base_node, 1, 0)
            }
        }
        element := kc_typecheck_resolve_type(base_node)
        for reverse in 0..dimensions.len {
            extent := dimensions[dimensions.len - reverse - 1]
            index_type := tc_array_index_type(extent)
            length := index_type != 0 ? kc_tc_type(index_type, 11) : (tc_array_count(extent, true) or return element)
            if index_type != 0 && !tc_enum_array_dense(index_type, tr_origin(extent)) {
                return element
            }
            if length <= 0 {
                tr_error(extent, (kc_english() ? "array length must be an integer from 1 to 2147483647" : "размер массива — целое число от 1 до 2147483647"))
                return element
            }
            element = tr_array(node, element, index_type, length)
            if element == builtins.int_id && length > 0 && tc_kind(element) != TcTypeKind.Array {
                return element
            }
        }
        return element
    }
    if name == "?" {
        inner := kc_typecheck_resolve_type(tr_arg(node, 0))
        if inner == builtins.void_id {
            tr_error(node, (kc_english() ? "void cannot be optional" : "void? не бывает"))
        }
        return ti_type(TcTypeKind.Option, inner)
    }
    if (name.len != 0 && name[0] == '#') || kc_tr_node(node, 4, 0) != 0 {
        tr_error(node, (kc_english() ? "expected a type, found a number" : "ожидался тип, а не число"))
        return builtins.int_id
    }
    qualifier := tr_qual(node)
    owner := tc_context(12)
    if qualifier.len == 0 && name == "cstr" && owner != 0 && kc_tc_binding_package(owner) {
        return builtins.cstr_id
    }
    if kc_tr_node(node, 7, 0) != 0 && name == "string" {
        return builtins.text_view
    }
    if qualifier.len == 0 && name == "str" && count == 0 && tc_type_named(node) == 0 {
        tr_error(node, (kc_english() ? "str was removed. Use string for an owned string or &string for a borrow" : "str больше нет: строка — string (своя; заимствованный вид — &string)"))
        return builtins.string_id
    }
    builtin := qualifier.len == 0 ? ti_lookup(&name) : 0
    module := qualifier.len != 0 ? tc_lookup_name(tc_native_text(&qualifier), kc_tr_node(node, 0, 0), false) : 0
    intrinsic := qualifier.clone()
    if module != 0 {
        intrinsic = TcSymbolKind(kc_tc_symbol(module, 0)) == TcSymbolKind.Module ? tc_text(11, kc_call_module(module)) : ""
    }
    if intrinsic == "reflect" && name == "Field" {
        if module == 0 {
            tr_error(node, (kc_english() ? "reflect.Field requires import \"std:reflect\"" : "reflect.Field требует import \"std:reflect\""))
        }
        builtin = ti_reflect_field()
    }
    if intrinsic == "embed" && name == "Program" {
        if module == 0 {
            tr_error(node, "embed.Program requires import \"std:embed\"")
        }
        if count != 0 {
            tr_error(node, "embed.Program takes no type parameters")
        }
        return ti_shader_program()
    }
    if intrinsic == "json" && name == "Raw" {
        if module == 0 {
            tr_error(node, (kc_english() ? "json.Raw requires import \"std:json\"" : "json.Raw требует import \"std:json\""))
        }
        if count != 0 {
            tr_error(node, (kc_english() ? "json.Raw takes no type arguments" : "json.Raw не принимает параметры типа"))
        }
        return ti_json_raw()
    }
    if qualifier.len == 0 && (name == "err" || name == "error") && tc_type_named(node) == 0 {
        tr_error(node, (kc_english() ? "the built-in type {name} was removed. Use T or E for a result, string for a text error and fail value to return an error" : "встроенный тип {name} удалён: результат — T or E, текстовая ошибка — string, возврат ошибки — fail значение"))
        return builtins.int_id
    }
    base := 0
    if builtin != 0 {
        base = builtin
    }
    else if name == "thread" && qualifier.len == 0 {
        imported := tc_lookup_name(tc_native_text("thread"), kc_tr_node(node, 0, 0), false)
        if imported == 0 || TcSymbolKind(kc_tc_symbol(imported, 0)) != TcSymbolKind.Module {
            tr_error(node, (kc_english() ? "thread requires import \"std:thread\"" : "thread не подключён: import \"std:thread\""))
        }
        if count != 1 {
            tr_error(node, (kc_english() ? "thread[T] takes the result type of wait()" : "thread[T]: один тип — что даёт wait()"))
            return ti_type(TcTypeKind.Thread, builtins.void_id)
        }
        element := kc_typecheck_resolve_type(tr_arg(node, 0))
        kc_tr_transfer_use(node, element, tc_native_text((kc_english() ? "threads require owned values: " : "в thread — своё: ")))
        return ti_type(TcTypeKind.Thread, element)
    } else if name == "map" && qualifier.len == 0 {
        if count != 2 {
            tr_error(node, (kc_english() ? "map[K, V] takes a key type and a value type" : "map[K, V]: тип ключей и тип значений"))
            return ti_map(builtins.int_id, builtins.int_id)
        }
        key := kc_typecheck_resolve_type(tr_arg(node, 0))
        value := kc_typecheck_resolve_type(tr_arg(node, 1))
        if key == builtins.text_view {
            tr_error(tr_arg(node, 0), (kc_english() ? "use owned strings as keys, as in map[string, ...]" : "ключ map — string (своя строка): map[string, ...]"))
            key = builtins.string_id
        }
        else if tc_kind(key) == TcTypeKind.Struct && kc_tc_type(key, 16) == 0 && kc_tr_type(key, 1) == 0 && kc_tc_type(key, 25) != 0 {
            kc_typecheck_resolve_struct(key)
        }
        if !tr_hashable(key) {
            tr_error(tr_arg(node, 0), (kc_english() ? "map keys may be numbers, enums, bool, string, handles, vectors or structs, arrays, optionals and unions of these. Views, containers and resources are unsupported. Got {tc_name(key)}" : "ключ map — число, перечисление, bool, string, handle, вектор или структура, массив, optional, union из таких значений; виды, контейнеры и ресурсы не подходят, а здесь {tc_name(key)}"))
        }
        else {
            tr_hash_require(key)
        }
        if tr_contains_view(node, value) {
            tr_error(tr_arg(node, 1), (kc_english() ? "maps cannot store borrowed strings. Use map[K, string]" : "map не хранит вид на чужую строку: map[K, string]"))
        }
        if value == builtins.void_id {
            tr_error(tr_arg(node, 1), (kc_english() ? "a map cannot store void" : "map[K, void] не бывает"))
        }
        return ti_map(key, value)
    } else if name == "chan" && qualifier.len == 0 {
        // Keep lookup order identical even though channels need no module tag.
        _ = tc_lookup_name(tc_native_text("task"), kc_tr_node(node, 0, 0), false)
        if count != 1 {
            tr_error(node, (kc_english() ? "chan[T] takes the type of messages on the channel" : "chan[T]: один тип — что идёт по каналу"))
            return ti_type(TcTypeKind.Channel, builtins.int_id)
        }
        element := kc_typecheck_resolve_type(tr_arg(node, 0))
        kc_tr_transfer_use(node, element, tc_native_text((kc_english() ? "channels require owned values: " : "по каналу — своё: ")))
        if element == builtins.void_id {
            tr_error(node, (kc_english() ? "a channel cannot carry void" : "chan[void] не бывает"))
        }
        return ti_type(TcTypeKind.Channel, element)
    } else if (name == "mutex" || name == "atomic" || name == "task" || name == "shared") && qualifier.len == 0 && count == 1 {
        element := kc_typecheck_resolve_type(tr_arg(node, 0))
        kc_tr_transfer_use(node, element, tc_native_text((kc_english() ? "{name} requires owned values: " : "в {name} — своё: ")))
        if element == builtins.void_id {
            tr_error(node, (kc_english() ? "{name}[void] is invalid" : "{name}[void] не бывает"))
        }
        if name == "atomic" {
            if !tc_integer(element) && element != builtins.bool_id {
                tr_error(node, (kc_english() ? "atomic supports integers and bool. Got {tc_name(element)}. Consider mutex[{tc_name(element)}]" : "atomic — для целых и bool: atomic[int], а здесь {tc_name(element)} (остальное — mutex[{tc_name(element)}])"))
            }
            return ti_type(TcTypeKind.Atomic, element)
        }
        return ti_type(name == "shared" ? TcTypeKind.Shared : (name == "mutex" ? TcTypeKind.Mutex : TcTypeKind.Future), element)
    } else if name == "ptr" && qualifier.len == 0 {
        if count != 1 {
            tr_error(node, (kc_english() ? "a pointer needs one type argument: ptr[T]" : "указателю нужен один тип: *T"))
            return ti_type(TcTypeKind.Pointer, builtins.void_id)
        }
        saved := tr_state(1)
        tr_set(1, saved + 1)
        target := kc_typecheck_resolve_type(tr_arg(node, 0))
        tr_set(1, saved)
        return ti_type(TcTypeKind.Pointer, target)
    } else if name == "set" && qualifier.len == 0 {
        if count != 1 {
            tr_error(node, (kc_english() ? "set[E] requires an enum type E" : "set[E]: E — перечисление"))
            return ti_type(TcTypeKind.Set, builtins.int_id)
        }
        element := kc_typecheck_resolve_type(tr_arg(node, 0))
        if tc_kind(element) != TcTypeKind.Enum {
            tr_error(node, (kc_english() ? "set[E] requires an enum, got {tc_name(element)}" : "set[E] — из значений перечисления, а здесь {tc_name(element)}"))
        }
        else if kc_tc_type(element, 11) > 64 {
            tr_error(node, (kc_english() ? "sets support up to 64 variants, but {tc_name(element)} has {kc_tc_type(element, 11)}" : "в set — до 64 значений, а у {tc_name(element)} их {kc_tc_type(element, 11)}"))
        }
        else if kc_tc_type(element, 33) != 0 {
            enum_base := kc_tr_type(element, 3)
            underlying := enum_base != 0 ? tc_name(enum_base) : "u32"
            tr_error(node, (kc_english() ? "cannot use set[{tc_name(element)}] because {tc_name(element)} assigns explicit numbers. Sets use sequential bits. Use {underlying} with bit masks and & or |" : "set[{tc_name(element)}] нельзя: у {tc_name(element)} числа заданы (= N), а set — бит на значение по порядку; флаги из чисел — {underlying} со своими битами и & |"))
        }
        return ti_type(TcTypeKind.Set, element)
    } else if (name == "pool" || name == "handle") && qualifier.len == 0 {
        if count != 1 {
            tr_error(node, (kc_english() ? "{name}[T] takes one element type" : "{name}[T]: один тип элементов"))
            return name == "pool" ? ti_type(TcTypeKind.Pool, builtins.int_id) : ti_type(TcTypeKind.Handle, builtins.int_id)
        }
        element := kc_typecheck_resolve_type(tr_arg(node, 0))
        if name == "handle" {
            return ti_type(TcTypeKind.Handle, element)
        }
        if tr_contains_view(node, element) {
            tr_error(node, (kc_english() ? "pool[{tc_name(element)}] cannot store a borrowed string" : "pool[{tc_name(element)}] нельзя: pool не хранит вид на чужую строку"))
        }
        if element == builtins.void_id {
            tr_error(node, (kc_english() ? "a pool cannot store void" : "pool[void] не бывает"))
        }
        return ti_type(TcTypeKind.Pool, element)
    } else if name == "box" && qualifier.len == 0 {
        if count != 1 {
            tr_error(node, (kc_english() ? "box[T] takes one type" : "box[T]: один тип"))
            return ti_type(TcTypeKind.Box, builtins.int_id)
        }
        saved := tr_state(0)
        tr_set(0, saved + 1)
        element := kc_typecheck_resolve_type(tr_arg(node, 0))
        tr_set(0, saved)
        if tr_contains_view(node, element) {
            tr_error(node, (kc_english() ? "box[{tc_name(element)}] cannot store a borrowed string. Use box[string]" : "box[{tc_name(element)}] нельзя: box не хранит вид на чужую строку: box[string]"))
        }
        if element == builtins.void_id {
            tr_error(node, (kc_english() ? "a box cannot store void" : "box[void] не бывает"))
        }
        return ti_type(TcTypeKind.Box, element)
    } else if name == "simd" && qualifier.len == 0 {
        array := count == 1 ? kc_typecheck_resolve_type(tr_arg(node, 0)) : builtins.int_id
        lane := tc_kind(array) == TcTypeKind.Array && kc_tc_type(array, 5) == 0 && kc_tc_type(array, 9) == 0
        element := lane ? kc_tc_type(array, 1) : builtins.int_id
        length := lane ? kc_tc_type(array, 8) : 0
        if !((element == builtins.f32_id && length == 4) || (element == builtins.f64_id && length == 2) ||
            (tc_kind(element) == TcTypeKind.Int && ((kc_tc_type(element, 14) == 32 && length == 4) || (kc_tc_type(element, 7) == 0 && kc_tc_type(element, 14) == 64 && length == 2)))) {
            tr_error(node, (kc_english() ? "simd supports f32[4], i32[4], u32[4], f64[2] and u64[2] masks" : "simd: поддерживаются f32[4], i32[4], u32[4], f64[2], u64[2] (маска)"))
            return ti_type(TcTypeKind.Array, builtins.f32_id, 4, TiShape.Simd)
        }
        return ti_type(TcTypeKind.Array, element, length, TiShape.Simd)
    } else if (name == "soa" || name == "aosoa") && qualifier.len == 0 {
        if count != 1 {
            tr_error(node, (kc_english() ? "soa requires a list of structs, as in soa list[T]" : "soa — у списка: soa list[T] (T — структура)"))
            return ti_type(TcTypeKind.List, builtins.int_id)
        }
        list_node := tr_arg(node, 0)
        if tr_name(list_node) != "list" || tr_qual(list_node).len != 0 || kc_tr_node(list_node, 3, 0) != 1 {
            tr_error(node, (kc_english() ? "soa requires a list of structs, as in soa list[T]" : "soa — у списка: soa list[T] (T — структура)"))
            return kc_typecheck_resolve_type(list_node)
        }
        saved := tr_state(0)
        tr_set(0, saved + 1)
        element := kc_typecheck_resolve_type(tr_arg(list_node, 0))
        tr_set(0, saved)
        block := 0
        if name == "aosoa" {
            extent := kc_tr_node_copy(node)
            kc_tr_node_set(extent, 2, kc_tr_node(node, 11, 0))
            block = tc_array_count(extent, true) or 16
            if block < 1 || block > 1024 || (block & (block - 1)) != 0 {
                tr_error(node, (kc_english() ? "aosoa block size must be a power of two between 1 and 1024" : "aosoa: размер блока — степень двойки от 1 до 1024"))
                block = 16
            }
        }
        type_id := block != 0 ? ti_type(TcTypeKind.List, element, block, TiShape.Blocked) : ti_type(TcTypeKind.List, element, 0, TiShape.Soa)
        kc_tr_soa_use(node, type_id)
        return type_id
    } else if name == "list" && qualifier.len == 0 {
        if count != 1 {
            tr_error(node, (kc_english() ? "list[T] takes one element type" : "list[T]: один тип элементов"))
            return ti_type(TcTypeKind.List, builtins.int_id)
        }
        saved := tr_state(0)
        tr_set(0, saved + 1)
        element := kc_typecheck_resolve_type(tr_arg(node, 0))
        tr_set(0, saved)
        if element == builtins.void_id {
            tr_error(node, (kc_english() ? "a list cannot store void. Specify the element type" : "list[void] не бывает: нужен тип элементов"))
            return ti_type(TcTypeKind.List, builtins.int_id)
        }
        if tr_contains_view(node, element) {
            tr_error(node, (kc_english() ? "list[{tc_name(element)}] cannot store a borrowed string. Use list[string]" : "list[{tc_name(element)}] нельзя: список не хранит вид на чужую строку: list[string]"))
        }
        return kc_tr_node(node, 7, 0) != 0 ? ti_type(TcTypeKind.List, element, 0, TiShape.Slice) : ti_type(TcTypeKind.List, element)
    } else {
        symbol := tc_type_named(node)
        if symbol != 0 {
            base = kc_tc_symbol(symbol, 1)
            if kc_tr_type(base, 0) != 0 && tr_state(1) == 0 {
                tr_error(node, (kc_english() ? "{tc_name(base)} is opaque in C. Use it only through ptr[{tc_name(base)}]" : "{tc_name(base)} — только как *{tc_name(base)}: что внутри, C не показывает"))
            }
            if tc_kind(base) == TcTypeKind.Union && tr_state(0) == 0 {
                kc_typecheck_resolve_union(base)
            }
            if kc_tc_type(base, 31) != 0 {
                if count == 0 {
                    tr_error(node, (kc_english() ? "{tc_name(base)} is generic. Supply a type, as in {tc_name(base)}[Type]" : "{tc_name(base)} — обобщённая: {tc_name(base)}[тип]"))
                    return builtins.int_id
                }
                parameters := kc_tr_type(base, 2)
                if count != parameters {
                    tr_error(node, (kc_english() ? "{tc_name(base)} expects {parameters} arguments in brackets" : "{tc_name(base)}: параметров в [ ] нужно {parameters}"))
                    return builtins.int_id
                }
                arguments := kc_tr_types_new()
                for index in 0..count {
                    kc_tr_types_push(arguments, tr_generic_argument(kc_tr_struct_parameter(base, index), tr_arg(node, index)))
                }
                return kc_tr_instantiate_struct(node, base, arguments)
            }
        } else if qualifier.len != 0 {
            tr_error(node, (kc_english() ? "package {qualifier} has no type {name}" : "в пакете {qualifier} нет типа {name}"), true)
            return builtins.int_id
        }
        else {
            lower: string
            for index in 0..name.len {
                byte := name[index]
                lower.push(byte >= 'A' && byte <= 'Z' ? u8(byte + 32) : byte)
            }
            if ti_lookup(&lower) != 0 || lower == "list" {
                tr_error(node, (kc_english() ? "unknown type {name}. Built-in types are lowercase: {lower}" : "нет такого типа: {name} — встроенные пишутся с маленькой буквы: {lower}"))
            }
            else {
                likely := tc_near_name(&name, true)
                if likely.len != 0 {
                    tr_error(node, (kc_english() ? "unknown type {name}. Did you mean {likely}?" : "нет такого типа: {name} — может, {likely}?"))
                }
                else {
                    tr_error(node, (kc_english() ? "unknown type {name}" : "нет такого типа: {name}"))
                }
            }
            return builtins.int_id
        }
    }
    if count == 0 {
        return base
    }
    if count == 1 {
        extent := tr_arg(node, 0)
        index_type := tc_array_index_type(extent)
        length := index_type != 0 ? kc_tc_type(index_type, 11) : (tc_array_count(extent, true) or return base)
        if index_type != 0 && !tc_enum_array_dense(index_type, tr_origin(extent)) {
            return base
        }
        if length > 0 {
            return tr_array(node, base, index_type, length)
        }
        constant := tc_array_constant(extent)
        extent_name := tr_name(extent)
        if kc_tr_node(extent, 4, 0) != 0 || (extent_name.len != 0 && extent_name[0] == '#') || (constant != 0 && TcSymbolKind(kc_tc_symbol(constant, 0)) == TcSymbolKind.Constant) {
            tr_error(extent, (kc_english() ? "array length must be an integer from 1 to 2147483647" : "размер массива — целое число от 1 до 2147483647"))
            return base
        }
    }
    tr_error(node, (kc_english() ? "{name} takes no arguments in brackets. Write an array as T[N] with N > 0" : "{name} не принимает параметров в [ ]; массив — T[N] с числом N > 0"))
    return base
}

