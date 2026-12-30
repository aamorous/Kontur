// The stage graph is topologically ordered and bounded before any backend
// tool is run. Helpers are shared by stages, emitted only when reachable.
struct KgStage {
    vertex, compute, attached: bool
    declarations, output, arguments, types, helpers, prelude: string
    active, ready, records: map[int, bool]
    work: map[int, int]
    sampler_needed, textured: bool
    settings: string
    bindings, uniform_slot: int
    simple_vertex: bool
}

fun kg_record_code(m: *KgModule, stage: *KgStage, id: int, depth: int = 0) {
    if stage.records.has(id) || m.failed {
        return
    }
    if depth > 12 {
        kg_error(*m, (kc_english() ? "Recursive or deeply nested struct" : "Циклическая или слишком глубокая структура"), m.records[id].line)
        return
    }
    r := m.records[id].clone()
    code := "struct {kg_gl_type(r.name)} {{\n"
    for f in &r.fields {
        if !kg_value_type(f.ty) {
            child := m.types.get(f.ty) or -1
            if child < 0 || f.count != 0 {
                kg_error(*m, (kc_english() ? "Invalid type {f.ty} for field {f.name}" : "Недопустимый тип {f.ty} поля {f.name}"), f.line)
                return
            }
            kg_record_code(*m, *stage, child, depth + 1)
        }
        code.push("    {kg_gl_field(f, "f_")};\n")
    }
    code.push("};\n")
    stage.types.push(&code)
    stage.records[id] = true
}

fun kg_reachable(m: *KgModule, bodies: &list[KgBody], stage: *KgStage, id, depth: int) -> int {
    if prior := stage.work.get(id) {
        return prior
    }
    if m.failed {
        return 0
    }
    if depth > 32 || stage.active.has(id) {
        kg_error(*m, (kc_english() ? "GPU recursion or call chain longer than 32" : "Рекурсия или цепочка вызовов GPU длиннее 32"), m.functions[id].line)
        return 0
    }
    stage.active[id] = true
    body := &bodies[id]
    if (stage.vertex || stage.compute) && body.fragment_only {
        kg_error(*m, (kc_english() ? "discard, derivatives and implicit texture levels require @fragment" : "discard, производные и неявный уровень текстуры требуют @fragment"), m.functions[id].line)
        return 0
    }
    for r in &body.records {
        kg_record_code(*m, *stage, r)
    }
    cost := body.work
    for index, call in &body.calls {
        per_call := kg_reachable(*m, bodies, *stage, call, depth + 1)
        cost += per_call * body.repeats[index]
        if m.failed || cost > 4194304 {
            kg_error(*m, (kc_english() ? "Too much work in one GPU stage" : "Слишком большой объём работы в одной стадии GPU"), m.functions[id].line)
            return 0
        }
    }
    if stage.helpers.len > 4194304 - body.code.len {
        kg_error(*m, (kc_english() ? "GPU stage too large" : "Слишком большая стадия GPU"), m.functions[id].line)
        return 0
    }
    stage.helpers.push("#line {m.functions[id].line}\n")
    // Mark each floating result, including helper returns. A precise
    // variable at the call site alone does not constrain the callee.
    // Record fields can hold floating results too. A precise record at
    // the caller does not propagate across the function return in glslang.
    if stage.compute && (kg_component(body.result_type) == "f32" || kg_matrix(body.result_type) || m.types.has(body.result_type)) {
        stage.helpers.push("precise ")
    }
    stage.helpers.push(body.code)
    stage.sampler_needed = stage.sampler_needed || body.default_sampler
    stage.work[id] = cost
    return cost
}

// The stage record fixes the wire layout, independently of dead field
// elimination in any one fragment. Keep attributes, system values and
// uniform blocks out of it. A GLSL vector plus swizzles is portable to
// GLES 2 / WebGL 1 where layout(component=...) is unavailable.
struct KgVarying {
    name, scalar, precision, values: string
    width, parts: int
    flat: bool
}

struct KgLane {
    slot, first, width: int
}

fun kg_varying(slots: *list[KgVarying], field: &KgField) -> KgLane {
    scalar := kg_component(field.ty)
    flat := field.role == "flat"
    width := kg_scalar(field.ty) ? 1 : kg_width(field.ty)
    for i in 0..slots.len {
        if slots[i].width + width > 4 || slots[i].scalar != scalar || slots[i].precision != field.precision || slots[i].flat != flat {
            continue
        }
        first := slots[i].width
        slots[i].width += width
        slots[i].parts += 1
        slots[i].values.push(", ku_result.f_{field.name}")
        slots[i].name = "k_link_{i}"
        return KgLane{slot: i, first: first, width: width}
    }
    slots.push({name: "k_out_{field.name}", scalar: scalar, precision: field.precision.clone(),
        values: "ku_result.f_{field.name}", width: width, parts: 1, flat: flat})
    return KgLane{slot: slots.len - 1, width: width}
}

