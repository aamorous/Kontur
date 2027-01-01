package render

import "std:math"

pub enum EffectKind {
    None
    Flash
    Outline
    Gray
    Dissolve
    Wave
    Sway
    Grade
    Blur
    Sharp
}

// All data is POD. Ordinary draws keep None and use the original compact shader.
pub struct Effect {
    pub kind: EffectKind
    pub amount, seconds, density: f32
    pub color: vec4
}

pub fun valid_effect(value: &Effect) -> bool {
    if value.kind == EffectKind.None {
        return true
    }
    return int(value.kind) >= 1 && int(value.kind) <= 9 && value.amount >= 0 && value.amount <= 1 && math.abs(value.seconds) < 1e9 && value.density >= 1 && value.density <= 16 && value.color.x >= 0 && value.color.x <= 1 && value.color.y >= 0 && value.color.y <= 1 && value.color.z >= 0 && value.color.z <= 1 && value.color.w >= 0 && value.color.w <= 1
}

pub fun effect(kind: &EffectKind, amount: f32 = 1, color: &vec4 = {1, 1, 1, 1}, seconds: f32 = 0, density: f32 = 1) -> Effect or string {
    value := Effect{kind: kind, amount: amount, color: color, seconds: seconds, density: density}
    if !valid_effect(value) {
        return fail "render.effect: amount/color 0..1, density 1..16 и конечное время"
    }
    return ok value
}

// Sampling effects must keep neighbours inside their own atlas region. Flash /
// gray and textured dissolve share batches even when their UV rectangles differ.
pub fun region_effect(kind: &EffectKind) -> bool {
    return kind == EffectKind.Outline || kind == EffectKind.Wave || kind == EffectKind.Sway || kind == EffectKind.Grade || kind == EffectKind.Blur || kind == EffectKind.Sharp
}
