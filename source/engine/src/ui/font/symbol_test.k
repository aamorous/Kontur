package font

import "engine:internal/render"
import "shape"

symbol_draws: int

fun sample_symbol(code: rune) -> Symbol? {
    symbol_draws += 1
    return Symbol{texture: {index: 21}, colored: code == '🌿'}
}

@test fun device_symbols_share_advances_between_layout_and_caret_and_rasterize_only_on_screen() -> void or string {
    symbol_draws = 0
    f := Face{pixel_height: 16, line_height: 16, ascent: 12, em_scale: 1}
    f.glyphs['a'] = {advance: 8}
    f.glyphs['?'] = {advance: 5}
    assert(measure(&f, "a🌿a", 16).x == 21)
    f.fallback = sample_symbol
    value := "a🌿a"
    assert(measure(&f, value, 16).x == 32)
    assert(measure(&f, "☀️", 16).x == 16)
    assert(hit_x(&f, value, 16, 10) == 1 && hit_x(&f, value, 16, 22) == 5)
    last, next := wrap_line(&f, value, 0, 16, 24)
    assert(last == 5 && next == 5)
    run := layout(&f, value, 16)?
    assert(run.glyphs.len == 1 && run.glyphs[0].area.x == 8)
    canvas := shape.empty_canvas()
    shape.begin_frame(*canvas, 120, 100)
    ink := vec4{0.125, 0.25, 0.5, 0.5}
    draw_layout(*canvas, &run, {}, {0, -48}, ink)?
    text(*canvas, &f, {}, {0, 180}, value, 16, ink)?
    assert(symbol_draws == 0 && canvas.vertices.len == 0)
    draw_layout(*canvas, &run, {}, {0, 16}, ink)?
    text(*canvas, &f, {}, {0, 32}, "Ω", 16, ink)?
    assert(symbol_draws == 2 && canvas.vertices.len == 8)
    assert(canvas.vertices[0].rgba == render.rgba8({1, 1, 1, 0.5}))
    assert(canvas.vertices[4].rgba == render.rgba8(ink))
    assert(canvas.batches[0].texture.index == 21 && canvas.batches[0].material == render.Material.Texture)
    return ok
}
