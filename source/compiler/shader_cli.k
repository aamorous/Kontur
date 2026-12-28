when build.os != "web" {
    fun sn_report(project: int) -> string {
        output: string = "{{\"diagnostics\":["
        for i in 0..sh_read(project, 0, 5) {
            if i != 0 {
                output.push(u8(','))
            }
            file := jv_quote(tr_text(sh_read(project, 7, 0, i)))
            line := sh_read(project, 7, 1, i) - 1
            severity := sh_read(project, 7, 3, i)
            message := jv_quote(tr_text(sh_read(project, 7, 2, i)))
            output.push("{{\"file\":{file},\"line\":{line},\"severity\":{severity},\"message\":{message}}}")
        }
        output.push("],\"programs\":[")
        for i in 0..sh_read(project, 0, 4, -1) {
            if i != 0 {
                output.push(u8(','))
            }
            program := sh_read(project, 0, 4, i)
            name := jv_quote(sh_text(program, 3, 0))
            vertex := jv_quote(sh_text(program, 3, 1))
            fragment := jv_quote(sh_text(program, 3, 2))
            compute := jv_quote(sh_text(program, 3, 3))
            output.push("{{\"name\":{name},\"vertex\":{vertex},\"fragment\":{fragment},\"compute\":{compute}}}")
        }
        output.push("],\"stages\":[")
        first := true
        for i in 0..sh_read(project, 0, 3, -1) {
            block := sh_read(project, 0, 3, i)
            if !first {
                output.push(u8(','))
            }
            first = false
            name := jv_quote(sh_text(block, 2, 0))
            stage := jv_quote(sh_stage(block))
            file := jv_quote(sh_text(block, 2, 5))
            output.push("{{\"name\":{name},\"stage\":{stage},\"file\":{file}}}")
        }
        output.push("]}}\n")
        return output
    }

    export fun kc_shader_cli(vector: int) -> int {
        args := sh_strings(vector)
        if args.len < 3 || (args.len == 3 && args[2] == "--help") {
            kc_cli_write(sh_store("kontur shader file.k [--check] [--toolchain path] [--validator path]\n"), args.len < 3)
            return args.len < 3 ? 2 : 0
        }
        check := false
        i := 3
        for i < args.len {
            arg := &args[i]
            if arg == "--check" {
                check = true
            } else if (arg == "--validator" || arg == "--toolchain") && i + 1 < args.len {
                i += 1
                if arg == "--validator" {
                    sh_validator = sh_store(args[i])
                } else {
                    sh_bundle = sh_filesystem(0, sh_store(args[i]))
                    sh_bundle_checked = true
                }
            } else {
                kc_cli_write(sh_store("unknown shader option {arg}\n"), true)
                return 2
            }
            i += 1
        }
        project := sh_project_load(sh_store(args[2]))
        if check {
            sn_validate(project)
        }
        kc_cli_write(sh_store(sn_report(project)), false)
        return sh_read(project, 0, 5) == 0 ? 0 : 1
    }
}
