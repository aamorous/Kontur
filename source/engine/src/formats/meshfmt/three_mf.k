// 3MF Core: declared units, build items and recursive component transforms.
package meshfmt

import "std:zip"
import "std:xml"
import "std:strings"
import "std:math"

pub struct ThreeMf {
    pub parts: list[Part]
    pub millimeters_per_unit: f64
}

fun mf_number(d: &xml.Doc, node: int, name: &string) -> f64 or string {
    value := strings.parse_float(xml.attr(d, node, name))?
    if !(math.abs(value) <= 1e9) {
        return fail "3MF: неверная координата"
    }
    return ok value
}

fun mf_integer(d: &xml.Doc, node: int, name: &string, fallback: int = -1) -> int or string {
    value := xml.attr(d, node, name)
    if value == "" {
        return ok fallback
    }
    number := strings.parse_int(value)?
    if number < 0 {
        return fail "3MF: отрицательный индекс или id"
    }
    return ok number
}

fun mf_transform(text: &string) -> f64[12] or string {
    out := dxf_identity3()
    if text == "" {
        return ok out
    }
    fields := strings.fields(text)
    if fields.len != 12 {
        return fail "3MF: у преобразования должно быть 12 чисел"
    }
    for i in 0..12 {
        value := strings.parse_float(fields[i])?
        if !(math.abs(value) <= 1e9) {
            return fail "3MF: неверное преобразование"
        }
        // 3MF serializes the three columns, then translation.
        row := i % 3
        col := i / 3
        out[row * 4 + col] = value
    }
    return ok out
}

fun mf_color(d: &xml.Doc, pid, index: int, resources: &map[int, int]) -> vec4 or string {
    if pid < 0 {
        return ok Grey
    }
    resource := resources.get(pid) or return fail "3MF: отсутствует материал"
    tag := xml.name(d, resource)
    group := tag == "colorgroup" || tag.ends(":colorgroup")
    if tag != "basematerials" && !group {
        return fail "3MF: этот тип материала пока не поддерживается"
    }
    current := 0
    for child in &d.nodes[resource].children {
        child_tag := xml.name(d, child)
        if group ? !(child_tag == "color" || child_tag.ends(":color")) : child_tag != "base" {
            continue
        }
        if current == index {
            text := xml.attr(d, child, group ? "color" : "displaycolor")
            if text.len != 7 && text.len != 9 || !text.starts("#") {
                return fail "3MF: неверный цвет материала"
            }
            color: vec4 = {0, 0, 0, 1}
            for i in 0..(text.len - 1) / 2 {
                channel := 0
                for j in 0..2 {
                    c := int(text[1 + i * 2 + j])
                    digit := c >= 48 && c <= 57 ? c - 48 : c >= 65 && c <= 70 ? c - 55 : c >= 97 && c <= 102 ? c - 87 : -1
                    if digit < 0 {
                        return fail "3MF: неверный цвет материала"
                    }
                    channel = channel * 16 + digit
                }
                color[i] = f32(channel) / 255
            }
            return ok color
        }
        current += 1
    }
    return fail "3MF: индекс материала вне списка"
}

