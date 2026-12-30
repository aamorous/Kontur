// Resolve each marker in its declaring file. Aliases are local to a file
// and two headers with the same alias need different resources and errors.
@safe extern fun kc_cw_drop(declaration, owner, method, position: int)

struct CwIndex {
    package_id: int
    resources: map[string, int]
    errors: map[int, CwErrors]
    seen: map[int, bool]
    procedures: map[string, int]
}

fun cw_binding(owner, qualifier, source: int) -> int {
    binding := kc_sp_import(owner, qualifier, source)
    return binding != 0 && kc_sp_package(binding, 1) != 0 ? binding : 0
}

fun cw_index_procedures(index: *CwIndex, binding: int) {
    if index.seen.has(binding) {
        return
    }
    index.seen[binding] = true
    for i in 0..kc_sp_count(1, binding) {
        file := package_file(binding, i)
        for j in 0..kc_sp_count(3, file) {
            declaration := kc_sp_item(3, file, j)
            if DeclKind(kc_sp_decl(declaration, 0)) == DeclKind.Function {
                procedure := kc_sp_decl(declaration, 5)
                key := "{binding}:{tc_text(6, procedure)}"
                if !index.procedures.has(&key) {
                    index.procedures[key] = procedure
                }
            }
        }
    }
}

fun cw_find(index: *CwIndex, binding, word: int) -> int {
    if binding == 0 {
        return 0
    }
    cw_index_procedures(*index, binding)
    key := "{binding}:{tr_text(word)}"
    if procedure := index.procedures.get(&key) {
        return procedure
    }
    // C names that are Kontur keywords have a trailing underscore.
    return index.procedures.get("{key}_") or 0
}

fun cw_type(node: int, qualifier: &string) -> string {
    if node == 0 {
        return "void"
    }
    name := tr_name(node)
    count := kc_tr_node(node, 3, 0)
    if (name == "ptr" && count == 1) || name == "list" {
        parts: list[string]
        for i in 0..count {
            parts.push(cw_type(tr_arg(node, i), qualifier))
        }
        return "{name}[{cg_join(&parts)}]"
    }
    prefix := tr_qual(node)
    if prefix.len != 0 {
        return "{prefix}.{name}"
    }
    if ti_lookup(&name) != 0 || name == "cstr" || name == "void" {
        return name
    }
    return "{qualifier}.{name}"
}

fun cw_narrow(name: &string) -> bool = name == "i8" || name == "i16" || name == "i32"

fun cw_signed(name: &string) -> bool = cw_narrow(name) || name == "i64"

fun cw_integer(name: &string) -> bool = cw_signed(name) || name == "u8" || name == "u16" || name == "u32" || name == "u64"

struct CwCall {
    origin, source, binding, procedure: int
    name, qualifier, callee: string
    parameters, arguments, outputs: list[string]
    checks, locals: string
}

fun cw_error(call: &CwCall, message: &string) -> bool {
    sp_error(call.origin, "@wrap {call.name}: {message}")
    return false
}

fun cw_pointer(node: int) -> bool = tr_name(node) == "ptr" && kc_tr_node(node, 3, 0) == 1

fun cw_resource(index: &CwIndex, binding, element: int) -> int {
    return index.resources.get("{binding}:{tr_name(element)}") or 0
}

