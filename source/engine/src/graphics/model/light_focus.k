package model

import "std:math"

struct LightFocus {
    enabled, overflow: bool
    at: vec3
    fade, cutoff: f32
    distance: f32[8]
}

// Opt into a spatial budget for a scene with more lamps than slots. Set
// after clear_lights, before submitting point lights. The focus need not be
// the eye, e.g. on an orthographic map use the selected patch of ground.
pub fun prioritize_lights(r: *Renderer, at: vec3, fade: f32 = 0) {
    if r.point_count != 0 || !finite(at) || !(fade >= 0) {
        return
    }
    r.light_focus = {enabled: true, at: at, fade: fade}
}

fun light_slot(r: *Renderer, at: vec3, radius, strength: f32) -> int {
    if !r.light_focus.enabled {
        if r.point_count >= 8 {
            return -1
        }
        r.point_count += 1
        return r.point_count - 1
    }
    if !(strength > 0) || !(radius > 0) || !finite(at) {
        return -1
    }
    // A broad fire can reach the focus from farther away than a small
    // lamp. Never rank by intensity, so a flicker cannot reorder the set.
    d := math.length(r.light_focus.at - at) - radius * 0.5
    if r.point_count < 8 {
        index := r.point_count
        r.point_count += 1
        r.light_focus.distance[index] = d
        return index
    }
    worst := -1
    boundary := d
    for i in 0..8 {
        // A capsule shadow, marked with a negative radius, is reserved.
        if r.point_pos[i].w > 0 && r.light_focus.distance[i] > boundary {
            worst, boundary = i, r.light_focus.distance[i]
        }
    }
    if !r.light_focus.overflow || boundary < r.light_focus.cutoff {
        r.light_focus.cutoff = boundary
        r.light_focus.overflow = true
    }
    if worst >= 0 {
        r.light_focus.distance[worst] = d
    }
    return worst
}

// Soften handover in the last few world units before the nearest omitted
// light. Preserve a small floor for perfectly symmetric rings of lamps.
// Compute only while writing uniforms, leaving the next pass unchanged.
fun light_colors(r: &Renderer) -> vec4[8] {
    result := r.point_col
    if r.light_focus.overflow && r.light_focus.fade > 0 {
        for i in 0..r.point_count {
            if r.point_pos[i].w > 0 {
                blend := math.smoothstep(f32(0), r.light_focus.fade, r.light_focus.cutoff - r.light_focus.distance[i])
                result[i].w *= 0.14 + 0.86 * blend
            }
        }
    }
    return result
}