fun kg_emit_varyings(s: *KgStage, slots: &list[KgVarying], input: bool) {
    direction := input ? "in" : "out"
    for i, slot in &slots {
        flat := slot.flat ? "flat " : ""
        kind := slot.scalar == "i32" ? "ivec" : slot.scalar == "u32" ? "uvec" : "vec"
        ty := slot.width == 1 ? kg_gl_type(slot.scalar) : "{kind}{slot.width}"
        s.declarations.push("layout(location={i}) {flat}{direction} {slot.precision}{ty} {slot.name};\n")
        if !input {
            value := slot.parts == 1 ? slot.values.clone() : "{ty}({slot.values})"
            s.output.push("{slot.name} = {value};\n")
        }
    }
}

fun kg_interface(m: *KgModule, stage: *KgStage, ty: &string, input: bool) -> string {
    vertex := stage.vertex
    fields := input && vertex
    if ty == "vec4" {
        if fields {
            stage.declarations.push("layout(location=0) in vec4 k_input;\n")
            stage.simple_vertex = true
            return "k_input"
        }
        if vertex {
            stage.declarations.push("layout(location=0) out vec4 k_out_value;\n")
            source := stage.simple_vertex ? "k_input" : "ku_result"
            stage.output.push("gl_Position = ku_result;\nk_out_value = {source};\n")
        } else {
            stage.declarations.push("layout(location=0) in vec4 k_out_value;\n")
        }
        return "k_out_value"
    }
    id := m.types.get(ty) or -1
    if id < 0 || !m.records[id].shader {
        kg_error(*m, (kc_english() ? "Stage interface type {ty} requires @shader struct" : "Тип {ty} на границе стадий требует @shader struct"))
        return ""
    }
    record := m.records[id].clone()
    location, positions := 0, 0
    arguments: string
    slots: list[KgVarying]
    lanes: list[KgLane]
    for f in &record.fields {
        if f.count != 0 || (!kg_scalar(f.ty) && kg_width(f.ty) == 0) {
            kg_error(*m, (kc_english() ? "Invalid interface type {f.ty}" : "Недопустимый тип интерфейса {f.ty}"), f.line)
            return ""
        }
        if f.role == "position" || (!fields && f.name == "position" && f.ty == "vec4" && f.role == "") {
            positions += 1
            if fields || f.ty != "vec4" || positions != 1 {
                kg_error(*m, (kc_english() ? "The @vertex result must contain exactly one position field of type vec4" : "position — единственное поле vec4 в результате @vertex"), f.line)
                return ""
            }
            if vertex {
                stage.output.push("gl_Position = ku_result.f_{f.name};\n")
            } else {
                lanes.push({slot: -1})
            }
            continue
        }
        if f.role == "vertex_id" || f.role == "instance_id" {
            if !fields || f.ty != "u32" {
                kg_error(*m, (kc_english() ? "{f.role} is only valid as a u32 input to @vertex" : "{f.role} допустим только как вход u32 в @vertex"), f.line)
                return ""
            }
            kg_append(*arguments, f.role == "vertex_id" ? "uint(gl_VertexIndex)" : "uint(gl_InstanceIndex)")
            continue
        }
        if f.role == "frag_coord" || f.role == "front_facing" {
            if vertex || (f.role == "frag_coord" ? f.ty != "vec4" : f.ty != "bool") {
                kg_error(*m, (kc_english() ? "Check the type and stage for {f.role}" : "Проверьте тип и стадию {f.role}"), f.line)
                return ""
            }
            lanes.push({slot: -1})
            continue
        }
        if (fields && f.role != "") || kg_component(f.ty) == "bool" ||
        (!fields && kg_component(f.ty) != "f32" && f.role != "flat") {
            kg_error(*m, (kc_english() ? "Integer fields between stages require flat. Vertex attributes omit it" : "Для целочисленных полей между стадиями нужен flat, атрибуты вершин передаются без него"), f.line)
            return ""
        }
        if location >= 16 {
            kg_error(*m, (kc_english() ? "Stage interfaces support up to 16 fields" : "Не более 16 полей на границе стадий"), f.line)
            return ""
        }
        if fields {
            name := "k_in_{f.name}"
            stage.declarations.push("layout(location={location}) in {f.precision}{kg_gl_type(f.ty)} {name};\n")
            kg_append(*arguments, &name)
        } else {
            lanes.push(kg_varying(*slots, f))
        }
        location += 1
    }
    if !fields {
        kg_emit_varyings(*stage, &slots, input)
        if input {
            letters := "xyzw"
            for i, lane in &lanes {
                if lane.slot < 0 {
                    kg_append(*arguments, record.fields[i].role == "front_facing" ? "gl_FrontFacing" : "gl_FragCoord")
                    continue
                }
                slot := &slots[lane.slot]
                if slot.parts == 1 {
                    kg_append(*arguments, slot.name)
                } else {
                    kg_append(*arguments, "{slot.name}.{letters[lane.first..lane.first + lane.width]}")
                }
            }
        }
    }
    if vertex && !input && positions != 1 {
        kg_error(*m, (kc_english() ? "The @vertex result requires a position field of type vec4" : "Результат @vertex должен содержать поле position vec4"), record.line)
    }
    return "{kg_gl_type(ty)}({arguments})"
}

