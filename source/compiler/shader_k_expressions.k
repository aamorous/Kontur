fun kg_sample(m: *KgModule, g: *KgBody, name: &string, args: &list[KgValue]) -> KgValue {
    size := name == "texture_size"
    fetch := name == "texel_fetch"
    grad := name == "sample_grad"
    if args.len < 2 || !kg_resource(args[0].ty) || args[0].ty == "sampler" {
        kg_error(*m, (kc_english() ? "{name}: expected a texture and coordinates" : "{name}: нужна текстура и координаты"))
        return {}
    }
    texture := args[0].ty.clone()
    paired := args[1].ty == "sampler"
    g.default_sampler = g.default_sampler || !paired
    base := paired ? 2 : 1
    expected := grad ? 3 : name == "sample" || size ? 1 : 2
    if args.len != base + expected {
        kg_error(*m, (kc_english() ? "{name}: incorrect argument count" : "{name}: неправильное число аргументов"))
        return {}
    }
    if size || fetch {
        lod := args.len - 1
        if !args[lod].literal || args[lod].ty != "i32" || args[lod].code != "0" {
            kg_error(*m, (kc_english() ? "{name}: specify level 0 for direct texture access" : "{name}: для прямого доступа к текстуре укажите уровень 0"))
            return {}
        }
    }
    if !size {
        coords := texture == "texture2D" ? "vec2" : "vec3"
        if (fetch && texture == "textureCube") || args[base].ty != (fetch ? "i{coords}" : coords.clone()) || args[base].count != 0 {
            kg_error(*m, (kc_english() ? "{name}: invalid coordinate type for {texture}" : "{name}: неверный тип координат для {texture}"))
            return {}
        }
    }
    implicit := name == "sample" || name == "sample_bias"
    if implicit {
        g.fragment_only = true
        g.implicit_filter = true
    }
    api := fetch ? "texelFetch" : size ? "textureSize" : grad ? "textureGrad" : name == "sample_lod" ? "textureLod" : "texture"
    sampler_type := texture == "textureCube" ? "samplerCube" : texture == "texture2DArray" ? "sampler2DArray" : "sampler2D"
    filter := paired ? args[1].code.clone() : "ku_default_sampler"
    arguments := "{sampler_type}({args[0].code}, {filter})"
    if fetch {
        coord := args[base].ty.clone()
        arguments = "{arguments}, clamp({args[base].code}, {coord}(0), textureSize({arguments}, 0) - {coord}(1)), 0"
    } else {
        for i in base..args.len {
            kg_append(*arguments, args[i].code)
        }
    }
    output: string = size ? (texture == "texture2DArray" ? "ivec3" : "ivec2") : "vec4"
    return KgValue{ty: output, code: "{api}({arguments})"}
}

fun kg_intrinsic(m: *KgModule, g: *KgBody, name: &string, args: &list[KgValue]) -> KgValue {
    minimum, maximum := 1, 1
    output: string
    api := name.clone()
    switch name {
    case "sample", "sample_lod", "sample_grad", "sample_bias", "texture_size", "texel_fetch":
        return kg_sample(*m, *g, name, args)
    case "ddx", "ddy", "fwidth":
        api = name == "ddx" ? "dFdx" : name == "ddy" ? "dFdy" : "fwidth"
        g.fragment_only = true
    case "sin", "cos", "tan", "asin", "acos", "abs", "sign", "floor", "round", "ceil", "trunc", "fract", "normalize",
        "exp", "exp2", "sqrt", "inversesqrt", "log", "log2", "radians", "degrees", "transpose", "inverse":
        minimum = 1
    case "determinant", "length":
        output = "f32"
    case "dot", "distance":
        minimum, maximum, output = 2, 2, "f32"
    case "atan":
        maximum = 2
    case "min", "max", "pow", "mod", "cross", "reflect", "step":
        minimum, maximum = 2, 2
    case "clamp", "mix", "smoothstep", "refract", "faceforward":
        minimum, maximum = 3, 3
    case "all", "any":
        output = "bool"
    default:
        kg_error(*m, (kc_english() ? "Function {name} is unavailable on the GPU" : "Функция {name} недоступна на GPU"))
        return {}
    }
    if args.len < minimum || args.len > maximum {
        kg_error(*m, (kc_english() ? "Incorrect argument count for {name}" : "Неверное число аргументов {name}"))
        return {}
    }
    if output.len == 0 {
        index := name == "step" ? 1 : name == "smoothstep" ? 2 : 0
        output = args[index].ty.clone()
    }
    code: string
    for arg in &args {
        if !kg_value_type(arg.ty) || arg.count != 0 {
            kg_error(*m, (kc_english() ? "{name}: expected a scalar, vector or matrix" : "{name}: требуется скаляр, вектор или матрица"))
        }
        if arg.literal && arg.ty == "i32" && kg_component(&output) == "f32" {
            kg_append(*code, "float({arg.code})")
        } else {
            kg_append(*code, arg.code)
        }
    }
    return KgValue{ty: output, code: "{api}({code})"}
}

