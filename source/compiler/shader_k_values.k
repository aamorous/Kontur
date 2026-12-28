// An expression is fully typed before emission. Only read-only data enters
// the shader. Lvalues originate in a local variable, never in a resource.
struct KgValue {
    ty, code: string
    count: int
    write, literal: bool
    bounded: bool
    lo, hi: int
}

struct KgLocal {
    name: string
    value: KgValue
}

struct KgBody {
    locals: list[KgLocal]
    calls, repeats: list[int]
    records: list[int]
    result_type, code: string
    depth, nested, loop_depth, trips, work, base: int
    fragment_only, implicit_filter, default_sampler: bool
}

fun kg_use(g: *KgBody, i: int) {
    for id in &g.records {
        if id == i {
            return
        }
    }
    g.records.push(i)
}

fun kg_known(m: *KgModule, g: *KgBody, ty: &string) {
    if kg_value_type(ty) || kg_resource(ty) || ty == "void" {
        return
    }
    if i := m.types.get(ty) {
        kg_use(*g, i)
    } else {
        kg_error(*m, "Тип {ty} недоступен в коде GPU")
    }
}

fun kg_zero(m: *KgModule, ty: &string, depth: int = 0) -> string {
    switch ty {
    case "bool":
        return "false"
    case "i32":
        return "0"
    case "u32":
        return "0u"
    case "f32":
        return "0.0"
    }
    if kg_matrix(ty) || kg_width(ty) != 0 {
        return "{ty}(0)"
    }
    r := m.types.get(ty) or -1
    if r < 0 || depth >= 12 {
        kg_error(*m, "Нельзя создать значение типа {ty} на GPU")
        return ""
    }
    code := "{kg_gl_type(ty)}("
    for i in 0..m.records[r].fields.len {
        if m.records[r].fields[i].count != 0 || code.len > 16384 {
            kg_error(*m, "Массивы полей разрешены только в uniform")
            return ""
        }
        if i > 0 {
            code.push(", ")
        }
        child := m.records[r].fields[i].ty.clone()
        code.push(kg_zero(*m, &child, depth + 1))
        if m.failed {
            return ""
        }
    }
    code.push(")")
    return code
}

fun kg_component(ty: &string) -> string {
    if kg_width(ty) == 0 {
        return ty.clone()
    }
    if ty[0] == 'u' {
        return "u32"
    }
    if ty[0] == 'i' {
        return "i32"
    }
    if ty[0] == 'b' {
        return "bool"
    }
    return "f32"
}

fun kg_match(m: *KgModule, value: *KgValue, wanted: &string) {
    if value.count != 0 {
        kg_error(*m, "Для массива шейдера требуется индекс")
        return
    }
    if value.ty == wanted {
        return
    }
    if value.literal && value.ty == "i32" {
        if wanted == "f32" {
            value.code = "float({value.code})"
            value.ty = "f32"
            return
        }
        if wanted == "u32" && value.lo >= 0 {
            value.code = "uint({value.code})"
            value.ty = "u32"
            return
        }
    }
    kg_error(*m, "Шейдер ожидает {wanted}, получен {value.ty}")
}

fun kg_lookup(m: *KgModule, g: &KgBody, name: &string) -> KgValue {
    index := g.locals.len
    for index > 0 {
        index -= 1
        if g.locals[index].name == name {
            return g.locals[index].value.clone()
        }
    }
    kg_error(*m, "Имя {name} не объявлено в шейдере. Передайте данные через uniform")
    return {}
}

fun kg_member(m: *KgModule, base: *KgValue, field: &string) {
    if base.count > 0 {
        kg_error(*m, "Перед чтением поля нужен индекс массива")
        return
    }
    base.bounded, base.literal = false, false
    if record := m.types.get(base.ty) {
        for f in &m.records[record].fields {
            if f.name == field {
                base.ty = f.ty.clone()
                base.count = f.count
                base.code.push(".f_{field}")
                return
            }
        }
    }
    width := kg_width(base.ty)
    if width == 0 || field.len == 0 || field.len > 4 {
        kg_error(*m, "У {base.ty} нет поля {field}")
        return
    }
    used, group := 0, -1
    for i in 0..field.len {
        lane := -1
        alphabet := "xyzwrgba"
        for j in 0..alphabet.len {
            if field[i] == alphabet[j] {
                lane = j
                break
            }
        }
        if lane < 0 || lane % 4 >= width || (group != -1 && group != lane / 4) {
            kg_error(*m, "У {base.ty} нет компонент {field}")
            return
        }
        group = lane / 4
        mask := 1 << (lane % 4)
        if (used & mask) != 0 {
            base.write = false
        }
        used |= mask
    }
    if field.len == 1 {
        base.ty = kg_component(base.ty)
    } else {
        prefix := base.ty[0] == 'v' ? "" : base.ty[0..1].clone()
        base.ty = "{prefix}vec{field.len}"
    }
    base.code.push(".{field}")
}

