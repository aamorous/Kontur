    when build.os != "web" {
        @safe extern fun kc_solver_open(query: int)

        @safe extern fun kc_solver_close()

        fun prove_body(file: ElfImage, body: &ElfBody, job: int) -> int {
            expected := &proof_jobs[job - 1].symbol
            if body.symbol != expected {
                cli_fatal("kontur verify: not proven: specialized symbol for {expected}")
            }
            query := 0
            unsafe {
                query = prove_native(ptr[u8](file.data + body.offset), body.size, file.arm, job)
            }
            if query == 0 || proof_smt.len == 0 {
                cli_fatal("kontur verify: not proven: empty verification condition")
            }
            kc_solver_open(query)
            defer kc_solver_close()
            return proof_check_claims(job)
        }

        export fun kc_verify_image(path: int, arm, verbose: bool) -> int {
            if !cp_flag(CpFlag.ProofHost) {
                cli_fatal("kontur verify: not proven: requires a 64-bit Linux host")
            }
            if proof_jobs.len == 0 {
                cli_fatal("kontur verify: not proven: no #verify functions, specify a function name")
            }
            names: list[string]
            for job in &proof_jobs {
                names.push(job.symbol.clone())
            }
            file := elf_open(path, arm)
            defer kc_cli_drop_binary(file.data)
            bodies := elf_symbols(file, &names)
            status := 0
            for i, body in &bodies {
                checked := prove_body(file, body, i + 1)
                if checked > status {
                    status = checked
                }
                if checked == 0 && verbose {
                    arch := arm ? "arm64" : "amd64"
                    name := &proof_jobs[i].name
                    details := proof_details(i)
                    cli_write("verified {name}: Kontur source == optimized MIR == {arch} ELF return value for all inputs {details}\n")
                }
            }
            return status
        }
    }
