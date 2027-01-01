package model

import "std:embed"
import "engine:internal/gfx"

struct Code {
    vertex, lit, grid, glow, glow_grid, shadow, shadow_cutout, shell, peel, composite_vertex, composite_fragment, sky_fragment: string
}

fun shader_code(compact: bool) -> Code {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" || build.renderer == "gl2" || build.renderer == "gles2" || build.renderer == "webgl1" {
        when build.renderer_d3d12 {
            if gfx.backend() == gfx.Backend.D3D12 {
                basic := embed.program("../../../assets/shaders/model/surface.k", name: "compact", target: "dxil", vertex: ShaderLayout, uniform: CameraBlock)
                shadow := embed.program("../../../assets/shaders/model/surface.k", name: "shadow", target: "dxil", vertex: ShaderLayout, uniform: CameraBlock)
                cutout := embed.program("../../../assets/shaders/model/surface.k", name: "cutout", target: "dxil", vertex: ShaderLayout, uniform: CameraBlock)
                shell := embed.program("../../../assets/shaders/model/surface.k", name: "shell", target: "dxil", vertex: ShaderLayout, uniform: CameraBlock)
                peel := embed.program("../../../assets/shaders/model/surface.k", name: "peel", target: "dxil", vertex: ShaderLayout, uniform: CameraBlock)
                composite := embed.program("../../../assets/shaders/model/composite.k", name: "composite", target: "dxil", vertex: QuadVertex, uniform: Background)
                sky := embed.program("../../../assets/shaders/model/composite.k", name: "sky", target: "dxil", vertex: QuadVertex, uniform: Sky)
                when build.model_compact_only {
                    return {vertex: (basic.vertex).clone(), lit: (basic.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                } else {
                lit := embed.program("../../../assets/shaders/model/surface.k", name: "lit", target: "dxil", vertex: ShaderLayout, uniform: CameraBlock)
                grid := embed.program("../../../assets/shaders/model/surface.k", name: "grid", target: "dxil", vertex: ShaderLayout, uniform: CameraBlock)
                glow := embed.program("../../../assets/shaders/model/surface.k", name: "glow", target: "dxil", vertex: ShaderLayout, uniform: CameraBlock)
                glow_grid := embed.program("../../../assets/shaders/model/surface.k", name: "glow_grid", target: "dxil", vertex: ShaderLayout, uniform: CameraBlock)
                return {vertex: (lit.vertex).clone(), lit: compact ? (basic.fragment).clone() : (lit.fragment).clone(), grid: (grid.fragment).clone(), glow: (glow.fragment).clone(), glow_grid: (glow_grid.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                }
            }
        }
        when build.renderer_d3d11 {
            if gfx.backend() == gfx.Backend.D3D11 {
                basic := embed.program("../../../assets/shaders/model/surface.k", name: "compact", target: "hlsl50", vertex: ShaderLayout, uniform: CameraBlock)
                shadow := embed.program("../../../assets/shaders/model/surface.k", name: "shadow", target: "hlsl50", vertex: ShaderLayout, uniform: CameraBlock)
                cutout := embed.program("../../../assets/shaders/model/surface.k", name: "cutout", target: "hlsl50", vertex: ShaderLayout, uniform: CameraBlock)
                shell := embed.program("../../../assets/shaders/model/surface.k", name: "shell", target: "hlsl50", vertex: ShaderLayout, uniform: CameraBlock)
                peel := embed.program("../../../assets/shaders/model/surface.k", name: "peel", target: "hlsl50", vertex: ShaderLayout, uniform: CameraBlock)
                composite := embed.program("../../../assets/shaders/model/composite.k", name: "composite", target: "hlsl50", vertex: QuadVertex, uniform: Background)
                sky := embed.program("../../../assets/shaders/model/composite.k", name: "sky", target: "hlsl50", vertex: QuadVertex, uniform: Sky)
                when build.model_compact_only {
                    return {vertex: (basic.vertex).clone(), lit: (basic.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                } else {
                lit := embed.program("../../../assets/shaders/model/surface.k", name: "lit", target: "hlsl50", vertex: ShaderLayout, uniform: CameraBlock)
                grid := embed.program("../../../assets/shaders/model/surface.k", name: "grid", target: "hlsl50", vertex: ShaderLayout, uniform: CameraBlock)
                glow := embed.program("../../../assets/shaders/model/surface.k", name: "glow", target: "hlsl50", vertex: ShaderLayout, uniform: CameraBlock)
                glow_grid := embed.program("../../../assets/shaders/model/surface.k", name: "glow_grid", target: "hlsl50", vertex: ShaderLayout, uniform: CameraBlock)
                return {vertex: (lit.vertex).clone(), lit: compact ? (basic.fragment).clone() : (lit.fragment).clone(), grid: (grid.fragment).clone(), glow: (glow.fragment).clone(), glow_grid: (glow_grid.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                }
            }
        }
        when build.renderer_vulkan {
            if gfx.backend() == gfx.Backend.Vulkan {
                basic := embed.program("../../../assets/shaders/model/surface.k", name: "compact", target: "spirv", vertex: ShaderLayout, uniform: CameraBlock)
                shadow := embed.program("../../../assets/shaders/model/surface.k", name: "shadow", target: "spirv", vertex: ShaderLayout, uniform: CameraBlock)
                cutout := embed.program("../../../assets/shaders/model/surface.k", name: "cutout", target: "spirv", vertex: ShaderLayout, uniform: CameraBlock)
                shell := embed.program("../../../assets/shaders/model/surface.k", name: "shell", target: "spirv", vertex: ShaderLayout, uniform: CameraBlock)
                peel := embed.program("../../../assets/shaders/model/surface.k", name: "peel", target: "spirv", vertex: ShaderLayout, uniform: CameraBlock)
                composite := embed.program("../../../assets/shaders/model/composite.k", name: "composite", target: "spirv", vertex: QuadVertex, uniform: Background)
                sky := embed.program("../../../assets/shaders/model/composite.k", name: "sky", target: "spirv", vertex: QuadVertex, uniform: Sky)
                when build.model_compact_only {
                    return {vertex: (basic.vertex).clone(), lit: (basic.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                } else {
                lit := embed.program("../../../assets/shaders/model/surface.k", name: "lit", target: "spirv", vertex: ShaderLayout, uniform: CameraBlock)
                grid := embed.program("../../../assets/shaders/model/surface.k", name: "grid", target: "spirv", vertex: ShaderLayout, uniform: CameraBlock)
                glow := embed.program("../../../assets/shaders/model/surface.k", name: "glow", target: "spirv", vertex: ShaderLayout, uniform: CameraBlock)
                glow_grid := embed.program("../../../assets/shaders/model/surface.k", name: "glow_grid", target: "spirv", vertex: ShaderLayout, uniform: CameraBlock)
                return {vertex: (lit.vertex).clone(), lit: compact ? (basic.fragment).clone() : (lit.fragment).clone(), grid: (grid.fragment).clone(), glow: (glow.fragment).clone(), glow_grid: (glow_grid.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                }
            }
        }
        if gfx.backend() == gfx.Backend.OpenGL {
            if gfx.legacy_gl() {
                when build.renderer_gles2 || build.renderer_webgl1 || build.renderer == "gles2" || build.renderer == "webgl1" {
                    basic := embed.program("../../../assets/shaders/model/surface.k", name: "compact_legacy", target: "essl100", vertex: ShaderLayout, uniform: CameraBlock)
                    shadow := embed.program("../../../assets/shaders/model/surface.k", name: "shadow", target: "essl100", vertex: ShaderLayout, uniform: CameraBlock)
                    cutout := embed.program("../../../assets/shaders/model/surface.k", name: "cutout", target: "essl100", vertex: ShaderLayout, uniform: CameraBlock)
                    shell := embed.program("../../../assets/shaders/model/surface.k", name: "shell", target: "essl100", vertex: ShaderLayout, uniform: CameraBlock)
                    peel := embed.program("../../../assets/shaders/model/surface.k", name: "peel", target: "essl100", vertex: ShaderLayout, uniform: CameraBlock)
                    composite := embed.program("../../../assets/shaders/model/composite.k", name: "composite_legacy", target: "essl100", vertex: QuadVertex, uniform: Background)
                    sky := embed.program("../../../assets/shaders/model/composite.k", name: "sky_legacy", target: "essl100", vertex: QuadVertex, uniform: Sky)
                    when build.model_compact_only {
                        return {vertex: (basic.vertex).clone(), lit: (basic.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                    } else {
                    lit := embed.program("../../../assets/shaders/model/surface.k", name: "lit_legacy", target: "essl100", vertex: ShaderLayout, uniform: CameraBlock)
                    grid := embed.program("../../../assets/shaders/model/surface.k", name: "grid_legacy", target: "essl100", vertex: ShaderLayout, uniform: CameraBlock)
                    glow := embed.program("../../../assets/shaders/model/surface.k", name: "glow_legacy", target: "essl100", vertex: ShaderLayout, uniform: CameraBlock)
                    glow_grid := embed.program("../../../assets/shaders/model/surface.k", name: "glow_grid_legacy", target: "essl100", vertex: ShaderLayout, uniform: CameraBlock)
                    return {vertex: (lit.vertex).clone(), lit: compact ? (basic.fragment).clone() : (lit.fragment).clone(), grid: (grid.fragment).clone(), glow: (glow.fragment).clone(), glow_grid: (glow_grid.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                    }
                }
                when build.renderer_gl2 || build.renderer == "gl2" {
                    basic := embed.program("../../../assets/shaders/model/surface.k", name: "compact_legacy", target: "glsl120", vertex: ShaderLayout, uniform: CameraBlock)
                    shadow := embed.program("../../../assets/shaders/model/surface.k", name: "shadow", target: "glsl120", vertex: ShaderLayout, uniform: CameraBlock)
                    cutout := embed.program("../../../assets/shaders/model/surface.k", name: "cutout", target: "glsl120", vertex: ShaderLayout, uniform: CameraBlock)
                    shell := embed.program("../../../assets/shaders/model/surface.k", name: "shell", target: "glsl120", vertex: ShaderLayout, uniform: CameraBlock)
                    peel := embed.program("../../../assets/shaders/model/surface.k", name: "peel", target: "glsl120", vertex: ShaderLayout, uniform: CameraBlock)
                    composite := embed.program("../../../assets/shaders/model/composite.k", name: "composite_legacy", target: "glsl120", vertex: QuadVertex, uniform: Background)
                    sky := embed.program("../../../assets/shaders/model/composite.k", name: "sky_legacy", target: "glsl120", vertex: QuadVertex, uniform: Sky)
                    when build.model_compact_only {
                        return {vertex: (basic.vertex).clone(), lit: (basic.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                    } else {
                    lit := embed.program("../../../assets/shaders/model/surface.k", name: "lit_legacy", target: "glsl120", vertex: ShaderLayout, uniform: CameraBlock)
                    grid := embed.program("../../../assets/shaders/model/surface.k", name: "grid_legacy", target: "glsl120", vertex: ShaderLayout, uniform: CameraBlock)
                    glow := embed.program("../../../assets/shaders/model/surface.k", name: "glow_legacy", target: "glsl120", vertex: ShaderLayout, uniform: CameraBlock)
                    glow_grid := embed.program("../../../assets/shaders/model/surface.k", name: "glow_grid_legacy", target: "glsl120", vertex: ShaderLayout, uniform: CameraBlock)
                    return {vertex: (lit.vertex).clone(), lit: compact ? (basic.fragment).clone() : (lit.fragment).clone(), grid: (grid.fragment).clone(), glow: (glow.fragment).clone(), glow_grid: (glow_grid.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                    }
                }
            } else {
                when build.renderer_gles || build.renderer_webgl2 {
                    basic := embed.program("../../../assets/shaders/model/surface.k", name: "compact", target: "essl300", vertex: ShaderLayout, uniform: CameraBlock)
                    shadow := embed.program("../../../assets/shaders/model/surface.k", name: "shadow", target: "essl300", vertex: ShaderLayout, uniform: CameraBlock)
                    cutout := embed.program("../../../assets/shaders/model/surface.k", name: "cutout", target: "essl300", vertex: ShaderLayout, uniform: CameraBlock)
                    shell := embed.program("../../../assets/shaders/model/surface.k", name: "shell", target: "essl300", vertex: ShaderLayout, uniform: CameraBlock)
                    peel := embed.program("../../../assets/shaders/model/surface.k", name: "peel", target: "essl300", vertex: ShaderLayout, uniform: CameraBlock)
                    composite := embed.program("../../../assets/shaders/model/composite.k", name: "composite", target: "essl300", vertex: QuadVertex, uniform: Background)
                    sky := embed.program("../../../assets/shaders/model/composite.k", name: "sky", target: "essl300", vertex: QuadVertex, uniform: Sky)
                    when build.model_compact_only {
                        return {vertex: (basic.vertex).clone(), lit: (basic.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                    } else {
                    lit := embed.program("../../../assets/shaders/model/surface.k", name: "lit", target: "essl300", vertex: ShaderLayout, uniform: CameraBlock)
                    grid := embed.program("../../../assets/shaders/model/surface.k", name: "grid", target: "essl300", vertex: ShaderLayout, uniform: CameraBlock)
                    glow := embed.program("../../../assets/shaders/model/surface.k", name: "glow", target: "essl300", vertex: ShaderLayout, uniform: CameraBlock)
                    glow_grid := embed.program("../../../assets/shaders/model/surface.k", name: "glow_grid", target: "essl300", vertex: ShaderLayout, uniform: CameraBlock)
                    return {vertex: (lit.vertex).clone(), lit: compact ? (basic.fragment).clone() : (lit.fragment).clone(), grid: (grid.fragment).clone(), glow: (glow.fragment).clone(), glow_grid: (glow_grid.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                    }
                }
                when build.renderer_gl {
                    basic := embed.program("../../../assets/shaders/model/surface.k", name: "compact", target: "glsl330", vertex: ShaderLayout, uniform: CameraBlock)
                    shadow := embed.program("../../../assets/shaders/model/surface.k", name: "shadow", target: "glsl330", vertex: ShaderLayout, uniform: CameraBlock)
                    cutout := embed.program("../../../assets/shaders/model/surface.k", name: "cutout", target: "glsl330", vertex: ShaderLayout, uniform: CameraBlock)
                    shell := embed.program("../../../assets/shaders/model/surface.k", name: "shell", target: "glsl330", vertex: ShaderLayout, uniform: CameraBlock)
                    peel := embed.program("../../../assets/shaders/model/surface.k", name: "peel", target: "glsl330", vertex: ShaderLayout, uniform: CameraBlock)
                    composite := embed.program("../../../assets/shaders/model/composite.k", name: "composite", target: "glsl330", vertex: QuadVertex, uniform: Background)
                    sky := embed.program("../../../assets/shaders/model/composite.k", name: "sky", target: "glsl330", vertex: QuadVertex, uniform: Sky)
                    when build.model_compact_only {
                        return {vertex: (basic.vertex).clone(), lit: (basic.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                    } else {
                    lit := embed.program("../../../assets/shaders/model/surface.k", name: "lit", target: "glsl330", vertex: ShaderLayout, uniform: CameraBlock)
                    grid := embed.program("../../../assets/shaders/model/surface.k", name: "grid", target: "glsl330", vertex: ShaderLayout, uniform: CameraBlock)
                    glow := embed.program("../../../assets/shaders/model/surface.k", name: "glow", target: "glsl330", vertex: ShaderLayout, uniform: CameraBlock)
                    glow_grid := embed.program("../../../assets/shaders/model/surface.k", name: "glow_grid", target: "glsl330", vertex: ShaderLayout, uniform: CameraBlock)
                    return {vertex: (lit.vertex).clone(), lit: compact ? (basic.fragment).clone() : (lit.fragment).clone(), grid: (grid.fragment).clone(), glow: (glow.fragment).clone(), glow_grid: (glow_grid.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
                    }
                }
            }
        }
        panic("gfx: shader format for the selected renderer was not included in this build")
    } else {
        basic := embed.program("../../../assets/shaders/model/surface.k", name: "compact", vertex: ShaderLayout, uniform: CameraBlock)
        shadow := embed.program("../../../assets/shaders/model/surface.k", name: "shadow", vertex: ShaderLayout, uniform: CameraBlock)
        cutout := embed.program("../../../assets/shaders/model/surface.k", name: "cutout", vertex: ShaderLayout, uniform: CameraBlock)
        shell := embed.program("../../../assets/shaders/model/surface.k", name: "shell", vertex: ShaderLayout, uniform: CameraBlock)
        peel := embed.program("../../../assets/shaders/model/surface.k", name: "peel", vertex: ShaderLayout, uniform: CameraBlock)
        composite := embed.program("../../../assets/shaders/model/composite.k", name: "composite", vertex: QuadVertex, uniform: Background)
        sky := embed.program("../../../assets/shaders/model/composite.k", name: "sky", vertex: QuadVertex, uniform: Sky)
        when build.model_compact_only {
            return {vertex: (basic.vertex).clone(), lit: (basic.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
        } else {
        lit := embed.program("../../../assets/shaders/model/surface.k", name: "lit", vertex: ShaderLayout, uniform: CameraBlock)
        grid := embed.program("../../../assets/shaders/model/surface.k", name: "grid", vertex: ShaderLayout, uniform: CameraBlock)
        glow := embed.program("../../../assets/shaders/model/surface.k", name: "glow", vertex: ShaderLayout, uniform: CameraBlock)
        glow_grid := embed.program("../../../assets/shaders/model/surface.k", name: "glow_grid", vertex: ShaderLayout, uniform: CameraBlock)
        return {vertex: (lit.vertex).clone(), lit: compact ? (basic.fragment).clone() : (lit.fragment).clone(), grid: (grid.fragment).clone(), glow: (glow.fragment).clone(), glow_grid: (glow_grid.fragment).clone(), shadow: (shadow.fragment).clone(), shadow_cutout: (cutout.fragment).clone(), shell: (shell.fragment).clone(), peel: (peel.fragment).clone(), composite_vertex: (composite.vertex).clone(), composite_fragment: (composite.fragment).clone(), sky_fragment: (sky.fragment).clone()}
        }
    }
}
