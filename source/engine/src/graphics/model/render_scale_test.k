package model

import "engine:internal/gfx"
import "viewport"

@test fun switching_between_supersampled_native_and_reduced_rendering_keeps_the_display_size() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 32)?
    defer close(*r)
    r.active = true
    r.offscreen = false
    shadows(*r, false)
    size := viewport.View{320, 240, 640, 480, 2}
    for scale in &f32[4] {
        2, 1, 0.5, 2
    } {
        r.render_scale = scale
        prepare(*r, size)?
        assert(r.width == u32(640 * scale) && r.height == u32(480 * scale))
        assert(r.direct_pass == (scale == 1))
        assert((r.target == gfx.empty_target()) == r.direct_pass)
    }
    assert(size.pixels_w == 640 && size.pixels_h == 480)
    return ok
}

@test fun optional_timer_falls_back_to_manual_scale() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 16)?
    defer close(*r)
    r.render_scale = 0.875
    assert(!dynamic_resolution(*r, 400))
    assert(current_scale(&r) == 0.875)
    enabled := dynamic_resolution(*r, 60)
    assert(enabled == gfx.caps(gpu).timestamp_queries)
    assert(current_scale(&r) == (enabled ? f32(1) : f32(0.875)))
    assert(dynamic_resolution(*r, 0))
    assert(current_scale(&r) == 0.875)
    return ok
}

@test fun passes_follow_receivers_and_final_material_not_previous_frame() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 16)?
    defer close(*r)
    assert(r.pipelines[0] != gfx.empty_pipeline() && r.pipelines[1] != gfx.empty_pipeline())
    for i in 2..8 {
        assert(r.pipelines[i] == gfx.empty_pipeline())
    }
    r.active = true
    r.offscreen = true
    r.camera = camera_look({0, 0, 6}, {})
    shadows(*r, true)
    h := cube(*r)?
    view := viewport.View{64, 64, 64, 64, 1}
    for step in 0..6 {
        begin(*r, 64, 64)
        r.shadow_only = step == 1
        if step > 0 {
            draw(*r, h, cast_shadow: step != 3, two_sided: step == 4)?
        }
        // Options changed by the UI after submission affect this frame.
        grid(*r, step >= 4 ? 1 : 0)
        glow(*r, step >= 4)
        r.shadow_strength = step == 5 ? 0 : 1
        prepare(*r, view)?
        assert(r.shadow_ready == (step == 2 || step == 4))
        if step < 2 {
            assert(r.shadow_width == 0 && r.shadow_pipeline[0] == gfx.empty_pipeline())
        } else {
            assert(r.shadow_width > 0 && r.shadow_pipeline[0] != gfx.empty_pipeline())
        }
        assert(r.shadow_pipeline[1] == gfx.empty_pipeline())
        assert((r.both_shadow[1] != gfx.empty_pipeline()) == (step >= 4))
        assert((r.both[6] != gfx.empty_pipeline()) == (step >= 4))
        assert((r.pipelines[6] != gfx.empty_pipeline()) == (step == 5))
        assert(gfx.begin_frame(gpu)?)
        record(*r, view)?
        gfx.cancel_frame(gpu)
        assert(r.stats.shadow_draws == (r.shadow_ready ? 1 : 0))
        assert(r.instances.len == (step < 2 ? 0 : 1))
    }
    return ok
}