fun cw_arguments(call: *CwCall, index: &CwIndex, declaration: &CwProcedure) -> bool {
    count := kc_tc_proc(call.procedure, 6)
    at := 0
    for arg in &declaration.arguments {
        if at >= count {
            return cw_error(call, (kc_english() ? "too many arguments for {call.callee} (expected {count})" : "аргументов больше, чем у {call.callee} (у неё {count})"))
        }
        node := kc_ts_proc(call.procedure, 2, at)
        ct := cw_type(node, call.qualifier)
        name := &arg.name
        switch arg.kind {
        case NativeArgument.Given:
            call.arguments.push(name.clone())
        case NativeArgument.Output:
            if !cw_pointer(node) {
                return cw_error(call, (kc_english() ? "out {name} requires a pointer here, but {call.callee} takes {ct}" : "out {name} — у {call.callee} здесь не указатель, а {ct}"))
            }
            inner := cw_type(tr_arg(node, 0), call.qualifier)
            call.locals.push("    {name}: {inner}\n")
            call.arguments.push("addr({name})")
            if cw_signed(&inner) {
                call.outputs.push("int({name})")
            } else {
                call.outputs.push(name.clone())
            }
        case NativeArgument.Buffer:
            if at + 1 >= count || (tr_name(node) != "ptr" && tr_name(node) != "cstr") {
                return cw_error(call, (kc_english() ? "{name} is a {arg.spelling} buffer. {call.callee} must take a pointer followed by a length" : "{name}: {arg.spelling} — буфер: у {call.callee} здесь нужны указатель и за ним длина"))
            }
            length := cw_type(kc_ts_proc(call.procedure, 2, at + 1), call.qualifier)
            if !cw_integer(&length) {
                return cw_error(call, (kc_english() ? "{name} is a buffer. After the pointer, {call.callee} takes {length} instead of an integer length" : "{name} — буфер, а за указателем у {call.callee} не длина (целое), а {length}"))
            }
            call.parameters.push("{name}: &{arg.spelling}")
            pointer := ct.clone()
            if tr_name(node) == "cstr" {
                pointer = "ptr[u8]"
            }
            call.arguments.push("{pointer}({name})")
            call.arguments.push("{length}({name}.len)")
            at += 1
        case NativeArgument.Parameter:
            host := ct.clone()
            value := name.clone()
            if tr_name(node) == "cstr" {
                host = "string"
            } else if tr_name(node) == "ptr" {
                resource := cw_pointer(node) ? cw_resource(index, call.binding, tr_arg(node, 0)) : 0
                if resource == 0 {
                    return cw_error(call, (kc_english() ? "{name} is a C pointer ({ct}). Declare an @resource, out {name}, or a buffer {name}: list[T]" : "{name} — указатель C ({ct}): объявите для него @resource, или out {name}, или буфер {name}: list[T]"))
                }
                host = tr_text(resource)
                value = "{name}.ptr"
            } else if cw_signed(&ct) {
                host = "int"
                value = "{ct}({name})"
                if cw_narrow(&ct) {
                    bits := ct == "i8" ? 8 : ct == "i16" ? 16 : 32
                    limit := 1 << (bits - 1)
                    call.checks.push((kc_english() ? "    if {name} < {-limit} || {name} > {limit - 1} {{ panic(\"{call.name}: {name} does not fit in {ct} (required by {call.callee})\") }}\n" : "    if {name} < {-limit} || {name} > {limit - 1} {{ panic(\"{call.name}: {name} не помещается в {ct} (так его ждёт {call.callee})\") }}\n"))
                }
            }
            call.parameters.push("{name}: &{host}")
            call.arguments.push(value)
        }
        at += 1
    }
    if at != count {
        return cw_error(call, (kc_english() ? "{call.callee} takes {count} parameters, got {at}" : "у {call.callee} параметров {count}, а здесь — {at}"))
    }
    return true
}

struct CwShape {
    count: int
    tagged: bool
}

