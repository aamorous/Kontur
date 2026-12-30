fun kg_local(m: *KgModule, g: *KgBody, name: &string, value: KgValue) {
    for i in g.base..g.locals.len {
        if g.locals[i].name == name {
            kg_error(*m, (kc_english() ? "Variable {name} is already declared in this block" : "Переменная {name} уже объявлена в этом блоке"))
            return
        }
    }
    g.locals.push(KgLocal{name: name.clone(), value: value})
}

fun kg_init(m: *KgModule, g: *KgBody) {
    name := kg_ident(*m)
    field: KgField
    inferred := kg_eat(*m, LexKind.Define)
    if !inferred {
        kg_require(*m, LexKind.Colon, ":")
        kg_type(*m, *field)
        if field.role != "" || field.count != 0 || field.ty == "void" || kg_resource(field.ty) {
            kg_error(*m, (kc_english() ? "Invalid local type {field.ty} in shader" : "Недопустимый локальный тип {field.ty} в шейдере"))
            return
        }
        kg_known(*m, *g, field.ty)
    }
    value: KgValue
    if inferred || kg_eat(*m, LexKind.Assign) {
        value = kg_expr(*m, *g)
        if inferred {
            if value.count != 0 || value.ty == "void" || kg_resource(value.ty) {
                kg_error(*m, (kc_english() ? "Invalid local value {value.ty}" : "Недопустимое локальное значение {value.ty}"))
                return
            }
            field.ty = value.ty.clone()
        } else {
            kg_match(*m, *value, field.ty)
        }
    } else {
        value.code = kg_zero(*m, field.ty)
    }
    variable := "k_{g.locals.len}_{name}"
    g.code.push("{field.precision}{kg_gl_type(field.ty)} {variable} = {value.code};\n")
    kg_local(*m, *g, &name, KgValue{ty: field.ty.take(), code: variable, write: true})
}

fun kg_loop_bound(m: *KgModule) -> int {
    negative := kg_eat(*m, LexKind.Minus)
    n := kg_decimal(*m, 1048576)
    return negative ? -n : n
}

fun kg_end_scope(g: *KgBody, limit: int) {
    for g.locals.len > limit {
        _ = g.locals.pop()
    }
}

fun kg_loop(m: *KgModule, g: *KgBody) {
    name := kg_ident(*m)
    kg_require(*m, LexKind.KwIn, "in")
    first := kg_loop_bound(*m)
    closed := kg_eat(*m, LexKind.DotDotEq)
    if !closed {
        kg_require(*m, LexKind.DotDot, "..")
    }
    end := kg_loop_bound(*m) + (closed ? 1 : 0)
    count := end - first
    if count <= 0 || count > 4096 || g.trips * count > 65536 {
        kg_error(*m, (kc_english() ? "GPU loops require 1 to 4096 iterations and at most 65,536 iterations across nested loops" : "Цикл GPU должен иметь 1..4096 итераций и не более 65536 во вложенных циклах"))
        return
    }
    base := g.locals.len
    variable := "k_{base}_{name}"
    g.code.push("for (int {variable} = {first}; {variable} < {end}; ++{variable}) ")
    kg_local(*m, *g, &name, KgValue{ty: "i32", code: variable, bounded: true, lo: first, hi: end - 1})
    g.trips *= count
    g.loop_depth += 1
    _ = kg_block(*m, *g)
    g.loop_depth -= 1
    g.trips /= count
    kg_end_scope(*g, base)
}

fun kg_if(m: *KgModule, g: *KgBody) -> bool {
    exits := true
    for !m.failed {
        test := kg_expr(*m, *g)
        kg_match(*m, *test, "bool")
        g.code.push("if ({test.code}) ")
        yes := kg_block(*m, *g)
        exits = exits && yes
        after := m.at
        kg_breaks(*m)
        if !kg_eat(*m, LexKind.KwElse) {
            m.at = after
            return false
        }
        g.code.push("else ")
        if !kg_eat(*m, LexKind.KwIf) {
            no := kg_block(*m, *g)
            return exits && no
        }
    }
    return false
}

fun kg_return(m: *KgModule, g: *KgBody) {
    if g.result_type == "void" {
        g.code.push("return;\n")
        return
    }
    value: KgValue
    if kg_eat(*m, LexKind.LBrace) {
        ty := g.result_type.clone()
        value = kg_call(*m, *g, &ty, true)
    } else {
        value = kg_expr(*m, *g)
    }
    kg_match(*m, *value, g.result_type)
    g.code.push("return {value.code};\n")
}

