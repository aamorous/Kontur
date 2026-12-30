@safe extern fun kc_sh_store(bytes: ptr[u8], count: int) -> int

@safe extern fun kc_sh_allocate(kind: int) -> int

@safe extern fun kc_sh_read(object, kind, field, index: int) -> int

@safe extern fun kc_sh_write(object, kind, field, value: int)

@safe extern fun kc_sh_issue_append(project, file, line, message: int)

@safe extern fun kc_sh_fs(operation, first, second: int) -> int

@safe extern fun kc_stream_open(path: int, write: bool) -> int

extern fun kc_stream_read(handle: int, bytes: ptr[u8], size: int) -> int

@safe extern fun kc_stream_close(handle: int) -> bool

when build.os != "web" {
    extern fun kc_stream_write(handle: int, bytes: ptr[u8], size: int) -> bool

    @safe extern fun kc_stream_seek(handle, offset: int) -> bool

    @safe extern fun kc_read_bounded(path, limit: int) -> int

    @safe extern fun kc_drop_input(input: int)
}

sh_identities: map[string, int]

fun sh_store(text: &string) -> int {
    unsafe {
        return kc_sh_store(ptr[u8](text), text.len)
    }
}

fun sh_space(byte: u8) -> bool = byte == ' ' || (byte >= '\t' && byte <= '\r')

fun sh_starts(text, prefix: &string) -> bool {
    if text.len < prefix.len {
        return false
    }
    for index in 0..prefix.len {
        if text[index] != prefix[index] {
            return false
        }
    }
    return true
}

fun sh_lines(text: &string) -> list[string] {
    lines: list[string]
    first := 0
    for index in 0..text.len {
        if text[index] == '\n' {
            lines.push(text[first..index].clone())
            first = index + 1
        }
    }
    lines.push(text[first..].clone())
    return lines
}

fun sh_trim(text: &string) -> string {
    first, last := 0, text.len
    for first < last && (text[first] == ' ' || text[first] == '\t' || text[first] == '\r' || text[first] == '\n') {
        first += 1
    }
    for last > first && (text[last - 1] == ' ' || text[last - 1] == '\t' || text[last - 1] == '\r' || text[last - 1] == '\n') {
        last -= 1
    }
    return text[first..last].clone()
}

fun sh_alpha(byte: u8) -> bool = (byte >= 'a' && byte <= 'z') || (byte >= 'A' && byte <= 'Z')

fun sh_identifier(text: &string) -> bool {
    if text.len == 0 || text.len > 64 || (!sh_alpha(text[0]) && text[0] != '_') {
        return false
    }
    for index in 1..text.len {
        byte := text[index]
        if !sh_alpha(byte) && (byte < '0' || byte > '9') && byte != '_' {
            return false
        }
    }
    return true
}

fun sh_utf8(pointer, count: int) -> bool {
    index := 0
    unsafe {
        for index < count {
            byte := ptr[u8](pointer)[index]
            index += 1
            if byte == 0 {
                return false
            }
            if byte < 128 {
                continue
            }
            need := byte >= 0xC2 && byte <= 0xDF ? 1 : (byte >= 0xE0 && byte <= 0xEF ? 2 : (byte >= 0xF0 && byte <= 0xF4 ? 3 : -1))
            if need < 0 || need > count - index {
                return false
            }
            mask := need == 1 ? u8(31) : (need == 2 ? u8(15) : u8(7))
            value := int(byte & mask)
            for child in 0..need {
                _ = child
                next := ptr[u8](pointer)[index]
                index += 1
                if (next & u8(0xC0)) != u8(0x80) {
                    return false
                }
                value = (value << 6) | int(next & u8(63))
            }
            if (need == 1 && value < 128) || (need == 2 && value < 2048) || (need == 3 && value < 65536) || value > 0x10FFFF || (value >= 0xD800 && value <= 0xDFFF) {
                return false
            }
        }
    }
    return true
}

fun sh_read(object, kind, field: int, index: int = 0) -> int = kc_sh_read(object, kind, field, index)

fun sh_text(object, kind, field: int) -> string = tr_text(sh_read(object, kind, field))

