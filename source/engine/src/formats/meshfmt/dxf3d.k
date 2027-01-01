// ASCII DXF surfaces retain XYZ. This is independent of sheet projection.
package meshfmt

import "std:strings"
import "std:math"

pub struct DxfMesh {
    pub parts: list[Part]
    pub omitted_solids, omitted_entities, omitted_degenerate_triangles: int
}

struct DxfPair3 {
    code: int
    value: string
}

struct DxfEntity3 {
    kind: string
    fields: list[DxfPair3]
}

fun dxf_value3(e: &DxfEntity3, code: int, fallback: &string = "") -> &string {
    for p in &e.fields {
        if p.code == code {
            return p.value
        }
    }
    return fallback
}

fun dxf_number3(e: &DxfEntity3, code: int, fallback: f64 = 0) -> f64 or string {
    text := dxf_value3(e, code)
    if text == "" {
        return ok fallback
    }
    value := strings.parse_float(text)?
    if !(math.abs(value) <= 1e12) {
        return fail "DXF 3D: неверное число"
    }
    return ok value
}

fun dxf_integer3(e: &DxfEntity3, code: int, fallback: int = 0) -> int or string {
    text := dxf_value3(e, code)
    return text == "" ? ok fallback : strings.parse_int(text)
}

fun dxf_point3(e: &DxfEntity3, code: int = 10) -> vec3 or string {
    return ok {f32(dxf_number3(e, code)?), f32(dxf_number3(e, code + 10)?), f32(dxf_number3(e, code + 20)?)}
}

fun dxf_entities3(source: &string) -> list[DxfEntity3] or string {
    if source.len > 64 * 1024 * 1024 || source.starts("AutoCAD Binary DXF") {
        return fail "DXF 3D: нужен ASCII DXF размером до 64 МиБ"
    }
    lines := strings.split(source, "\n")
    out: list[DxfEntity3]
    i := 0
    for i + 1 < lines.len {
        code := strings.parse_int(strings.trim(lines[i]))?
        value := strings.trim(lines[i + 1])
        if code == 0 {
            out.push({kind: value.clone()})
        } else if out.len > 0 {
            out[out.len - 1].fields.push({code: code, value: value.clone()})
        }
        i += 2
    }
    return ok out
}

// The transform is row-major 3x4. DXF insert translation/rotation/scale are
// composed before vertices are stored; mirrored placements reverse winding.
fun dxf_identity3() -> f64[12] {
    return {
        1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0
    }
}

fun dxf_compose3(a, b: &f64[12]) -> f64[12] {
    c: f64[12]
    for r in 0..3 {
        for col in 0..4 {
            c[r * 4 + col] = col == 3 ? a[r * 4 + 3] : 0
            for k in 0..3 {
                c[r * 4 + col] += a[r * 4 + k] * b[k * 4 + col]
            }
        }
    }
    return c
}

fun dxf_transform3(p: &vec3, m: &f64[12], scale: f64) -> vec3 {
    out: vec3
    for r in 0..3 {
        out[r] = f32((m[r * 4] * f64(p.x) + m[r * 4 + 1] * f64(p.y) + m[r * 4 + 2] * f64(p.z) + m[r * 4 + 3]) * scale)
    }
    return out
}

fun dxf_face3(part: *Part, points: &list[vec3], matrix: &f64[12], scale: f64) -> int or string {
    if points.len < 3 || points.len > 4 || part.pos.len > 2000000 - points.len {
        return fail "DXF 3D: неверная или слишком большая поверхность"
    }
    base := u32(part.pos.len)
    for p in &points {
        part.pos.push(dxf_transform3(p, matrix, scale))
    }
    determinant := matrix[0] * (matrix[5] * matrix[10] - matrix[6] * matrix[9]) - matrix[1] * (matrix[4] * matrix[10] - matrix[6] * matrix[8]) + matrix[2] * (matrix[4] * matrix[9] - matrix[5] * matrix[8])
    omitted := 0
    for k in 1..points.len - 1 {
        a, b, c := part.pos[int(base)], part.pos[int(base) + k], part.pos[int(base) + k + 1]
        ux, uy, uz := f64(b.x) - f64(a.x), f64(b.y) - f64(a.y), f64(b.z) - f64(a.z)
        vx, vy, vz := f64(c.x) - f64(a.x), f64(c.y) - f64(a.y), f64(c.z) - f64(a.z)
        if uy * vz - uz * vy == 0 && uz * vx - ux * vz == 0 && ux * vy - uy * vx == 0 {
            omitted += 1
            continue
        }
        part.idx.push(base)
        part.idx.push(base + u32(determinant < 0 ? k + 1 : k))
        part.idx.push(base + u32(determinant < 0 ? k : k + 1))
    }
    return ok omitted
}

