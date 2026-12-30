// Declarations are indexed in package order, including the synthesized list
// package. The bridge projects a header and publishes checked records. Name
// conflicts, visibility, overloads, aliases and layout rules are decided here.
struct GlobalDeclaration {
    node, owner, name, position: int
    visible, local: bool
}

@safe extern fun kc_gd_header(node, owner: int, name, position: ptr[int], visible, local: ptr[bool])

@safe extern fun kc_gd_private(source_index, name, symbol: int)

@safe extern fun kc_gd_meta(node, field, index: int) -> int

@safe extern fun kc_gd_attach(node, symbol, type_id, base, private_file: int)

@safe extern fun kc_gd_inherit(base, name: int) -> int

fun gd_file(d: GlobalDeclaration) -> int = d.local ? kc_vs_read(4, d.position, 0) : -1

fun gd_type(d: GlobalDeclaration, symbol: int, kind: TcTypeKind, base: int = 0, inherit: bool = false) -> int {
    name := d.name
    if kc_sp_package(d.owner, 2) == 0 {
        name = tc_native_text("{tc_text(10, d.owner)}.{tr_text(d.name)}")
    }
    file := gd_file(d)
    t := 0
    if inherit {
        t = kc_gd_inherit(base, name)
    } else {
        code := base == 0 ? ci_decl(d.owner, d.name, file) : kc_bnd_type_c(base)
        if base == 0 {
            ci_reserve(code)
        }
        t = kc_ti_primitive(int(kind), name, code, kc_tc_type(base, 14), 0, kc_tc_type(base, 7) != 0, false, base != 0)
    }
    kc_gd_attach(d.node, symbol, t, base, file + 1)
    return t
}

fun gd_global(d: GlobalDeclaration, symbol: int, constant, binding: bool) {
    bound := binding && !constant
    mutable := !constant && !(bound && kc_call_package(d.owner, 6, tc_native_text("#const:{tr_text(d.name)}")) != 0)
    code := bound ? kc_call_package(d.owner, 4, d.name) : 0
    if code == 0 {
        code = ci_decl(d.owner, d.name, gd_file(d))
    }
    if constant {
        code = tc_native_text("k_c_{tr_text(code)}")
    }
    ci_reserve(code)
    kc_gd_global(d.node, symbol, code, mutable)
}

@safe extern fun kc_gd_struct(type_id, alignment, bound: int, packed, generic, opaque: bool)

@safe extern fun kc_gd_enum(node, type_id, base, width: int, signed: bool)

@safe extern fun kc_gd_global(node, symbol, code: int, mutable: bool)

@safe extern fun kc_gd_publish(kind, handle: int)

fun gd_header(node, owner: int) -> GlobalDeclaration {
    d := GlobalDeclaration{node: node, owner: owner}
    unsafe {
        kc_gd_header(node, owner, addr(d.name), addr(d.position), addr(d.visible), addr(d.local))
    }
    return d
}

fun gd_symbol(d: GlobalDeclaration, kind: TcSymbolKind) -> int {
    symbol := ast_symbol(kind, d.name, d.position)
    kc_sp_symbol_set(symbol, 1, d.owner)
    kc_sp_symbol_set(symbol, 2, d.local ? 1 : 0)
    kc_sp_symbol_set(symbol, 4, d.visible ? 1 : 0)
    return symbol
}

fun gd_key(name, source_index: int, local: bool) -> int {
    if local {
        return tc_native_text("#file{source_index}:{tc_text(11, name)}")
    }
    return name
}

fun gd_visibility_error(position, name: int) {
    sp_error(position, (kc_english() ? "{tc_text(11, name)}: declarations in the same file must have the same visibility" : "{tc_text(11, name)}: объявления в одном файле не могут иметь разную видимость"))
}

fun gd_insert(symbol, name: int) -> bool {
    scope := tc_context(20)
    source_index := kc_tc_symbol(symbol, 21)
    local := kc_tc_symbol(symbol, 22) != 0
    key := gd_key(name, source_index, local)
    old := kc_sp_scope_get(scope, key)
    if old != 0 {
        sp_error(kc_ob_read(3, symbol, 5), (kc_english() ? "{tc_text(11, name)} was already declared on line {kc_ob_read(3, old, 0)}" : "имя {tc_text(11, name)} уже объявлено (строка {kc_ob_read(3, old, 0)})"))
        return false
    }
    if source_index >= 0 && source_index < tc_context(21) {
        other := local ? kc_sp_scope_get(scope, name) : kc_tc_name(6, name, 0, source_index)
        if other != 0 {
            same := kc_tc_symbol(other, 21) == source_index
            for index in 0..kc_tc_symbol(other, 7) {
                procedure := kc_sp_item(6, other, index)
                if kc_vs_read(4, kc_sp_position(2, procedure), 0) == source_index {
                    same = true
                    break
                }
            }
            if same {
                gd_visibility_error(kc_ob_read(3, symbol, 5), name)
                return false
            }
        }
        if local {
            kc_gd_private(source_index, name, symbol)
        }
    }
    kc_sp_scope_put(scope, key, symbol)
    return true
}

