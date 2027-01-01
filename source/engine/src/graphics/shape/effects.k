package shape

import "engine:internal/render"
import "std:math"

pub fun effect(c: *Canvas, kind: &render.EffectKind, amount: f32 = 1, color: &vec4 = {1, 1, 1, 1}, seconds: f32 = 0, density: f32 = 1) -> void or string {
    value := render.effect(kind, amount, color, seconds, density)?
    c.state.effect = value
    return ok
}

pub fun effect_data(c: *Canvas, value: &render.Effect) -> void or string {
    if !render.valid_effect(value) {
        return fail "shape.effect: неверные параметры"
    }
    c.state.effect = value
    return ok
}

@inline fun effect_bounds(c: &Canvas, uv: &vec2[4]) -> vec4 {
    if c.state.effect.kind == render.EffectKind.None {
        return {}
    }
    if c.state.region_override {
        return c.state.effect_region
    }
    lo := uv[0]
    hi := uv[0]
    for value in &uv {
        lo = {math.min(lo.x, value.x), math.min(lo.y, value.y)}
        hi = {math.max(hi.x, value.x), math.max(hi.y, value.y)}
    }
    if render.region_effect(c.state.effect.kind) {
        return {lo.x, lo.y, hi.x, hi.y}
    }
    if c.state.effect.kind == render.EffectKind.Dissolve && lo == hi {
        return {}
    }
    return {
        0, 0, 1, 1
    }
}

pub fun effect_kind(c: &Canvas) -> render.EffectKind {
    return c.state.effect.kind
}

pub fun effect_region(c: *Canvas, region: &vec4? = none) -> void or string {
    if value := region {
        if !(value.x >= 0 && value.y >= 0 && value.z >= value.x && value.w >= value.y && value.z <= 1 && value.w <= 1) {
            return fail "shape.effect_region: нормализованные границы atlas 0..1"
        }
        c.state.effect_region = value
        c.state.region_override = true
    } else {
        c.state.region_override = false
    }
    return ok
}
