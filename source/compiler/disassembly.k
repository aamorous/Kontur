    when build.os != "web" {
        struct Disassembly {
            offset, instructions, branches, jumps, calls, selects: int
            listing: string
        }

        fun dis_x86_prefix(op: &string) -> bool {
            switch op {
            case "addr32", "addr16", "data16", "data32", "bnd", "notrack", "lock",
                "rep", "repe", "repz", "repne", "repnz", "cs", "ds", "es", "fs",
                "gs", "ss", "xacquire", "xrelease":
                return true
            }
            return sh_starts(op, "rex")
        }

        fun dis_classify(result: *Disassembly, text: &string, arm: bool) {
            start := 0
            for {
                end := start
                for end < text.len && text[end] != ' ' && text[end] != '\t' {
                    end += 1
                }
                op := &text[start..end]
                if op.len == 0 || !((op[0] >= 'a' && op[0] <= 'z') || (op[0] >= 'A' && op[0] <= 'Z')) {
                    cli_fatal("kontur compare: undecoded instruction in {text}")
                }
                if !arm && dis_x86_prefix(op) {
                    start = end
                    for start < text.len && (text[start] == ' ' || text[start] == '\t') {
                        start += 1
                    }
                    continue
                }
                if arm {
                    switch op {
                    case "cbz", "cbnz", "tbz", "tbnz":
                        result.branches += 1
                    case "b", "br":
                        result.jumps += 1
                    case "bl":
                        result.calls += 1
                    case "csel", "csinc", "csinv", "csneg", "cinc", "cinv", "cneg", "cset", "csetm", "fcsel":
                        result.selects += 1
                    default:
                        if sh_starts(op, "b.") || sh_starts(op, "bc.") {
                            result.branches += 1
                        } else if sh_starts(op, "bra") {
                            result.jumps += 1
                        } else if sh_starts(op, "blr") {
                            result.calls += 1
                        }
                    }
                } else if sh_starts(op, "jmp") || op == "ljmp" {
                    result.jumps += 1
                } else if op[0] == 'j' || sh_starts(op, "loop") || op == "xbegin" {
                    result.branches += 1
                } else if sh_starts(op, "call") || op == "lcall" {
                    result.calls += 1
                } else if sh_starts(op, "cmov") {
                    result.selects += 1
                }
                return
            }
        }

        // GNU objdump prints byte pairs on x86 and a little-endian word on ARM.
        // Validate the address and every byte before counting the instruction.
        fun dis_instruction(file: ElfImage, body: &ElfBody, result: *Disassembly, line: &string) {
            at, address := 0, 0
            for at < line.len && hex_digit(line[at]) >= 0 {
                if address > 0x07ffffffffffffff {
                    cli_fatal("kontur compare: noncontiguous disassembly near {line}")
                }
                address = address * 16 + hex_digit(line[at])
                at += 1
            }
            if at == 0 || at >= line.len || line[at] != ':' || address != body.pc + result.offset {
                cli_fatal("kontur compare: noncontiguous disassembly near {line}")
            }
            at += 1
            for at < line.len && (line[at] == ' ' || line[at] == '\t') {
                at += 1
            }
            raw: int[16]
            length := 0
            for at < line.len && line[at] != '\t' {
                if line[at] == ' ' {
                    at += 1
                    continue
                }
                if length == 16 || at + 1 >= line.len || hex_digit(line[at]) < 0 || hex_digit(line[at + 1]) < 0 {
                    cli_fatal("kontur compare: invalid instruction bytes in {line}")
                }
                raw[length] = hex_digit(line[at]) * 16 + hex_digit(line[at + 1])
                length += 1
                at += 2
            }
            if at >= line.len {
                cli_fatal("kontur compare: expected GNU objdump with instruction bytes")
            }
            if (file.arm && length != 4) || length == 0 || length > 15 || length > body.size - result.offset {
                cli_fatal("kontur compare: invalid instruction length in {line}")
            }
            for i in 0..length {
                if elf_uint(file, body.offset + result.offset + i, 1) != raw[file.arm ? 3 - i : i] {
                    cli_fatal("kontur compare: instruction bytes disagree with ELF in {line}")
                }
            }
            text := sh_trim(line[at + 1..])
            dis_classify(*result, &text, file.arm)
            result.instructions += 1
            result.listing.push("    +0x{result.offset:04x}  {text}\n")
            result.offset += length
        }

        fun disassemble(file: ElfImage, body: &ElfBody, path: int, tool: &string) -> Disassembly {
            cmd := kc_cli_args()
            cli_word(cmd, tool)
            cli_word(cmd, "-d")
            cli_word(cmd, "-z")
            cli_word(cmd, "--insn-width=16")
            cli_word(cmd, "--disassemble={body.symbol}")
            if !file.arm {
                cli_word(cmd, "-M")
                cli_word(cmd, "intel")
            }
            cli_word(cmd, "--")
            kc_cli_push(cmd, path)
            run := cli_capture(cmd)
            if run.code != 0 {
                cli_fatal("kontur compare: cannot disassemble with {tool}, select GNU objdump with --objdump\n{run.errors}")
            }
            label := " <{body.symbol}>:"
            inside := false
            result: Disassembly
            for raw in &sh_lines(run.output) {
                line := sh_trim(raw)
                if !inside {
                    inside = path_suffix(&line, &label)
                } else if line.len > 0 {
                    dis_instruction(file, body, *result, &line)
                    if result.offset == body.size {
                        break
                    }
                }
            }
            if result.offset != body.size {
                cli_fatal("kontur compare: incomplete disassembly of {body.symbol}")
            }
            return result
        }
    }
