package camera

pub struct Postprocess {
    pub pixels: int
    pub grade, blur: f32
    pub tint: vec4
    pub blur_allowed: bool
    pub refresh: int // 0 uses four frames, 1 disables cached blur reuse
}

pub fun postprocess() -> Postprocess {
    return {
        tint: {1, 1, 1, 1}, blur_allowed: true, refresh: 4
    }
}

pub fun pixels(c: *Camera, step: int, grade: f32 = 0) -> void or string {
    if step < 0 || step > 8 || !(grade >= 0 && grade <= 1) {
        return fail "camera.pixels: step 0..8, grade 0..1"
    }
    c.post.pixels = step
    c.post.grade = grade
    return ok
}

pub fun pixels_get(c: &Camera) -> int {
    return c.post.pixels
}

pub fun blur(c: *Camera, amount: f32, tint: &vec4 = {1, 1, 1, 1}) -> void or string {
    if !(amount >= 0 && amount <= 1 && tint.x >= 0 && tint.x <= 1 && tint.y >= 0 && tint.y <= 1 && tint.z >= 0 && tint.z <= 1 && tint.w >= 0 && tint.w <= 1) {
        return fail "camera.blur: amount/tint 0..1"
    }
    c.post.blur = c.post.blur_allowed ? amount : f32(0)
    c.post.tint = tint
    return ok
}

pub fun set_blur_allowed(c: *Camera, on: bool) {
    c.post.blur_allowed = on
    if !on {
        c.post.blur = 0
    }
}

pub fun blur_allowed(c: &Camera) -> bool {
    return c.post.blur_allowed
}

pub fun blurred(c: &Camera) -> f32 {
    return c.post.blur
}
