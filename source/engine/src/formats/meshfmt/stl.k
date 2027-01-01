package meshfmt

import "std:math"
import "std:strings"

fun number(text: &string) -> f32 or string {
    value := strings.parse_float(text)?
    if !(value >= -3.402823466e38 && value <= 3.402823466e38) {
        return fail "координата модели не помещается в f32"
    }
    return ok f32(value)
}

pub fun read_stl(data, name: &string) -> list[Part] or string {
    p: Part = {name: name.clone(), color: Grey}
    binary := false
    if data.len >= 84 {
        count := int(u32le(data, 80))
        binary = count == (data.len - 84) / 50 && (data.len - 84) % 50 == 0
        if binary {
            p.pos.reserve(count * 3)
            for i in 0..count {
                for k in 0..3 {
                    at := 84 + i * 50 + 12 + k * 12
                    p.pos.push({f32le(data, at), f32le(data, at + 4), f32le(data, at + 8)})
                }
            }
        }
    }
    if !binary {
        for line in &strings.split(data, "\n") {
            fields := strings.fields(line)
            if fields.len < 4 || fields[0] != "vertex" {
                continue
            }
            x := number(fields[1])?
            y := number(fields[2])?
            z := number(fields[3])?
            p.pos.push({x, y, z})
        }
        for p.pos.len % 3 != 0 {
            p.pos.pop()
        }
    }
    if p.pos.len == 0 {
        return fail "в STL нет треугольников"
    }
    p.idx.reserve(p.pos.len)
    for i in 0..p.pos.len {
        p.idx.push(u32(i))
    }
    validate(&p)?
    return ok {p}
}

// f64 fallback keeps finite normals for very large/tiny finite coordinates.
// The common f32 path preserves the original export's exact rounding.
fun triangle_normal(a, b, c: &vec3) -> vec3 {
    normal := math.cross(b - a, c - a)
    length := math.length(normal)
    if finite(normal) && length > 0 && length <= 3.402823466e38 {
        return normal / length
    }
    x1, y1, z1 := f64(b.x) - f64(a.x), f64(b.y) - f64(a.y), f64(b.z) - f64(a.z)
    x2, y2, z2 := f64(c.x) - f64(a.x), f64(c.y) - f64(a.y), f64(c.z) - f64(a.z)
    x, y, z := y1 * z2 - z1 * y2, z1 * x2 - x1 * z2, x1 * y2 - y1 * x2
    size := math.sqrt(x * x + y * y + z * z)
    return size > 0 ? vec3{f32(x / size), f32(y / size), f32(z / size)} : vec3{}
}

// The turn is explicit: the viewer uses it for Y-up GLB and Z-up STL.
pub fun write_stl(parts: &list[Part], turn: fun(&vec3) -> vec3) -> string or string {
    triangles := 0
    for p in &parts {
        validate(p)?
        triangles += p.idx.len / 3
    }
    if u64(triangles) > 4294967295 {
        return fail "слишком много треугольников для STL"
    }
    out := "Kontur STL".clone()
    for out.len < 80 {
        out.push(u8(32))
    }
    put_u32(*out, u32(triangles))
    for p in &parts {
        for triangle in 0..p.idx.len / 3 {
            t := triangle * 3
            a, b, c := turn(p.pos[int(p.idx[t])]), turn(p.pos[int(p.idx[t + 1])]), turn(p.pos[int(p.idx[t + 2])])
            if !finite(a) || !finite(b) || !finite(c) {
                return fail "преобразование модели дало не конечную координату"
            }
            normal := triangle_normal(a, b, c)
            put_vec3(*out, normal)
            put_vec3(*out, a)
            put_vec3(*out, b)
            put_vec3(*out, c)
            out.push(u8(0))
            out.push(u8(0))
        }
    }
    return ok out
}
