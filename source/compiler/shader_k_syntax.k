// Kontur shader modules use the regular Kontur lexer, including newline
// insertion. Keep a bounded index of declarations before checking bodies.
// The GPU subset has no pointers, string operations, allocation or foreign
// calls. All names and operations written to the driver come from this IR.
struct KgToken {
    kind: LexKind
    word: string
    line, column: int
}

struct KgField {
    name, ty, role, precision: string
    count, line: int
}

struct KgRecord {
    name: string
    shader: bool
    fields: list[KgField]
    line: int
}

struct KgFunction {
    name, stage, result_type, precision: string
    args: list[KgField]
    body, end, line: int
    short: bool
}

struct KgModule {
    project, file, at: int
    tokens: list[KgToken]
    records: list[KgRecord]
    functions: list[KgFunction]
    types, names: map[string, int]
    mixed, failed: bool
}

fun kg_kind(m: &KgModule, ahead: int = 0) -> LexKind {
    i := m.at + ahead
    return i < 0 || i >= m.tokens.len ? LexKind.EOF : m.tokens[i].kind
}

fun kg_line(m: &KgModule) -> int {
    if m.at < m.tokens.len {
        return m.tokens[m.at].line
    }
    return m.tokens.len == 0 ? 1 : m.tokens[m.tokens.len - 1].line
}

fun kg_word(m: &KgModule, ahead: int = 0) -> string {
    i := m.at + ahead
    if i < 0 || i >= m.tokens.len {
        return ""
    }
    return m.tokens[i].word.clone()
}

fun kg_error(m: *KgModule, message: &string, line: int = 0) {
    if !m.failed {
        sh_issue(m.project, m.file, line > 0 ? line : kg_line(m), message)
        m.failed = true
    }
}

fun kg_eat(m: *KgModule, kind: LexKind) -> bool {
    if kg_kind(m) != kind {
        return false
    }
    m.at += 1
    return true
}

fun kg_require(m: *KgModule, kind: LexKind, name: &string) {
    if !kg_eat(*m, kind) {
        got := kg_word(m)
        kg_error(*m, (kc_english() ? "Expected {name}, found '{got}'" : "Ожидалось {name}, найдено «{got}»"))
    }
}

fun kg_breaks(m: *KgModule) {
    for kg_eat(*m, LexKind.Semi) {}
}

fun kg_ident(m: *KgModule) -> string {
    name := kg_word(m)
    if !kg_eat(*m, LexKind.Ident) || !sh_identifier(&name) {
        kg_error(*m, (kc_english() ? "Shader names must contain at most 64 ASCII letters, digits or underscores" : "Ожидалось имя шейдера из латинских букв, цифр и _ (до 64 символов)"))
        return ""
    }
    return name
}

fun kg_decimal(m: *KgModule, max_value: int) -> int {
    text := kg_word(m)
    if !kg_eat(*m, LexKind.Int) || text.len == 0 {
        kg_error(*m, (kc_english() ? "Expected an integer constant" : "Нужна целая константа"))
        return 0
    }
    n := 0
    for i in 0..text.len {
        c := text[i]
        if !digit(c) || n > max_value / 10 || n * 10 + int(c) - 48 > max_value {
            kg_error(*m, (kc_english() ? "Expected a decimal constant up to {max_value}" : "Допустима десятичная константа до {max_value}"))
            return 0
        }
        n = n * 10 + int(c) - 48
    }
    return n
}

fun kg_resource(ty: &string) -> bool =
ty == "texture2D" || ty == "sampler" || ty == "textureCube" || ty == "texture2DArray"

fun kg_scalar(ty: &string) -> bool =
ty == "bool" || ty == "f32" || ty == "u32" || ty == "i32"

fun kg_width(ty: &string) -> int {
    switch ty {
    case "vec2", "ivec2", "uvec2", "bvec2":
        return 2
    case "vec3", "ivec3", "uvec3", "bvec3":
        return 3
    case "vec4", "ivec4", "uvec4", "bvec4":
        return 4
    }
    return 0
}

fun kg_matrix(ty: &string) -> bool = ty == "mat2" || ty == "mat3" || ty == "mat4"

fun kg_value_type(ty: &string) -> bool = kg_scalar(ty) || kg_width(ty) != 0 || kg_matrix(ty)

