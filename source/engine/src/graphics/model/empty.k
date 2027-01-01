package model

import "engine:internal/gfx"

pub fun empty_mesh_builder() -> MeshBuilder {
    return {}
}

pub fun empty_renderer() -> Renderer {
    return {
        gpu: gfx.empty_device(), lightmap: gfx.empty_texture(), lens: empty_magnifier(), reflection: empty_reflection(),
        pipelines: {gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline(), gfx.empty_pipeline()},
        shadow_pipeline: {gfx.empty_pipeline(), gfx.empty_pipeline()}, shell_pipeline: gfx.empty_pipeline(),
        composite: gfx.empty_pipeline(), sky: gfx.empty_pipeline(), quad: gfx.empty_buffer(), white: gfx.empty_texture(), sampler: gfx.empty_sampler(), mip_sampler: gfx.empty_sampler(),
        color: gfx.empty_texture(), depth: gfx.empty_texture(), target: gfx.empty_target(),
        shadow_color: gfx.empty_texture(), shadow_depth: gfx.empty_texture(), shadow_target: gfx.empty_target(), shadow_sampler: gfx.empty_sampler()
    }
}