fun dxf_collect3(entities: &list[DxfEntity3], first, end: int, blocks: &map[string, int[2]], bases: &map[string, vec3], matrix: &f64[12], scale: f64, part: *Part, result: *DxfMesh, depth: int) -> void or string {
    if depth > 32 {
        return fail "DXF 3D: цикл или слишком глубокая вложенность блоков"
    }
    i := first
    for i < end {
        entity := &entities[i]
        if entity.kind == "3DFACE" {
            a, b, c := dxf_point3(entity, 10)?, dxf_point3(entity, 11)?, dxf_point3(entity, 12)?
            d := dxf_point3(entity, 13)?
            points: list[vec3] = {a, b, c}
            if dxf_value3(entity, 13) != "" && d != c {
                points.push(d)
            }
            result.omitted_degenerate_triangles += dxf_face3(*part, &points, matrix, scale)?
        } else if entity.kind == "INSERT" {
            name := dxf_value3(entity, 2)
            range := blocks.get(name) or return fail "DXF 3D: отсутствует блок {name}"
            base := bases.get(name) or vec3{}
            if dxf_number3(entity, 210)? != 0 || dxf_number3(entity, 220)? != 0 || dxf_number3(entity, 230, 1)? != 1 || dxf_integer3(entity, 70, 1)? != 1 || dxf_integer3(entity, 71, 1)? != 1 {
                return fail "DXF 3D: повёрнутая OCS или массив INSERT пока не поддерживается"
            }
            p := dxf_point3(entity)?
            angle := dxf_number3(entity, 50)? * math.PI / 180
            x, y, z := dxf_number3(entity, 41, 1)?, dxf_number3(entity, 42, 1)?, dxf_number3(entity, 43, 1)?
            if x == 0 || y == 0 || z == 0 {
                return fail "DXF 3D: нулевой масштаб INSERT"
            }
            m := dxf_identity3()
            m[0] = math.cos(angle) * x
            m[1] = -math.sin(angle) * y
            m[4] = math.sin(angle) * x
            m[5] = math.cos(angle) * y
            m[10] = z
            m[3] = f64(p.x) - m[0] * f64(base.x) - m[1] * f64(base.y)
            m[7] = f64(p.y) - m[4] * f64(base.x) - m[5] * f64(base.y)
            m[11] = f64(p.z) - z * f64(base.z)
            dxf_collect3(entities, range[0], range[1], blocks, bases, dxf_compose3(matrix, m), scale, *part, *result, depth + 1)?
        } else if entity.kind == "POLYLINE" && (dxf_integer3(entity, 70)? * 64) != 0 {
            vertices: list[vec3]
            faces: list[int[4]]
            i += 1
            for i < end && entities[i].kind == "VERTEX" {
                v := &entities[i]
                if (dxf_integer3(v, 70)? * 64) == 0 && dxf_value3(v, 71) != "" {
                    faces.push({dxf_integer3(v, 71)?, dxf_integer3(v, 72)?, dxf_integer3(v, 73)?, dxf_integer3(v, 74)?})
                } else {
                    vertices.push(dxf_point3(v)?)
                }
                i += 1
            }
            if i >= end || entities[i].kind != "SEQEND" {
                return fail "DXF 3D: оборвана полигональная сетка"
            }
            for face in &faces {
                points: list[vec3]
                for index in &face {
                    if index == 0 {
                        break
                    }
                    at := math.abs(index) - 1
                    if at >= vertices.len {
                        return fail "DXF 3D: индекс грани вне списка вершин"
                    }
                    points.push(vertices[at])
                }
                if points.len < 3 {
                    // Polyface records can encode standalone points or edges.
                    result.omitted_entities += 1
                } else {
                    result.omitted_degenerate_triangles += dxf_face3(*part, &points, matrix, scale)?
                }
            }
        } else if entity.kind == "3DSOLID" || entity.kind == "BODY" || entity.kind == "REGION" || strings.contains(entity.kind, "SURFACE") || entity.kind == "MESH" {
            result.omitted_solids += 1
        } else if entity.kind != "SEQEND" {
            result.omitted_entities += 1
        }
        i += 1
    }
    return ok
}

pub fun read_dxf3d(source, name: &string, allow_partial: bool = false) -> DxfMesh or string {
    entities := dxf_entities3(source)?
    blocks: map[string, int[2]]
    bases: map[string, vec3]
    first, end := -1, -1
    section := "".clone()
    unit := 0
    block_start := -1
    block_name := "".clone()
    for i, e in &entities {
        if e.kind == "SECTION" {
            section = dxf_value3(e, 2).clone()
            if section == "ENTITIES" {
                first = i + 1
            }
            for k in 0..e.fields.len - 1 {
                if e.fields[k].code == 9 && e.fields[k].value == "$INSUNITS" {
                    unit = strings.parse_int(e.fields[k + 1].value)?
                }
            }
        } else if e.kind == "ENDSEC" && section == "ENTITIES" {
            end = i
        } else if section == "BLOCKS" && e.kind == "BLOCK" {
            block_start = i + 1
            block_name = dxf_value3(e, 2).clone()
            bases[block_name] = dxf_point3(e)?
        } else if e.kind == "ENDBLK" && block_start >= 0 {
            blocks[block_name] = {block_start, i}
            block_start = -1
        }
    }
    if first < 0 || end < first {
        return fail "DXF 3D: нет секции ENTITIES"
    }
    scale: f64 = 1
    switch unit {
    case 0, 4:
    case 1:
        scale = 25.4
    case 2:
        scale = 304.8
    case 5:
        scale = 10
    case 6:
        scale = 1000
    case 7:
        scale = 1000000
    default:
        return fail "DXF 3D: неподдерживаемая единица INSUNITS {unit}"
    }
    result: DxfMesh
    part: Part = {name: name.clone(), color: Grey}
    dxf_collect3(&entities, first, end, &blocks, &bases, dxf_identity3(), scale, *part, *result, 0)?
    if result.omitted_solids > 0 && !allow_partial {
        return fail "DXF 3D: {result.omitted_solids} объектов требуют декодера ACIS/SAB или другого типа поверхности; неполный импорт не выполнен"
    }
    validate(&part)?
    result.parts.push(part.take())
    return ok result
}

pub fun dxf_has_surface(source: &string) -> bool {
    entities := dxf_entities3(source) or return false
    for e in &entities {
        if e.kind == "3DFACE" || e.kind == "3DSOLID" || e.kind == "BODY" || e.kind == "MESH" || strings.contains(e.kind, "SURFACE") {
            return true
        }
        if e.kind == "POLYLINE" && ((dxf_integer3(e, 70) or 0) & 64) != 0 {
            return true
        }
    }
    return false
}
