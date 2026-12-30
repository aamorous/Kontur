// Zero is only a valid enum default if a variant actually has that value.
// Empty containers don't construct elements. A zeroed resource is live.
fun kc_cp_nonzero(type_id: int) -> bool {
    if type_id == 0 || kc_tc_type(type_id, 30) != 0 {
        return false
    }
    if kc_tc_type(type_id, 26) != 0 {
        return true
    }
    part switch tc_kind(type_id) {
    case TcTypeKind.Enum:
        count := kc_tc_type(type_id, 34)
        for index in 0..count {
            if kc_tc_item(7, type_id, index) == 0 {
                return false
            }
        }
        return count > 0
    case TcTypeKind.Array:
        return kc_tc_type(type_id, 8) > 0 && kc_cp_nonzero(kc_tc_type(type_id, 1))
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        for index in 0..kc_tc_type(type_id, 23) {
            if kc_cp_nonzero(kc_tc_field(type_id, index, 0)) {
                return true
            }
        }
    }
    return false
}

fun cp_default_body(type_id: int, constant: bool) -> string {
    body: string
    if tc_kind(type_id) == TcTypeKind.Array {
        count := kc_tc_type(type_id, 8)
        if count == 0 {
            return "{{0}}"
        }
        item := cp_default(kc_tc_type(type_id, 1), constant)
        body.push("{{{{")
        for index in 0..count {
            if index != 0 {
                body.push(", ")
            }
            body.push(item)
        }
        body.push("}}}}")
        return body
    }
    for index in 0..kc_tc_type(type_id, 23) {
        field_type := kc_tc_field(type_id, index, 0)
        if kc_cp_nonzero(field_type) {
            if body.len > 0 {
                body.push(", ")
            }
            body.push(".{cp_name(CpName.Field, type_id, index)} = {cp_default(field_type, constant)}")
        }
    }
    if kc_tc_type(type_id, 26) != 0 {
        if body.len > 0 {
            body.push(", ")
        }
        body.push(".__kontur_live = true")
    }
    if body.len == 0 {
        return "{{0}}"
    }
    return "{{{body}}}"
}

fun cp_default(type_id: int, constant: bool) -> string {
    if !kc_cp_nonzero(type_id) {
        return "(({cp_type(type_id)}){{0}})"
    }
    if tc_kind(type_id) == TcTypeKind.Enum {
        return cp_name(CpName.EnumNumber, type_id, 0)
    }
    if constant {
        return "(({cp_type(type_id)}){cp_default_body(type_id, true)})"
    }
    return "k_default_{cp_type(type_id)}()"
}

fun cp_defaults(output: int) {
    needed: list[int]
    for index in 0..cp_count(CpTable.Types) {
        type_id := cp_item(CpTable.Types, index)
        if kc_cp_nonzero(type_id) {
            needed.push(type_id)
            name := cp_type(type_id)
            cp_put(output, "static inline K_UNUSED {name} k_default_{name}(void);\n")
        }
    }
    for type_id in &needed {
        name := cp_type(type_id)
        cp_put(output, "static inline K_UNUSED {name} k_default_{name}(void) {{ {name} r = {{0}};\n")
        if tc_kind(type_id) == TcTypeKind.Array {
            count := kc_tc_type(type_id, 8)
            item := cp_default(kc_tc_type(type_id, 1), false)
            cp_put(output, "for (k_int i = 0; i < {count}; i++) r.a[i] = {item};\n")
        } else {
            for index in 0..kc_tc_type(type_id, 23) {
                member := kc_tc_field(type_id, index, 0)
                if kc_cp_nonzero(member) {
                    cp_put(output, "r.{cp_name(CpName.Field, type_id, index)} = {cp_default(member, false)};\n")
                }
            }
        }
        if kc_tc_type(type_id, 26) != 0 {
            cp_put(output, "r.__kontur_live = true;\n")
        }
        cp_put(output, "return r; }}\n")
    }
}

// The native adapter owns the exact input span until this unit is complete.
// A batch is at most 1024 * (comma + 3 digits) + 32 newlines.
@safe extern fun kc_cp_embed(index: int, length: ptr[int]) -> ptr[u8]

fun cp_embed(output, index: int) {
    length := 0
    data: ptr[u8]
    unsafe {
        data = kc_cp_embed(index, addr(length))
    }
    cp_put(output, "static K_ALIGN(16) const u8 k_embed_{index}[{length + 1}] = {{")
    batch: u8[4128]
    start := 0
    for start < length {
        end := start + 1024
        if end > length {
            end = length
        }
        used := 0
        for at in start..end {
            if at > 0 {
                batch[used] = 44
                used += 1
                if at % 32 == 0 {
                    batch[used] = 10
                    used += 1
                }
            }
            value := 0
            unsafe {
                value = int(data[at])
            }
            if value >= 100 {
                batch[used] = u8(48 + value / 100)
                used += 1
            }
            if value >= 10 {
                batch[used] = u8(48 + value / 10 % 10)
                used += 1
            }
            batch[used] = u8(48 + value % 10)
            used += 1
        }
        unsafe {
            kc_cp_append(output, addr(batch[0]), used)
        }
        start = end
    }
    cp_put(output, length > 0 ? ",0}};\n" : "0}};\n")
}