@test fun coarse_depth_never_hides_a_visible_tile_or_closes_a_crack() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 16)?
    defer close(*r)
    r.camera = camera_look({0, 0, 4}, {})
    accepted := 0
    for round in 0..13 {
        r.camera.roll = f32(round * 17)
        begin(*r, 400, 240)
        assert(r.cover.len == 0)
        for part in 0..7 {
            z := f32(part) * 0.41
            offset := f32(part % 3) - 1
            occluder(*r, {offset, 0, z}, {0.87, 0, 0.7 * offset}, {0.1, 1.1, 0.3})
            if r.cover.len == 0 {
                continue
            }
            // Reconstruct both bit ranges independently of the span builder.
            occupied: u64
            for tile in 0..960 {
                if r.cover[tile] > 0 {
                    occupied |= u64(1) << (tile % 40)
                    occupied |= u64(1) << (40 + tile / 40)
                }
            }
            assert(r.cover_axes == occupied)
            for block in 0..60 {
                depth := r.cover[960 + block]
                assert(r.cover[1020] <= depth)
                if depth > 0 {
                    accepted += 1
                    for y in 0..4 {
                        for x in 0..4 {
                            assert(r.cover[(block / 10 * 4 + y) * 40 + block % 10 * 4 + x] >= depth)
                        }
                    }
                }
            }
            for n in 0..61 {
                x0, y0 := (n * 13) % 20, (n * 7) % 12
                x1, y1 := x0 + (n * 17) % 20, y0 + n % 12
                depth := f32(n % 12) * 0.09
                all := true
                for y in y0..y1 + 1 {
                    for x in x0..x1 + 1 {
                        all = all && r.cover[y * 40 + x] > depth
                    }
                }
                assert(behind_tiles(r.cover, x0, x1, y0, y1, depth) == all)
            }
        }
    }
    assert(accepted > 100)
    return ok
}

@test fun screen_depth_requires_all_blocks_and_resets_between_frames() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 16)?
    defer close(*r)
    r.camera = camera_look({0, 0, 4}, {})
    r.active = true
    mesh := cube(*r)?
    begin(*r, 400, 240)
    for side in &f32[2] {
        -1, 1
    } {
        occluder(*r, {4.001 * side, 0, 2}, {4, 0, 0}, {0, 4, 0})
        assert(r.cover[1020] == 0)
    }
    draw(*r, mesh, identity())?
    assert(r.stats.culled == 0)
    occluder(*r, {0, 0, 1.5}, {1.1, 0, 0}, {0, 4, 0})
    assert(r.cover_axes == ~u64(0))
    assert(r.cover[1020] > 0.39 && r.cover[1020] <= 0.4)
    for t in 0..960 {
        assert(r.cover[t] >= r.cover[1020])
    }
    draw(*r, mesh, identity())?
    assert(r.stats.culled == 1)
    // An object straddling the middle plane and a closer one stay visible.
    draw(*r, mesh, {position: {0, 0, 1.5}, scale: {0.2, 0.2, 0.2}})?
    draw(*r, mesh, {position: {0, 0, 3}, scale: {0.2, 0.2, 0.2}})?
    assert(r.stats.culled == 1)
    begin(*r, 400, 240)
    occluder(*r, {0, 0, 2}, {0.4, 0, 0}, {0, 0.4, 0})
    assert(r.cover[1020] == 0)
    assert(r.cover_axes != 0 && r.cover_axes != ~u64(0))
    // A horizontal gap exercises the high row bits independently of X.
    begin(*r, 400, 240)
    for side in &f32[2] {
        -1, 1
    } {
        occluder(*r, {0, 4.001 * side, 2}, {4, 0, 0}, {0, 4, 0})
    }
    assert((r.cover_axes & (u64(1) << 63)) != 0)
    assert((r.cover_axes & (u64(1) << 52)) == 0)
    draw(*r, mesh, identity())?
    assert(r.stats.culled == 0)
    return ok
}

@test fun partial_blocks_inspect_only_the_projected_cells() {
    tiles: list[f32]
    tiles.reserve(1021)
    for n in 0..1021 {
        tiles.push(1)
    }
    tiles[1020] = 0
    for n in 0..960 {
        x, y := n % 40, n / 40
        block := 960 + (y / 4) * 10 + x / 4
        tiles[block] = 0
        tiles[n] = 0.5
        // A cell at equal depth is visible. Exercise every position of a
        // gap, including cells just outside a partially covered block.
        assert(!behind_tiles(&tiles, 0, 39, 0, 23, 0.5))
        outside := x < 1 || y < 2 || x > 37 || y > 22
        assert(behind_tiles(&tiles, 1, 37, 2, 22, 0.5) == outside)
        outside = x < 3 || y < 1 || x > 10 || y > 4
        assert(behind_tiles(&tiles, 3, 10, 1, 4, 0.5) == outside)
        tiles[n] = 1
        tiles[block] = 1
    }
}
