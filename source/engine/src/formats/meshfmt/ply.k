package meshfmt

import "std:binary"
import "std:crypto"
import "std:math"
import "std:strings"

const PlyLimit: int = 2000000
const PlyHeaderLimit: int = 256 * 1024
const PlyFileLimit: int = 128 * 1024 * 1024

enum PlyType {
    Missing
    Char
    Uchar
    Short
    Ushort
    Int
    Uint
    Float
    Double
}

struct PlyProperty {
    name: string
    value: PlyType
    count: PlyType
}

struct PlyBody {
    name: string
    vertices, faces: int
    normals: bool
}

struct PlyHeader {
    binary: bool
    offset, vertices, faces: int
    vertex_properties, face_properties: list[PlyProperty]
    bodies: list[PlyBody]
}

fun ply_type(name: &string) -> PlyType {
    switch name {
    case "char", "int8":
        return PlyType.Char
    case "uchar", "uint8":
        return PlyType.Uchar
    case "short", "int16":
        return PlyType.Short
    case "ushort", "uint16":
        return PlyType.Ushort
    case "int", "int32":
        return PlyType.Int
    case "uint", "uint32":
        return PlyType.Uint
    case "float", "float32":
        return PlyType.Float
    case "double", "float64":
        return PlyType.Double
    }
    return PlyType.Missing
}

fun ply_integer(kind: PlyType) -> bool {
    return kind != PlyType.Missing && kind != PlyType.Float && kind != PlyType.Double
}

fun ply_size(kind: PlyType) -> int {
    switch kind {
    case PlyType.Char, PlyType.Uchar:
        return 1
    case PlyType.Short, PlyType.Ushort:
        return 2
    case PlyType.Double:
        return 8
    default:
        return 4
    }
}

fun ply_positive(text: &string) -> int or string {
    amount := strings.parse_int(text) or return fail "PLY: неверное количество элементов"
    if amount <= 0 || amount > PlyLimit {
        return fail "PLY: необходимо от 1 до 2 000 000 вершин и граней"
    }
    return ok amount
}

fun ply_property(fields: &list[string]) -> PlyProperty or string {
    out: PlyProperty
    if fields.len == 3 {
        out = {name: fields[2].clone(), value: ply_type(fields[1])}
    }
    else if fields.len == 5 && fields[1] == "list" {
        out = {name: fields[4].clone(), count: ply_type(fields[2]), value: ply_type(fields[3])}
        if !ply_integer(out.count) {
            return fail "PLY: неверный тип размера списка"
        }
    }
    else {
        return fail "PLY: неверное объявление свойства"
    }
    if out.value == PlyType.Missing {
        return fail "PLY: неизвестный тип свойства"
    }
    return ok out
}

fun ply_add_property(properties: *list[PlyProperty], property: PlyProperty) -> void or string {
    if properties.len >= 64 {
        return fail "PLY: слишком много свойств элемента"
    }
    for previous in &properties {
        if previous.name == property.name {
            return fail "PLY: повторное свойство {property.name}"
        }
    }
    properties.push(property.take())
    return ok
}

fun ply_vertex_flags(properties: &list[PlyProperty]) -> int {
    flags := 0
    for p in &properties {
        switch p.name {
        case "x":
            flags |= 1
        case "y":
            flags |= 2
        case "z":
            flags |= 4
        case "nx":
            flags |= 8
        case "ny":
            flags |= 16
        case "nz":
            flags |= 32
        }
    }
    return flags
}