fun kg_gl_type(ty: &string) -> string {
    switch ty {
    case "i32":
        return "int"
    case "u32":
        return "uint"
    case "f32":
        return "float"
    case "shader.Camera":
        return "KuCamera"
    case "shader.Vertex":
        return "KuVertex"
    case "shader.Pixel":
        return "KuPixel"
    }
    if kg_value_type(ty) || kg_resource(ty) || ty == "void" {
        return ty.clone()
    }
    return "Ks_{ty}"
}

fun kg_gl_field(f: &KgField, prefix: &string = "") -> string {
    extent := f.count == 0 ? "" : "[{f.count}]"
    return "{f.precision}{kg_gl_type(f.ty)} {prefix}{f.name}{extent}"
}

fun kg_role(name: &string) -> bool {
    switch name {
    case "position", "vertex_id", "instance_id", "flat", "uniform", "frag_coord", "front_facing":
        return true
    }
    return false
}

fun kg_type(m: *KgModule, field: *KgField) {
    if kg_role(kg_word(m)) {
        field.role = kg_ident(*m)
    }
    if kg_word(m) == "highp" || kg_word(m) == "mediump" || kg_word(m) == "lowp" {
        field.precision = "{kg_ident(*m)} "
    }
    field.ty = kg_ident(*m)
    if field.ty == "shader" && kg_eat(*m, LexKind.Dot) {
        field.ty = "shader.{kg_ident(*m)}"
    }
    if kg_eat(*m, LexKind.LBracket) {
        field.count = kg_decimal(*m, 4096)
        if field.count == 0 {
            kg_error(*m, (kc_english() ? "Shader arrays need a nonzero length" : "У массива шейдера нужна ненулевая длина"))
        }
        kg_require(*m, LexKind.RBracket, "]")
    }
}

// A field qualifier is legal only on a shader interface. Resource qualifiers
// are legal only on a stage parameter and cannot produce writable references.
fun kg_fields(m: *KgModule, params, shader: bool) -> list[KgField] {
    items: list[KgField]
    used: map[string, bool]
    end := params ? LexKind.RParen : LexKind.RBrace
    kg_breaks(*m)
    for !m.failed && kg_kind(m) != end {
        start := items.len
        for {
            line := kg_line(m)
            name := kg_ident(*m)
            if m.failed || used.has(&name) || items.len >= 128 {
                kg_error(*m, (kc_english() ? "Duplicate name or more than 128 shader fields: {name}" : "Повторное имя или больше 128 полей в шейдере: {name}"), line)
                return items
            }
            used[name.clone()] = true
            items.push(KgField{name: name, line: line})
            if !kg_eat(*m, LexKind.Comma) {
                break
            }
        }
        kg_require(*m, LexKind.Colon, ":")
        field: KgField
        kg_type(*m, *field)
        if field.role != "" && (!shader || params != (field.role == "uniform")) {
            kg_error(*m, (kc_english() ? "Qualifier {field.role} is invalid here" : "Квалификатор {field.role} недопустим здесь"))
        }
        if params && field.count != 0 {
            kg_error(*m, (kc_english() ? "Pass the array inside a uniform block" : "Передавайте массив внутри блока uniform"))
        }
        if kg_resource(field.ty) && (!params || field.role != "") {
            kg_error(*m, (kc_english() ? "Pass textures and samplers as separate parameters" : "Текстуры и семплеры передаются отдельными параметрами"))
        }
        for index in start..items.len {
            items[index].ty = field.ty.clone()
            items[index].count = field.count
            items[index].role = field.role.clone()
            items[index].precision = field.precision.clone()
        }
        if kg_kind(m) != end && !kg_eat(*m, LexKind.Comma) && (params || kg_kind(m) != LexKind.Semi) {
            if params && kg_kind(m) == LexKind.Semi && kg_kind(m, 1) == end {
                kg_breaks(*m)
            } else {
                kg_error(*m, (kc_english() ? "Expected a field or parameter separator" : "Ожидался разделитель полей или параметров"))
            }
        }
        kg_breaks(*m)
    }
    kg_require(*m, end, params ? ")" : "}")
    return items
}

fun kg_add_record(m: *KgModule, rec: KgRecord) {
    if m.types.has(rec.name) || kg_value_type(rec.name) || kg_resource(rec.name) || rec.name == "void" {
        kg_error(*m, (kc_english() ? "Invalid or duplicate struct name {rec.name}" : "Недопустимое или повторное имя структуры {rec.name}"), rec.line)
        return
    }
    m.types[rec.name.clone()] = m.records.len
    m.records.push(rec)
}

