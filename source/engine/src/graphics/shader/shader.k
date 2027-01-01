// shader.attach is resolved by the compiler. Its typed functions and resource
// arguments become a checked pair of static modules for the active renderer.
package shader

import "std:embed"
import "engine:internal/gfx"
import "engine:model"

pub struct Vertex {
    pub pos, normal: vec3
    pub uv: vec2
    pub color: vec4
}

pub struct Camera {
    pub mvp: mat4
}

pub struct Pixel {
    pub uv: vec2
    pub normal: vec3
    pub color: vec4
}

// Native builds may switch device on graphics recovery. Resolve the selected
// backend again in init, not once at process startup or once per frame.
pub fun choose(spirv, glsl330, glsl120, essl300, essl100, hlsl50, dxil, fallback: embed.Program = {}) -> embed.Program {
    switch gfx.selected_backend() {
    case Vulkan:
        if spirv.vertex.len != 0 {
            return spirv
        }
    case D3D12:
        if dxil.vertex.len != 0 {
            return dxil
        }
    case D3D11:
        if hlsl50.vertex.len != 0 {
            return hlsl50
        }
    case OpenGL, OpenGL2:
        if gfx.legacy_gl() {
            if essl100.vertex.len != 0 {
                return essl100
            }
            if glsl120.vertex.len != 0 {
                return glsl120
            }
        } else {
            if essl300.vertex.len != 0 {
                return essl300
            }
            if glsl330.vertex.len != 0 {
                return glsl330
            }
        }
    default:
    }
    return fallback
}

pub fun bind(mesh: &model.Mesh, program: &embed.Program, textured: bool, custom_vertex: bool = false, camera: bool = true) -> model.Mesh or string {
    return model.attach_surface(mesh, program, textured, custom_vertex, camera)
}

pub fun bind(r: *model.Renderer, mesh: &model.Mesh, program: &embed.Program, textured: bool, custom_vertex: bool = false, camera: bool = true) -> model.Mesh or string {
    return model.attach_surface(*r, mesh, program, textured, custom_vertex, camera)
}

pub fun bind_params[T](mesh: &model.Mesh, program: &embed.Program, textured: bool, params: &T, custom_vertex: bool = false, camera: bool = true) -> model.Mesh or string {
    return model.attach_parameters(mesh, program, textured, params, custom_vertex, camera)
}

pub fun bind_params[T](r: *model.Renderer, mesh: &model.Mesh, program: &embed.Program, textured: bool, params: &T, custom_vertex: bool = false, camera: bool = true) -> model.Mesh or string {
    return model.attach_parameters(*r, mesh, program, textured, params, custom_vertex, camera)
}

// Updates affect subsequent draws. Already submitted instances retain the
// parameter snapshot they had when draw was called.
pub fun update[T](mesh: &model.Mesh, params: &T) -> void or string {
    return model.update_parameters(mesh, params)
}

pub fun update[T](r: *model.Renderer, mesh: &model.Mesh, params: &T) -> void or string {
    return model.update_parameters(*r, mesh, params)
}