fun sh_filesystem(operation, first: int = 0, second: int = 0) -> int = kc_sh_fs(operation, first, second)

fun sh_issue(project, file, line: int, message: &string) {
    if sh_read(project, 0, 5) < 128 {
        kc_sh_issue_append(project, file, line > 0 ? line : 1, sh_store(message))
    }
}

fun sh_file(project, path: int) -> int {
    if !sh_utf8(path, tr_text(path).len) {
        sh_issue(project, sh_store("<invalid-path>"), 1, "Shader paths must be UTF-8")
        return 0
    }
    limit := 8 * 1024 * 1024
    input := 0
    when build.os != "web" {
        input = kc_read_bounded(path, limit)
    } else {
        input = sh_filesystem(4, path)
    }
    if input == 0 {
        sh_issue(project, path, 1, "Cannot read shader module (expected 1 byte to 8 MiB)")
        return 0
    }
    pointer := sh_read(input, 6, 0)
    count := sh_read(input, 6, 1)
    if pointer == 0 || count > limit || count < 1 || tr_text(pointer).len != count || !sh_utf8(pointer, count) {
        sh_issue(project, path, 1, "Shader module must be UTF-8 without NUL bytes, up to 8 MiB")
        return 0
    }
    kc_sh_write(project, 0, 7, count)
    file := kc_sh_allocate(1)
    kc_sh_write(file, 1, 0, path)
    kc_sh_write(file, 1, 1, pointer)
    kc_sh_write(file, 1, 2, sh_read(project, 0, 2, -1))
    kc_sh_write(project, 0, 2, file)
    return file
}

fun sh_block(project: int, name: &string) -> int {
    for index in 0..sh_read(project, 0, 3, -1) {
        block := sh_read(project, 0, 3, index)
        if sh_text(block, 2, 0) == name {
            return block
        }
    }
    return 0
}

fun sh_program(project: int, name: &string) -> int {
    for index in 0..sh_read(project, 0, 4, -1) {
        program := sh_read(project, 0, 4, index)
        if sh_text(program, 3, 0) == name {
            return program
        }
    }
    return 0
}

fun sh_strings(vector: int) -> list[string] {
    values: list[string]
    for index in 0..kc_native_word(vector, -1) {
        values.push(tr_text(kc_native_word(vector, index)))
    }
    return values
}

// Shader source paths have already passed UTF-8 validation. Preserve those
// bytes, normalize platform separators and escape C/GLSL line-directive syntax.
fun sh_line_path(path: &string) -> string {
    out: string
    for index in 0..path.len {
        byte := path[index] == '\\' ? u8('/') : path[index]
        if byte == '"' {
            out.push("\\\"")
        } else if byte == '?' {
            out.push("\\?")
        } else if byte == '\n' {
            out.push("\\n")
        } else if byte == '\t' {
            out.push("\\t")
        } else if byte < 0x20 || byte == 0x7F {
            out.push(u8('\\'))
            out.push(u8(int('0') + int(byte >> 6)))
            out.push(u8(int('0') + int((byte >> 3) & u8(7))))
            out.push(u8(int('0') + int(byte & u8(7))))
        } else {
            out.push(byte)
        }
    }
    return out
}

fun sh_stage_name(name: &string) -> bool = name == "compute" || name == "vertex" || name == "fragment"

