when build.os != "web" {
    @safe extern fun kc_shader_job_field(job, field: int) -> int

    fun sv_layout(job, text: int) -> bool {
        root := kc_jv_parse(text != 0 ? text : kc_shader_job_field(job, 0))
        sl_layout(kc_shader_job_field(job, 1), root, kc_shader_job_field(job, 2), kc_shader_job_field(job, 3), kc_shader_job_field(job, 4))
        return kc_error_count() == 0
    }

    @safe extern fun kc_shader_job_read(job, path: int) -> int

    @safe extern fun kc_shader_job_size(job: int) -> int

    struct ShBuild {
        job, origin: int
        stage, target, path: string
        formula, layout, settings, debug, metal, hlsl, es: bool
    }

    fun sv_command(name: &string, args: &list[string]) -> int {
        command := st_start(name)
        for arg in &args {
            kc_cli_push(command, sh_store(arg))
        }
        return command
    }

    fun sv_run(job: int, name: &string, args: &list[string]) -> bool {
        return sv_execute(job, sv_command(name, args), false) != 0
    }

    fun sv_move(plan: &ShBuild, path, to: &string) -> bool {
        if sh_filesystem(10, sh_store(path), sh_store(to)) == 0 {
            tc_error(plan.origin, (kc_english() ? "embed.shader: cannot move {path} to {to}" : "embed.shader: не удалось переместить {path} в {to}"))
            return false
        }
        return true
    }

    // The only input is a complete stage lowered from Kontur. There are no
    // user macros, include paths or preprocessor variants to scan or execute.
    fun sv_compile(plan: &ShBuild, output: &string) -> int {
        suffix := plan.stage == "vertex" ? "vert" : plan.stage == "fragment" ? "frag" : "comp"
        return sv_execute(plan.job, sv_command("glslangValidator",
            {
                "-S", suffix.clone(), "-V", "--target-env", "vulkan1.0", plan.path.clone(), "-o", output.clone()
            }), false, plan.path)
    }

    fun sv_tools(plan: &ShBuild) -> string {
        tools: list[string] = {"glslangValidator", "spirv-opt", "spirv-val", "spirv-cross"}
        switch plan.target {
        case "wgsl":
            tools.push("tint")
        case "dxil":
            tools.push("dxc")
            tools.push("dxv")
        case "dxbc":
            tools.push("fxc")
        case "metallib":
            tools.push("xcrun")
        }
        identity: string
        for tool in &tools {
            id := st_tool(tool).identity
            if id == 0 {
                tc_error(plan.origin, (kc_english() ? "embed.shader target {plan.target} requires {tool} in PATH" : "embed.shader target {plan.target}: нужен {tool} в PATH"))
                return ""
            }
            identity.push("|")
            identity.push(tr_text(id))
        }
        return identity
    }

    fun sv_guard(plan: &ShBuild, bytes: int) -> bool {
        if plan.stage != "compute" {
            return true
        }
        unsafe {
            if bytes != 0 && kc_shader_audit(ptr[u8](bytes), kc_shader_job_size(plan.job), plan.settings) {
                return true
            }
        }
        tc_error(plan.origin, (kc_english() ? "embed.shader: @compute: cannot verify SPIR-V bounds, interface or precision after optimization" : "embed.shader: @compute: не подтверждены границы, интерфейс или точность SPIR-V после оптимизации"))
        return false
    }

    fun sv_validate(plan: &ShBuild, module: &string) -> bool {
        return sv_run(plan.job, "spirv-val", {"--target-env", "vulkan1.0", module.clone()})
    }

    // Keep API resource slots unchanged when cross-compiling. The low
    // GLSL profiles use one flat array for a UBO and named vertex inputs.
    fun sv_target(plan: &ShBuild, module, output: &string) -> bool {
        if plan.target == "wgsl" {
            return sv_run(plan.job, "tint", {module.clone(), "--format", "wgsl", "--validate", "true", "-o", output.clone()})
        }
        args: list[string] = {module.clone(), "--output", output.clone()}
        ios := tc_text(13, 0) == "ios"
        if plan.target == "reflect" {
            args.push("--reflect")
        } else if plan.metal {
            args.push("--msl")
            args.push("--msl-decoration-binding")
            if ios {
                args.push("--msl-ios")
            }
        } else if plan.hlsl {
            args.push("--hlsl")
            args.push("--shader-model")
            args.push(plan.target == "hlsl50" || plan.target == "dxbc" ? "50" : "60")
        } else {
            if plan.es {
                args.push("--es")
            }
            args.push("--version")
            args.push(plan.target == "essl100" ? "100" : plan.target == "glsl120" ? "120" : plan.es ? "300" : "330")
            args.push("--no-420pack-extension")
            args.push("--fixup-clipspace")
            args.push("--glsl-emit-push-constant-as-ubo")
            if plan.target == "essl100" || plan.target == "glsl120" {
                args.push("--flatten-ubo")
                if plan.stage == "vertex" {
                    for location in 0..16 {
                        args.push("--rename-interface-variable")
                        args.push("in")
                        args.push("{location}")
                        args.push("kg_attr_{location}")
                    }
                }
            }
        }
        if !sv_run(plan.job, "spirv-cross", &args) {
            return false
        }
        if plan.target == "dxil" || plan.target == "dxbc" {
            text := "{output}.hlsl"
            if !sv_move(plan, output, &text) {
                return false
            }
            stage := plan.stage == "vertex" ? "vs" : plan.stage == "fragment" ? "ps" : "cs"
            if plan.target == "dxil" {
                dx: list[string] = {"-T", "{stage}_6_0", "-E", "main", "-Fo", output.clone(), plan.debug ? "-Od" : "-O3", text.clone()}
                return sv_run(plan.job, "dxc", &dx) && sv_run(plan.job, "dxv", {output.clone()})
            }
            return sv_run(plan.job, "fxc", {"/T", "{stage}_5_0", "/E", "main", "/Fo", output.clone(), text.clone()})
        }
        if plan.target == "metallib" {
            text := "{output}.metal"
            air := "{output}.air"
            sdk := ios ? "iphoneos" : "macosx"
            if !sv_move(plan, output, &text) {
                return false
            }
            return sv_run(plan.job, "xcrun", {"-sdk", sdk.clone(), "metal", "-c", text.clone(), "-o", air.clone()}) &&
            sv_run(plan.job, "xcrun", {"-sdk", sdk.clone(), "metallib", air.clone(), "-o", output.clone()})
        }
        return true
    }

    fun sv_optimize(plan: &ShBuild, module, output: &string, strip: bool) -> bool {
        command := st_start("spirv-opt")
        kc_shader_passes(command, plan.target == "essl100", plan.formula, plan.target == "glsl120", plan.stage == "fragment")
        if strip {
            kc_cli_push(command, sh_store("--strip-debug"))
        }
        kc_cli_push(command, sh_store(module))
        kc_cli_push(command, sh_store("-o"))
        kc_cli_push(command, sh_store(output))
        return sv_execute(plan.job, command, false) != 0
    }

    fun sv_compile_variant(plan: &ShBuild, dir, path, key: int) -> int {
        job := plan.job
        work := kc_cli_workdir(dir)
        if work == 0 {
            tc_error(plan.origin, (kc_english() ? "embed.shader: cannot create a temporary directory in {tr_text(dir)}" : "embed.shader: не удалось создать временный каталог в {tr_text(dir)}"))
            return 0
        }
        tmp := tr_text(sh_filesystem(2, work, sh_store("module")))
        // A failed tool must not leave a usable partial shader in the cache.
        defer {
            for ext in & {"", ".meta", ".spv", ".opt.spv", ".hlsl", ".air", ".metal"} {
                _ = sh_filesystem(11, sh_store("{tmp}{ext}"))
            }
            kc_cli_rmdir(work)
        }
        spv := "{tmp}.spv"
        optimized := "{tmp}.opt.spv"
        strip := plan.target == "spirv" && !plan.debug
        // Legacy GL uses a different legal optimization sequence. Reuse
        // only the unoptimized module in that case. Keep the audit for
        // compute and the backend verifier on every newly translated stage.
        share := !plan.formula && !plan.layout
        reusable := share && !strip && plan.target != "essl100" && plan.target != "glsl120"
        if !reusable || !sn_copy(plan.path, &optimized, true) {
            if (!share || !sn_copy(plan.path, &spv, false)) && sv_compile(plan, &spv) == 0 {
                return 0
            }
            if !sv_optimize(plan, &spv, &optimized, strip && !plan.layout) {
                return 0
            }
        }
        if plan.metal || plan.hlsl {
            if !sv_run(job, "spirv-opt", {"--convert-relaxed-to-half", optimized.clone(), "-o", spv.clone()}) {
                return 0
            }
            _ = sh_filesystem(11, sh_store(&optimized))
            if !sv_move(plan, &spv, &optimized) {
                return 0
            }
        }
        if !sv_validate(plan, &optimized) {
            return 0
        }
        if plan.stage == "compute" && plan.target != "spirv" {
            if !sv_guard(plan, kc_shader_job_read(job, sh_store(&optimized))) {
                return 0
            }
        }
        reflection := 0
        if plan.layout && plan.target != "reflect" {
            command := sv_command("spirv-cross", {optimized.clone(), "--reflect"})
            reflection = sv_execute(job, command, true)
            if reflection == 0 {
                return 0
            }
            if tr_text(reflection).len == 0 {
                tc_error(plan.origin, (kc_english() ? "embed.shader: empty SPIR-V interface description" : "embed.shader: пустое описание интерфейса SPIR-V"))
                return 0
            }
            if !sv_layout(job, reflection) {
                return 0
            }
        }
        if plan.target == "spirv" {
            if strip && plan.layout {
                if !sv_run(job, "spirv-opt", {"--strip-debug", optimized.clone(), "-o", tmp.clone()}) || !sv_validate(plan, &tmp) {
                    return 0
                }
            } else if !sv_move(plan, &optimized, &tmp) {
                return 0
            }
        } else if !sv_target(plan, &optimized, &tmp) {
            return 0
        }
        at := sh_store(&tmp)
        data := kc_shader_job_read(job, at)
        if data == 0 {
            tc_error(plan.origin, (kc_english() ? "embed.shader: tool did not produce {tmp}" : "embed.shader: инструмент не создал результат {tmp}"))
            return 0
        }
        if plan.target == "spirv" && !sv_guard(plan, data) {
            return 0
        }
        if plan.layout && plan.target == "reflect" && !sv_layout(job, data) {
            return 0
        }
        if !sv_publish(job, at, path, key, data, reflection) {
            tc_error(plan.origin, (kc_english() ? "embed.shader: cannot write cache {tr_text(path)}" : "embed.shader: не удалось записать кэш {tr_text(path)}"))
            return 0
        }
        return data
    }

    fun kc_shader_variant(job, origin, path, source, target_id, stage_id: int, formula, layout, settings: bool) -> int {
        stage := tr_text(stage_id)
        target := tr_text(target_id)
        if !sh_stage_name(&stage) {
            tc_error(origin, (kc_english() ? "embed.shader: expected vertex, fragment or compute for stage, got {stage}" : "embed.shader: stage — vertex, fragment или compute; получен {stage}"))
            return 0
        }
        metal := target == "msl" || target == "metallib"
        hlsl := target == "hlsl50" || target == "hlsl60" || target == "dxil" || target == "dxbc"
        es := target == "essl300" || target == "essl100"
        if !metal && !hlsl && !es && target != "glsl330" && target != "glsl120" && target != "spirv" && target != "wgsl" && target != "reflect" {
            tc_error(origin, (kc_english() ? "embed.shader: unknown target {target} (glsl330, glsl120, essl300, essl100, spirv, msl, metallib, hlsl50, hlsl60, dxil, dxbc, wgsl, reflect)" : "embed.shader: неизвестный target {target} (glsl330, glsl120, essl300, essl100, spirv, msl, metallib, hlsl50, hlsl60, dxil, dxbc, wgsl, reflect)"))
            return 0
        }
        plan := ShBuild{job: job, origin: origin, stage: stage.clone(), target: target.clone(), path: tr_text(path),
            formula: formula, layout: layout, settings: settings, debug: tc_context(13) != 0, metal: metal, hlsl: hlsl, es: es}
        identity := sv_tools(&plan)
        if identity.len == 0 {
            return 0
        }
        dir := sh_filesystem(2, sh_filesystem(7), sh_store("shaders"))
        _ = sh_filesystem(8, dir)
        flags := "kontur-shader-v20|{target}|{tc_text(13, 0)}|{stage}|{plan.debug}|{formula}|{layout}|{settings}|{identity}"
        key := sv_digest(sh_store(&flags), source)
        output := sh_filesystem(2, dir, sh_store("{tr_text(key)}-{target}.bin"))
        hit := sv_cached(job, output, key)
        if hit == 0 {
            return sv_compile_variant(&plan, dir, output, key)
        }
        if target == "spirv" && !sv_guard(&plan, hit) {
            return 0
        }
        if layout && !sv_layout(job, target == "reflect" ? hit : 0) {
            return 0
        }
        return hit
    }
}