fun kg_constructor(m: *KgModule, g: *KgBody, ty: &string, args: *list[KgValue], keys: &list[string]) -> KgValue {
    code: string
    if record := m.types.get(ty) {
        kg_use(*g, record)
        fields := m.records[record].fields.clone()
        seen: map[string, int]
        for i in 0..keys.len {
            if keys[i].len == 0 || seen.has(keys[i]) {
                kg_error(*m, (kc_english() ? "Specify each field of {ty} once by name" : "Для {ty} укажите поля по именам, без повторов"))
                return {}
            }
            seen[keys[i].clone()] = i
        }
        found := 0
        for f in &fields {
            if index := seen.get(f.name) {
                kg_match(*m, *args[index], f.ty)
                kg_append(*code, args[index].code)
                found += 1
            } else if f.role == "position" || (f.role == "" && f.name == "position" && f.ty == "vec4") {
                kg_error(*m, (kc_english() ? "{ty} is missing position {f.name}" : "В {ty} не задана позиция {f.name}"))
                return {}
            } else {
                kg_append(*code, kg_zero(*m, f.ty))
            }
        }
        if found != keys.len {
            kg_error(*m, (kc_english() ? "Unknown field {ty}" : "Неизвестное поле {ty}"))
        }
    } else {
        if !kg_value_type(ty) {
            kg_error(*m, (kc_english() ? "Unknown type {ty}" : "Неизвестный тип {ty}"))
            return {}
        }
        if args.len == 0 {
            return KgValue{ty: ty.clone(), code: kg_zero(*m, ty)}
        }
        if kg_scalar(ty) && args.len != 1 {
            kg_error(*m, (kc_english() ? "Conversion to {ty} requires one argument" : "Преобразование в {ty} требует один аргумент"))
        }
        for i in 0..args.len {
            if keys[i].len != 0 || args[i].count != 0 || !kg_value_type(args[i].ty) {
                kg_error(*m, (kc_english() ? "Invalid constructor argument for {ty}" : "Некорректный аргумент конструктора {ty}"))
                return {}
            }
            kg_append(*code, args[i].code)
        }
    }
    return KgValue{ty: ty.clone(), code: "{kg_gl_type(ty)}({code})"}
}

fun kg_call(m: *KgModule, g: *KgBody, name: &string, literal: bool) -> KgValue {
    args: list[KgValue]
    keys: list[string]
    end := literal ? LexKind.RBrace : LexKind.RParen
    kg_breaks(*m)
    for !m.failed && kg_kind(m) != end {
        key: string
        if literal && kg_kind(m) == LexKind.Ident && kg_kind(m, 1) == LexKind.Colon {
            key = kg_ident(*m)
            m.at += 1
        }
        keys.push(key)
        args.push(kg_expr(*m, *g))
        if args.len > 128 {
            kg_error(*m, (kc_english() ? "Too many shader arguments" : "Слишком много аргументов в шейдере"))
        }
        kg_breaks(*m)
        if !kg_eat(*m, LexKind.Comma) {
            break
        }
        kg_breaks(*m)
    }
    kg_require(*m, end, literal ? "}" : ")")
    if m.failed {
        return {}
    }
    if literal || kg_scalar(name) {
        return kg_constructor(*m, *g, name, *args, &keys)
    }
    if id := m.names.get(name) {
        if m.functions[id].stage != "" || args.len != m.functions[id].args.len {
            kg_error(*m, (kc_english() ? "Cannot call a stage as a helper or incorrect argument count for {name}" : "Нельзя вызвать стадию как помощник или нарушено число аргументов {name}"))
            return {}
        }
        values: string
        for i in 0..args.len {
            expected := m.functions[id].args[i].ty.clone()
            kg_match(*m, *args[i], &expected)
            kg_append(*values, args[i].code)
        }
        g.calls.push(id)
        g.repeats.push(g.trips)
        return KgValue{ty: m.functions[id].result_type.clone(), code: "kf_{name}({values})"}
    }
    return kg_intrinsic(*m, *g, name, &args)
}

