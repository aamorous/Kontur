    when build.os != "web" {
        @safe extern fun kc_inspect_build(source, name, path: int, verify: bool) -> bool

        @safe extern fun kc_inspect_field(field: int) -> int

        @safe extern fun kc_inspect_ir(source: int)

        fun inspect_arg(args, index: int) -> int {
            if index >= kc_native_word(args, -1) {
                return 0
            }
            raw := kc_native_word(args, index)
            word := tr_text(raw)
            return word.len > 0 && word[0] != '-' ? raw : 0
        }

        fun inspect_target(verify: bool) -> bool {
            os := tc_text(13, 0)
            arch := tc_text(14, 0)
            if !cp_flag(CpFlag.ProofHost) {
                cli_fatal(verify ? "kontur verify: not proven: requires 64-bit Linux host" : "kontur compare: requires a 64-bit Linux host")
            }
            if (os != "linux" && os != "android") || (arch != "amd64" && arch != "arm64") {
                cli_fatal(verify ? "kontur verify: not proven: expected a Linux or Android amd64 or arm64 target" :
                    "kontur compare: expected Linux or Android ELF for amd64 or arm64")
            }
            return arch == "arm64"
        }

        fun inspect_path(verify: bool) -> int {
            work := kc_cli_workdir(kc_cli_tmp())
            if work == 0 {
                cli_fatal(verify ? "kontur verify: cannot create temporary directory" : "kontur compare: cannot create temporary directory")
            }
            path := package_child(work, verify ? "verify.so" : "program")
            kc_cli_temporary(work, true)
            kc_cli_temporary(path, false)
            kc_cli_temporary(tc_native_text("{tr_text(path)}.c"), false)
            return path
        }

        export fun kc_verify_cli(args: int) -> int {
            count := kc_native_word(args, -1)
            if count == 3 && tr_text(kc_native_word(args, 2)) == "--help" {
                cli_write("kontur verify FILE.k [FUNCTION] [--arch amd64|arm64]\n")
                cli_write("With no function name, verify all #verify declarations in the compilation.\n")
                cli_write("Prove equal release return values across source, optimized MIR and ELF.\n")
                cli_write("Pure acyclic int/bool functions with up to six arguments. Requires Linux, Clang and libz3.\n")
                cli_write("Unmodelled operations, timeouts and mismatches fail. The target is never run.\n")
                return 0
            }
            source := inspect_arg(args, 2)
            name := inspect_arg(args, 3)
            if (count != 3 && count != 4) || source == 0 || (count == 4 && name == 0) {
                cli_fatal("kontur verify FILE.k [FUNCTION]")
            }
            arm := inspect_target(true)
            path := inspect_path(true)
            ir_settings.comparison = name
            if !kc_inspect_build(source, name, path, true) {
                return 1
            }
            return kc_verify_image(path, arm, true)
        }

        export fun kc_ir_cli(args: int) -> int {
            count := kc_native_word(args, -1)
            if count == 3 && tr_text(kc_native_word(args, 2)) == "--help" {
                cli_write("kontur ir FILE.k --hir|--mir|--optimized\n")
                cli_write("kontur ir FILE.k --pretty [--hir|--mir|--optimized] [--function NAME] [--source]\n")
                cli_write("kontur ir FILE.k --asm [--mir|--optimized] [--function NAME] [--source]\n")
                return 0
            }
            source := inspect_arg(args, 2)
            if count < 4 || source == 0 {
                cli_fatal((kc_english() ? "kontur ir file.k|dir --hir|--mir|--optimized|--pretty|--asm" : "kontur ir файл.k|папка --hir|--mir|--optimized|--pretty|--asm"))
            }
            stage := IrStage.None
            listing, pretty, positions := false, false, false
            name := 0
            at := 3
            for at < count {
                flag := tr_text(kc_native_word(args, at))
                at += 1
                if (flag == "--asm" || flag == "--pretty") && !listing {
                    listing = true
                    pretty = flag == "--pretty"
                } else if flag == "--source" && !positions {
                    positions = true
                } else if flag == "--function" && name == 0 {
                    name = inspect_arg(args, at)
                    at += 1
                    if name == 0 {
                        cli_fatal("kontur ir: --function expects a name")
                    }
                } else {
                    if flag != "--hir" && flag != "--mir" && flag != "--optimized" {
                        cli_fatal("kontur ir: unknown or repeated option {flag}")
                    }
                    if stage != IrStage.None {
                        cli_fatal("kontur ir: choose one IR stage")
                    }
                    stage = flag == "--hir" ? IrStage.Hir : (flag == "--mir" ? IrStage.Mir : IrStage.Optimized)
                }
            }
            if listing && !pretty && stage == IrStage.Hir {
                cli_fatal("kontur ir: --asm requires --mir or --optimized")
            }
            if !listing && (positions || name != 0) {
                cli_fatal("kontur ir: --source and --function require --asm or --pretty")
            }
            if stage == IrStage.None {
                stage = IrStage.Optimized
            }
            ir_settings = {stage: stage, requested: name, listing: listing, pretty: pretty, positions: positions}
            kc_inspect_ir(source)
            return 0
        }
    }