// energy(*xs) -> compute.apply(embed.shader(energy, target: "spirv"), *xs).
// Resolve the runtime by import identity, even if the alias is shadowed.
fun sh_dispatch(expression, callee, values, procedure: int) -> int {
    file := tc_context(18) >= 0 ? tc_context(18) : kc_tc_expr(callee, 42)
    runtime := kc_call_source(file, 2)
    if runtime == 0 {
        tc_error(expression, (kc_english() ? "add import \"engine:compute\" to call @compute on a list" : "для вызова @compute со списком добавьте import \"engine:compute\""))
        return ti_type(TcTypeKind.Result, builtins.void_id, builtins.string_id)
    }
    settings := sh_with_uniform(procedure) ? kc_tc_item(0, expression, 1) : 0
    if settings != 0 && tc_text(18, expression, 1).len != 0 {
        tc_error(settings, (kc_english() ? "pass uniform as the second positional argument to @compute" : "для запуска @compute укажите uniform вторым позиционным аргументом"))
        return ti_type(TcTypeKind.Result, builtins.void_id, builtins.string_id)
    }
    entry := settings != 0 ? "apply_uniform" : "apply"
    symbol := kc_tc_name(0, tc_native_text(entry), kc_tc_package_scope(runtime), 0)
    if symbol == 0 || TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Procedure || kc_tc_symbol(symbol, 7) != 1 {
        tc_error(expression, (kc_english() ? "running @compute requires engine:compute.{entry}" : "для запуска @compute нужна функция engine:compute.{entry}"))
        return ti_type(TcTypeKind.Result, builtins.void_id, builtins.string_id)
    }
    module := ast_like(ExprKind.Call, expression)
    kc_tc_expr_set(module, 3, tr_identifier(kc_call_node_new(callee, tc_native_text("shader"))))
    kc_ga_push_named(module, callee, tc_native_text(""))
    kc_ga_push_named(module, tc_reflect_text(callee, tc_native_text("spirv")), tc_native_text("target"))
    kc_tc_expr_set(module, 2, eb_file(module, "shader"))

    target := ast_like(ExprKind.Ident, callee)
    kc_sc_target_name(target, symbol)
    kc_tc_expr_set(target, 8, symbol)
    kc_tc_expr_set(expression, 3, target)
    kc_ga_truncate(expression, 0)
    kc_ga_push_named(expression, module, tc_native_text(""))
    kc_ga_push_named(expression, values, tc_native_text(""))
    // Specialize from the declared layout, never from a caller's equally
    // sized but unrelated record. Ordinary borrow and argument checks follow.
    target_proc := kc_tc_item(2, symbol, 0)
    if settings != 0 {
        params := tc_generic_parameters(kc_gu_proc_parameters(target_proc))
        if params.len != 1 {
            tc_error(expression, (kc_english() ? "engine:compute.apply_uniform expects a type parameter" : "engine:compute.apply_uniform ожидает параметр типа"))
            return ti_type(TcTypeKind.Result, builtins.void_id, builtins.string_id)
        }
        bindings := kc_gu_bindings(0, 0, 0, 0)
        _ = kc_gu_bindings(bindings, 2, kc_tr_constraint(params[0], 1), kc_tc_parameter(procedure, 1, 0))
        target_proc = kc_gc_instantiate(target_proc, bindings, target)
        kc_ga_push_named(expression, settings, tc_native_text(""))
    }
    return kc_typecheck_arguments(expression, target_proc, 0, true, false)
}

fun sh_vec4(type_id: int) -> bool = type_id != 0 && kc_tc_type(type_id, 3) == 4 &&
kc_tc_type(type_id, 22) == builtins.f32_id && kc_tc_type(type_id, 13) == 0 && kc_tc_type(type_id, 6) == 0

fun kc_shader_stage_arg(expression, explicit_stage: int) -> int {
    _ = kc_typecheck_expr(expression, 0)
    procedure := kc_tc_expr(expression, 7)
    if procedure == 0 {
        tc_error(expression, (kc_english() ? "embed.shader requires a named function" : "embed.shader: нужна именованная функция"))
        return 0
    }
    for index in 0..kc_ts_proc(procedure, 0, 0) {
        attr := kc_ts_proc(procedure, 1, index)
        if sh_stage_name(tr_text(attr)) {
            if explicit_stage != 0 && tr_text(explicit_stage) != tr_text(attr) {
                tc_error(expression, (kc_english() ? "embed.shader: stage does not match the function attribute" : "embed.shader: stage не совпадает с атрибутом функции"))
                return 0
            }
            return attr
        }
    }
    return explicit_stage
}

