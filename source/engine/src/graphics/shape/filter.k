package shape

import "engine:internal/render"

pub fun filter(c: *Canvas, value: &render.Filter) {
    c.state.filter = value
}

pub fun smooth(c: *Canvas, on: bool) {
    c.state.filter = on ? render.Filter.Linear : render.Filter.Nearest
}
