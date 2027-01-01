// meshfmt.odin: one owned piece of a 3D model, with its original part names.
package meshfmt

import "std:math"

pub struct Span {
    pub tri: int
    pub name: string
}

pub struct Part {
    pub name: string
    pub color: vec4
    pub surface_gloss, surface_metalness: u8
    pub pos, nrm: list[vec3]
    pub idx: list[u32]
    pub uv: list[vec2]
    pub texture_path: string
    pub texture_key: string
    pub texture_data: shared[string]?
    pub spans: list[Span]
    // Optional linear RGBA multipliers, one per vertex (glTF COLOR_0).
    pub colors: list[vec4]
}

pub const Grey: vec4 = {0.75, 0.77, 0.8, 1}

pub fun part_name(p: &Part, triangle: int) -> string {
    if p.spans.len == 0 {
        return (p.name).clone()
    }
    lo, hi := 0, p.spans.len - 1
    for lo < hi {
        mid := (lo + hi + 1) / 2
        if p.spans[mid].tri <= triangle {
            lo = mid
        } else {
            hi = mid - 1
        }
    }
    return (p.spans[lo].name).clone()
}

pub fun hsl(h, s, l: f32) -> vec4 {
    c := (1 - math.abs(2 * l - 1)) * s
    x := c * (1 - math.abs(math.mod(h / 60, f32(2)) - 1))
    m := l - c / 2
    rgb: vec3
    if h < 60 {
        rgb = {c, x, 0}
    }
    else if h < 120 {
        rgb = {x, c, 0}
    }
    else if h < 180 {
        rgb = {0, c, x}
    }
    else if h < 240 {
        rgb = {0, x, c}
    }
    else if h < 300 {
        rgb = {x, 0, c}
    }
    else {
        rgb = {c, 0, x}
    }
    return {
        rgb.x + m, rgb.y + m, rgb.z + m, 1
    }
}

pub fun name_color(name: &string) -> vec4 {
    hash: u32 = 2166136261
    for i in 0..name.len {
        hash = (hash ^ u32(name[i])) *% 16777619
    }
    return hsl(f32(hash % 360), 0.28, 0.66)
}

fun finite(v: &vec3) -> bool {
    return v.x == v.x && v.y == v.y && v.z == v.z && math.abs(v.x) <= 3.402823466e38 && math.abs(v.y) <= 3.402823466e38 && math.abs(v.z) <= 3.402823466e38
}

pub fun validate(p: &Part) -> void or string {
    if p.pos.len == 0 || p.idx.len < 3 || p.idx.len % 3 != 0 {
        return fail "в модели нет полных треугольников"
    }
    if p.uv.len != 0 && p.uv.len != p.pos.len {
        return fail "число UV не совпадает с числом точек"
    }
    for uv in &p.uv {
        if !(math.abs(uv.x) <= 3.402823466e38 && math.abs(uv.y) <= 3.402823466e38) {
            return fail "UV модели не конечны"
        }
    }
    if p.nrm.len != 0 && p.nrm.len != p.pos.len {
        return fail "число нормалей не совпадает с числом точек"
    }
    if p.colors.len != 0 && p.colors.len != p.pos.len {
        return fail "число цветов не совпадает с числом точек"
    }
    for c in &p.colors {
        if !finite(c.xyz) || !(math.abs(c.w) <= 3.402823466e38) {
            return fail "цвет вершины не конечен"
        }
    }
    if !finite(p.color.xyz) || !(math.abs(p.color.w) <= 3.402823466e38) {
        return fail "цвет модели не конечен"
    }
    for v in &p.pos {
        if !finite(v) {
            return fail "координата модели не конечна"
        }
    }
    for v in &p.nrm {
        if !finite(v) {
            return fail "нормаль модели не конечна"
        }
    }
    for index in &p.idx {
        if u64(index) >= u64(p.pos.len) {
            return fail "индекс треугольника вне списка точек"
        }
    }
    previous := -1
    for span in &p.spans {
        if span.tri < 0 || span.tri <= previous || span.tri >= p.idx.len / 3 {
            return fail "неверная граница имени детали"
        }
        previous = span.tri
    }
    return ok
}