// A uniform is a borrowed record at the CPU boundary. The shader observes
// its actual bytes. Reject layouts that would need a hidden packing pass.
fun sh_uniform_type(type_id: int) -> string {
    if type_id == builtins.f32_id {
        return "float"
    }
    if type_id == builtins.i32_id {
        return "int"
    }
    if type_id == builtins.u32_id {
        return "uint"
    }
    if kc_tc_type(type_id, 13) != 0 || kc_tc_type(type_id, 6) != 0 {
        return ""
    }
    width := kc_tc_type(type_id, 3)
    if width >= 2 && width <= 4 && kc_tc_type(type_id, 22) == builtins.f32_id {
        return "vec{width}"
    }
    if kc_tc_type(type_id, 4) == 4 {
        return "mat4"
    }
    return ""
}

// The same validator drives declarations and the generic compute API.
// Record the byte offsets and GPU types only. No private field names cross
// the package boundary and the signature is a compile-time constant.
fun sh_uniform_layout(record, origin: int) -> string {
    signature: string
    if record == 0 || tc_kind(record) != TcTypeKind.Struct || tc_algebra(record) ||
    kc_tc_type(record, 13) != 0 || kc_tc_type(record, 30) != 0 {
        tc_error(origin, (kc_english() ? "uniform requires a Kontur struct" : "uniform ожидает структуру Контур"))
        return ""
    }
    kc_typecheck_resolve_struct(record)
    fields := kc_tc_type(record, 23)
    if fields == 0 || kc_tc_type(record, 12) != 0 || kc_tc_type(record, 17) != 0 || kc_tc_type(record, 20) != 0 {
        tc_error(origin, (kc_english() ? "uniform requires a nonempty struct without owned data, borrows or @packed" : "uniform ожидает непустую структуру без владения, заимствований и @packed"))
        return ""
    }
    offset := 0
    for i in 0..fields {
        name := tc_text(15, record, i)
        field := kc_tc_field(record, i, 0)
        if field == 0 {
            return ""
        }
        array := tc_kind(field) == TcTypeKind.Array
        item := array ? kc_tc_type(field, 1) : field
        if !sh_identifier(&name) || sh_starts(&name, "gl_") {
            tc_error(origin, (kc_english() ? "uniform: {name} is invalid in GLSL" : "uniform: имя {name} недопустимо в GLSL"))
            return ""
        }
        if sh_uniform_type(item).len == 0 || kc_tc_field(record, i, 2) != 0 {
            tc_error(origin, (kc_english() ? "uniform: field {name} has unsupported type {tc_name(field)}. Expected f32, i32, u32, vec2, vec3, vec4 or mat4" : "uniform: поле {name} имеет неподдерживаемый тип {tc_name(field)}, нужны f32, i32, u32, vec2, vec3, vec4 или mat4"))
            return ""
        }
        size := ce_layout(item).size
        if array && (size % 16 != 0 || kc_tc_type(field, 8) < 1 || kc_tc_type(field, 9) != 0 || kc_tc_type(field, 13) != 0) {
            tc_error(origin, (kc_english() ? "uniform: {name} requires a vec4[N] or mat4[N] array with std140 stride" : "uniform: для {name} нужен массив vec4[N] или mat4[N] с шагом std140"))
            return ""
        }
        alignment := array || size >= 12 ? 16 : size
        field_layout := ce_member(record, i, offset)
        actual := field_layout.offset
        offset = ce_align(offset, alignment)
        if actual != offset {
            tc_error(origin, (kc_english() ? "uniform: offset of field {name} is {actual}. std140 requires {offset} (alignment {alignment})" : "uniform: поле {name} имеет смещение {actual}, std140 требует {offset} (выравнивание {alignment})"))
            return ""
        }
        signature.push("{offset}:{sh_uniform_type(item)}")
        if array {
            signature.push("[{kc_tc_type(field, 8)}]")
        }
        signature.push(";")
        offset = ce_after(&field_layout)
    }
    size := ce_layout(record).size
    expected := ce_align(offset, 16)
    if size != expected {
        tc_error(origin, (kc_english() ? "uniform: size of {tc_name(record)} is {size}. std140 requires {expected}. Check @align(16) on the struct" : "uniform: размер {tc_name(record)} равен {size}, std140 требует {expected}. Проверьте @align(16) у структуры"))
        return ""
    }
    return signature
}