fun kg_statement(m: *KgModule, g: *KgBody) -> bool {
    line := kg_line(m)
    g.code.push("#line {line}\n")
    if kg_eat(*m, LexKind.KwIf) {
        return kg_if(*m, *g)
    }
    if kg_eat(*m, LexKind.KwFor) {
        kg_loop(*m, *g)
        return false
    }
    if kg_eat(*m, LexKind.KwReturn) {
        kg_return(*m, *g)
        return true
    }
    if kg_word(m) == "discard" {
        m.at += 1
        g.fragment_only = true
        g.code.push("discard;\n")
        return true
    }
    if kg_kind(m) == LexKind.KwBreak || kg_kind(m) == LexKind.KwContinue {
        if g.loop_depth == 0 {
            kg_error(*m, (kc_english() ? "Jump outside a shader loop" : "Переход за пределами цикла шейдера"))
        }
        g.code.push("{kg_word(m)};\n")
        m.at += 1
        return false
    }
    if kg_kind(m) == LexKind.Ident && (kg_kind(m, 1) == LexKind.Define || kg_kind(m, 1) == LexKind.Colon) {
        kg_init(*m, *g)
        return false
    }
    place := kg_expr(*m, *g)
    if place.ty == "void" {
        g.code.push("{place.code};\n")
        return false
    }
    op := kg_word(m)
    if !place.write || place.count != 0 {
        kg_error(*m, (kc_english() ? "Only shader local variables can be modified" : "Можно изменять только локальную переменную шейдера"), line)
        return false
    }
    if op != "=" && op != "+=" && op != "-=" && op != "*=" && op != "/=" {
        kg_error(*m, (kc_english() ? "Expected an assignment in the shader" : "Ожидалось присваивание в шейдере"), line)
        return false
    }
    m.at += 1
    value := kg_expr(*m, *g)
    if op.len == 1 {
        kg_match(*m, *value, place.ty)
    } else {
        result := kg_binary(*m, place.clone(), op[0..1], value.clone())
        kg_match(*m, *result, place.ty)
    }
    g.code.push("{place.code} {op} {value.code};\n")
    return false
}

fun kg_block(m: *KgModule, g: *KgBody) -> bool {
    if g.nested >= 32 {
        kg_error(*m, (kc_english() ? "Shader nesting too deep" : "Слишком глубокая вложенность шейдера"))
        return false
    }
    kg_require(*m, LexKind.LBrace, "{{")
    g.code.push("{{\n")
    base, previous := g.locals.len, g.base
    if g.nested != 0 {
        g.base = base
    }
    g.nested += 1
    exits := false
    kg_breaks(*m)
    for !m.failed && kg_kind(m) != LexKind.RBrace {
        if kg_kind(m) == LexKind.EOF {
            kg_error(*m, (kc_english() ? "Unterminated shader body" : "Не закрыто тело шейдера"))
            break
        }
        g.work += g.trips
        if g.work > 1048576 || g.code.len > 1048576 {
            kg_error(*m, (kc_english() ? "Shader body size limit exceeded" : "Превышен предел размера тела шейдера"))
            break
        }
        terminated := kg_statement(*m, *g)
        exits = exits || terminated
        if kg_kind(m) != LexKind.RBrace && !kg_eat(*m, LexKind.Semi) {
            kg_error(*m, (kc_english() ? "Expected the end of a shader line" : "Ожидался конец строки в шейдере"))
        }
        kg_breaks(*m)
    }
    kg_require(*m, LexKind.RBrace, "}")
    g.nested -= 1
    g.base = previous
    kg_end_scope(*g, base)
    g.code.push("}\n")
    return exits
}

fun kg_check_function(m: *KgModule, id: int) -> KgBody {
    f := m.functions[id].clone()
    g := KgBody{result_type: f.result_type.clone(), trips: 1}
    m.at = f.body
    kg_known(*m, *g, f.result_type)
    args: string
    for arg in &f.args {
        kg_known(*m, *g, arg.ty)
        value := "ka_{arg.name}"
        kg_append(*args, "{arg.precision}{kg_gl_type(arg.ty)} {value}")
        writable := arg.role == "" && !kg_resource(arg.ty)
        kg_local(*m, *g, arg.name, KgValue{ty: arg.ty.clone(), code: value, write: writable})
    }
    g.code = "{f.precision}{kg_gl_type(f.result_type)} kf_{f.name}({args}) "
    if f.short {
        g.code.push("{{\n")
        kg_return(*m, *g)
        g.code.push("}\n")
    } else if !kg_block(*m, *g) && f.result_type != "void" {
        kg_error(*m, (kc_english() ? "{f.name}: some paths return no value" : "{f.name}: не все ветви возвращают значение"), f.line)
    }
    if m.at != f.end {
        kg_error(*m, (kc_english() ? "Unexpected continuation of function {f.name}" : "Неожиданное продолжение функции {f.name}"))
    }
    g.locals.clear()
    return g
}