fun kg_uniform(m: *KgModule, s: *KgStage, arg: &KgField) -> string {
    id := m.types.get(arg.ty) or -1
    if id < 0 || m.records[id].shader || s.settings != "" {
        kg_error(*m, (kc_english() ? "Use a single regular settings struct for uniform" : "Для uniform используйте одну обычную структуру настроек"), arg.line)
        return ""
    }
    s.settings = arg.ty.clone()
    slot := s.compute || s.attached ? 1 : s.uniform_slot
    block := s.attached || s.compute ? "KonturSettings" : arg.ty.clone()
    s.declarations.push("layout(std140, set=0, binding={slot}) uniform {block} {{\n")
    fields: string
    vectors := 0
    for f in &m.records[id].fields {
        if !kg_value_type(f.ty) || kg_component(f.ty) == "bool" {
            kg_error(*m, (kc_english() ? "Field {f.name} is incompatible with uniform" : "Поле {f.name} несовместимо с uniform"), f.line)
            return ""
        }
        vectors += (f.count == 0 ? 1 : f.count) * (kg_matrix(f.ty) ? int(f.ty[3]) - 48 : 1)
        s.declarations.push("    {kg_gl_field(f)};\n")
        kg_append(*fields, "ku_params.{f.name}")
    }
    if vectors > 1024 {
        kg_error(*m, (kc_english() ? "Uniform block exceeds 1024 vector slots" : "Блок uniform превышает бюджет 1024 векторных слотов"), arg.line)
    }
    s.declarations.push("} ku_params;\n")
    return "{kg_gl_type(arg.ty)}({fields})"
}

fun kg_resource_arg(m: *KgModule, s: *KgStage, arg: &KgField) -> string {
    sampler := arg.ty == "sampler"
    if s.bindings >= 16 || (s.attached && (s.bindings > 3 || (s.bindings == 2 ? arg.ty != "texture2D" : !sampler))) {
        kg_error(*m, (kc_english() ? "Check texture and sampler count and order" : "Проверьте порядок и число текстур и семплеров"), arg.line)
        return ""
    }
    name := s.attached ? (sampler ? "linear_sampler" : "atlas") : arg.name.clone()
    s.declarations.push("layout(set=0, binding={s.bindings}) uniform {arg.ty} {name};\n")
    s.bindings += 1
    s.textured = s.textured || !sampler
    return name
}

// A storage record has no implicit byte gaps, array stride ambiguity or
// writable pointers. Each invocation owns exactly one fixed-width element.
// Scalar CPU/compute calls keep their existing f32 -> f32 ABI.
fun kg_storage_element(m: *KgModule, s: *KgStage, f: &KgFunction) -> string {
    ty := &f.args[0].ty
    if f.result_type != ty || f.args.len > 2 {
        kg_error(*m, (kc_english() ? "@compute must return its input type. The optional second parameter may be uniform" : "@compute возвращает входной тип, второй параметр может быть uniform"), f.line)
        return ""
    }
    if ty == "f32" {
        return "float"
    }
    id := m.types.get(ty) or -1
    if id < 0 || !m.records[id].shader || m.records[id].fields.len == 0 || m.records[id].fields.len > 16 {
        kg_error(*m, (kc_english() ? "@compute requires f32 or an @shader record of 1 to 16 vectors" : "@compute работает с f32 или записью @shader из 1..16 векторов"), f.line)
        return ""
    }
    for field in &m.records[id].fields {
        if field.role != "" || field.count != 0 || field.precision != "" ||
        (field.ty != "vec4" && field.ty != "uvec4" && field.ty != "ivec4") {
            kg_error(*m, (kc_english() ? "@compute records support only unqualified vec4, uvec4 and ivec4 fields" : "В записи @compute допустимы только поля vec4, uvec4 и ivec4 без модификаторов"), field.line)
            return ""
        }
    }
    kg_record_code(*m, *s, id)
    return kg_gl_type(ty)
}