fun kg_struct(m: *KgModule, shader: bool) {
    line := kg_line(m)
    name := kg_ident(*m)
    kg_require(*m, LexKind.LBrace, "{{")
    fields := kg_fields(*m, false, shader)
    if fields.len == 0 {
        kg_error(*m, (kc_english() ? "Empty struct in shader" : "Пустая структура в шейдере"), line)
    }
    kg_add_record(*m, KgRecord{name: name, shader: shader, line: line, fields: fields})
}

fun kg_skip_body(m: *KgModule) {
    depth := 1
    for depth > 0 && kg_kind(m) != LexKind.EOF {
        if kg_kind(m) == LexKind.LBrace {
            depth += 1
        } else if kg_kind(m) == LexKind.RBrace {
            depth -= 1
        }
        m.at += 1
    }
    if depth != 0 {
        kg_error(*m, (kc_english() ? "Unterminated shader block" : "Незакрытый блок в шейдере"))
    }
}

fun kg_function(m: *KgModule, stage: &string) {
    f := KgFunction{stage: stage.clone(), line: kg_line(m)}
    f.name = kg_ident(*m)
    kg_require(*m, LexKind.LParen, "(")
    f.args = kg_fields(*m, true, stage != "")
    if kg_eat(*m, LexKind.Arrow) {
        ret: KgField
        kg_type(*m, *ret)
        if ret.role.len != 0 || ret.count != 0 || kg_resource(ret.ty) {
            kg_error(*m, (kc_english() ? "Invalid shader function return type" : "Недопустимый результат функции шейдера"))
        }
        f.result_type, f.precision = ret.ty.take(), ret.precision.take()
    } else {
        f.result_type = "void"
    }
    f.short = kg_eat(*m, LexKind.Assign)
    f.body = m.at
    if f.short {
        for kg_kind(m) != LexKind.Semi && kg_kind(m) != LexKind.EOF {
            m.at += 1
        }
    } else {
        kg_require(*m, LexKind.LBrace, "{{")
        kg_skip_body(*m)
    }
    f.end = m.at
    if m.names.has(f.name) || m.functions.len >= 512 {
        kg_error(*m, (kc_english() ? "Duplicate function or more than 512 functions in the module: {f.name}" : "Повторная функция или больше 512 функций в модуле: {f.name}"), f.line)
        return
    }
    m.names[f.name.clone()] = m.functions.len
    m.functions.push(f)
}

fun kg_scan(m: *KgModule, s: &Scanner, tokens: &list[Lexeme]) {
    if tokens.len > 262144 {
        kg_error(*m, (kc_english() ? "Shader exceeds 262,144 tokens" : "Шейдер превышает 262144 токена"))
        return
    }
    m.tokens.reserve(tokens.len)
    for t in &tokens {
        text := t.kind == LexKind.Semi || t.kind == LexKind.EOF ? "" : token_text(s, t)
        if text.len > 128 && !m.mixed {
            kg_error(*m, (kc_english() ? "Shader token too long" : "Слишком длинный токен в шейдере"), t.begin.line)
            return
        }
        m.tokens.push(KgToken{kind: t.kind, line: t.begin.line, column: t.begin.column, word: text})
    }
}

fun kg_module(m: *KgModule) {
    for !m.failed {
        kg_breaks(*m)
        if kg_kind(m) == LexKind.EOF {
            break
        }
        annotation: string
        if kg_eat(*m, LexKind.At) {
            annotation = kg_ident(*m)
            kg_breaks(*m)
            if annotation != "shader" && !sh_stage_name(&annotation) {
                kg_error(*m, (kc_english() ? "Unknown shader attribute @{annotation}" : "Неизвестный атрибут шейдера @{annotation}"))
                break
            }
        }
        if kg_eat(*m, LexKind.KwStruct) && (annotation == "" || annotation == "shader") {
            kg_struct(*m, annotation == "shader")
        } else if kg_eat(*m, LexKind.KwFun) && annotation != "shader" {
            kg_function(*m, &annotation)
        } else {
            kg_error(*m, (kc_english() ? "Shader modules allow struct, fun, @shader, @vertex, @fragment and @compute" : "В модуле шейдеров допустимы struct, fun, @shader, @vertex, @fragment и @compute"))
        }
        if kg_kind(m) != LexKind.EOF && !kg_eat(*m, LexKind.Semi) {
            kg_error(*m, (kc_english() ? "Expected the end of the shader declaration" : "Ожидался конец объявления шейдера"))
        }
    }
}
