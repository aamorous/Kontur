when build.os != "web" {
    @safe extern fun kc_sh_replace(from, to: int) -> bool

    // The linker already built and validated these stages. Retain a bounded
    // copy for this compilation only. Cold multi-backend builds can reuse the
    // same SPIR-V without trusting a second read from an external cache.
    struct SnModules {
        raw, optimized: int
    }

    sn_modules: map[string, SnModules]
    sn_reflection: map[string, int]
    sn_retained: int

    fun sn_retain(file: &string) -> int {
        space := 32 * 1024 * 1024 - sn_retained
        if space <= 0 {
            return 0
        }
        blob := kc_read_bounded(sh_store(file), space)
        if blob != 0 {
            sn_retained += sh_read(blob, 6, 1)
        }
        return blob
    }

    fun sn_copy(source, destination: &string, optimized: bool) -> bool {
        item := sn_modules.get(source) or return false
        bytes := optimized ? item.optimized : item.raw
        if bytes == 0 {
            return false
        }
        output := kc_stream_open(sh_store(destination), true)
        if output == 0 {
            return false
        }
        written := false
        unsafe {
            written = kc_stream_write(output, ptr[u8](sh_read(bytes, 6, 0)), sh_read(bytes, 6, 1))
        }
        return kc_stream_close(output) && written
    }

    struct SnSite {
        project, file, line: int
        name: string
    }

    fun sn_site(project, item: int, program: bool) -> SnSite {
        kind := program ? 3 : 2
        base := program ? 4 : 2
        return SnSite{project: project, name: sh_text(item, kind, 0),
            file: sh_read(item, kind, base), line: sh_read(item, kind, base + 1)}
    }

    fun sn_issue(site: &SnSite, message: &string) -> bool {
        sh_issue(site.project, site.file, site.line, message)
        return false
    }

    fun sn_diagnostic(site: &SnSite, line: &string) -> bool {
        if !sh_starts(line, "ERROR:") {
            return false
        }
        rest := sh_trim(line[6..])
        for index in 0..sh_read(site.project, 0, 2, -1) {
            file := sh_read(site.project, 0, 2, index)
            path := sh_text(file, 1, 0)
            prefix: string
            for i in 0..path.len {
                prefix.push(path[i] == '\\' ? u8('/') : path[i])
            }
            prefix.push(u8(':'))
            if !sh_starts(&rest, &prefix) {
                continue
            }
            pos := prefix.len
            number := 0
            for pos < rest.len && digit(rest[pos]) {
                if number <= 2147483647 {
                    number = number * 10 + int(rest[pos]) - 48
                }
                pos += 1
            }
            if pos > prefix.len && pos < rest.len && rest[pos] == ':' {
                if number < 1 || number > 2147483647 {
                    number = 1
                }
                sh_issue(site.project, sh_read(file, 1, 0), number, "[{site.name}] {sh_trim(rest[pos + 1..])}")
                return true
            }
        }
        return false
    }

    fun sn_run(site: &SnSite, command: int) -> bool {
        result := st_run(command)
        if result.code == 0 {
            return true
        }
        stdout := tr_text(result.output)
        stderr := tr_text(result.error)
        located := false
        for line in &sh_lines("{stdout}\n{stderr}") {
            if sn_diagnostic(site, line) {
                located = true
            }
        }
        if !located {
            return sn_issue(site, "[{site.name}] {stdout}{stderr}")
        }
        return false
    }

    fun sn_key(site: &SnSite) -> string {
        key: string = "program-v6"
        for name in & {"glslangValidator", "spirv-opt", "spirv-val", "spirv-cross"} {
            id := st_tool(name).identity
            if id == 0 {
                _ = sn_issue(site, "Shader tool unavailable: {name}")
                return ""
            }
            key.push("|{tr_text(id)}")
        }
        return "{sh_hash(&key):016x}"
    }

    fun sn_read(path, limit: int) -> int {
        input := kc_read_bounded(path, limit)
        if input == 0 {
            return 0
        }
        pointer := sh_read(input, 6, 0)
        if !sh_utf8(pointer, sh_read(input, 6, 1)) {
            kc_drop_input(input)
            return 0
        }
        return pointer
    }

    fun sn_write(path: int, text: &string) -> bool {
        tmp := sh_store("{tr_text(path)}.{sh_filesystem(12)}.tmp")
        if sh_filesystem(9, tmp, sh_store(text)) != 0 && kc_sh_replace(tmp, path) {
            return true
        }
        _ = sh_filesystem(11, tmp)
        return false
    }

    fun sn_optimize(site: &SnSite, raw, optimized: &string, stage: &string) -> bool {
        command := st_start("spirv-opt")
        kc_shader_passes(command, false, stage == "compute", false, stage == "fragment")
        kc_cli_push(command, sh_store(raw))
        kc_cli_push(command, sh_store("-o"))
        kc_cli_push(command, sh_store(optimized))
        return sn_run(site, command)
    }

    // The stamp covers the exact bytes read by this process. Recompile on
    // incomplete writes, stale metadata or invalid reflection documents.
    fun sn_stage(project, block: int) -> bool {
        if sh_read(block, 2, 6) != 0 {
            return true
        }
        site := sn_site(project, block, false)
        key := sn_key(&site)
        if key.len == 0 {
            return false
        }
        dir := sh_text(project, 0, 1)
        base := sh_filesystem(2, sh_store(&dir), sh_store("{site.name}-{key}"))
        json := sh_store("{tr_text(base)}.json")
        stamp := sh_store("{tr_text(base)}.ok")
        limit := 16 * 1024 * 1024
        saved := sn_read(stamp, 64)
        if saved != 0 {
            cached := sn_read(json, limit)
            if cached != 0 && tr_text(saved) == tr_text(sv_digest(base, cached)) {
                layout := kc_jv_parse(cached)
                if layout != 0 {
                    sn_reflection[sh_text(block, 2, 5)] = cached
                    kc_sh_write(block, 2, 6, layout)
                    return true
                }
            }
        }
        tmp := "{tr_text(base)}.{sh_filesystem(12)}"
        raw := "{tmp}.raw.spv"
        opt := "{tmp}.spv"
        reflected := "{tmp}.json"
        defer {
            _ = sh_filesystem(11, sh_store(&raw))
            _ = sh_filesystem(11, sh_store(&opt))
            _ = sh_filesystem(11, sh_store(&reflected))
        }
        if !sn_run(&site, sv_command("glslangValidator", {"-V", "--target-env", "vulkan1.0", "-I{dir}",
            sh_text(block, 2, 5), "-o", raw.clone()})) ||
        !sn_optimize(&site, &raw, &opt, sh_stage(block)) ||
        !sn_run(&site, sv_command("spirv-val", {"--target-env", "vulkan1.0", opt.clone()})) ||
        !sn_run(&site, sv_command("spirv-cross", {opt.clone(), "--reflect", "--output", reflected.clone()})) {
            return false
        }
        if sh_stage(block) == "compute" {
            module := kc_read_bounded(sh_store(&opt), 128 * 1024 * 1024)
            if module == 0 {
                return sn_issue(&site, "Cannot read compute stage")
            }
            settings := kb_contains(tr_text(sn_read(sh_read(block, 2, 5), 8 * 1024 * 1024)), "uniform KonturSettings {{")
            valid := false
            unsafe {
                valid = kc_shader_audit(ptr[u8](sh_read(module, 6, 0)), sh_read(module, 6, 1), settings)
            }
            kc_drop_input(module)
            if !valid {
                return sn_issue(&site, (kc_english() ? "@compute: cannot verify SPIR-V bounds, interface or precision after optimization" : "@compute: не подтверждены границы, интерфейс или точность SPIR-V после оптимизации"))
            }
        }
        data := sn_read(sh_store(&reflected), limit)
        layout := kc_jv_parse(data)
        if layout == 0 {
            return sn_issue(&site, "Invalid shader reflection JSON")
        }
        if !kc_sh_replace(sh_store(&reflected), json) || !sn_write(stamp, tr_text(sv_digest(base, data))) {
            return sn_issue(&site, "Cannot write shader reflection cache")
        }
        sn_reflection[sh_text(block, 2, 5)] = data
        sn_modules[sh_text(block, 2, 5)] = SnModules{raw: sn_retain(&raw), optimized: sn_retain(&opt)}
        kc_sh_write(block, 2, 6, layout)
        return true
    }

    fun sn_program(project, program: int) -> bool {
        if sh_read(program, 3, 6) != 0 {
            return true
        }
        compute := sh_text(program, 3, 3)
        if compute.len != 0 {
            block := sh_block(project, &compute)
            if block == 0 || !sn_stage(project, block) {
                return false
            }
            kc_sh_write(program, 3, 6, 1)
            return true
        }
        vertex := sh_block(project, sh_text(program, 3, 1))
        fragment := sh_block(project, sh_text(program, 3, 2))
        if vertex == 0 || fragment == 0 || !sn_stage(project, vertex) || !sn_stage(project, fragment) ||
        !sl_pair(project, program, vertex, fragment) {
            return false
        }
        site := sn_site(project, program, true)
        key := sn_key(&site)
        if key.len == 0 {
            return false
        }
        dir := sh_text(project, 0, 1)
        stamp := sh_filesystem(2, sh_store(&dir), sh_store("program-{site.name}-{key}.ok"))
        vs := sh_text(vertex, 2, 5)
        fs := sh_text(fragment, 2, 5)
        signature := tr_text(sv_digest(stamp, sh_store("{vs}|{fs}")))
        saved := sn_read(stamp, 64)
        if saved == 0 || tr_text(saved) != signature {
            binary := "{tr_text(stamp)}.{sh_filesystem(12)}.spv"
            defer {
                _ = sh_filesystem(11, sh_store(&binary))
            }
            if !sn_run(&site, sv_command("glslangValidator", {"-V", "--target-env", "vulkan1.0", "-l",
                "-I{dir}", vs.clone(), fs.clone(), "-o", binary.clone()})) {
                return false
            }
            if !sn_write(stamp, &signature) {
                return sn_issue(&site, "Cannot write shader program cache")
            }
        }
        kc_sh_write(program, 3, 6, 1)
        return true
    }

    fun sn_validate(project: int) {
        if sh_read(project, 0, 5) != 0 {
            return
        }
        for i in 0..sh_read(project, 0, 3, -1) {
            block := sh_read(project, 0, 3, i)
            _ = sn_stage(project, block)
        }
        if sh_read(project, 0, 5) == 0 {
            for i in 0..sh_read(project, 0, 4, -1) {
                _ = sn_program(project, sh_read(project, 0, 4, i))
            }
        }
    }
}
