package effects

@test fun only_the_quarter_size_scratch_is_shared_with_pixelation() {
    w: World
    w.small.width = 123
    w.soft.width = 321
    w.pixelated.width = 456
    for step in 2..9 {
        w.pixel_step = step
        w.blur_buffers = false
        assert(pixel_target(&w).width == 456)
        w.blur_buffers = true
        assert(pixel_target(&w).width == (step == 4 ? 123 : 456))
    }
    world_close(*w)
    assert(pixel_target(&w).width == 0)
}