fun kg_io(m: *KgModule, s: *KgStage, f: &KgFunction) {
    if f.args.len == 0 {
        kg_error(*m, (kc_english() ? "Stage requires an input parameter" : "Стадии нужен входной параметр"), f.line)
        return
    }
    if f.args[0].role != "" {
        kg_error(*m, (kc_english() ? "The first stage parameter must carry input data" : "Первый параметр стадии — входные данные"), f.line)
        return
    }
    if s.vertex && s.attached {
        kg_mesh_vertex(*m, *s, f)
        return
    }
    s.bindings = s.attached ? 2 : 1
    if s.compute {
        element := kg_storage_element(*m, *s, f)
        s.declarations.push("layout(local_size_x=64) in;\nlayout(std430,set=0,binding=0) buffer Data {{ {element} values[]; }};\n")
        s.arguments = "values[i]"
        s.output = "values[i] = ku_result;\n"
    } else {
        s.arguments = kg_interface(*m, *s, f.args[0].ty, true)
        if s.vertex {
            _ = kg_interface(*m, *s, f.result_type, false)
        } else {
            if f.result_type != "vec4" {
                kg_error(*m, (kc_english() ? "@fragment must return vec4" : "@fragment возвращает vec4"), f.line)
                return
            }
            s.declarations.push("layout(location=0) out vec4 k_color;\n")
            s.output = "k_color = ku_result;\n"
        }
    }
    for i in 1..f.args.len {
        arg := &f.args[i]
        value: string
        if arg.role == "uniform" {
            value = kg_uniform(*m, *s, arg)
        } else if kg_resource(arg.ty) && !s.compute {
            value = kg_resource_arg(*m, *s, arg)
        } else {
            kg_error(*m, (kc_english() ? "Expected a uniform block, texture or sampler after the input" : "После входных данных нужны uniform, текстура или семплер"), arg.line)
            return
        }
        kg_append(*s.arguments, &value)
    }
    if s.sampler_needed {
        if s.bindings >= 16 || (s.attached && s.bindings != 3) {
            kg_error(*m, (kc_english() ? "Could not assign an automatic sampler" : "Не удалось назначить автоматический семплер"), f.line)
            return
        }
        name := s.attached ? "linear_sampler" : "ku_default_sampler"
        s.declarations.push("layout(set=0, binding={s.bindings}) uniform sampler {name};\n")
        if s.attached {
            s.declarations.push("#define ku_default_sampler linear_sampler\n")
        }
    }
}

// If a pair uses distinct records, reserve a separate slot after the
// textures and samplers. Equal records deliberately share binding zero.
fun kg_fragment_slot(m: &KgModule, vs, fs: int, automatic: bool) -> int {
    if vs < 0 || fs < 0 {
        return 0
    }
    a, b: string
    for arg in &m.functions[vs].args {
        if arg.role == "uniform" {
            a = arg.ty.clone()
        }
    }
    for arg in &m.functions[fs].args {
        if arg.role == "uniform" {
            b = arg.ty.clone()
        }
    }
    if a.len == 0 || b.len == 0 || a == b {
        return 0
    }
    slot := 1
    for index in & {vs, fs} {
        binding := 1
        for arg in &m.functions[index].args {
            if kg_resource(arg.ty) {
                binding += 1
            }
        }
        if automatic {
            binding += 1
        }
        if binding > slot {
            slot = binding
        }
    }
    return slot
}

fun kg_stage_code(m: *KgModule, bodies: &list[KgBody], id: int, stage: *KgStage, partner: int = -1) -> string {
    f := m.functions[id].clone()
    stage.vertex, stage.compute = f.stage == "vertex", f.stage == "compute"
    _ = kg_reachable(*m, bodies, *stage, id, 0)
    m.at = f.body
    if !stage.attached && f.stage == "fragment" {
        stage.uniform_slot = kg_fragment_slot(m, partner, id, stage.sampler_needed)
        if stage.uniform_slot >= 16 {
            kg_error(*m, (kc_english() ? "Insufficient slots for a second uniform block" : "Недостаточно слотов для второго блока uniform"), f.line)
            return ""
        }
    }
    kg_io(*m, *stage, &f)
    if m.failed {
        return ""
    }
    path := sh_line_path(tr_text(m.file))
    text := "#version 450\n#extension GL_GOOGLE_cpp_style_line_directive : require\nprecision highp float;\nprecision highp int;\n{stage.types}{stage.declarations}#line {f.line} \"{path}\"\n{stage.helpers}void main() {{\n"
    if stage.compute {
        // Keep the single guarded block required by the SPIR-V auditor.
        text.push("uint i = gl_GlobalInvocationID.x; if (i < uint(values.length())) {{\nprecise ")
    }
    text.push(stage.prelude)
    text.push("{kg_gl_type(f.result_type)} ku_result = kf_{f.name}({stage.arguments});\n{stage.output}}\n")
    if stage.compute {
        text.push("}\n")
    }
    return text
}