fun mf_object(d: &xml.Doc, object: int, resources: &map[int, int], transform: &f64[12], scale: f64, out: *list[Part], depth: int) -> void or string {
    if depth > 32 || out.len >= 4096 {
        return fail "3MF: цикл компонентов или слишком много экземпляров"
    }
    mesh := xml.child(d, object, "mesh")
    components := xml.child(d, object, "components")
    if (mesh >= 0) == (components >= 0) {
        return fail "3MF: объект должен содержать mesh или components"
    }
    if components >= 0 {
        for c in &d.nodes[components].children {
            if xml.name(d, c) != "component" {
                continue
            }
            if xml.has_attr(d, c, "p:path") {
                return fail "3MF: внешние компоненты Production Extension пока не поддерживаются"
            }
            target := resources.get((mf_integer(d, c, "objectid", -1)?)) or return fail "3MF: отсутствует компонент"
            mf_object(d, target, resources, dxf_compose3(transform, mf_transform(xml.attr(d, c, "transform"))?), scale, *out, depth + 1)?
        }
        return ok
    }
    vertices := xml.child(d, mesh, "vertices")
    triangles := xml.child(d, mesh, "triangles")
    if vertices < 0 || triangles < 0 {
        return fail "3MF: у mesh отсутствуют vertices/triangles"
    }
    part: Part = {name: xml
            .attr(d, object, "name", "3MF object")
            .clone(), color: mf_color(d, (mf_integer(d, object, "pid", -1)?), (mf_integer(d, object, "pindex", 0)?), resources)?}
    for v in &d.nodes[vertices].children {
        if xml.name(d, v) != "vertex" {
            continue
        }
        if part.pos.len >= 2000000 {
            return fail "3MF: слишком много вершин"
        }
        p: vec3 = {f32(mf_number(d, v, "x")?), f32(mf_number(d, v, "y")?), f32(mf_number(d, v, "z")?)}
        part.pos.push(dxf_transform3(p, transform, scale))
    }
    det := transform[0] * (transform[5] * transform[10] - transform[6] * transform[9]) - transform[1] * (transform[4] * transform[10] - transform[6] * transform[8]) + transform[2] * (transform[4] * transform[9] - transform[5] * transform[8])
    pieces: list[Part]
    colors: map[string, int]
    triangle_count := 0
    for t in &d.nodes[triangles].children {
        if xml.name(d, t) != "triangle" {
            continue
        }
        if triangle_count >= 2000000 {
            return fail "3MF: слишком много треугольников"
        }
        pid := (mf_integer(d, t, "pid", mf_integer(d, object, "pid", -1)?)?)
        p1 := (mf_integer(d, t, "p1", mf_integer(d, object, "pindex", 0)?)?)
        p2, p3 := (mf_integer(d, t, "p2", p1)?), (mf_integer(d, t, "p3", p1)?)
        if p1 != p2 || p1 != p3 {
            return fail "3MF: градиенты цвета по углам треугольника пока не поддерживаются"
        }
        color := mf_color(d, pid, p1, resources)?
        key := "{color.x}/{color.y}/{color.z}/{color.w}"
        slot := colors.get(key) or -1
        if slot < 0 {
            if pieces.len >= 128 || (pieces.len + 1) * part.pos.len > 4194304 {
                return fail "3MF: слишком много материалов или копий вершин"
            }
            slot = pieces.len
            pieces.push({name: part.name.clone(), color: color, pos: part.pos.clone()})
            colors[key] = slot
        }
        a, b, c := (mf_integer(d, t, "v1", -1)?), (mf_integer(d, t, "v2", -1)?), (mf_integer(d, t, "v3", -1)?)
        if a < 0 || b < 0 || c < 0 || a >= part.pos.len || b >= part.pos.len || c >= part.pos.len {
            return fail "3MF: неверный индекс треугольника"
        }
        pieces[slot].idx.push(u32(a))
        pieces[slot].idx.push(u32(det < 0 ? c : b))
        pieces[slot].idx.push(u32(det < 0 ? b : c))
        triangle_count += 1
    }
    for piece in &pieces {
        validate(piece)?
        out.push(piece.clone())
    }
    return ok
}

pub fun load_3mf(source, name: &string) -> ThreeMf or string {
    files := zip.read(source, limit: 128 * 1024 * 1024)?
    target := "3D/3dmodel.model".clone()
    for file in &files {
        if file.name == "_rels/.rels" {
            rel := xml.parse(file.data)?
            found := false
            for child in &rel.nodes[rel.root].children {
                if strings.ends(xml.attr(&rel, child, "Type"), "/3dmodel") {
                    if found {
                        return fail "3MF: несколько стартовых моделей"
                    }
                    target = xml.attr(&rel, child, "Target").clone()
                    if target.starts("/") {
                        target = target[1..].clone()
                    }
                    found = true
                }
            }
        }
    }
    for file in &files {
        if file.name != target {
            continue
        }
        d := xml.parse(file.data)?
        if xml.name(&d, d.root) != "model" || xml.attr(&d, d.root, "requiredextensions") != "" {
            return fail "3MF: неизвестная модель или обязательное расширение"
        }
        unit := xml.attr(&d, d.root, "unit", "millimeter")
        scale: f64 = 1
        switch unit {
        case "millimeter":
        case "micron":
            scale = 0.001
        case "centimeter":
            scale = 10
        case "meter":
            scale = 1000
        case "inch":
            scale = 25.4
        case "foot":
            scale = 304.8
        default:
            return fail "3MF: неизвестная единица {unit}"
        }
        root := xml.child(&d, d.root, "resources")
        build := xml.child(&d, d.root, "build")
        if root < 0 || build < 0 {
            return fail "3MF: нет resources/build"
        }
        resources: map[int, int]
        for node in &d.nodes[root].children {
            id := (mf_integer(&d, node, "id", -1)?)
            if id < 0 {
                continue
            }
            if resources.get(id) != none {
                return fail "3MF: повторный id ресурса"
            }
            resources[id] = node
        }
        out: list[Part]
        for item in &d.nodes[build].children {
            if xml.name(&d, item) != "item" {
                continue
            }
            object := resources.get((mf_integer(&d, item, "objectid", -1)?)) or return fail "3MF: отсутствует объект build"
            mf_object(&d, object, &resources, mf_transform(xml.attr(&d, item, "transform"))?, scale, *out, 0)?
        }
        if out.len == 0 {
            return fail "3MF: нет печатаемых объектов"
        }
        return ok {parts: out.take(), millimeters_per_unit: scale}
    }
    return fail "3MF: отсутствует стартовая модель"
}

pub fun read_3mf(source, name: &string) -> list[Part] or string {
    loaded := load_3mf(source, name)?
    return ok loaded.parts.take()
}