// Binding zero in a compute shader is the existing read/write data array.
fun sh_uniform_block(type_id: int, stage: &string) -> string {
    binding := stage == "compute" ? 1 : 0
    out := "layout(std140, set = 0, binding = {binding}) uniform KonturSettings {{\n"
    for i in 0..kc_tc_type(type_id, 23) {
        name := tc_text(15, type_id, i)
        t := kc_tc_field(type_id, i, 0)
        if tc_kind(t) == TcTypeKind.Array {
            out.push("    {sh_uniform_type(kc_tc_type(t, 1))} {name}[{kc_tc_type(t, 8)}];\n")
        } else {
            out.push("    {sh_uniform_type(t)} {name};\n")
        }
    }
    out.push("}} settings;\n")
    return out
}

fun sh_with_uniform(procedure: int) -> bool = kc_tc_proc(procedure, 6) == 2 && kc_tc_parameter(procedure, 1, 3) != 0

// Only the bound input and fields of the bound uniform parameter are visible.
fun sh_formula_value(node, argument, settings: int) -> string {
    if node == 0 {
        return ""
    }
    kind := tc_expr_kind(node)
    type_id := kc_tc_expr(node, 2)
    if type_id == 0 {
        return ""
    }
    if settings != 0 && kind == ExprKind.Field {
        base := kc_tc_expr(node, 3)
        if tc_expr_kind(base) == ExprKind.Ident && kc_tc_expr(base, 8) == settings {
            record := kc_tc_expr(base, 2)
            index := kc_tc_expr(node, 26)
            if index < 0 || index >= kc_tc_type(record, 23) || kc_tc_field(record, index, 0) != type_id {
                return ""
            }
            return "settings.{tc_text(15, record, index)}"
        }
    }
    if type_id != builtins.f32_id && (settings == 0 ? !sh_vec4(type_id) : sh_uniform_type(type_id).len == 0) {
        return ""
    }
    if kind == ExprKind.Index && settings != 0 {
        base := kc_tc_expr(node, 3)
        index := kc_tc_expr(node, 4)
        t := kc_tc_expr(base, 2)
        if tc_kind(t) != TcTypeKind.Array || tc_expr_kind(index) != ExprKind.Integer {
            return ""
        }
        at := kc_tc_expr(index, 17)
        ref := sh_formula_value(base, argument, settings)
        if ref.len == 0 || at < 0 || at >= kc_tc_type(t, 8) {
            return ""
        }
        return "{ref}[{at}]"
    }
    if kind == ExprKind.Ident && kc_tc_expr(node, 8) == argument {
        return "x"
    }
    if kind == ExprKind.Integer {
        return "{kc_tc_expr(node, 17)}.0"
    }
    if kind == ExprKind.Float {
        text := tc_text(2, node)
        for ch in &text {
            if !(ch >= '0' && ch <= '9') && ch != '.' && ch != '-' && ch != '+' && ch != 'e' && ch != 'E' {
                return ""
            }
        }
        return text
    }
    if kind == ExprKind.Literal && sh_vec4(type_id) && kc_tc_expr(node, 12) == 4 {
        out: string = "vec4("
        for i in 0..4 {
            if i < kc_tc_expr(node, 35) && tc_text(18, node, i).len != 0 {
                return ""
            }
            part_value := sh_formula_value(kc_tc_item(0, node, i), argument, settings)
            if part_value.len == 0 {
                return ""
            }
            if i != 0 {
                out.push(",")
            }
            out.push(part_value)
        }
        out.push(")")
        return out
    }
    if kind != ExprKind.Binary && kind != ExprKind.Unary && kind != ExprKind.Field {
        return ""
    }
    left := sh_formula_value(kc_tc_expr(node, 3), argument, settings)
    if left.len == 0 {
        return ""
    }
    if kind == ExprKind.Field {
        field := tc_text(0, node)
        if field == "x" || field == "y" || field == "z" || field == "w" {
            if kc_tc_type(kc_tc_expr(kc_tc_expr(node, 3), 2), 4) != 0 {
                column := field == "x" ? 0 : field == "y" ? 1 : field == "z" ? 2 : 3
                return "({left})[{column}]"
            }
            return "({left}).{field}"
        }
        return ""
    }
    op := LexKind(kc_tc_expr(node, 1))
    if kind == ExprKind.Unary {
        if op == LexKind.Minus {
            return "(-{left})"
        }
        return ""
    }
    symbol := op == LexKind.Star ? "*" : op == LexKind.Plus ? "+" : op == LexKind.Minus ? "-" : ""
    right := sh_formula_value(kc_tc_expr(node, 4), argument, settings)
    if symbol.len == 0 || right.len == 0 {
        return ""
    }
    return "({left} {symbol} {right})"
}