fun cp_stored_constant(t: int) -> bool {
    kind := tc_kind(t)
    return kind == TcTypeKind.Struct || kind == TcTypeKind.Array || kind == TcTypeKind.Tuple || tc_algebra(t)
}

// A constant in Kontur can still require helper calls in C. Keep this
// distinction local to the backend, including inside aggregate literals.
fun cp_initializer_calls(e: int) -> bool {
    if e == 0 {
        return false
    }
    if tc_half(cg_type(e)) {
        return true
    }
    part switch tc_expr_kind(e) {
    case ExprKind.Ident:
        symbol := cg_symbol(e)
        if symbol != 0 && cg_symbol_kind(symbol) == TcSymbolKind.Constant && cp_stored_constant(cg_type(e)) {
            return cp_initializer_calls(ce_initializer(symbol))
        }
    case ExprKind.Binary:
        left := cg_left(e)
        t := cg_type(left)
        if tc_string(t) || tc_algebra(t) || tc_algebra(cg_type(cg_right(e))) ||
        tc_kind(t) == TcTypeKind.Struct || tc_kind(t) == TcTypeKind.Union ||
        tc_kind(t) == TcTypeKind.Handle || kc_tc_type(ti_unview(t), 32) != 0 {
            return true
        }
        return cp_initializer_calls(left) || cp_initializer_calls(cg_right(e))
    case ExprKind.Unary:
        return tc_algebra(cg_type(e)) || cp_initializer_calls(cg_left(e))
    case ExprKind.Literal:
        for i in 0..kc_tc_expr(e, 12) {
            if cp_initializer_calls(cg_arg(e, i)) {
                return true
            }
        }
    }
    return false
}

fun cp_needs_runtime(symbol, value, type_id: int) -> bool {
    if cg_symbol_kind(symbol) == TcSymbolKind.Constant {
        return cp_stored_constant(type_id) && cp_initializer_calls(ce_initializer(symbol))
    }
    return kc_gv_read(value, 3) != 0 || kc_cp_nonzero(type_id) || cp_initializer_calls(kc_tc_symbol(symbol, 20))
}

fun cp_global(output, value: int) {
    if kc_sp_package(kc_sp_decl(value, 6), 1) != 0 {
        return
    }
    symbol := kc_gv_read(value, 1)
    type_id := kc_tc_symbol(symbol, 1)
    name, storage := cp_name(CpName.Symbol, symbol), cp_type(type_id)
    if cp_needs_runtime(symbol, value, type_id) {
        cp_put(output, "static {storage} {name};\n")
    } else if TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Constant {
        kind := tc_kind(type_id)
        initial := cg_constant(ce_initializer(symbol), type_id)
        if cp_stored_constant(type_id) {
            metadata := ti_is_field(type_id) || (kind == TcTypeKind.Array && ti_is_field(kc_tc_type(type_id, 1)))
            prefix := metadata ? "const " : ""
            cp_put(output, "static {prefix}{storage} {name} = {initial};\n")
        } else {
            cp_put(output, "#define {name} ({initial})\n")
        }
    } else if kc_tc_symbol(symbol, 20) != 0 && kc_tc_type(type_id, 12) == 0 {
        cp_put(output, "static {storage} {name} = {cg_constant(kc_tc_symbol(symbol, 20), type_id)};\n")
    } else {
        cp_put(output, "static {storage} {name};\n")
    }
}

fun cp_type_helpers(output: int, prototypes: bool) {
    for index in 0..cp_count(CpTable.Types) {
        type_id := cp_item(CpTable.Types, index)
        if kc_tc_type(type_id, 12) != 0 || tc_kind(type_id) == TcTypeKind.List {
            if prototypes {
                cp_support_prototypes(output, type_id)
            } else {
                cp_support(output, type_id)
            }
        }
    }
}

fun cp_values(output: int) {
    cp_defaults(output)
    cp_type_helpers(output, true)
    for index in 0..cp_count(CpTable.Embeds) {
        cp_embed(output, index)
    }
    // Dependencies were recorded in postorder even across source files.
    for index in 0..cp_count(CpTable.Globals) {
        cp_global(output, cp_item(CpTable.Globals, index))
    }
    cp_put(output, "static void k_globals_start(void);\n")
}