// Only a top-level "or" belongs to the wrapper. Nested result types and
// commas in generic arguments cannot split a success tuple.
fun cw_shape(text: &string, position: int) -> CwShape {
    depth := 0
    last := text.len
    for i in 0..text.len {
        ch := text[i]
        if ch == '(' || ch == '[' || ch == '{' {
            depth += 1
        } else if ch == ')' || ch == ']' || ch == '}' {
            depth -= 1
        } else if depth == 0 && ch == ' ' && sh_starts(text[i..], " or ") {
            last = i
            break
        }
    }
    tagged := last < text.len
    if tagged && sh_trim(text[last + 4..]) != "string" {
        sp_error(position, (kc_english() ? "@wrap returns an error string. Use T or string or void or string" : "@wrap возвращает текстовую ошибку: используйте T or string или void or string"))
        return CwShape{count: -1}
    }
    value := sh_trim(text[..last])
    if value.len >= 2 && value[0] == '(' && value[value.len - 1] == ')' {
        value = sh_trim(&value[1..value.len - 1])
    }
    result := CwShape{tagged: tagged}
    if value.len == 0 || value == "void" {
        return result
    }
    depth = 0
    first := 0
    for i in 0..value.len + 1 {
        ch := i == value.len ? u8(',') : value[i]
        if ch == '(' || ch == '[' || ch == '{' {
            depth += 1
        } else if ch == ')' || ch == ']' || ch == '}' {
            depth -= 1
        } else if depth == 0 && ch == ',' {
            part := sh_trim(&value[first..i])
            if part == "err" {
                sp_error(position, (kc_english() ? "@wrap: the err/nil protocol was removed. Use T or string or void or string" : "@wrap: протокол err/nil удалён; используйте T or string или void or string"))
                return CwShape{count: -1}
            }
            if part.len != 0 {
                result.count += 1
            }
            first = i + 1
        }
    }
    return result
}

fun cw_return_node(procedure: int) -> int {
    return kc_ts_proc(procedure, 3, 0) == 0 ? 0 : kc_ts_proc(procedure, 9, 0)
}

fun cw_failure(out: *string, call: &CwCall, index: *CwIndex, condition: &string) -> bool {
    out.push("        if {condition} {{\n")
    if mark := index.errors.get(call.binding) {
        header := cw_binding(index.package_id, mark.owner, kc_vs_read(4, mark.position, 0))
        method := cw_find(*index, header, mark.method)
        owner := tr_text(mark.owner)
        if method == 0 {
            sp_error(mark.position, (kc_english() ? "@errors {tr_text(mark.qualifier)}: unknown function {owner}.{tr_text(mark.method)}" : "@errors {tr_text(mark.qualifier)}: нет функции {owner}.{tr_text(mark.method)}"))
            return false
        }
        if cw_binding(index.package_id, mark.owner, call.source) != header {
            return cw_error(call, (kc_english() ? "@errors requires importing {owner} from the same header" : "для @errors импортируйте {owner} из того же заголовка"))
        }
        converts := cw_type(cw_return_node(method), &owner) == "ptr[u8]"
        message := "{owner}.{tc_text(6, method)}()"
        if converts {
            message = "string({message})"
        }
        out.push("            _m := {message}\n")
        out.push("            return fail \"{call.name}: {{_m}}\"\n")
    } else {
        out.push((kc_english() ? "            return fail \"{call.name}: {call.callee} failed\"\n" : "            return fail \"{call.name}: {call.callee} не смогла\"\n"))
    }
    out.push("        }}\n")
    return true
}