fun ply_header(data: &string) -> PlyHeader or string {
    out: PlyHeader
    element := 0
    format_seen, magic_seen := false, false
    at := 0
    for at < data.len && at < PlyHeaderLimit {
        first := at
        for at < data.len && at < PlyHeaderLimit && data[at] != 10 {
            at += 1
        }
        if at == data.len || at == PlyHeaderLimit {
            break
        }
        fields := strings.fields(data[first..at])
        at += 1
        if !magic_seen {
            if fields.len != 1 || fields[0] != "ply" {
                return fail "PLY: отсутствует сигнатура"
            }
            magic_seen = true
            continue
        }
        if fields.len == 0 {
            continue
        }
        switch fields[0] {
        case "format":
            if format_seen || fields.len != 3 || fields[2] != "1.0" || (fields[1] != "ascii" && fields[1] != "binary_little_endian") {
                return fail "PLY: поддерживаются ASCII и binary little-endian версии 1.0"
            }
            out.binary = fields[1] == "binary_little_endian"
            format_seen = true
        case "comment":
            if fields.len >= 2 && fields[1] == "kontur_body" {
                if fields.len != 6 || out.bodies.len >= 4096 || (fields[4] != "0" && fields[4] != "1") {
                    return fail "PLY: неверное описание детали Kontur"
                }
                name := fields[5] == "-" ? "".clone() : crypto.unbase64(fields[5])?
                out.bodies.push({name: name.take(), vertices: (ply_positive(fields[2])?), faces: (ply_positive(fields[3])?), normals: fields[4] == "1"})
            }
        case "obj_info":
        case "element":
            if fields.len != 3 {
                return fail "PLY: неверное объявление элемента"
            }
            if fields[1] == "vertex" && element == 0 {
                element = 1
                out.vertices = ply_positive(fields[2])?
            }
            else if fields[1] == "face" && element == 1 {
                element = 2
                out.faces = ply_positive(fields[2])?
            }
            else {
                return fail "PLY: ожидаются элементы vertex и face в этом порядке"
            }
        case "property":
            p := ply_property(&fields)?
            if element == 1 && p.count == PlyType.Missing {
                ply_add_property(*out.vertex_properties, p.take())?
            }
            else if element == 2 {
                ply_add_property(*out.face_properties, p.take())?
            }
            else {
                return fail "PLY: поддерживаются только скалярные свойства вершин"
            }
        case "end_header":
            if !format_seen || element != 2 {
                return fail "PLY: отсутствуют формат или грани"
            }
            if (ply_vertex_flags(out.vertex_properties) & 7) != 7 {
                return fail "PLY: требуются координаты x, y, z"
            }
            out.offset = at
            indices_found := false
            for p in &out.face_properties {
                if (p.name == "vertex_indices" || p.name == "vertex_index") && p.count != PlyType.Missing && ply_integer(p.value) {
                    indices_found = true
                }
            }
            if indices_found {
                return ok out
            }
            return fail "PLY: отсутствует целочисленный список индексов граней"
        default:
            return fail "PLY: неизвестная строка заголовка"
        }
    }
    return fail "PLY: отсутствует end_header или заголовок слишком большой"
}

fun ply_binary_number(data: &string, at: int, kind: PlyType) -> f64 or string {
    switch kind {
    case PlyType.Char:
        return ok f64(data[at] as i8)
    case PlyType.Uchar:
        return ok f64(data[at])
    case PlyType.Short:
        return ok f64((binary.read_u16_le(data, at)?) as i16)
    case PlyType.Ushort:
        return ok f64(binary.read_u16_le(data, at)?)
    case PlyType.Int:
        return ok f64(binary.read_i32_le(data, at)?)
    case PlyType.Uint:
        return ok f64(binary.read_u32_le(data, at)?)
    case PlyType.Float:
        return ok f64(binary.read_f32_le(data, at)?)
    default:
        return binary.read_f64_le(data, at)
    }
}

fun ply_number(data: &string, at: *int, kind: PlyType, binary_mode: bool) -> f64 or string {
    if binary_mode {
        size := ply_size(kind)
        if data.len - at < size {
            return fail "PLY: файл обрывается внутри элемента"
        }
        value := ply_binary_number(data, at, kind)?
        at += size
        return ok value
    }
    for at < data.len && data[at] <= 32 {
        at += 1
    }
    first := at
    for at < data.len && data[at] > 32 && at - first < 64 {
        at += 1
    }
    if at == first || (at < data.len && data[at] > 32) {
        return fail "PLY: пустое или слишком длинное число"
    }
    token := data[first..at]
    if !ply_integer(kind) {
        return strings.parse_float(token)
    }
    value := strings.parse_int(token) or return fail "PLY: ожидалось целое число"
    lo, hi: i64 = -2147483648, 2147483647
    switch kind {
    case PlyType.Char:
        lo, hi = -128, 127
    case PlyType.Uchar:
        lo, hi = 0, 255
    case PlyType.Short:
        lo, hi = -32768, 32767
    case PlyType.Ushort:
        lo, hi = 0, 65535
    case PlyType.Uint:
        lo, hi = 0, 4294967295
    default:
    }
    if i64(value) < lo || i64(value) > hi {
        return fail "PLY: целое число вне диапазона свойства"
    }
    return ok f64(value)
}

fun ply_vertex(data: &string, at: *int, header: &PlyHeader) -> (vec3, vec3, vec4) or string {
    point, normal: vec3
    color := Grey
    for p in &header.vertex_properties {
        value := ply_number(data, *at, p.value, header.binary)?
        switch p.name {
        case "x":
            point.x = f32(value)
        case "y":
            point.y = f32(value)
        case "z":
            point.z = f32(value)
        case "nx":
            normal.x = f32(value)
        case "ny":
            normal.y = f32(value)
        case "nz":
            normal.z = f32(value)
        case "red", "green", "blue", "alpha":
            channel := p.name == "red" ? 0 : p.name == "green" ? 1 : p.name == "blue" ? 2 : 3
            maximum: f64 = ply_integer(p.value) ? 255 : 1
            if !(value >= 0 && value <= maximum) {
                return fail "PLY: канал цвета вне диапазона"
            }
            color[channel] = f32(value / maximum)
        }
    }
    return ok (point, normal, color)
}

