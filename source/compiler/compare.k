    when build.os != "web" {
        struct CompareOptions {
            tool: string
            branchless, no_inline, positions: bool
            flags: list[string]
            limits: int[5]
        }

        fun compare_limit(flag, text: &string) -> int {
            if text.len == 0 {
                cli_fatal("kontur compare: {flag} requires a nonnegative integer")
            }
            value := 0
            for i in 0..text.len {
                d := int(text[i]) - int('0')
                if d < 0 || d > 9 || value > (2147483647 - d) / 10 {
                    cli_fatal("kontur compare: invalid value for {flag}")
                }
                value = value * 10 + d
            }
            return value
        }

        fun compare_options(args: int, arm: bool) -> CompareOptions {
            options: CompareOptions
            options.flags = {"--max-mir-branches", "--min-removed", "--max-checks", "--max-instructions", "--max-bytes"}
            for i in 0..options.flags.len {
                options.limits[i] = -1
            }
            count := kc_native_word(args, -1)
            at := 4
            for at < count {
                flag := tr_text(kc_native_word(args, at))
                at += 1
                if flag == "--source" && !options.positions {
                    options.positions = true
                } else if flag == "--branchless" && !options.branchless {
                    options.branchless = true
                } else if flag == "--no-inline" && !options.no_inline {
                    options.no_inline = true
                } else if flag == "--objdump" && options.tool.len == 0 {
                    tool := inspect_arg(args, at)
                    if tool == 0 {
                        cli_fatal("kontur compare: --objdump requires a tool path")
                    }
                    options.tool = tr_text(tool)
                    at += 1
                } else {
                    k := 0
                    for k < options.flags.len && options.flags[k] != flag {
                        k += 1
                    }
                    if k == options.flags.len || options.limits[k] >= 0 {
                        cli_fatal("kontur compare: unknown or repeated option {flag}")
                    }
                    text := at < count ? tr_text(kc_native_word(args, at)) : ""
                    options.limits[k] = compare_limit(&flag, &text)
                    at += 1
                }
            }
            if options.no_inline {
                cli_input(CliInputs.Flag, tc_native_text("-fno-inline"))
            }
            if options.tool.len == 0 {
                host := tr_text(kc_cli_host(false))
                if arm && host != "arm64" {
                    options.tool = "aarch64-linux-gnu-objdump"
                } else if !arm && host != "amd64" {
                    options.tool = "x86_64-linux-gnu-objdump"
                } else {
                    options.tool = "objdump"
                }
            }
            return options
        }

        fun compare_report(options: &CompareOptions, region: bool, native: &Disassembly, body: &ElfBody) -> int {
            before, after := kc_inspect_field(5), kc_inspect_field(6)
            removed := before - after
            checks := kc_inspect_field(8)
            cli_write("MIR branches={before} -> {after} removed={removed}")
            if region {
                cli_write(" checked-index=n/a\n")
            } else {
                cli_write(" checked-index={kc_inspect_field(7)} -> {checks}\n")
            }
            cli_write("Native instructions={native.instructions} bytes={body.size} conditional={native.branches} selects={native.selects} jumps={native.jumps} calls={native.calls}\n")
            status := 0
            if options.branchless && native.branches != 0 {
                cli_write("kontur compare: --branchless failed, {native.branches} conditional branches in {body.symbol}\n", true)
                status = 1
            }
            actual: int[5] = {after, removed, checks, native.instructions, body.size}
            for i, flag in &options.flags {
                limit := options.limits[i]
                if limit < 0 {
                    continue
                }
                if i == 2 && region {
                    cli_write("kontur compare: --max-checks requires SSA index operations\n", true)
                    status = 1
                } else if (i == 1 ? actual[i] < limit : actual[i] > limit) {
                    cli_write("kontur compare: {flag} {limit} failed, actual {actual[i]}\n", true)
                    status = 1
                }
            }
            return status
        }

        export fun kc_compare_cli(args: int) -> int {
            source := inspect_arg(args, 2)
            name := inspect_arg(args, 3)
            if source == 0 || name == 0 {
                cli_fatal("kontur compare FILE FUNCTION [--source] [--no-inline] [--branchless] [--objdump PATH]\n  [--max-mir-branches N] [--min-removed N] [--max-checks N] [--max-instructions N] [--max-bytes N]")
            }
            arm := inspect_target(false)
            options := compare_options(args, arm)
            path := inspect_path(false)
            ir_settings.comparison = name
            ir_settings.positions = options.positions
            if !kc_inspect_build(source, name, path, false) {
                return 1
            }
            region := kc_inspect_field(0) != 0
            before, after := tr_text(kc_inspect_field(1)), tr_text(kc_inspect_field(2))
            c, symbol := tr_text(kc_inspect_field(3)), tr_text(kc_inspect_field(4))
            if before.len == 0 || after.len == 0 || c.len == 0 || symbol.len == 0 {
                cli_fatal("kontur compare: no emitted body for {tr_text(name)}")
            }
            kind := region ? "region" : "ssa"
            suffix := options.no_inline ? " (-fno-inline)" : ""
            cli_write("MIR before ({kind})\n{before}\nMIR optimized\n{after}\nC release{suffix}\n{c}\n")
            file := elf_open(path, arm)
            defer kc_cli_drop_binary(file.data)
            bodies := elf_symbols(file, {symbol.clone()})
            body := &bodies[0]
            native := disassemble(file, body, path, options.tool)
            extra := body.symbol == symbol ? "" : " (specialized)"
            os, arch := tc_text(13, 0), tc_text(14, 0)
            cli_write("Native {os}/{arch} {body.symbol}{extra}\n{native.listing}\n")
            return compare_report(&options, region, &native, body)
        }
    }
