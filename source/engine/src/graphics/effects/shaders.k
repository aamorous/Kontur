package effects

import "std:embed"
import "engine:internal/gfx"
import "stream"

struct VertexLayout {
    pos: vec2
    uv: vec2
    color: u8[4]
}

struct Code {
    vertex, texture, texture_multiply, sdf, sdf_multiply, sdf_light: string
}

fun code_flash() -> Code {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        when build.renderer_d3d12 {
            if gfx.backend() == gfx.Backend.D3D12 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_light", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_d3d11 {
            if gfx.backend() == gfx.Backend.D3D11 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_light", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_vulkan {
            if gfx.backend() == gfx.Backend.Vulkan {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_light", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        if gfx.backend() == gfx.Backend.OpenGL {
            if gfx.legacy_gl() {
                when build.renderer_gles2 || build.renderer_webgl1 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_light", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_light", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            } else {
                when build.renderer_gles || build.renderer_webgl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_light", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_light", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            }
        }
        panic("gfx: shader format for the selected renderer was not included in this build")
    } else {
        texture := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture", vertex: VertexLayout, uniform: stream.EffectBlock)
        texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_texture_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "flash_sdf_light", vertex: VertexLayout, uniform: stream.EffectBlock)
        return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
    }
}

fun code_outline() -> Code {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        when build.renderer_d3d12 {
            if gfx.backend() == gfx.Backend.D3D12 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_light", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_d3d11 {
            if gfx.backend() == gfx.Backend.D3D11 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_light", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_vulkan {
            if gfx.backend() == gfx.Backend.Vulkan {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_light", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        if gfx.backend() == gfx.Backend.OpenGL {
            if gfx.legacy_gl() {
                when build.renderer_gles2 || build.renderer_webgl1 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_light", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_light", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            } else {
                when build.renderer_gles || build.renderer_webgl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_light", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_light", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            }
        }
        panic("gfx: shader format for the selected renderer was not included in this build")
    } else {
        texture := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture", vertex: VertexLayout, uniform: stream.EffectBlock)
        texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_texture_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "outline_sdf_light", vertex: VertexLayout, uniform: stream.EffectBlock)
        return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
    }
}

fun code_gray() -> Code {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        when build.renderer_d3d12 {
            if gfx.backend() == gfx.Backend.D3D12 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_light", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_d3d11 {
            if gfx.backend() == gfx.Backend.D3D11 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_light", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_vulkan {
            if gfx.backend() == gfx.Backend.Vulkan {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_light", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        if gfx.backend() == gfx.Backend.OpenGL {
            if gfx.legacy_gl() {
                when build.renderer_gles2 || build.renderer_webgl1 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_light", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_light", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            } else {
                when build.renderer_gles || build.renderer_webgl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_light", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_light", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            }
        }
        panic("gfx: shader format for the selected renderer was not included in this build")
    } else {
        texture := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture", vertex: VertexLayout, uniform: stream.EffectBlock)
        texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_texture_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "gray_sdf_light", vertex: VertexLayout, uniform: stream.EffectBlock)
        return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
    }
}

fun code_dissolve() -> Code {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        when build.renderer_d3d12 {
            if gfx.backend() == gfx.Backend.D3D12 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_light", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_d3d11 {
            if gfx.backend() == gfx.Backend.D3D11 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_light", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_vulkan {
            if gfx.backend() == gfx.Backend.Vulkan {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_light", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        if gfx.backend() == gfx.Backend.OpenGL {
            if gfx.legacy_gl() {
                when build.renderer_gles2 || build.renderer_webgl1 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_light", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_light", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            } else {
                when build.renderer_gles || build.renderer_webgl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_light", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_light", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            }
        }
        panic("gfx: shader format for the selected renderer was not included in this build")
    } else {
        texture := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture", vertex: VertexLayout, uniform: stream.EffectBlock)
        texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_texture_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "dissolve_sdf_light", vertex: VertexLayout, uniform: stream.EffectBlock)
        return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
    }
}

fun code_wave() -> Code {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        when build.renderer_d3d12 {
            if gfx.backend() == gfx.Backend.D3D12 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_light", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_d3d11 {
            if gfx.backend() == gfx.Backend.D3D11 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_light", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_vulkan {
            if gfx.backend() == gfx.Backend.Vulkan {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_light", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        if gfx.backend() == gfx.Backend.OpenGL {
            if gfx.legacy_gl() {
                when build.renderer_gles2 || build.renderer_webgl1 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_light", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_light", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            } else {
                when build.renderer_gles || build.renderer_webgl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_light", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_light", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            }
        }
        panic("gfx: shader format for the selected renderer was not included in this build")
    } else {
        texture := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture", vertex: VertexLayout, uniform: stream.EffectBlock)
        texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_texture_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "wave_sdf_light", vertex: VertexLayout, uniform: stream.EffectBlock)
        return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
    }
}

