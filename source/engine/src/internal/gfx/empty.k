package gfx

// Command storage starts with closed handles, then callers set public draw/pass fields.
pub fun empty_draw() -> Draw {
    return {}
}

pub fun empty_pass() -> Pass {
    return {}
}
