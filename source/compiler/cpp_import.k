// Read scalar ABI metadata through libclang. Cursor and type handles are
// valid only until the translation unit is closed. Keep only owned text.
@safe extern fun kc_cxx_cursor(cursor, field: int, index: int = 0) -> int

@safe extern fun kc_cxx_type(handle, field: int) -> int

@safe extern fun kc_cxx_shims(binding, source: int)

@safe extern fun kc_bh_put(binding, table, key, value: int)

struct CxxValue {
    kontur, native, spelling: string
    name, problem, cast: string
    pointer, reference: bool
}

struct CxxFunction {
    name, scope, qualified, file: string
    line: int
    result: CxxValue
    params: list[CxxValue]
    problem, shim: string
}

struct CxxHeader {
    binding: int
    include: string
    functions: list[CxxFunction]
}

cxx_headers: list[CxxHeader]
cxx_needed: map[string, bool]
cxx_seen: map[string, bool]

fun cxx_reset() {
    cxx_headers.clear()
    cxx_needed.clear()
    cxx_seen.clear()
}

fun cxx_value(handle: int, parameter: bool, depth: int = 0) -> CxxValue {
    node := kc_cxx_type(handle, 1)
    kind := kc_cxx_type(node, 0)
    value := CxxValue{spelling: tr_text(kc_cxx_type(node, 2))}
    if depth > 8 {
        value.problem = (kc_english() ? "C++ type nested too deeply" : "слишком глубокий тип C++").clone()
        return value
    }
    switch kind {
    case 103, 101:
        // CXType_LValueReference and CXType_Pointer.
        inner := kc_cxx_type(node, 3)
        base := cxx_value(inner, false, depth + 1)
        constant := kc_cxx_type(inner, 4) != 0
        qualifier: string
        if constant {
            qualifier.push("const ")
        }
        if kc_cxx_type(inner, 5) != 0 {
            qualifier.push("volatile ")
        }
        if kind == 103 {
            if base.kontur.len == 0 || base.kontur == "void" || base.pointer {
                value.problem = (kc_english() ? "reference {value.spelling} needs an explicit C wrapper" : "ссылка {value.spelling} требует явной C-обёртки").clone()
                return value
            }
            if !parameter {
                // Scalar references returned by C++ are copied.
                base.spelling = value.spelling.clone()
                return base
            }
            value.kontur = "ptr[{base.kontur}]"
            value.native = "{qualifier}{base.native} *"
            value.reference = true
            value.cast = "*reinterpret_cast<{tr_text(kc_cxx_type(inner, 2))} *>"
            return value
        }
        if base.kontur.len == 0 || base.pointer || base.reference {
            value.problem = (kc_english() ? "pointer {value.spelling} needs an explicit C wrapper" : "указатель {value.spelling} требует явной C-обёртки").clone()
            return value
        }
        element := kc_cxx_type(kc_cxx_type(inner, 1), 0)
        if element == 4 || element == 13 {
            value.kontur = constant && parameter ? "cstr" : "ptr[u8]"
            value.native = "{qualifier}char *"
        } else {
            value.kontur = "ptr[{base.kontur}]"
            value.native = "{qualifier}{base.native} *"
        }
        value.pointer = true
        value.cast = "reinterpret_cast<{value.spelling}>"
        return value
    case 106:
        // Enumerations use Clang's target-dependent underlying integer.
        base := cxx_value(kc_cxx_type(node, 6), false, depth + 1)
        base.spelling = value.spelling.clone()
        base.cast = "static_cast<{value.spelling}>"
        return base
    case 2:
        value.kontur = "void"
        value.native = "void"
    case 3:
        value.kontur = "bool"
        value.native = "bool"
    case 21:
        value.kontur = "f32"
        value.native = "float"
    case 22:
        value.kontur = "f64"
        value.native = "double"
    default:
        if (kind >= 4 && kind <= 11) || (kind >= 13 && kind <= 19 && kind != 15) {
            size := kc_cxx_type(node, 7)
            if size == 1 || size == 2 || size == 4 || size == 8 {
                sign := kind >= 13 ? "i" : "u"
                prefix := kind >= 13 ? "" : "u"
                value.kontur = "{sign}{size * 8}"
                value.native = "{prefix}int{size * 8}_t"
                return value
            }
        }
        value.problem = (kc_english() ? "type {value.spelling} needs an explicit C interface. Automatic bindings support numbers, bool, void, scalar references and pointers" : "тип {value.spelling}: нужен явный C-интерфейс (автопривязка поддерживает числа, bool, void, скалярные ссылки и указатели)").clone()
    }
    return value
}

fun cxx_read_function(cursor: int, kind: int, function: *CxxFunction) {
    if kind == 30 {
        function.problem = (kc_english() ? "C++ template. Declare a regular function for the required types" : "шаблон C++: объявите обычную функцию для нужных типов").clone()
        return
    }
    if tc_instance_starts(function.name, "operator") {
        function.problem = (kc_english() ? "C++ operators need an explicit adapter function" : "оператор C++ требует явной функции-адаптера").clone()
        return
    }
    if kc_cxx_cursor(cursor, 6) != 0 {
        function.problem = (kc_english() ? "variadic C++ functions need an explicit wrapper" : "вариадическая функция C++ требует явной обёртки").clone()
        return
    }
    function.result = cxx_value(kc_cxx_cursor(cursor, 7), false)
    function.problem = function.result.problem.clone()
    count := kc_cxx_cursor(cursor, 8)
    names: map[string, bool]
    for i in 0..count {
        param := kc_cxx_cursor(cursor, 9, i)
        value := cxx_value(kc_cxx_cursor(param, 10), true)
        name := tr_text(kc_cxx_cursor(param, 1))
        if name.len == 0 || header_reserved(&name) {
            name = "a{i}"
        }
        for names.has(&name) {
            name.push(u8('_'))
        }
        names[name] = true
        value.name = name
        if function.problem.len == 0 && (value.kontur.len == 0 || value.kontur == "void") {
            if value.problem.len != 0 {
                function.problem = value.problem.clone()
            } else {
                function.problem = (kc_english() ? "void parameter" : "параметр void").clone()
            }
        }
        function.params.push(value)
    }
}

