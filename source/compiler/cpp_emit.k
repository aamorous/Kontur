// Generate adapters only after overload resolution. Unreferenced declarations
// may be deleted, consteval or intentionally lack a definition.
fun cxx_adapter(function: &CxxFunction, native, shims: *string) {
    shim := &function.shim
    bridge := "{shim}_native"
    types, params, arguments, forward: list[string]
    checks: string
    for i, param in &function.params {
        arg := "a{i}"
        params.push("{param.native} {arg}")
        types.push(param.spelling.clone())
        if param.reference {
            checks.push("    if (!{arg}) {{ *error = \"null C++ reference: {arg}\"; return false; }}\n")
        }
        if param.cast.len != 0 {
            arguments.push("{param.cast}({arg})")
        } else {
            arguments.push(arg.clone())
        }
        forward.push(arg)
    }
    result := &function.result
    returns := result.kontur != "void"
    parameters := cg_join(&params)
    separator := params.len > 0 ? ", " : ""
    output, assignment: string
    if returns {
        output = "{result.native} *result, "
        assignment = "*result = "
    }
    signature := "{result.spelling} (*)({cg_join(&types)})"
    call := "(static_cast<{signature}>(&{function.qualified}))({cg_join(&arguments)})"
    if returns {
        cast := result.pointer ? "reinterpret_cast" : "static_cast"
        call = "{cast}<{result.native}>({call})"
    }
    abi := "{bridge}({parameters}{separator}{output}const char **error)"
    native.push("extern \"C\" bool {abi} noexcept {{\n")
    native.push("    kontur_cpp_exception = nullptr;\n")
    native.push(&checks)
    native.push("    try {{\n        {assignment}{call};\n        return true;\n")
    native.push("    }} catch (const std::exception& e) {{\n        kontur_cpp_exception = std::current_exception();\n        *error = e.what();\n")
    native.push("    }} catch (...) {{\n        kontur_cpp_exception = std::current_exception();\n        *error = \"unknown C++ exception\";\n    }}\n    return false;\n}}\n")
    shims.push("extern bool {abi};\n")
    shims.push("static K_UNUSED {result.native} {shim}(")
    if params.len == 0 {
        shims.push("void")
    } else {
        shims.push(&parameters)
    }
    shims.push(") {{\n")
    if returns {
        shims.push("    {result.native} result = {{0}};\n")
        forward.push("&result")
    }
    forward.push("&error")
    shims.push("    const char *error = NULL;\n")
    at := "{cp_escape(function.file)}:{function.line}: {cp_escape(function.qualified)}"
    shims.push("    if (!{bridge}({cg_join(&forward)})) k_panic(\"{at}\", error ? error : \"C++ exception\");\n")
    if returns {
        shims.push("    return result;\n")
    }
    shims.push("}}\n")
}

fun cxx_materialize() {
    for header in &cxx_headers {
        native, shims: string
        for function in &header.functions {
            if function.shim.len == 0 || !cxx_needed.has(function.shim) {
                continue
            }
            if native.len == 0 {
                native.push("#include <stdint.h>\n#include <exception>\n")
                native.push(header.include)
                native.push("namespace {{ thread_local std::exception_ptr kontur_cpp_exception; }}\n")
            }
            cxx_adapter(function, *native, *shims)
        }
        if native.len != 0 {
            kc_cxx_shims(header.binding, tc_native_text(&shims))
            source: int
            when build.os != "web" {
                source = cache_cpp_source(tc_native_text(&native))
            }
            if source == 0 {
                kc_cli_fatal(tc_native_text((kc_english() ? "cannot write the generated C++ wrapper" : "не записывается сгенерированная C++-обёртка")))
                return
            }
            native_input(header.binding, NativeInput.Link, source)
        }
    }
    cxx_reset()
}
