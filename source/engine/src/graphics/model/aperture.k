package model

import "std:math"

// Whole uses screen-door coverage for the cheapest general-purpose fade.
// Veil blends the nearest skin of a group of overlapping occluders once.
// Primary and Secondary limit that veil to rays between eye and subject.
// Two targets let one group return while another recedes. Cast shadows
// and reflected silhouettes retain the original geometry.
pub enum Aperture {
    Whole
    Primary
    Secondary
    Veil
    // For a broad obstruction, dissolve its entire outline gently and
    // open a clearer view at the active sight lines. A full dissolve still
    // keeps the silhouette, so retain it in the depth pass.
    Facade
    // Independent fades around two lines on a single occluder.
    Pair
}

// Select the cheaper single-line path whenever one subject is in the
// clear. For draw, use these as dissolve, aperture and secondary_dissolve.
pub fun sight_fade(primary, secondary: f32) -> (f32, Aperture, f32) {
    if secondary <= 0 {
        return primary, Aperture.Primary, 0
    }
    if primary <= 0 {
        return secondary, Aperture.Secondary, 0
    }
    return primary, Aperture.Pair, secondary
}

pub struct Sight {
    pub centre: vec3
    pub radius: f32
}

// Offset in the camera's right/up plane in the same units as radius.
// Matches the Facade branch of surface.k. The caller checks depth
// and multiplies by the occluder's own dissolve amount.
pub fun facade_window(offset: vec2, radius: f32) -> f32 {
    if !(radius > 0.0001 && radius < 1.0e12) {
        return 0
    }
    fraction := (1.96 * offset.x * offset.x + offset.y * offset.y) / (radius * radius)
    return 1.24 - 1.08 * math.smoothstep(f32(0.198), 0.93, fraction)
}

fun sight_vector(s: &Sight) -> vec4 {
    if !(s.radius > 0.0001 && s.radius < 1.0e12) || !finite(s.centre) {
        return {}
    }
    return {s.centre.x, s.centre.y, s.centre.z, 1 / (s.radius * s.radius)}
}

// Set after begin, before submitting the first masked object.
pub fun sight_lines(r: *Renderer, primary: &Sight, secondary: &Sight = {}) {
    r.primary_sight, r.secondary_sight = sight_vector(primary), sight_vector(secondary)
}
