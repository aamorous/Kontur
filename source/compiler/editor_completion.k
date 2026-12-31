struct EdItems {
    output: int
    any: bool
}

fun ed_item(items: *EdItems, name, detail: &string) {
    if items.any {
        cp_put(items.output, ",")
    }
    items.any = true
    cp_put(items.output, "{{\"label\":")
    cp_put(items.output, jv_quote(name, false))
    cp_put(items.output, ",\"detail\":")
    cp_put(items.output, jv_quote(detail, false))
    cp_put(items.output, "}}")
}

fun ed_exported(symbol: int, kind: TcSymbolKind, header: bool) -> bool {
    if header || kc_tc_symbol(symbol, 15) != 0 {
        return true
    }
    if kind == TcSymbolKind.Procedure {
        for i in 0..kc_tc_symbol(symbol, 7) {
            if kc_tc_proc(kc_tc_item(2, symbol, i), 3) != 0 {
                return true
            }
        }
    }
    return false
}

fun ed_package_items(items: *EdItems, owner, file: int, imported: bool) {
    if owner == 0 || kc_sp_package(owner, 4) == 0 {
        return
    }
    header := kc_sp_package(owner, 1) != 0
    for i in 0..kc_sp_count(2, owner) {
        symbol := kc_sp_item(2, owner, i)
        kind := TcSymbolKind(kc_tc_symbol(symbol, 0))
        name := tc_text(4, symbol)
        if imported {
            if kind == TcSymbolKind.Package || kind == TcSymbolKind.Module || (name.len > 0 && name[0] == '_') ||
            !ed_exported(symbol, kind, header) {
                continue
            }
        } else if kc_tc_symbol(symbol, 22) != 0 && kc_tc_symbol(symbol, 21) != file {
            continue
        }
        ed_item(*items, &name, ed_symbol_detail(symbol))
    }
}

fun ed_module(name: &string) -> string {
    switch name {
    case "fmt":
        return "print println"
    case "temp":
        return "cstr reset reserve used"
    case "thread":
        return "cpus"
    case "task":
        return "after stopping"
    case "build":
        return "os arch"
    case "json":
        return "encode pretty decode Raw"
    case "embed":
        return "file shader program Program"
    }
    return ""
}

fun ed_methods(items: *EdItems, type_id: int, kind: TcTypeKind) -> string {
    if tc_algebra(type_id) {
        size := kc_tc_type(type_id, 3)
        if size == 0 {
            size = kc_tc_type(type_id, 4)
        }
        return size == 2 ? "x y" : size == 3 ? "x y z" : "x y z w"
    }
    part switch kind {
    case TcTypeKind.Arena:
        return "used reserved peak growths reserve reserve_virtual trim reset"
    case TcTypeKind.List:
        if kc_tc_type(type_id, 18) == 0 {
            ed_item(*items, "map", (kc_english() ? "map(project) — transform each element into a new list" : "map(project) — преобразовать элементы в новый список"))
            ed_item(*items, "where", (kc_english() ? "where(test) — collect matching elements in a new list" : "where(test) — собрать подходящие элементы в новый список"))
            if kc_tc_type(type_id, 17) == 0 {
                ed_item(*items, "retain", (kc_english() ? "retain(test) — keep matches in place. Can be followed by .each(action)" : "retain(test) — оставить подходящие элементы на месте. Можно продолжить через .each(action)"))
                ed_item(*items, "each", (kc_english() ? "each(action) — modify elements in place" : "each(action) — изменить элементы на месте"))
            }
        }
        return "push insert swap pop get remove swap_remove clear reserve len cap clone take"
    case TcTypeKind.String:
        return "push clear reserve len clone take"
    case TcTypeKind.Str:
        return "len clone"
    case TcTypeKind.Map:
        return "has get remove clear reserve len clone take"
    case TcTypeKind.Channel:
        return "send recv try_recv close"
    case TcTypeKind.Atomic:
        return "load store add swap compare_swap"
    case TcTypeKind.Future:
        return "wait ready"
    case TcTypeKind.Pool:
        return "add has get remove clear len clone take"
    case TcTypeKind.Set:
        return "len"
    case TcTypeKind.Thread:
        return "wait"
    }
    return ""
}

