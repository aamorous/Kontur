package model

import "viewport"

// Read-only state for diagnostics; inspection never allocates a target or draw.
pub struct MagnifierInfo {
    pub requested, ready: bool
    pub width, height: u32
    pub screen: vec2
    pub box: viewport.Rect
    pub zoom: f32
}

pub fun magnifier_info(r: &Renderer) -> MagnifierInfo {
    return {
        requested: r.lens.active, ready: r.lens.active && r.lens.ready,
        width: r.lens.width, height: r.lens.height, screen: r.lens.screen, box: r.lens.box, zoom: r.lens.zoom
    }
}
