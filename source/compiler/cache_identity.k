when build.os != "web" {
    @safe extern fun kc_cache_flag(index: int, value: bool) -> int

    // Read only the program headers and note segments. Other hosts, unusual
    // ELF layouts and missing build IDs use the executable's complete hash.
    fun cache_note_id(notes: ElfImage) -> int {
        at := 0
        for notes.size - at >= 12 {
            names := elf_uint(notes, at, 4)
            bytes := elf_uint(notes, at + 4, 4)
            kind := elf_uint(notes, at + 8, 4)
            at += 12
            name := (names + 3) & ~3
            data := (bytes + 3) & ~3
            if !elf_range(at, name + data, notes.size) {
                break
            }
            if kind == 3 && names == 4 && bytes >= 16 && elf_uint(notes, at, 4) == 0x00554e47 {
                digest := kc_ir_digest()
                kc_cache_raw(digest, notes.data + at + name, bytes)
                return kc_ir_finish(digest)
            }
            at += name + data
        }
        return 0
    }

    fun cache_elf_id(input: int) -> int {
        programs: u8[7168]
        notes: u8[4096]
        file: ElfImage
        unsafe {
            file = ElfImage{data: int(addr(programs[0])), size: 64}
            if kc_stream_read(input, addr(programs[0]), file.size) != file.size {
                return 0
            }
        }
        if elf_uint(file, 0, 4) != 0x464c457f || elf_uint(file, 4, 2) != 0x0102 ||
        elf_uint(file, 54, 2) != 56 {
            return 0
        }
        count := elf_uint(file, 56, 2)
        if count > 128 || !kc_stream_seek(input, elf_uint(file, 32, 8)) {
            return 0
        }
        file.size = count * 56
        unsafe {
            if kc_stream_read(input, addr(programs[0]), file.size) != file.size {
                return 0
            }
        }
        for i in 0..count {
            at := i * 56
            size := elf_uint(file, at + 32, 8)
            if elf_uint(file, at, 4) != 4 || size < 12 || size > notes.len ||
            !kc_stream_seek(input, elf_uint(file, at + 8, 8)) {
                continue
            }
            image: ElfImage
            unsafe {
                if kc_stream_read(input, addr(notes[0]), size) != size {
                    continue
                }
                image = ElfImage{data: int(addr(notes[0])), size: size}
            }
            if hash := cache_note_id(image); hash != 0 {
                return hash
            }
        }
        return 0
    }

    fun cache_compiler_id() -> int {
        path := kc_sh_fs(6, 0, 0)
        when build.os == "linux" {
            if input := kc_stream_open(path, false); input != 0 {
                id := cache_elf_id(input)
                if kc_stream_close(input) && id != 0 {
                    return id
                }
            }
        }
        return kc_cache_file(path)
    }

    fun cache_context(target: int, checking: bool) -> int {
        compiler := cache_compiler_id()
        if compiler == 0 {
            return 0
        }
        key := kc_ir_digest()
        kc_ir_hash_text(key, tc_native_text(checking ? "kontur-checked-leaves-v2" : "kontur-ir-cache-v2"))
        kc_ir_hash_text(key, compiler)
        kc_ir_hash_text(key, kc_path_full(target))
        kc_ir_hash_text(key, tc_native_text(tc_text(13, 0)))
        kc_ir_hash_text(key, tc_native_text(tc_text(14, 0)))
        if checking {
            kc_ir_hash_text(key, tc_native_text(kc_bnd_debug() ? "debug" : "release"))
        } else {
            kc_ir_hash_text(key, tc_native_text(cp_flag(CpFlag.Tests) ? "tests" : "program"))
            kc_ir_hash_text(key, tc_native_text(cp_flag(CpFlag.Shared) ? "shared" : "exe"))
            kc_ir_hash_text(key, tc_native_text(kc_gg_checked_math() ? "checked" : "wrap"))
        }
        for i in 0..kc_cache_flag(-1, false) {
            kc_ir_hash_text(key, kc_cache_flag(i, false))
            kc_ir_hash_text(key, kc_cache_flag(i, true))
        }
        return kc_ir_finish(key)
    }

    fun cache_ir_open(target: int) {
        key := cache_context(target, false)
        if key == 0 {
            return
        }
        root := package_child(kc_sh_fs(7, 0, 0), "ir-v1")
        kc_sh_fs(8, package_child(root, "functions"), 0)
        kc_sh_fs(8, package_child(root, "regions"), 0)
        kc_sh_fs(8, package_child(root, "fragments"), 0)
        ir_settings.cache = root
        ir_settings.context = key
        cache_pack_open(key)
    }
}