fun gd_function(d: GlobalDeclaration) {
    procedure := kc_sp_decl(d.node, 5)
    if kc_tc_proc(procedure, 7) != 0 {
        kc_gd_publish(int(DeclKind.Function), procedure)
        return
    }
    source_index := kc_vs_read(4, d.position, 0)
    key := gd_key(d.name, source_index, d.local)
    symbol := kc_sp_scope_get(tc_context(20), key)
    if symbol == 0 {
        symbol = gd_symbol(d, TcSymbolKind.Procedure)
        _ = gd_insert(symbol, d.name)
    }
    if TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Procedure {
        sp_error(d.position, (kc_english() ? "name {tc_text(11, d.name)} is already in use on line {kc_ob_read(3, symbol, 0)}" : "имя {tc_text(11, d.name)} уже занято (строка {kc_ob_read(3, symbol, 0)})"))
        return
    }
    if d.local && (kc_tc_proc(procedure, 5) != 0 || kc_ts_proc(procedure, 5, 0) != 0) {
        sp_error(d.position, (kc_english() ? "file cannot be combined with extern or export because C uses a shared linkage name" : "file несовместим с extern/export: у C общее имя связывания"))
    }
    if !d.local && kc_tc_name(6, d.name, 0, source_index) != 0 {
        gd_visibility_error(d.position, d.name)
    }
    kc_sp_append(2, symbol, procedure)
    if kc_tc_proc(procedure, 0) == 0 {
        native := kc_tc_proc(procedure, 5) != 0 || kc_ts_proc(procedure, 5, 0) != 0
        ci_reserve(ci_procedure(procedure, d.owner, tr_text(d.name), native, kc_tc_binding_package(d.owner)))
        kc_gd_publish(int(DeclKind.Function), procedure)
    }
}

fun gd_structure(d: GlobalDeclaration, symbol, type_id: int, binding: bool) {
    packed := false
    alignment := 0
    for index in 0..kc_gd_meta(d.node, 0, 0) {
        attribute := tc_text(11, kc_gd_meta(d.node, 1, index))
        if attribute == "packed" {
            packed = true
        } else if attribute == "view" {
            sp_error(d.position, (kc_english() ? "-> &T describes a borrowed return value. A struct owns its fields. Store only the iterator position (at: int) and pass the string separately: fun next(it: *{tc_text(11, d.name)}, s: &string) -> string?, for x in next(*it, &text)" : "-> &T задаёт заимствованный результат функции, а структура хранит своё. Итератору — только где он сейчас (at: int), а строку — параметром: fun next(it: *{tc_text(11, d.name)}, s: &string) -> string?, for x in next(*it, &text)"))
        } else if tc_instance_starts(&attribute, "align:") {
            size := tc_int_text(attribute[6..])
            if size > 0 && size <= 4096 && (size & (size - 1)) == 0 {
                alignment = size
            } else {
                sp_error(d.position, (kc_english() ? "@align(N) expects a power of two up to 4096, got {attribute[6..]}" : "@align(N): N — степень двойки до 4096 (1, 2, 4 ... 16 ...), а здесь {attribute[6..]}"))
            }
        } else {
            sp_error(d.position, (kc_english() ? "expected @packed or @align(N) on a struct, found @{attribute}" : "у структуры атрибуты — @packed и @align(N), а здесь @{attribute}"))
        }
    }
    generic := kc_gd_meta(d.node, 2, 0) > 0
    bound := binding ? kc_call_package(d.owner, 4, d.name) : 0
    opaque := bound != 0 && kc_call_package(d.owner, 5, d.name) != 0
    kc_gd_struct(type_id, alignment, bound, packed, generic, opaque)
    if gd_insert(symbol, d.name) && !generic {
        kc_gd_publish(int(DeclKind.Structure), type_id)
    }
}

fun gd_alias(d: GlobalDeclaration, symbol: int, binding: bool) {
    alias := kc_gd_meta(d.node, 3, 0) != 0
    if alias && !binding {
        // Forward references are resolved after the package scope is complete.
        kc_tc_symbol_set(symbol, 1, builtins.int_id)
        kc_sp_symbol_set(symbol, 5, d.node)
    } else {
        base := kc_typecheck_resolve_type(kc_gd_meta(d.node, 4, 0))
        if alias {
            kc_tc_symbol_set(symbol, 1, base)
            kc_sp_symbol_set(symbol, 4, 1)
        } else {
            inherit := tc_algebra(base) || tc_kind(base) == TcTypeKind.Handle || tc_kind(base) == TcTypeKind.Pointer
            if !inherit && !tc_numeric(base) && base != builtins.bool_id {
                sp_error(d.position, (kc_english() ? "distinct supports numbers, bool, vectors, matrices, handle[T] and pointers. Example: distinct {tc_text(11, d.name)}: f64. Got {tc_name(base)}" : "distinct — для чисел, bool, векторов и матриц, handle[T], *T: distinct {tc_text(11, d.name)}: f64, а здесь {tc_name(base)}"))
                base = builtins.int_id
            }
            _ = gd_type(d, symbol, tc_kind(base), base, inherit)
        }
    }
    _ = gd_insert(symbol, d.name)
}

