package stream

import "engine:internal/gfx"
import "engine:internal/render"

// Separate optional provider: applications not importing engine:effects don't
// embed effect programs or create those pipelines. There is no draw callback.
pub struct Effects {
    pub max_batches, resources, selection: u32
    pub open: fun(&gfx.Device, u32) -> void or string
    pub close: fun(&gfx.Device)
}

pub struct EffectBlock {
    pub view, parameters, color, region, texel: vec4
}

pub fun register_effect(kind: &render.EffectKind, material: &render.Material, blend: &render.Blend, pipeline: &gfx.Pipeline, smooth: bool = false) -> void or string {
    index := int(kind) * 8 + int(material) * 4 + int(blend)
    if smooth {
        if kind != render.EffectKind.Blur {
            return fail "stream: linear variant only for blur"
        }
        index = 80 + int(material) * 4 + int(blend)
    }
    if int(kind) < 1 || int(kind) > 9 || index < 8 || index >= 88 || pipeline == (gfx.empty_pipeline()) {
        return fail "stream.register_effect: неверный pipeline"
    }
    effect_pipelines[index] = pipeline
    return ok
}

pub fun effect_ready(kind: &render.EffectKind) -> bool {
    index := int(kind)
    return index > 0 && index <= 9 && effect_pipelines[index * 8] != (gfx.empty_pipeline())
}
