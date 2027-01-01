package model

import "engine:internal/gfx"
import "services"

@test fun window_warmup_fills_the_same_caches_once() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    services.configure_performance({prewarm_shaders: true}, 60)?
    defer {
        _ = services.configure_performance({}, 0)
    }
    r := open(gpu, 32)?
    defer close(*r)
    both := r.both[0]
    depth := r.shadow_pipeline[0]
    assert(both != gfx.empty_pipeline() && r.both[1] != gfx.empty_pipeline())
    assert(depth != gfx.empty_pipeline() && r.both_shadow[0] != gfx.empty_pipeline())
    prewarm(*r)?
    assert(r.both[0] == both && r.shadow_pipeline[0] == depth)
    close(*r)
    switch prewarm(*r) {
    case ok:
        assert(false)
    case fail:
    }
    return ok
}

@test fun model_variants_follow_build_flag() -> void or string {
    gpu := gfx.open(gfx.config())?
    defer gfx.close(gpu)
    r := open(gpu, 8)?
    defer close(*r)
    code := shader_code(r.compact)
    assert(code.vertex.len > 0 && code.lit.len > 0 && code.shadow.len > 0)
    when build.model_compact_only {
        assert(r.compact && code.grid.len == 0 && code.glow.len == 0 && code.glow_grid.len == 0)
    } else {
        assert(!r.compact && code.grid.len > 0 && code.glow.len > 0 && code.glow_grid.len > 0)
    }
    return ok
}
