package model

import "std:math"

// A straight profile occupies local Z in [-length/2,+length/2]. At each
// end the joint plane is z += x * start (or end). Rise is the difference
// in local Y between the ends. The cross sections stay upright on a slope.
// All four quantities are expressed before Transform.scale.
pub struct Miter {
    pub length, start, end, rise: f32
}

fun coefficients(j: &Miter) -> vec3 {
    return { (j.start + j.end) * 0.5, (j.end - j.start) / j.length, j.rise / j.length}
}

// CPU counterpart to the vertex stage for picking, anchors and tests.
pub fun miter_point(p: vec3, j: &Miter) -> vec3 {
    if !(j.length > 0) {
        return p
    }
    c := coefficients(j)
    return {p.x, p.y + c.z * p.z, p.z + p.x * (c.x + c.y * p.z)}
}

// Palette draws use only x/w of their material rectangle. Store the two
// end slopes in y/z and fold the vertical incline into the instance basis.
// The 2048 marker is consumed before the material reaches the fragment.
// The layout, number of instances and sampler budget stay unchanged.
fun set_miter(i: *Instance, j: &Miter, lo, hi: vec3) -> vec2 or string {
    if !(j.length > 0 && j.length < 3.4e38) {
        return fail "model.draw: длина профиля должна быть положительной"
    }
    c := coefficients(j)
    if !finite(c) || 1 + math.min(c.y * lo.x, c.y * hi.x) <= 0.0001 {
        return fail "model.draw: срезы пересекаются внутри профиля"
    }
    reach := math.max(math.abs(lo.x), math.abs(hi.x)) * math.max(math.abs(c.x + c.y * lo.z), math.abs(c.x + c.y * hi.z))
    rise := math.abs(c.z)
    if !(reach <= 1.0e8 && rise <= 1.0e8) {
        return fail "model.draw: слишком большой изгиб профиля"
    }
    i.uv_rect.y, i.uv_rect.z = c.x, c.y
    i.m0.z += i.m0.y * c.z
    i.m1.z += i.m1.y * c.z
    i.m2.z += i.m2.y * c.z
    i.n2.w += 2048
    return ok {reach, rise}
}