fun gd_fits(value, width: int, signed, negative: bool) -> bool {
    if !signed {
        return !negative && (width >= 64 || (value as u64) < (u64(1) << width))
    }
    if !negative && value < 0 {
        return false
    }
    if width >= 64 {
        return true
    }
    high := 1 << (width - 1)
    return value >= -high && value < high
}

fun gd_enumeration(d: GlobalDeclaration, symbol, type_id: int) {
    count := kc_gd_meta(d.node, 5, 0)
    name := tc_text(11, d.name)
    if count == 0 {
        sp_error(d.position, (kc_english() ? "enum {name} has no variants" : "в enum {name} нет значений"))
    }
    width, signed := 32, true
    base := 0
    raw := kc_gd_meta(d.node, 6, 0)
    if tc_text(11, raw).len != 0 {
        storage := kc_ti_lookup(raw)
        if !tc_integer(storage) || storage == builtins.rune_id {
            sp_error(d.position, (kc_english() ? "the underlying enum type must be an integer, as in enum {name} u32 {{ ... }}. Got {tc_text(11, raw)}" : "у enum тип — целое: {name} enum u32 {{ ... }}, а здесь {tc_text(11, raw)}"))
        } else {
            base = storage
            width = kc_tc_type(base, 14)
            signed = kc_tc_type(base, 7) != 0
        }
    }
    // Keep diagnostics in declaration order. Valid enums take a single pass.
    names: map[string, int]
    values: map[int, int]
    for index in 0..count {
        variant := tc_text(11, kc_gd_meta(d.node, 7, index))
        value := kc_gd_meta(d.node, 8, index)
        negative := kc_gd_meta(d.node, 9, index) != 0
        duplicates := names.get(variant) or 0
        for previous in 0..duplicates {
            sp_error(d.position, (kc_english() ? "duplicate variant {variant} in {name}" : "в {name} дважды {variant}"))
        }
        if first := values.get(value) {
            for previous in first..index {
                if kc_gd_meta(d.node, 8, previous) == value {
                    other := tc_text(11, kc_gd_meta(d.node, 7, previous))
                    sp_error(d.position, (kc_english() ? "in {name}, variants {other} and {variant} share value {value}" : "в {name} у {other} и {variant} одно число {value}"))
                }
            }
        } else {
            values[value] = index
        }
        if !gd_fits(value, width, signed, negative) {
            label := base != 0 ? tc_name(base) : "i32"
            sign := negative ? "-" : ""
            magnitude := negative ? u64(0) -% (value as u64) : value as u64
            sp_error(d.position, (kc_english() ? "{variant} = {sign}{magnitude} does not fit in {label}" : "{variant} = {sign}{magnitude} не помещается в {label}"))
        }
        names[variant] = duplicates + 1
    }
    kc_gd_enum(d.node, type_id, base, width, signed)
    if gd_insert(symbol, d.name) {
        kc_gd_publish(int(DeclKind.Enum), type_id)
    }
}

fun gd_declare(node, owner: int) {
    kind := DeclKind(kc_sp_decl(node, 0))
    if kind == DeclKind.Import {
        return
    }
    d := gd_header(node, owner)
    if kind == DeclKind.Function {
        gd_function(d)
        return
    }
    binding := kc_sp_package(owner, 1) != 0
    if kind == DeclKind.Value {
        constant := kc_gd_meta(node, 10, 0) != 0
        symbol := gd_symbol(d, constant ? TcSymbolKind.Constant : TcSymbolKind.Global)
        gd_global(d, symbol, constant, binding)
        if gd_insert(symbol, d.name) {
            kc_gd_publish(int(kind), node)
        }
        return
    }
    symbol := gd_symbol(d, TcSymbolKind.Type)
    part switch kind {
    case DeclKind.Structure:
        gd_structure(d, symbol, gd_type(d, symbol, TcTypeKind.Struct), binding)
    case DeclKind.Enum:
        gd_enumeration(d, symbol, gd_type(d, symbol, TcTypeKind.Enum))
    case DeclKind.Union:
        type_id := gd_type(d, symbol, TcTypeKind.Union)
        if gd_insert(symbol, d.name) {
            kc_gd_publish(int(kind), type_id)
        }
    case DeclKind.Alias:
        gd_alias(d, symbol, binding)
    }
}