fun kc_shader_formula(expression, stage_text: int) -> int {
    stage := tr_text(stage_text)
    procedure := kc_tc_expr(expression, 7)
    if procedure == 0 || (kc_tc_proc(procedure, 6) != 1 && !sh_with_uniform(procedure)) || kc_tc_proc(procedure, 0) != 0 ||
    kc_tc_proc(procedure, 5) != 0 || kc_tc_proc(procedure, 7) != 0 || kc_tc_proc(procedure, 10) == 1 ||
    ParameterMode(kc_tc_parameter(procedure, 0, 1)) != ParameterMode.Own || kc_tc_parameter(procedure, 0, 2) != 0 {
        tc_error(expression, (kc_english() ? "embed.shader requires a named function taking one argument by value" : "embed.shader: нужна именованная функция с одним параметром по значению"))
        return 0
    }
    result := kc_tc_proc(procedure, 1)
    if result == 0 || kc_tc_parameter(procedure, 0, 0) != result ||
    (stage == "compute" ? result != builtins.f32_id : !sh_vec4(result)) {
        tc_error(expression, (kc_english() ? "embed.shader: compute expects f32 -> f32, vertex and fragment expect vec4 -> vec4" : "embed.shader: compute ожидает f32 -> f32, vertex и fragment ожидают vec4 -> vec4"))
        return 0
    }
    ce_check_body(procedure)
    if kc_tc_proc(procedure, 10) != 2 || kc_tc_proc(procedure, 19) != 1 || kc_tc_proc(procedure, 20) != int(StmtKind.Return) {
        tc_error(expression, (kc_english() ? "embed.shader: expected a single return statement" : "embed.shader: тело должно состоять из одного return"))
        return 0
    }
    exit := kc_sc_item(1, kc_tc_proc(procedure, 17), 0)
    if kc_sc_statement(exit, 9) != 1 {
        tc_error(expression, (kc_english() ? "embed.shader: expected a single return value" : "embed.shader: нужно одно возвращаемое значение"))
        return 0
    }
    node := kc_sc_item(0, exit, 0)
    binding := sh_with_uniform(procedure)
    settings := binding ? kc_tc_item(4, procedure, 1) : 0
    value := sh_formula_value(node, kc_tc_item(4, procedure, 0), settings)
    if value.len == 0 {
        tc_error(node, (kc_english() ? "embed.shader: expressions support the parameter, uniform fields, numbers, vec4, components, +, - and *" : "embed.shader: формула поддерживает параметр, поля uniform, числа, vec4, компоненты, +, - и *"))
        return 0
    }
    block := binding ? sh_uniform_block(kc_tc_parameter(procedure, 1, 0), &stage) : ""
    if stage == "compute" {
        return sh_store("#version 450\n{block}layout(local_size_x=64) in;\nlayout(std430,set=0,binding=0) buffer Data {{ float values[]; }};\nvoid main() {{ uint i=gl_GlobalInvocationID.x; if (i < uint(values.length())) {{ float x=values[i]; precise float y={value}; values[i]=y; }} }}\n")
    }
    if stage == "vertex" {
        return sh_store("#version 450\n{block}layout(location=0) in vec4 x;\nlayout(location=0) out vec4 pass_value;\nvoid main() {{ precise vec4 y={value}; gl_Position=y; pass_value=x; }}\n")
    }
    return sh_store("#version 450\n{block}layout(location=0) in vec4 x;\nlayout(location=0) out vec4 color;\nvoid main() {{ precise vec4 y={value}; color=y; }}\n")
}

