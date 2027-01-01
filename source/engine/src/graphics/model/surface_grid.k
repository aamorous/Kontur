package model

// Existing grid pipeline, with per-quad UV borders instead of world units.
// The ink shares ordinary surface depth testing and creates no overlay pass.
pub fun quad_grid(r: *Renderer, ink: vec4) {
    r.grid = {1, 1, ink.a, -1}
    r.grid_origin = {ink.r, ink.g, ink.b, 0}
}