fun code_sway() -> Code {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        when build.renderer_d3d12 {
            if gfx.backend() == gfx.Backend.D3D12 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_light", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_d3d11 {
            if gfx.backend() == gfx.Backend.D3D11 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_light", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_vulkan {
            if gfx.backend() == gfx.Backend.Vulkan {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_light", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        if gfx.backend() == gfx.Backend.OpenGL {
            if gfx.legacy_gl() {
                when build.renderer_gles2 || build.renderer_webgl1 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_light", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_light", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            } else {
                when build.renderer_gles || build.renderer_webgl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_light", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_light", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            }
        }
        panic("gfx: shader format for the selected renderer was not included in this build")
    } else {
        texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture", vertex: VertexLayout, uniform: stream.EffectBlock)
        texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_texture_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sway_sdf_light", vertex: VertexLayout, uniform: stream.EffectBlock)
        return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
    }
}

fun code_grade() -> Code {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        when build.renderer_d3d12 {
            if gfx.backend() == gfx.Backend.D3D12 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_light", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_d3d11 {
            if gfx.backend() == gfx.Backend.D3D11 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_light", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_vulkan {
            if gfx.backend() == gfx.Backend.Vulkan {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_light", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        if gfx.backend() == gfx.Backend.OpenGL {
            if gfx.legacy_gl() {
                when build.renderer_gles2 || build.renderer_webgl1 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_light", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_light", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            } else {
                when build.renderer_gles || build.renderer_webgl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_light", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_light", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            }
        }
        panic("gfx: shader format for the selected renderer was not included in this build")
    } else {
        texture := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture", vertex: VertexLayout, uniform: stream.EffectBlock)
        texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_texture_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "grade_sdf_light", vertex: VertexLayout, uniform: stream.EffectBlock)
        return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
    }
}

fun code_blur() -> Code {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        when build.renderer_d3d12 {
            if gfx.backend() == gfx.Backend.D3D12 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_light", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_d3d11 {
            if gfx.backend() == gfx.Backend.D3D11 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_light", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_vulkan {
            if gfx.backend() == gfx.Backend.Vulkan {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_light", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        if gfx.backend() == gfx.Backend.OpenGL {
            if gfx.legacy_gl() {
                when build.renderer_gles2 || build.renderer_webgl1 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_light", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_light", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            } else {
                when build.renderer_gles || build.renderer_webgl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_light", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_light", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            }
        }
        panic("gfx: shader format for the selected renderer was not included in this build")
    } else {
        texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture", vertex: VertexLayout, uniform: stream.EffectBlock)
        texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_texture_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_sdf_light", vertex: VertexLayout, uniform: stream.EffectBlock)
        return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
    }
}

fun code_sharp() -> Code {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        when build.renderer_d3d12 {
            if gfx.backend() == gfx.Backend.D3D12 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_light", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_d3d11 {
            if gfx.backend() == gfx.Backend.D3D11 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_light", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_vulkan {
            if gfx.backend() == gfx.Backend.Vulkan {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_light", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        if gfx.backend() == gfx.Backend.OpenGL {
            if gfx.legacy_gl() {
                when build.renderer_gles2 || build.renderer_webgl1 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_light", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_light", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            } else {
                when build.renderer_gles || build.renderer_webgl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_light", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_light", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            }
        }
        panic("gfx: shader format for the selected renderer was not included in this build")
    } else {
        texture := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture", vertex: VertexLayout, uniform: stream.EffectBlock)
        texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_texture_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "sharp_sdf_light", vertex: VertexLayout, uniform: stream.EffectBlock)
        return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
    }
}

fun code_blur_linear() -> Code {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        when build.renderer_d3d12 {
            if gfx.backend() == gfx.Backend.D3D12 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_multiply", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_light", target: "dxil", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_d3d11 {
            if gfx.backend() == gfx.Backend.D3D11 {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_multiply", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_light", target: "hlsl50", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_vulkan {
            if gfx.backend() == gfx.Backend.Vulkan {
                texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_multiply", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_light", target: "spirv", vertex: VertexLayout, uniform: stream.EffectBlock)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        if gfx.backend() == gfx.Backend.OpenGL {
            if gfx.legacy_gl() {
                when build.renderer_gles2 || build.renderer_webgl1 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_multiply", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_light", target: "essl100", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_multiply", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_light", target: "glsl120", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            } else {
                when build.renderer_gles || build.renderer_webgl2 {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_multiply", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_light", target: "essl300", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl {
                    texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_multiply", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_light", target: "glsl330", vertex: VertexLayout, uniform: stream.EffectBlock)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            }
        }
        panic("gfx: shader format for the selected renderer was not included in this build")
    } else {
        texture := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture", vertex: VertexLayout, uniform: stream.EffectBlock)
        texture_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_texture_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_multiply := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_multiply", vertex: VertexLayout, uniform: stream.EffectBlock)
        sdf_light := embed.program("../../../assets/shaders/stream/effects.k", name: "blur_linear_sdf_light", vertex: VertexLayout, uniform: stream.EffectBlock)
        return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), texture_multiply: (texture_multiply.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
    }
}