// Keep the interface of generated shaders even when a field or a whole
// uniform block is unused in this variant. WebGL 1 needs canonical loops.
// No relaxed arithmetic, FP16 conversion or removal of array guards here.
fun kc_shader_passes(vector: int, legacy, formula: bool, desktop_legacy: bool = false, fragment: bool = false) {
    if formula {
        kc_cli_push(vector, sh_store("--preserve-bindings"))
    }
    // ESSL 100 requires canonical loop headers. The general -O pipeline
    // can introduce comma expressions there. Scalarize before flattening UBOs.
    if legacy {
        for pass in & {
            "--merge-return", "--inline-entry-points-exhaustive", "--eliminate-dead-functions",
            "--eliminate-local-single-block", "--eliminate-local-single-store", "--scalar-replacement=100",
            "--convert-local-access-chains", "--eliminate-local-single-block", "--eliminate-local-single-store", "--ccp",
            "--simplify-instructions", "--eliminate-dead-branches", "--eliminate-dead-code-aggressive",
            "--copy-propagate-arrays", "--combine-access-chains", "--eliminate-dead-code-aggressive", "--cfg-cleanup"
        } {
            kc_cli_push(vector, sh_store(pass))
        }
    } else {
        kc_cli_push(vector, sh_store("-O"))
        if !desktop_legacy {
            // Schedule invariants after SSA, propagation and inlining. Reuse
            // the existing SPIR-V invocation, and let its legality analysis
            // decide what can move across a loop boundary. No fast-math.
            for pass in & {"--loop-invariant-code-motion", "--redundancy-elimination", "--simplify-instructions", "--eliminate-dead-code-aggressive"} {
                kc_cli_push(vector, sh_store(pass))
            }
        }
        if desktop_legacy {
            kc_cli_push(vector, sh_store("--combine-access-chains"))
            kc_cli_push(vector, sh_store("--eliminate-dead-code-aggressive"))
        }
    }
    if fragment && !formula {
        // Drop unconsumed varyings in specialized fragments only. Vertex
        // attributes must keep their declared locations for host reflection.
        kc_cli_push(vector, sh_store("--remove-unused-interface-variables"))
        kc_cli_push(vector, sh_store("--eliminate-dead-code-aggressive"))
    }
    if formula {
        kc_cli_push(vector, sh_store("--compact-ids"))
    }
}

fun sh_atomic_file(path: int, data: &string) {
    when build.os != "web" {
        if data.len > 0 {
            input := kc_read_bounded(path, data.len)
            if input != 0 {
                matches := false
                unsafe {
                    matches = kc_eb_same_text(sh_read(input, 6, 0), sh_read(input, 6, 1), ptr[u8](data), data.len)
                }
                kc_drop_input(input)
                if matches {
                    return
                }
            }
        }
    }
    temporary := sh_store("{tr_text(path)}.{sh_filesystem(12)}")
    saved := sh_filesystem(9, temporary, sh_store(data)) != 0
    when build.os != "web" {
        saved = saved && kc_sh_replace(temporary, path)
    } else {
        saved = saved && sh_filesystem(10, temporary, path) != 0
    }
    if !saved {
        _ = sh_filesystem(11, temporary)
        _ = sh_filesystem(13, sh_store("cannot write shader source cache {tr_text(path)}"))
    }
}

fun sh_stage(block: int) -> string {
    kind := sh_text(block, 2, 1)
    return kind == "vs" ? "vertex" : (kind == "fs" ? "fragment" : (kind == "cs" ? "compute" : ""))
}

when build.os != "web" {
    // Use the same bounded, streaming file digest as the native compiler
    // cache. One bundle supplies several tools; read its bytes only once.
    fun sh_file_identity(given: int) -> string {
        path := sh_filesystem(0, given)
        key := tr_text(path)
        if prior := sh_identities.get(&key) {
            return tr_text(prior)
        }
        hash := kc_cache_file(path)
        if hash == 0 {
            return "unreadable:{key}"
        }
        result := "{key}:{tr_text(hash)}"
        sh_identities[key] = sh_store(&result)
        return result
    }
}

fun sh_hash(text: &string) -> u64 {
    hash := u64(1469598103934665603)
    for index in 0..text.len {
        hash = (hash ^ u64(text[index])) * u64(1099511628211)
    }
    return hash
}