fun cw_body(call: &CwCall, index: *CwIndex, declaration: &CwProcedure) -> string {
    shape := cw_shape(declaration.results, call.origin)
    if shape.count < 0 {
        return ""
    }
    node := cw_return_node(call.procedure)
    result := cw_type(node, call.qualifier)
    rule := &declaration.failure
    condition, value: string
    if rule.len != 0 && (!shape.tagged || !cw_integer(&result)) {
        sp_error(call.origin, (kc_english() ? "@wrap: fail requires an integer C result and T or string" : "@wrap: fail применяется к целому результату C с T or string"))
        return ""
    }
    if node != 0 && result == "bool" {
        if shape.tagged {
            condition = "!_r"
        } else {
            value = "_r"
        }
    } else if node != 0 && cw_pointer(node) {
        if shape.tagged {
            condition = "_r == {{}}"
        }
        inner := tr_arg(node, 0)
        resource := cw_resource(index, call.binding, inner)
        if resource != 0 {
            value = "{tr_text(resource)}{{ptr: _r}}"
        } else if cw_type(inner, call.qualifier) == "u8" {
            value = "string(_r)"
        } else if shape.count > call.outputs.len {
            _ = cw_error(call, (kc_english() ? "{call.callee} returns a C pointer ({result}). Declare an @resource for it" : "результат {call.callee} — указатель C ({result}): объявите для него @resource"))
            return ""
        }
    } else if node != 0 && cw_integer(&result) {
        if shape.tagged {
            if rule.len == 0 {
                _ = cw_error(call, (kc_english() ? "specify when the integer status signals an error. Use void or string fail negative, fail nonzero or fail zero" : "для целого статуса укажите условие ошибки: void or string fail negative, fail nonzero или fail zero"))
                return ""
            }
            condition = rule == "nonzero" ? "_r != 0" : rule == "zero" ? "_r == 0" : "_r < 0"
        }
        value = cw_signed(&result) ? "int(_r)" : "_r"
    } else if node != 0 {
        value = "_r"
    }
    take_result := value.len != 0 && shape.count == call.outputs.len + 1
    values: list[string]
    if take_result {
        values.push(value.clone())
    }
    for output in &call.outputs {
        values.push(output.clone())
    }
    if values.len != shape.count {
        prefix := value.len > 0 ? (kc_english() ? "one return value plus " : "своё значение и ") : ""
        missing := call.outputs.len == 0 ? (kc_english() ? "no out parameters: " : "нет out: ") : ""
        _ = cw_error(call, (kc_english() ? "expected {shape.count} results, but {call.callee} provides {values.len} ({prefix}{missing}one per out parameter)" : "значений в результате {shape.count}, а {call.callee} даёт {values.len} ({prefix}{missing}out — по одному)"))
        return ""
    }
    if shape.tagged && condition.len == 0 {
        _ = cw_error(call, (kc_english() ? "a fallible wrapper requires {call.callee} to signal failure. Got {result}, expected bool, a pointer or an integer" : "результат с ошибкой, а {call.callee} не сообщает об отказе (её результат {result}: нужен bool, указатель или целое)"))
        return ""
    }
    arrow := declaration.results.len == 0 ? "" : " -> "
    out := "fun {call.name}({cg_join(call.parameters)}){arrow}{declaration.results} {{\n"
    out.push(call.checks)
    out.push(call.locals)
    out.push("    unsafe {{\n")
    assignment := condition.len != 0 || take_result ? "_r := " : node != 0 ? "_ = " : ""
    out.push("        {assignment}{call.callee}({cg_join(call.arguments)})\n")
    if condition.len != 0 && !cw_failure(*out, call, *index, &condition) {
        return ""
    }
    if shape.tagged && values.len > 1 {
        out.push("        return ok {{{cg_join(&values)}}}\n")
    } else if shape.tagged && values.len == 0 {
        out.push("        return ok\n")
    } else if values.len != 0 {
        prefix := shape.tagged ? "ok " : ""
        out.push("        return {prefix}{cg_join(&values)}\n")
    }
    out.push("    }}\n}}\n\n")
    return out
}