fun ply_face(data: &string, at: *int, header: &PlyHeader, first, vertices: int, indices: *list[u32]) -> void or string {
    index_list := false
    for p in &header.face_properties {
        if p.count == PlyType.Missing {
            _ = ply_number(data, *at, p.value, header.binary)?
            continue
        }
        count := ply_number(data, *at, p.count, header.binary)?
        if p.name != "vertex_index" && p.name != "vertex_indices" {
            if count < 0 || count > 255 {
                return fail "PLY: слишком длинный дополнительный список свойств грани"
            }
            for _ in 0..int(count) {
                _ = ply_number(data, *at, p.value, header.binary)?
            }
            continue
        }
        if index_list || count != 3 {
            return fail "PLY: требуются треугольные грани, выполните триангуляцию при экспорте"
        }
        index_list = true
        for _ in 0..3 {
            index := ply_number(data, *at, p.value, header.binary)?
            if index < f64(first) || index >= f64(first + vertices) {
                return fail "PLY: индекс грани вне списка вершин детали"
            }
            indices.push(u32(int(index) - first))
        }
    }
    return ok
}

pub fun read_ply(data, name: &string) -> list[Part] or string {
    if data.len > PlyFileLimit {
        return fail "PLY: файл больше 128 МБ"
    }
    header := ply_header(data)?
    normals := (ply_vertex_flags(header.vertex_properties) & 56) == 56
    if header.bodies.len == 0 {
        header.bodies.push({name: name.clone(), vertices: header.vertices, faces: header.faces, normals: normals})
    }
    vertices, faces := 0, 0
    for body in &header.bodies {
        vertices += body.vertices
        faces += body.faces
        if vertices > header.vertices || faces > header.faces || (body.normals && !normals) {
            return fail "PLY: описание деталей не соответствует сетке"
        }
    }
    if vertices != header.vertices || faces != header.faces {
        return fail "PLY: описание деталей не покрывает сетку"
    }
    at := header.offset
    parts: list[Part]
    for body in &header.bodies {
        part: Part = {name: body.name.clone()}
        sum: f64[4]
        for _ in 0..body.vertices {
            point, normal, color := ply_vertex(data, *at, &header)?
            part.pos.push(point)
            if body.normals {
                part.nrm.push(normal)
            }
            for i in 0..4 {
                sum[i] += f64(color[i])
            }
        }
        for i in 0..4 {
            part.color[i] = f32(sum[i] / f64(body.vertices))
        }
        parts.push(part.take())
    }
    first := 0
    for i, part in *parts {
        for _ in 0..header.bodies[i].faces {
            ply_face(data, *at, &header, first, part.pos.len, *part.idx)?
        }
        validate(part)?
        first += part.pos.len
    }
    if !header.binary {
        for at < data.len && data[at] <= 32 {
            at += 1
        }
    }
    if at != data.len {
        return fail "PLY: лишние данные после граней"
    }
    return ok parts
}

pub fun write_ply(parts: &list[Part], turn: fun(&vec3) -> vec3) -> string or string {
    if parts.len == 0 || parts.len > 4096 {
        return fail "PLY: необходимо от 1 до 4096 деталей"
    }
    out := "ply\nformat binary_little_endian 1.0\ncomment Kontur PLY: millimeters, Z-up\n".clone()
    vertices, faces := 0, 0
    for part in &parts {
        validate(part)?
        vertices += part.pos.len
        faces += part.idx.len / 3
        if vertices > PlyLimit || faces > PlyLimit || part.name.len > PlyHeaderLimit {
            return fail "PLY: сетка или имя детали слишком большие"
        }
        name := part.name == "" ? "-".clone() : crypto.base64(part.name)
        out.push("comment kontur_body {part.pos.len} {part.idx.len / 3} {part.nrm.len != 0 ? 1 : 0} {name}\n")
        if out.len > PlyHeaderLimit - 512 {
            return fail "PLY: имена деталей не помещаются в заголовок"
        }
    }
    out.push("element vertex {vertices}\nproperty float x\nproperty float y\nproperty float z\nproperty float nx\nproperty float ny\nproperty float nz\nproperty uchar red\nproperty uchar green\nproperty uchar blue\nproperty uchar alpha\nelement face {faces}\nproperty list uchar uint vertex_indices\nend_header\n")
    for part in &parts {
        color: u8[4]
        for i in 0..4 {
            color[i] = u8(math.round(math.clamp(part.color[i], f32(0), f32(1)) * 255))
        }
        for i, point in &part.pos {
            p := turn(point)
            normal := part.nrm.len == 0 ? vec3{} : turn(part.nrm[i])
            if !finite(p) || !finite(normal) {
                return fail "PLY: преобразование дало неконечную координату или нормаль"
            }
            put_vec3(*out, p)
            put_vec3(*out, normal)
            for channel in &color {
                out.push(channel)
            }
        }
    }
    first := 0
    for part in &parts {
        for t in 0..part.idx.len / 3 {
            out.push(u8(3))
            for corner in 0..3 {
                put_u32(*out, u32(first) + part.idx[t * 3 + corner])
            }
        }
        first += part.pos.len
    }
    return ok out
}
