// Physical layout shared with model.PackedVertex and model.Instance.
// Fields are unpacked at the entry point, so only the attributes a user
// actually reads survive SPIR-V dead-code elimination.
fun kg_mesh_inputs(s: *KgStage, camera: bool) {
    for location, name in & {"pos", "normal", "uv", "m0", "m1", "m2", "n0", "n1", "n2", "uv_rect", "tint"} {
        ty := location == 0 ? "vec3" : location == 2 ? "vec2" : "vec4"
        s.declarations.push("layout(location={location}) in {ty} k_in_{name};\n")
    }
    if camera {
        s.declarations.push("layout(std140,set=0,binding=0) uniform KonturCamera {{ mat4 view_projection; }} ku_camera;\n")
    }
    s.prelude.push("vec3 ku_n = (k_in_normal.xyz * 255.0 - 128.0) / 127.0;\n")
    s.prelude.push("vec3 ku_normal = vec3(dot(k_in_n0.xyz, ku_n), dot(k_in_n1.xyz, ku_n), dot(k_in_n2.xyz, ku_n));\n")
    s.prelude.push("float ku_norm2 = dot(ku_normal, ku_normal);\nku_normal = ku_norm2 > 1.0e-20 ? ku_normal * inversesqrt(max(ku_norm2, 1.0e-20)) : vec3(0.0);\n")
    s.prelude.push("vec2 ku_uv = k_in_uv_rect.xy + k_in_uv * k_in_uv_rect.zw;\n")
}

fun kg_mesh_vertex(m: *KgModule, s: *KgStage, f: &KgFunction) {
    if f.args[0].ty != "shader.Vertex" || f.args.len > 2 ||
    (f.args.len == 2 && (f.args[1].role != "uniform" || f.args[1].ty != "shader.Camera")) {
        kg_error(*m, (kc_english() ? "shader.attach: @vertex expects shader.Vertex and optionally uniform shader.Camera" : "shader.attach: @vertex ожидает shader.Vertex и при необходимости uniform shader.Camera"), f.line)
        return
    }
    camera := f.args.len == 2
    kg_mesh_inputs(*s, camera)
    s.arguments = "KuVertex(k_in_pos, ku_normal, ku_uv, k_in_tint)"
    if camera {
        s.prelude.push("mat4 ku_model = mat4(")
        for i, component in & {"x", "y", "z", "w"} {
            last := i == 3 ? "1.0" : "0.0"
            s.prelude.push("vec4(k_in_m0.{component}, k_in_m1.{component}, k_in_m2.{component}, {last})")
            if i < 3 {
                s.prelude.push(", ")
            }
        }
        s.prelude.push(");\n")
        kg_append(*s.arguments, "KuCamera(ku_camera.view_projection * ku_model)")
    }
    if f.result_type == "vec4" {
        s.declarations.push("layout(location=0) out vec4 k_out_value;\n")
        s.output = "gl_Position = ku_result;\nk_out_value = k_in_tint;\n"
    } else {
        _ = kg_interface(*m, *s, f.result_type, false)
    }
}

fun kg_default_vertex(m: *KgModule, f: &KgFunction) -> string {
    s: KgStage
    kg_mesh_inputs(*s, true)
    if f.args[0].ty == "shader.Pixel" {
        s.declarations.push("layout(location=0) out vec2 k_out_uv;\nlayout(location=1) out vec3 k_out_normal;\nlayout(location=2) out vec4 k_out_color;\n")
        s.output = "k_out_uv = ku_uv;\nk_out_normal = ku_normal;\nk_out_color = k_in_tint;\n"
    } else if f.args[0].ty == "vec4" {
        s.declarations.push("layout(location=0) out vec4 k_out_value;\n")
        s.output = "k_out_value = k_in_tint;\n"
    } else {
        kg_error(*m, (kc_english() ? "shader.attach: without an explicit vertex stage the fragment takes shader.Pixel or vec4" : "shader.attach: без vertex фрагмент принимает shader.Pixel или vec4"), f.line)
        return ""
    }
    s.prelude.push("vec4 ku_p = vec4(k_in_pos, 1.0);\n")
    s.prelude.push("vec4 ku_world = vec4(dot(k_in_m0, ku_p), dot(k_in_m1, ku_p), dot(k_in_m2, ku_p), 1.0);\n")
    return "#version 450\n{s.declarations}void main() {{\n{s.prelude}gl_Position = ku_camera.view_projection * ku_world;\n{s.output}}\n"
}
