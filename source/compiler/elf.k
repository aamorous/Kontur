    when build.os != "web" {
        // The file is read once. Section and symbol ranges below are byte offsets
        // into this immutable buffer, never addresses supplied by the target.
        struct ElfImage {
            data, size: int
            sections, section_count: int
            programs, program_count: int
            arm: bool
        }

        struct ElfBody {
            symbol: string
            pc, offset, size: int
        }

        fun elf_range(start, length, size: int) -> bool = start >= 0 && start <= size && length >= 0 && length <= size - start

        // Little-endian ELF64 on either target. Reject any high-bit offset via
        // elf_range before use. Neither alignment nor the host byte order matters.
        fun elf_uint(file: ElfImage, at, width: int) -> int {
            if !elf_range(at, width, file.size) || width > 8 {
                cli_fatal("kontur compare: truncated ELF field")
                return 0
            }
            value := u64(0)
            unsafe {
                for i in 0..width {
                    value |= u64(ptr[u8](file.data)[at + i]) << u64(8 * i)
                }
            }
            return int(value)
        }

        fun elf_open(path: int, arm: bool) -> ElfImage {
            size := 0
            data := 0
            unsafe {
                data = kc_cli_binary(path, addr(size))
            }
            if data == 0 || size < 64 {
                cli_fatal("kontur compare: cannot read ELF {tr_text(path)}")
            }
            file := ElfImage{data: data, size: size, arm: arm}
            kind := elf_uint(file, 16, 2)
            if elf_uint(file, 0, 4) != 0x464c457f || elf_uint(file, 4, 2) != 0x0102 ||
            elf_uint(file, 6, 1) != 1 || elf_uint(file, 20, 4) != 1 || elf_uint(file, 52, 2) != 64 ||
            (kind != 2 && kind != 3) || elf_uint(file, 18, 2) != (arm ? 183 : 62) {
                target := arm ? "arm64" : "amd64"
                cli_fatal("kontur compare: expected little-endian {target} ELF executable")
            }
            file.programs = elf_uint(file, 32, 8)
            file.program_count = elf_uint(file, 56, 2)
            if elf_uint(file, 54, 2) != 56 || !elf_range(file.programs, 56 * file.program_count, file.size) {
                cli_fatal("kontur compare: invalid ELF program table")
            }
            file.sections = elf_uint(file, 40, 8)
            file.section_count = elf_uint(file, 60, 2)
            if elf_uint(file, 58, 2) != 64 || !elf_range(file.sections, 64 * file.section_count, file.size) {
                cli_fatal("kontur compare: invalid ELF section table")
            }
            if file.section_count == 0 {
                cli_fatal("kontur compare: missing ELF sections")
            }
            for i in 0..file.section_count {
                section := file.sections + i * 64
                // SHT_NOBITS has no file contents.
                if elf_uint(file, section + 4, 4) != 8 &&
                !elf_range(elf_uint(file, section + 24, 8), elf_uint(file, section + 32, 8), file.size) {
                    cli_fatal("kontur compare: truncated ELF section")
                }
            }
            return file
        }

        // Match the exact file bytes to the executable PT_LOAD mapping. Never
        // infer a function body from section names or disassembly alone.
        fun elf_mapped(file: ElfImage, pc, offset, size: int) -> bool {
            found := false
            for i in 0..file.program_count {
                header := file.programs + i * 56
                if elf_uint(file, header, 4) != 1 {
                    continue
                }
                start := elf_uint(file, header + 8, 8)
                base := elf_uint(file, header + 16, 8)
                disk := elf_uint(file, header + 32, 8)
                memory := elf_uint(file, header + 40, 8)
                if !elf_range(start, disk, file.size) || disk > memory || !elf_range(base, memory, 9223372036854775807) {
                    return false
                }
                if base >= pc + size || base + memory <= pc || memory == 0 {
                    continue
                }
                // Reject conflicting/partial mappings as well as writable code.
                if found || (elf_uint(file, header + 4, 4) & 3) != 1 || base > pc || start > offset ||
                pc - base != offset - start || !elf_range(offset - start, size, disk) {
                    return false
                }
                found = true
            }
            return found
        }

        // Only compare may inspect a unique GCC specialization. Verification
        // checks the original symbol with its entire calling convention.
        fun elf_clone(suffix: &string) -> bool {
            i := 0
            for i < suffix.len {
                if sh_starts(suffix[i..], ".isra.") {
                    i += 6
                } else if sh_starts(suffix[i..], ".constprop.") {
                    i += 11
                } else {
                    return false
                }
                if i == suffix.len || !digit(suffix[i]) {
                    return false
                }
                for i < suffix.len && digit(suffix[i]) {
                    i += 1
                }
            }
            return true
        }

        fun elf_name(file: ElfImage, start, end: int) -> string {
            name: string
            if start >= end {
                cli_fatal("kontur compare: invalid ELF symbol name")
            }
            for i in start..end {
                c := u8(elf_uint(file, i, 1))
                if c == 0 {
                    return name
                }
                name.push(c)
            }
            cli_fatal("kontur compare: incomplete ELF name")
            return ""
        }

        fun elf_body(file: ElfImage, sym, index: int, name, symbol: &string) -> ElfBody {
            section := file.sections + index * 64
            pc := elf_uint(file, sym + 8, 8)
            size := elf_uint(file, sym + 16, 8)
            address := elf_uint(file, section + 16, 8)
            if elf_uint(file, section + 4, 4) != 1 || (elf_uint(file, section + 8, 8) & 6) != 6 ||
            address < 0 || pc < address || size <= 0 || size > 2147483647 || !elf_range(pc, size, 9223372036854775807) ||
            !elf_range(pc - address, size, elf_uint(file, section + 32, 8)) || (file.arm && ((pc | size) & 3) != 0) {
                cli_fatal("kontur compare: invalid ELF code range for {name}")
            }
            offset := elf_uint(file, section + 24, 8) + (pc - address)
            if !elf_mapped(file, pc, offset, size) {
                cli_fatal("kontur compare: unmapped ELF code for {name}")
            }
            return {symbol: symbol.clone(), pc: pc, offset: offset, size: size}
        }

        fun elf_symbols(file: ElfImage, names: &list[string]) -> list[ElfBody] {
            requested: map[string, int]
            found: list[ElfBody]
            for i, name in &names {
                if name.len == 0 || requested.has(name) {
                    cli_fatal("kontur verify: not proven: missing or duplicate function name")
                }
                requested[name.clone()] = i
                found.push(ElfBody{})
            }
            for i in 0..file.section_count {
                section := file.sections + 64 * i
                if elf_uint(file, section + 4, 4) != 2 {
                    continue
                }
                table := elf_uint(file, section + 24, 8)
                size := elf_uint(file, section + 32, 8)
                link := elf_uint(file, section + 40, 4)
                strings := file.sections + link * 64
                if elf_uint(file, section + 56, 8) != 24 || size % 24 != 0 ||
                link >= file.section_count || elf_uint(file, strings + 4, 4) != 3 {
                    cli_fatal("kontur compare: invalid ELF symbol table")
                }
                base := elf_uint(file, strings + 24, 8)
                end := base + elf_uint(file, strings + 32, 8)
                for j in 0..(size / 24) {
                    sym := table + 24 * j
                    index := elf_uint(file, sym + 6, 2)
                    if (elf_uint(file, sym + 4, 1) & 15) != 2 || index == 0 || index >= file.section_count {
                        continue
                    }
                    symbol := elf_name(file, base + elf_uint(file, sym, 4), end)
                    cut := symbol.len
                    if !requested.has(&symbol) {
                        cut = 0
                        for cut < symbol.len && symbol[cut] != '.' {
                            cut += 1
                        }
                        if cut == symbol.len {
                            continue
                        }
                    }
                    name := &symbol[0..cut]
                    if slot := requested.get(name) {
                        if found[slot].size != 0 || !elf_clone(symbol[cut..]) {
                            cli_fatal("kontur compare: split or ambiguous native body for {name} ({symbol})")
                        }
                        found[slot] = elf_body(file, sym, index, name, &symbol)
                    }
                }
            }
            for i, name in &names {
                if found[i].size == 0 {
                    cli_fatal("kontur compare: no native symbol {name} (inlined, unused or stripped). Inspect the caller or try --no-inline")
                }
            }
            return found
        }
    }