fun kg_primary(m: *KgModule, g: *KgBody) -> KgValue {
    kind := kg_kind(m)
    word := kg_word(m)
    if kind == LexKind.Minus || kind == LexKind.Plus || kind == LexKind.Bang || kind == LexKind.Tilde {
        m.at += 1
        item := kg_expr(*m, *g, 6)
        item.write = false
        item.code = "({word}{item.code})"
        if kind == LexKind.Minus && item.bounded {
            item.lo, item.hi = -item.hi, -item.lo
        }
        if kind == LexKind.Bang && item.ty != "bool" {
            kg_error(*m, (kc_english() ? "Operator ! requires bool" : "Операция ! требует bool"))
        }
        if kind == LexKind.Tilde {
            item.bounded, item.literal = false, false
        }
        return item
    }
    if kg_eat(*m, LexKind.LParen) {
        v := kg_expr(*m, *g)
        kg_require(*m, LexKind.RParen, ")")
        return v
    }
    if kind == LexKind.Int {
        number := kg_decimal(*m, 2147483647)
        return KgValue{ty: "i32", code: "{number}", literal: true, bounded: true, lo: number, hi: number}
    }
    if kg_eat(*m, LexKind.Float) {
        for i in 0..word.len {
            c := word[i]
            if !digit(c) && c != '.' && c != '+' && c != '-' && c != 'e' && c != 'E' {
                kg_error(*m, (kc_english() ? "Invalid f32 literal" : "Недопустимый литерал f32"))
                return {}
            }
        }
        return KgValue{ty: "f32", code: word}
    }
    if kg_eat(*m, LexKind.KwTrue) || kg_eat(*m, LexKind.KwFalse) {
        return KgValue{ty: "bool", code: word}
    }
    name := kg_ident(*m)
    if name == "shader" && kg_eat(*m, LexKind.Dot) {
        name = "shader.{kg_ident(*m)}"
    }
    if kg_eat(*m, LexKind.LParen) {
        return kg_call(*m, *g, &name, false)
    }
    if (m.types.has(&name) || kg_value_type(&name)) && kg_eat(*m, LexKind.LBrace) {
        return kg_call(*m, *g, &name, true)
    }
    return kg_lookup(*m, g, &name)
}

// The precedence table is shared with CPU expressions. The GPU only accepts
// operations with a defined lowering and whitelisted, side-effect-free calls.
fun kg_expr(m: *KgModule, g: *KgBody, minimum: int = 1) -> KgValue {
    if m.failed || g.depth >= 64 {
        kg_error(*m, (kc_english() ? "Shader expression nested too deeply" : "Слишком глубокое выражение в шейдере"))
        return {}
    }
    g.depth += 1
    defer g.depth -= 1
    v := kg_primary(*m, *g)
    ops := 0
    for !m.failed {
        ops += 1
        if ops > 256 || v.code.len > 65536 {
            kg_error(*m, (kc_english() ? "Shader expression too large" : "Слишком большое выражение в шейдере"))
            break
        }
        if kg_eat(*m, LexKind.Dot) {
            field := kg_ident(*m)
            kg_member(*m, *v, &field)
            continue
        }
        if kg_eat(*m, LexKind.LBracket) {
            index := kg_expr(*m, *g)
            kg_require(*m, LexKind.RBracket, "]")
            kg_index(*m, *v, &index)
            continue
        }
        kind := kg_kind(m)
        priority := precedence(kind)
        if priority < minimum {
            break
        }
        if kind == LexKind.KwIn || kind == LexKind.PlusWrap || kind == LexKind.MinusWrap || kind == LexKind.StarWrap {
            kg_error(*m, (kc_english() ? "Unsupported shader operator" : "Оператор не поддерживается в шейдере"))
            break
        }
        op := kg_word(m)
        m.at += 1
        rhs := kg_expr(*m, *g, priority + 1)
        v = kg_binary(*m, v, &op, rhs)
    }
    if minimum == 1 && !m.failed && kg_eat(*m, LexKind.Question) {
        if v.ty != "bool" {
            kg_error(*m, (kc_english() ? "Condition must be bool" : "Условие должно быть типа bool"))
            return {}
        }
        left := kg_expr(*m, *g)
        kg_require(*m, LexKind.Colon, ":")
        right := kg_expr(*m, *g)
        if left.literal {
            kg_match(*m, *left, right.ty)
        } else {
            kg_match(*m, *right, left.ty)
        }
        return KgValue{ty: left.ty.take(), code: "({v.code} ? {left.code} : {right.code})"}
    }
    return v
}
