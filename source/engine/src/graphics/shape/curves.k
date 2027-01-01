// Geometric error is measured in physical pixels, after the Canvas transform.
package shape

import "std:math"

pub fun pixel_scale(c: &Canvas) -> f32 {
    if c.pass.width > 0 && c.pass.view.x > 0 && c.pass.view.y > 0 {
        return math.max(f32(c.pass.width) / c.pass.view.x, f32(c.pass.height) / c.pass.view.y)
    }
    return c.pixel_ratio > 0 ? c.pixel_ratio : f32(1)
}

// Cached coverage meshes assume that a pixel spans the same length on either axis.
pub fun uniform_transform(c: &Canvas) -> bool {
    x, y := c.state.transform.x, c.state.transform.y
    a, d := math.dot(x, x), math.dot(y, y)
    tolerance := f32(0.00001) * math.min(a, d)
    return tolerance > 0 && math.abs(a - d) <= tolerance && math.abs(math.dot(x, y)) <= tolerance
}

// Largest singular value also covers rotation, shear and nonuniform scale.
pub fun screen_scale(c: &Canvas) -> f32 {
    x, y := c.state.transform.x, c.state.transform.y
    a, b, d := math.dot(x, x), math.dot(x, y), math.dot(y, y)
    return math.sqrt(math.max((a + d + math.sqrt((a - d) * (a - d) + 4 * b * b)) / 2, f32(0))) * pixel_scale(c)
}

fun arc_count(physical: f32, radians: f32, tolerance: f32) -> int {
    error := tolerance > 0 ? tolerance : f32(0.125)
    if physical <= error {
        return 3
    }
    angle := 2 * math.acos(math.clamp(1 - error / physical, f32(-1), f32(1)))
    if !(angle > 0) {
        return 4096
    }
    return math.clamp(int(math.ceil(math.abs(radians) / angle)), 3, 4096)
}

pub fun curve_steps(c: &Canvas, radius: f32, degrees: f32 = 360, tolerance: f32 = 0.125) -> int {
    return arc_count(math.abs(radius) * screen_scale(c), degrees * f32(math.PI / 180), tolerance)
}

pub fun quadratic_steps(c: &Canvas, a, control, b: &vec2, tolerance: f32 = 0.125) -> int {
    bend := point(c, a) - 2 * point(c, control) + point(c, b)
    error := tolerance > 0 ? tolerance : f32(0.125)
    return math.clamp(int(math.ceil(math.sqrt(math.length(bend) * pixel_scale(c) / (4 * error)))), 1, 4096)
}