// Track ranges of induction variables. Dynamic indices saturate in the
// index's own signedness, so a negative index never wraps into an address.
fun kg_index(m: *KgModule, base: *KgValue, index: &KgValue) {
    extent := base.count
    if extent == 0 && kg_width(base.ty) != 0 {
        extent = kg_width(base.ty)
        base.ty = kg_component(base.ty)
    } else if extent == 0 && kg_matrix(base.ty) {
        extent = int(base.ty[3]) - 48
        base.ty = "vec{extent}"
    }
    if extent <= 0 || (index.ty != "i32" && index.ty != "u32") || index.count != 0 {
        kg_error(*m, "Индекс на GPU должен быть целым, объект — массивом, матрицей или вектором")
        return
    }
    if index.bounded {
        if index.lo < 0 || index.hi >= extent {
            kg_error(*m, "Индекс вне границ 0..{extent}")
            return
        }
        base.code.push("[{index.code}]")
    } else if index.ty == "u32" {
        base.code.push("[min({index.code}, {extent - 1}u)]")
    } else {
        base.code.push("[clamp({index.code}, 0, {extent - 1})]")
    }
    base.count = 0
    base.bounded, base.literal = false, false
}

fun kg_binary(m: *KgModule, lhs: KgValue, op: &string, rhs: KgValue) -> KgValue {
    if lhs.count != 0 || rhs.count != 0 || !kg_value_type(lhs.ty) || !kg_value_type(rhs.ty) {
        kg_error(*m, "Оператор {op} неприменим к {lhs.ty} и {rhs.ty}")
        return {}
    }
    if lhs.literal && rhs.ty != "bool" && !kg_matrix(rhs.ty) {
        kg_match(*m, *lhs, kg_component(rhs.ty))
    }
    if rhs.literal && lhs.ty != "bool" && !kg_matrix(lhs.ty) {
        kg_match(*m, *rhs, kg_component(lhs.ty))
    }
    result := lhs.ty.clone()
    if op == "&&" || op == "||" {
        if lhs.ty != "bool" || rhs.ty != "bool" {
            kg_error(*m, "Логическая операция ожидает bool")
        }
    } else if op == "==" || op == "!=" || op == "<" || op == ">" || op == "<=" || op == ">=" {
        if lhs.ty != rhs.ty || (!kg_scalar(lhs.ty) && op != "==" && op != "!=") {
            kg_error(*m, "Несовместимое сравнение {lhs.ty} {op} {rhs.ty}")
        }
        result = "bool"
    } else if lhs.ty == "bool" || rhs.ty == "bool" {
        kg_error(*m, "Арифметика с bool не разрешена")
    } else if op == "*" && kg_matrix(lhs.ty) && kg_width(rhs.ty) != 0 {
        result = rhs.ty.clone()
    } else if lhs.ty != rhs.ty {
        if kg_scalar(lhs.ty) && (kg_component(rhs.ty) == lhs.ty || kg_matrix(rhs.ty)) {
            result = rhs.ty.clone()
        } else if !(kg_scalar(rhs.ty) && (kg_component(lhs.ty) == rhs.ty || kg_matrix(lhs.ty))) &&
        !(op == "*" && kg_width(lhs.ty) > 0 && kg_matrix(rhs.ty)) {
            kg_error(*m, "Разные типы {lhs.ty} и {rhs.ty} в операции {op}")
        }
    }
    if (op == "/" || op == "%") && (kg_component(rhs.ty) == "i32" || kg_component(rhs.ty) == "u32") && (!rhs.bounded || rhs.lo <= 0) {
        kg_error(*m, "Делитель при целочисленном делении на GPU должен быть заведомо положительным")
    }
    if (op == "<<" || op == ">>") && (!rhs.bounded || rhs.lo < 0 || rhs.hi > 31) {
        kg_error(*m, "Сдвиг на GPU должен быть в границах 0..31")
    }
    return KgValue{ty: result, code: "({lhs.code} {op} {rhs.code})"}
}

fun kg_append(code: *string, part: &string) {
    if code.len > 0 {
        code.push(", ")
    }
    code.push(part)
}