fun ed_method_detail(type_id: int, kind: TcTypeKind, name: &string) -> string {
    if name == "remove" && kind == TcTypeKind.Map {
        return (kc_english() ? "remove(k: {ed_type(kc_typecheck_map_key_argument(type_id))}) -> {ed_type(kc_tc_type(type_id, 1))}? — remove the key and take the value" : "remove(k: {ed_type(kc_typecheck_map_key_argument(type_id))}) -> {ed_type(kc_tc_type(type_id, 1))}? — удалить и забрать значение").clone()
    }
    if name == "remove" && kind == TcTypeKind.Pool {
        element := ed_type(kc_tc_type(type_id, 1))
        return (kc_english() ? "remove(h: handle[{element}]) -> {element}? — remove and take the element" : "remove(h: handle[{element}]) -> {element}? — удалить и забрать элемент").clone()
    }
    if name == "take" && (kind == TcTypeKind.Map || kind == TcTypeKind.Pool || kind == TcTypeKind.List) {
        return (kc_english() ? "take() -> {tc_name(type_id)} — take the whole container and leave it empty" : "take() -> {tc_name(type_id)} — забрать весь контейнер, оставить пустой").clone()
    }
    return "{tc_name(type_id)}.{name}"
}

fun ed_string_items(items: *EdItems, file, type_id: int) {
    if file < 0 || !tc_string(type_id) {
        return
    }
    owner := kc_call_source(file, 0)
    if owner == 0 {
        return
    }
    strings := kc_sp_import(owner, tc_native_text("strings"), file)
    if strings == 0 || kc_sp_package(strings, 0) == 0 || kc_sp_package(strings, 4) == 0 {
        return
    }
    for i in 0..kc_sp_count(2, strings) {
        member := kc_sp_item(2, strings, i)
        if TcSymbolKind(kc_tc_symbol(member, 0)) != TcSymbolKind.Procedure {
            continue
        }
        for j in 0..kc_tc_symbol(member, 7) {
            procedure := kc_tc_item(2, member, j)
            if kc_tc_proc(procedure, 6) == 0 || kc_tc_proc(procedure, 3) == 0 {
                continue
            }
            parameter := kc_tc_parameter(procedure, 0, 0)
            if parameter == type_id || (parameter == builtins.text_view && ParameterMode(kc_tc_parameter(procedure, 0, 1)) == ParameterMode.Read) {
                ed_item(*items, tc_text(4, member), ed_signature(procedure))
            }
        }
    }
}

fun ed_members(items: *EdItems, file, input, symbol: int) {
    if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Package {
        if tc_binary_package(symbol) {
            ed_item(*items, "encode", "fun encode(value: &T) -> string")
            ed_item(*items, "encode_compact", "fun encode_compact(value: &T) -> string")
            ed_item(*items, "decode", "fun decode(bytes: &string, value: *T, max_alloc: int = 536870912) -> void or string")
            ed_item(*items, "decode_compact", "fun decode_compact(bytes: &string, value: *T, max_alloc: int = 536870912) -> void or string")
        }
        ed_package_items(*items, kc_tc_symbol(symbol, 16), file, true)
        return
    }
    if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Module {
        label := tc_text(4, symbol)
        for word in lex_words(ed_module(tr_text(kc_call_module(symbol)))) {
            ed_item(*items, &word, "{label}.{word}")
        }
        return
    }
    if input == 0 {
        return
    }
    type_id := input
    if tc_kind(input) == TcTypeKind.Pointer && kc_tc_type(input, 1) != 0 {
        type_id = kc_tc_type(input, 1)
    }
    kind := tc_kind(type_id)
    if kind == TcTypeKind.Struct || kind == TcTypeKind.Tuple {
        for i in 0..kc_tc_type(type_id, 23) {
            if kind == TcTypeKind.Struct && !tc_algebra(type_id) &&
            !kc_typecheck_seen(kc_tc_type(type_id, 24), kc_tc_field(type_id, i, 1) != 0, kc_call_source(file, 0)) {
                continue
            }
            ed_item(*items, tc_text(15, type_id, i), ed_type(kc_tc_field(type_id, i, 0)))
        }
    }
    for word in lex_words(ed_methods(*items, type_id, kind)) {
        ed_item(*items, &word, ed_method_detail(type_id, kind, &word))
    }
    ed_string_items(*items, file, type_id)
}

