package sprite

import "engine:internal/render"
import "std:math"

pub fun set_effect(s: *Store, h: &Handle, kind: &render.EffectKind, amount: f32 = 1, color: &vec4 = {1, 1, 1, 1}, seconds: f32 = 0, density: f32 = 1) -> void or string {
    if !s.items.has(h) {
        return fail "sprite.set_effect: устаревшая ручка"
    }
    value := render.effect(kind, amount, color, seconds, density)?
    s.items[h].effect = value
    return ok
}

fun effect_value(s: &Store, value: &render.Effect) -> render.Effect {
    result := value
    // All built-in time frequencies are integer tenths. A common 20*pi period
    // keeps f32 phases precise during long sessions without changing the motion.
    seconds := s.now + f64(value.seconds)
    result.seconds = f32(seconds - math.floor(seconds / 62.83185307179586) * 62.83185307179586)
    return result
}
