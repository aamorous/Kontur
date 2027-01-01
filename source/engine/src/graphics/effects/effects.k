package effects

import "engine:internal/gfx"
import "engine:internal/render"
import "stream"

pub fun configure(kinds: &list[render.EffectKind], max_batches: u32 = 512) -> stream.Effects or string {
    if max_batches < 1 || max_batches > 8192 {
        return fail "effects.configure: max_batches 1..8192"
    }
    flags: bool[10]
    count, selection: u32
    for kind in &kinds {
        index := int(kind)
        if index < 1 || index > 9 {
            return fail "effects.configure: нужен эффект 1..9"
        }
        if !flags[index] {
            flags[index] = true
            count += 8
            selection |= u32(1) << u32(index)
        }
    }
    if flags[int(render.EffectKind.Blur)] {
        count += 8
    }
    return ok {max_batches: max_batches, resources: count, selection: selection, open: open, close: close}
}

// Prepare the selected pipeline set when the returned driver opens, before any
// draw. Standalone games need no separate provider/configure wiring.
pub fun driver(kinds: &list[render.EffectKind], max_batches: u32 = 512, passes: u32 = 8, wait_vsync: bool = true, preference: &gfx.Backend = gfx.Backend.Auto, frames: u32 = 2, extension: &stream.Extension? = none) -> render.Driver or string {
    if passes < 1 || passes > 64 {
        return fail "effects.driver: passes 1..64"
    }
    provider := configure(kinds, max_batches)?
    if kinds.len == 0 {
        return ok stream.driver(wait_vsync, preference, frames, extension, passes: passes)
    }
    return ok stream.driver(wait_vsync, preference, frames, extension, provider, passes)
}

file fun close(gpu: &gfx.Device) {}

file fun open(gpu: &gfx.Device, selection: u32) -> void or string {
    for index in 1..10 {
        if (selection & (u32(1) << u32(index))) == 0 {
            continue
        }
        code: Code
        switch index {
        case 1:
            code = code_flash()
        case 2:
            code = code_outline()
        case 3:
            code = code_gray()
        case 4:
            code = code_dissolve()
        case 5:
            code = code_wave()
        case 6:
            code = code_sway()
        case 7:
            code = code_grade()
        case 8:
            code = code_blur()
        case 9:
            code = code_sharp()
        }
        install(gpu, render.EffectKind(index), &code, false)?
        if index == 8 {
            install(gpu, render.EffectKind.Blur, code_blur_linear(), true)?
        }
    }
    return ok
}

file fun install(gpu: &gfx.Device, kind: &render.EffectKind, code: &Code, smooth: bool) -> void or string {
    attrs: list[gfx.Attr] = {{location: 0, components: 2, offset: 0}, {location: 1, components: 2, offset: 8}, {location: 2, components: 4, offset: 16, format: gfx.AttributeFormat.UNorm8}}
    for material in 0..2 {
        for blend in 0..4 {
            fragment := material == 0 ? (blend == 2 ? (code.texture_multiply).clone() : (code.texture).clone()) : (blend == 2 ? (code.sdf_multiply).clone() : blend == 3 ? (code.sdf_light).clone() : (code.sdf).clone())
            pipeline := gfx.pipeline(gpu, code.vertex, &fragment, 20, &attrs, {blend: blend == 0 ? gfx.Blend.Alpha : blend == 1 ? gfx.Blend.Add : blend == 2 ? gfx.Blend.Multiply : gfx.Blend.Light, blocks: {{name: "EffectBlock", slot: 0}}, bindings: {{name: "SPIRV_Cross_Combinedatlaslinear_sampler", texture_slot: 1, sampler_slot: 2}}})?
            stream.register_effect(kind, render.Material(material), render.Blend(blend), pipeline, smooth)?
        }
    }
    return ok
}