fun ed_local(items: *EdItems, symbol: int) {
    if symbol != 0 {
        ed_item(*items, tc_text(4, symbol), ed_type(kc_tc_symbol(symbol, 1)))
    }
}

fun ed_reached(pos, line, column: int) -> bool {
    row := kc_vs_read(4, pos, 1)
    return row > 0 && (row < line || (row == line && kc_vs_read(4, pos, 2) <= column))
}

fun ed_in_block(body, line, column: int) -> bool =
body != 0 && ed_reached(kc_sc_position(1, body), line, column) && !ed_reached(kc_sc_position(3, body), line, column)

fun ed_local_names(items: *EdItems, procedure, line, column: int) {
    for i in 0..kc_tc_proc(procedure, 6) {
        ed_item(*items, ed_parameter_name(procedure, i), ed_type(kc_tc_parameter(procedure, i, 0)))
    }
    pending: list[int]
    pending.push(kc_tc_proc(procedure, 17))
    for pending.len > 0 {
        node := pending.pop() or break
        if node == 0 || !ed_reached(kc_sc_position(1, node), line, column) {
            continue
        }
        kind := StmtKind(kc_sc_statement(node, 0))
        if kind == StmtKind.Block && !ed_in_block(node, line, column) {
            continue
        }
        if kind == StmtKind.Variable {
            for i in 0..kc_bnd_statement(node, 3) {
                ed_local(*items, kc_bnd_item(2, node, i))
            }
        }
        if kind == StmtKind.Range && ed_in_block(kc_sc_statement(node, 2), line, column) {
            ed_local(*items, kc_bnd_statement(node, 31))
            ed_local(*items, kc_bnd_statement(node, 30))
        }
        for i in 0..kc_sc_statement(node, 18) {
            pending.push(kc_sc_item(1, node, i))
        }
        for field in & {3, 4, 2} {
            child := kc_sc_statement(node, field)
            if child != 0 {
                pending.push(child)
            }
        }
    }
}

fun ed_names(output, owner, procedure, file, line, column: int) {
    items := EdItems{output: output}
    cp_put(output, ",\"items\":[")
    ed_item(*items, "asm", (kc_english() ? "asm(a, out b) {{ … }} — native instructions inside unsafe" : "asm(a, out b) {{ … }} — нативные инструкции внутри unsafe"))
    ed_item(*items, "file", (kc_english() ? "visible only within this file" : "видимость только внутри файла"))
    ed_item(*items, "ptr", (kc_english() ? "ptr[T] — raw pointer. Use &T for reading and *T for writing" : "ptr[T] — сырой указатель. Чтение через &T, изменение через *T"))
    for word in lex_words("package import fun struct enum union const return if else for in switch select case default break continue defer errdefer true false none nil try catch unsafe extern export or when pub") {
        ed_item(*items, &word, word == "for" ? (kc_english() ? "for x in &xs reads, in *xs modifies, in xs takes ownership of the list" : "for x in &xs читает, in *xs изменяет, in xs забирает владеющий список") : (kc_english() ? "keyword" : "слово языка"))
    }
    for type_id in &ti_named_types {
        ed_item(*items, tc_name(type_id), (kc_english() ? "a type" : "тип"))
    }
    ed_package_items(*items, owner, file, false)
    if procedure != 0 {
        ed_local_names(*items, procedure, line, column)
    }
    cp_put(output, "]")
}