// libclang's child visitor returns 1 to continue or 2 to recurse.
export fun kc_cxx_visit(cursor: int) -> int {
    system := kc_cxx_cursor(cursor, 11)
    if system != 0 && !cxx_top.has(system) {
        return 1
    }
    kind := kc_cxx_cursor(cursor, 0)
    if kind == 22 {
        name := tr_text(kc_cxx_cursor(cursor, 1))
        return name.len == 0 || name == "std" ? 1 : 2
    }
    if kind == 23 || kind == 1 {
        return 2
    }
    if kind != 8 && kind != 30 {
        return 1
    }
    usr := tr_text(kc_cxx_cursor(cursor, 2))
    if usr.len > 0 {
        if cxx_seen.has(&usr) {
            return 1
        }
        cxx_seen[usr] = true
    }
    name := tr_text(kc_cxx_cursor(cursor, 1))
    if name.len == 0 || tc_instance_starts(&name, "__") {
        return 1
    }
    parts: list[string]
    parent := kc_cxx_cursor(cursor, 3)
    for kc_cxx_cursor(parent, 0) == 22 {
        section := tr_text(kc_cxx_cursor(parent, 1))
        if section.len == 0 {
            return 1
        }
        parts.push(section)
        parent = kc_cxx_cursor(parent, 3)
    }
    scope: string
    for parts.len != 0 {
        if scope.len != 0 {
            scope.push("::")
        }
        scope.push(parts.pop() or break)
    }
    separator := scope.len > 0 ? "::" : ""
    qualified := "::{scope}{separator}{name}"
    file := tr_text(kc_cxx_cursor(cursor, 4))
    function := CxxFunction{name: name, scope: scope, qualified: qualified, file: file, line: kc_cxx_cursor(cursor, 5)}
    cxx_read_function(cursor, kind, *function)
    cxx_headers[cxx_headers.len - 1].functions.push(function)
    return 1
}

fun cxx_root(functions: &list[CxxFunction]) -> string {
    result: string
    for i, function in &functions {
        scope := &function.scope
        last := 0
        for last < scope.len && scope[last] != ':' {
            last += 1
        }
        if i == 0 {
            result = scope[..last].clone()
        } else if scope[..last] != result {
            return ""
        }
    }
    return result
}

fun cxx_public(function: &CxxFunction, common: &string) -> string {
    scope := &function.scope
    i := common.len
    if i > 0 && i < scope.len {
        i += 2
    }
    name: string
    for i < scope.len {
        if scope[i] == ':' {
            name.push(u8('_'))
            i += 2
        } else {
            name.push(scope[i])
            i += 1
        }
    }
    if name.len > 0 {
        name.push(u8('_'))
    }
    name.push(function.name)
    if header_reserved(&name) {
        name.push(u8('_'))
    }
    return name
}

fun cxx_declarations(header: *CxxHeader) -> HeaderTranslation {
    common := cxx_root(header.functions)
    prefix := tr_text(kc_sp_package(header.binding, 5))
    names: map[string, string]
    out: string
    for i, function in *header.functions {
        name := cxx_public(function, &common)
        if function.problem.len > 0 {
            kc_bh_put(header.binding, 3, tc_native_text(&name), tc_native_text(function.problem))
            out.push("// {name}: {function.problem}\n")
            continue
        }
        if earlier := names.get(&name) {
            if earlier != function.qualified {
                message := (kc_english() ? "ambiguous C++ name {name}: {earlier} and {function.qualified}" : "имя C++ {name} неоднозначно: {earlier} и {function.qualified}")
                return HeaderTranslation{problem: tc_native_text(&message)}
            }
        }
        names[name] = function.qualified.clone()
        function.shim = "k__cpp_{prefix}{i}"
        key := tc_native_text("#proc:{name}:{i + 1}")
        kc_bh_put(header.binding, 0, key, tc_native_text(function.shim))
        params: list[string]
        for param in &function.params {
            params.push("{param.name}: {param.kontur}")
        }
        out.push("pub extern fun {name}({cg_join(&params)})")
        if function.result.kontur != "void" {
            out.push(" -> {function.result.kontur}")
        }
        out.push(u8(10))
    }
    kc_cxx_shims(header.binding, tc_native_text(""))
    return HeaderTranslation{source: tc_native_text(&out)}
}

fun header_include(path: &string, local: bool) -> string {
    if local {
        return "#include \"{path}\"\n"
    }
    return "#include <{path}>\n"
}

fun cxx_source(binding, path: int, local: bool) -> HeaderTranslation {
    cxx_seen.clear()
    slot := cxx_headers.len
    cxx_headers.push(CxxHeader{binding: binding, include: header_include(tr_text(path), local)})
    problem := cxx_scan(path, local)
    if problem != 0 {
        return HeaderTranslation{problem: problem}
    }
    cxx_seen.clear()
    return cxx_declarations(*cxx_headers[slot])
}
