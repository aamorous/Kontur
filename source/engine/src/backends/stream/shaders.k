package stream

import "std:embed"
import "engine:internal/gfx"

struct CanvasCode {
    vertex, texture, sdf, sdf_multiply, sdf_light: string
}

fun canvas_code() -> CanvasCode {
    when (build.renderer == "native" && (build.os == "linux" || build.os == "android" || build.os == "windows")) || build.renderer == "gl" || build.renderer == "gles" || build.renderer == "webgl2" {
        when build.renderer_d3d12 {
            if gfx.backend() == gfx.Backend.D3D12 {
                texture := embed.program("../../../assets/shaders/stream/canvas.k", name: "texture", target: "dxil", vertex: VertexLayout, uniform: Camera)
                sdf := embed.program("../../../assets/shaders/stream/canvas.k", name: "text", target: "dxil", vertex: VertexLayout, uniform: Camera)
                sdf_multiply := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_multiply", target: "dxil", vertex: VertexLayout, uniform: Camera)
                sdf_light := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_light", target: "dxil", vertex: VertexLayout, uniform: Camera)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_d3d11 {
            if gfx.backend() == gfx.Backend.D3D11 {
                texture := embed.program("../../../assets/shaders/stream/canvas.k", name: "texture", target: "hlsl50", vertex: VertexLayout, uniform: Camera)
                sdf := embed.program("../../../assets/shaders/stream/canvas.k", name: "text", target: "hlsl50", vertex: VertexLayout, uniform: Camera)
                sdf_multiply := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_multiply", target: "hlsl50", vertex: VertexLayout, uniform: Camera)
                sdf_light := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_light", target: "hlsl50", vertex: VertexLayout, uniform: Camera)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        when build.renderer_vulkan {
            if gfx.backend() == gfx.Backend.Vulkan {
                texture := embed.program("../../../assets/shaders/stream/canvas.k", name: "texture", target: "spirv", vertex: VertexLayout, uniform: Camera)
                sdf := embed.program("../../../assets/shaders/stream/canvas.k", name: "text", target: "spirv", vertex: VertexLayout, uniform: Camera)
                sdf_multiply := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_multiply", target: "spirv", vertex: VertexLayout, uniform: Camera)
                sdf_light := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_light", target: "spirv", vertex: VertexLayout, uniform: Camera)
                return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
            }
        }
        if gfx.backend() == gfx.Backend.OpenGL {
            if gfx.legacy_gl() {
                when build.renderer_gles2 || build.renderer_webgl1 {
                    texture := embed.program("../../../assets/shaders/stream/canvas.k", name: "texture", target: "essl100", vertex: VertexLayout, uniform: Camera)
                    sdf := embed.program("../../../assets/shaders/stream/canvas.k", name: "text", target: "essl100", vertex: VertexLayout, uniform: Camera)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_multiply", target: "essl100", vertex: VertexLayout, uniform: Camera)
                    sdf_light := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_light", target: "essl100", vertex: VertexLayout, uniform: Camera)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl2 {
                    texture := embed.program("../../../assets/shaders/stream/canvas.k", name: "texture", target: "glsl120", vertex: VertexLayout, uniform: Camera)
                    sdf := embed.program("../../../assets/shaders/stream/canvas.k", name: "text", target: "glsl120", vertex: VertexLayout, uniform: Camera)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_multiply", target: "glsl120", vertex: VertexLayout, uniform: Camera)
                    sdf_light := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_light", target: "glsl120", vertex: VertexLayout, uniform: Camera)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            } else {
                when build.renderer_gles || build.renderer_webgl2 {
                    texture := embed.program("../../../assets/shaders/stream/canvas.k", name: "texture", target: "essl300", vertex: VertexLayout, uniform: Camera)
                    sdf := embed.program("../../../assets/shaders/stream/canvas.k", name: "text", target: "essl300", vertex: VertexLayout, uniform: Camera)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_multiply", target: "essl300", vertex: VertexLayout, uniform: Camera)
                    sdf_light := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_light", target: "essl300", vertex: VertexLayout, uniform: Camera)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
                when build.renderer_gl {
                    texture := embed.program("../../../assets/shaders/stream/canvas.k", name: "texture", target: "glsl330", vertex: VertexLayout, uniform: Camera)
                    sdf := embed.program("../../../assets/shaders/stream/canvas.k", name: "text", target: "glsl330", vertex: VertexLayout, uniform: Camera)
                    sdf_multiply := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_multiply", target: "glsl330", vertex: VertexLayout, uniform: Camera)
                    sdf_light := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_light", target: "glsl330", vertex: VertexLayout, uniform: Camera)
                    return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
                }
            }
        }
        panic("gfx: shader format for the selected renderer was not included in this build")
    } else {
        texture := embed.program("../../../assets/shaders/stream/canvas.k", name: "texture", vertex: VertexLayout, uniform: Camera)
        sdf := embed.program("../../../assets/shaders/stream/canvas.k", name: "text", vertex: VertexLayout, uniform: Camera)
        sdf_multiply := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_multiply", vertex: VertexLayout, uniform: Camera)
        sdf_light := embed.program("../../../assets/shaders/stream/canvas.k", name: "text_light", vertex: VertexLayout, uniform: Camera)
        return {vertex: (texture.vertex).clone(), texture: (texture.fragment).clone(), sdf: (sdf.fragment).clone(), sdf_multiply: (sdf_multiply.fragment).clone(), sdf_light: (sdf_light.fragment).clone()}
    }
}
