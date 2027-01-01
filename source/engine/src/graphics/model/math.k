package model

import "std:math"

pub struct Matrix {
    pub x, y, z, w: vec4
}

pub struct Camera {
    pub eye, target: vec3
    pub fov, size, near, far: f32
    pub roll: f32 // camera roll in degrees around the viewing direction, positive to the right
}

pub struct Transform {
    pub position, rotation: vec3
    pub scale: vec3
}

pub fun identity() -> Transform {
    return {
        scale: {1, 1, 1}
    }
}

fun radians(v: f32) -> f32 {
    return v * 0.017453292519943295
}

fun dot(a, b: &vec3) -> f32 {
    return a.x * b.x + a.y * b.y + a.z * b.z
}

fun cross(a, b: &vec3) -> vec3 {
    return {
        a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x
    }
}

fun normalized(v: &vec3) -> vec3 {
    n := math.length(v)
    return n > 0 ? v / n : vec3{0, 1, 0}
}

pub fun camera_look(eye, target: &vec3, fov: f32 = 60, near: f32 = 0.1, far: f32 = 500) -> Camera {
    n := math.max(near, f32(0.001))
    return {
        eye: eye, target: target, fov: math.clamp(fov, f32(1), f32(170)), near: n, far: math.max(far, n + 0.01)
    }
}

pub fun camera_iso(target: &vec3, size: f32 = 10, yaw: f32 = 45, pitch: f32 = 35.264, distance: f32 = 100) -> Camera {
    y, p := radians(yaw), radians(pitch)
    return {
        eye: target + vec3{math.cos(p) * math.sin(y), math.sin(p), math.cos(p) * math.cos(y)} * distance,
        target: target, size: math.max(size, f32(0.01)), near: 0.1, far: math.max(distance * 2, f32(0.11))
    }
}

fun rowmul(row: &vec4, m: &Matrix) -> vec4 {
    return m.x * row.x + m.y * row.y + m.z * row.z + m.w * row.w
}

pub fun view_projection(c: &Camera, width, height: f32) -> Matrix {
    forward := normalized(c.target - c.eye)
    right0 := normalized(cross(forward, forward.x * forward.x + forward.z * forward.z < 1e-10 ? vec3{0, 0, -1} : vec3{0, 1, 0}))
    up0 := cross(right0, forward)
    rc, rs := math.cos(radians(c.roll)), math.sin(radians(c.roll))
    right := right0 * rc - up0 * rs
    up := up0 * rc + right0 * rs
    view: Matrix = {x: {right.x, right.y, right.z, -dot(right, c.eye)}, y: {up.x, up.y, up.z, -dot(up, c.eye)}, z: {-forward.x, -forward.y, -forward.z, dot(forward, c.eye)}, w: {0, 0, 0, 1}}
    aspect := math.max(width, f32(1)) / math.max(height, f32(1))
    n, f := c.near, c.far
    projection: Matrix
    if c.fov == 0 {
        projection = {x: {2 / (c.size * aspect), 0, 0, 0}, y: {0, 2 / c.size, 0, 0}, z: {0, 0, 1 / (n - f), n / (n - f)}, w: {0, 0, 0, 1}}
    } else {
        tangent := 1 / math.tan(radians(c.fov) / 2)
        projection = {x: {tangent / aspect, 0, 0, 0}, y: {0, tangent, 0, 0}, z: {0, 0, f / (n - f), n * f / (n - f)}, w: {0, 0, -1, 0}}
    }
    return {
        x: rowmul(projection.x, view), y: rowmul(projection.y, view), z: rowmul(projection.z, view), w: rowmul(projection.w, view)
    }
}

// Vertex uniforms only. Subtract the eye before rotating. For perspective
// the third row stores scale and offset for z = w * scale + offset.
// Independent dot products in absolute coordinates lose the separation
// of nearby surfaces kilometres from the origin. Cropping a magnifier
// changes the first two axes only. Keep the CPU frustum in world space.
fun local_perspective(m: &Matrix, near, far: f32) -> Matrix {
    p := m
    p.x.w, p.y.w, p.w.w = 0, 0, 0
    p.z = {far / (far - near), 0, 0, near * far / (near - far)}
    return p
}

pub fun project(c: &Camera, point: &vec3, width, height: f32) -> vec2? {
    m := view_projection(c, width, height)
    p: vec4 = {point.x, point.y, point.z, 1}
    clip: vec4 = {math.dot(m.x, p), math.dot(m.y, p), math.dot(m.z, p), math.dot(m.w, p)}
    if clip.w <= 0.0001 {
        return none
    }
    return {
        (clip.x / clip.w * 0.5 + 0.5) * width, (0.5 - clip.y / clip.w * 0.5) * height
    }
}

pub struct Ray {
    pub origin, direction: vec3
}

// The ray starts at the near plane, for both perspective and orthographic
// cameras. Screen coordinates have the same top-left origin as project().
pub fun ray(c: &Camera, point: &vec2, width, height: f32) -> Ray? {
    if !(width > 0 && height > 0 && width < 1e9 && height < 1e9 && c.near > 0 && c.far > c.near) || !finite(c.eye) || !finite(c.target) || math.length(c.target - c.eye) == 0 {
        return none
    }
    forward := normalized(c.target - c.eye)
    right0 := normalized(cross(forward, forward.x * forward.x + forward.z * forward.z < 1e-10 ? vec3{0, 0, -1} : vec3{0, 1, 0}))
    up0 := cross(right0, forward)
    aspect := width / height
    rc, rs := math.cos(radians(c.roll)), math.sin(radians(c.roll))
    right := right0 * rc - up0 * rs
    up := up0 * rc + right0 * rs
    nx, ny := point.x / width * 2 - 1, 1 - point.y / height * 2
    out: Ray
    if c.fov == 0 {
        out = {origin: c.eye + right * (nx * c.size * aspect / 2) + up * (ny * c.size / 2) + forward * c.near, direction: forward}
    } else {
        tangent := math.tan(radians(c.fov) / 2)
        direction := forward + right * (nx * tangent * aspect) + up * (ny * tangent)
        out = {origin: c.eye + direction * c.near, direction: normalized(direction)}
    }
    if !finite(out.origin) || !finite(out.direction) {
        return none
    }
    return out
}

pub fun ground(c: &Camera, point: &vec2, width, height: f32, y: f32 = 0) -> vec3? {
    r := ray(c, point, width, height) or return none
    if math.abs(r.direction.y) < 0.000001 {
        return none
    }
    distance := (y - r.origin.y) / r.direction.y
    if distance < 0 {
        return none
    }
    p := r.origin + r.direction * distance
    if !finite(p) {
        return none
    }
    return p
}

pub fun rotation_rows(degrees: &vec3) -> vec3, vec3, vec3 {
    x, y, z := radians(degrees.x), radians(degrees.y), radians(degrees.z)
    sx, cx := math.sin(x), math.cos(x)
    sy, cy := math.sin(y), math.cos(y)
    sz, cz := math.sin(z), math.cos(z)
    // Rz * Ry * Rx, rows. Positions use scale, normals its inverse transpose.
    return {cz * cy, cz * sy * sx - sz * cx, cz * sy * cx + sz * sx},
    {
        sz * cy, sz * sy * sx + cz * cx, sz * sy * cx - cz * sx
    }, {-sy, cy * sx, cy * cx}
}