fun cw_procedure(index: *CwIndex, declaration: &CwProcedure, source: int) -> string {
    name := tr_text(declaration.name)
    alias := tr_text(declaration.qualifier)
    binding := cw_binding(index.package_id, declaration.qualifier, source)
    if binding == 0 {
        sp_error(declaration.position, (kc_english() ? "@wrap {name}: {alias} is not a C header (import {alias} \"x.h\")" : "@wrap {name}: {alias} — не заголовок C (import {alias} \"x.h\")"))
        return ""
    }
    procedure := cw_find(*index, binding, declaration.method)
    if procedure == 0 {
        reason := kc_call_package(binding, 3, declaration.method)
        method := tr_text(declaration.method)
        if reason != 0 {
            sp_error(declaration.position, (kc_english() ? "@wrap {name}: no {alias}.{method} found: {tr_text(reason)}" : "@wrap {name}: {alias}.{method} нет: {tr_text(reason)}"))
        } else {
            sp_error(declaration.position, (kc_english() ? "@wrap {name}: {alias} has no function {method}" : "@wrap {name}: в {alias} нет функции {method}"))
        }
        return ""
    }
    callee := "{alias}.{tc_text(6, procedure)}"
    call := CwCall{origin: declaration.position, source: source, binding: binding, procedure: procedure,
        name: name, qualifier: alias, callee: callee}
    if !cw_arguments(*call, index, declaration) {
        return ""
    }
    return cw_body(&call, *index, declaration)
}

fun cw_collect(index: *CwIndex, marks: &CwFile, source: int) {
    for resource in &marks.resources {
        binding := cw_binding(index.package_id, resource.qualifier, source)
        if binding == 0 {
            name := tr_text(resource.name)
            alias := tr_text(resource.qualifier)
            sp_error(resource.position, (kc_english() ? "@resource {name}: {alias} is not a C header (import {alias} \"x.h\")" : "@resource {name}: {alias} — не заголовок C (import {alias} \"x.h\")"))
            continue
        }
        key := "{binding}:{tr_text(resource.c_type)}"
        if !index.resources.has(&key) {
            index.resources[key] = resource.name
        }
    }
    for mark in &marks.errors {
        binding := cw_binding(index.package_id, mark.qualifier, source)
        if binding != 0 {
            index.errors[binding] = mark
        }
    }
}

fun cw_source(index: *CwIndex, marks: &CwFile, source: int) -> string {
    out: string
    for resource in &marks.resources {
        if cw_binding(index.package_id, resource.qualifier, source) != 0 {
            name := tr_text(resource.name)
            alias := tr_text(resource.qualifier)
            element := tr_text(resource.c_type)
            out.push("struct {name} {{\n    ptr: ptr[{alias}.{element}]\n}}\n\n")
        }
    }
    for procedure in &marks.procedures {
        out.push(cw_procedure(*index, procedure, source))
    }
    return out
}

fun cw_attach(owner, file: int, marks: &CwFile) {
    for i in 0..kc_sp_count(3, file) {
        declaration := kc_sp_item(3, file, i)
        if DeclKind(kc_sp_decl(declaration, 0)) != DeclKind.Structure {
            continue
        }
        name := tr_text(gd_header(declaration, owner).name)
        for resource in &marks.resources {
            if tr_text(resource.name) == name {
                kc_cw_drop(declaration, resource.drop_owner, resource.drop_name, resource.position)
            }
        }
    }
}

fun cw_expand(owner: int) {
    if cw_files.len == 0 {
        return
    }
    index := CwIndex{package_id: owner}
    count := kc_sp_count(1, owner)
    for i in 0..count {
        file := package_file(owner, i)
        if slot := cw_slots.get(file) {
            cw_collect(*index, &cw_files[slot], kc_sp_file(file))
        }
    }
    // Generated sources retain their author's import table. Only keep the
    // stable slot number across reentry into the parser.
    for i in 0..count {
        file := package_file(owner, i)
        slot := cw_slots.get(file) or -1
        if slot < 0 || (cw_files[slot].resources.len == 0 && cw_files[slot].procedures.len == 0) {
            continue
        }
        text := cw_source(*index, &cw_files[slot], kc_sp_file(file))
        path := (kc_english() ? "{tr_text(package_input_path(file))} (@resource and @wrap as seen by Kontur)" : "{tr_text(package_input_path(file))} (@resource и @wrap — так их видит Kontur)")
        generated := kc_source_append(owner, tc_native_text(&path), tc_native_text(&text), file)
        cw_attach(owner, generated, &cw_files[slot])
    }
}
