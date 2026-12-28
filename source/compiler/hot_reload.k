when build.os != "web" {
    struct HotPatch {
        baseline, manifest, text: string
        partial: bool
    }

    fun hot_hash_unit(text: &string) -> string {
        digest := kc_ir_digest()
        unsafe {
            kc_cache_raw(digest, int(ptr[u8](text)), text.len)
        }
        return tr_text(kc_ir_finish(digest))
    }

    // Every patch is relative to the executable that owns live state. A
    // revert therefore replaces a patched entry with the original host slot.
    // Missing unit markers or a stale manifest require a complete module.
    fun hot_patch(body, schema: &string, module: bool) -> HotPatch {
        procs: list[int]
        for i in 0..cp_count(CpTable.Procedures) {
            procedure := cp_item(CpTable.Procedures, i)
            if kc_tc_proc(procedure, 5) == 0 {
                procs.push(procedure)
            }
        }
        result: HotPatch
        if module {
            path := cli_env("KONTUR_HOT_BASE")
            if path.len == 0 {
                return {}
            }
            base := cli_text(tc_native_text(&path))
            if base.data == 0 || base.nul {
                return {}
            }
            result.manifest = tr_text(base.data)
            if result.manifest.len != 65 * (procs.len + 1) || result.manifest[0..64] != schema || result.manifest[64] != '\n' {
                return {}
            }
        } else {
            result.manifest.push(schema)
            result.manifest.push(u8('\n'))
        }
        tag := "\ntypedef int KONTUR_HOT_UNIT_"
        stop := "\nextern int KONTUR_HOT_END_UNIT;"
        at, same := 0, 0
        for i, pr in &procs {
            name := tr_text(kc_gi_c_name(pr))
            first := text_find(body, &tag, at)
            if first < 0 || !sh_starts(body[first + tag.len..], "{name};\n") {
                return {}
            }
            end := text_find(body, &stop, first)
            if end < 0 {
                return {}
            }
            end += stop.len
            digest := hot_hash_unit(body[first..end])
            if !module {
                result.manifest.push(&digest)
                result.manifest.push(u8('\n'))
            } else {
                offset := 65 * (i + 1)
                if result.manifest[offset + 64] != '\n' {
                    return {}
                }
                result.text.push(body[at..first])
                if result.manifest[offset..offset + 64] == digest {
                    result.text.push("\n#define {name}__hot_impl 0\n")
                    same += 1
                } else {
                    result.text.push(body[first..end])
                }
            }
            at = end
        }
        if text_find(body, &tag, at) >= 0 || text_find(body, "k_hot_functions[]", at) < 0 {
            return {}
        }
        digest := kc_ir_digest()
        ir_key_text(digest, result.manifest)
        result.baseline = tr_text(kc_ir_finish(digest))
        if module {
            cli_write("hotreload: compiling {procs.len - same}/{procs.len} procedure bodies\n", true)
            result.text.push(body[at..])
            result.partial = true
        }
        return result
    }

    fun hot_source(path, output, labels, cmd, flags: int, includes: &list[int], text: &string, module, tiny: bool) -> bool {
        boundary := hot_token(text, "typedef int KONTUR_HOT_BODIES_BOUNDARY;")
        if boundary < 0 {
            cli_fatal("hotreload: preprocessor lost body boundary")
        }
        shared := hot_flatten(text[0..boundary])
        body := &text[boundary..]
        schema := hot_schema(shared.text, body, labels, cmd, flags, includes)
        patch := hot_patch(body, &schema, module)
        target := tr_text(output)
        if !module && !cli_save(tc_native_text("{target}.hot.bodies"), patch.manifest) {
            return false
        }
        result: string
        result.reserve(shared.text.len + (patch.partial ? patch.text.len : body.len) + 256)
        result.push("#undef KONTUR_INTERNAL_HOT_SCHEMA_LITERAL\n#define KONTUR_INTERNAL_HOT_SCHEMA_LITERAL \"{schema}\"\n")
        baseline := patch.baseline.len == 0 ? "0" : "\"{patch.baseline}\""
        result.push("#undef KONTUR_INTERNAL_HOT_BASE_LITERAL\n#define KONTUR_INTERNAL_HOT_BASE_LITERAL {baseline}\n")
        hot_interface(*result, &shared, module)
        if patch.partial {
            result.push(patch.text)
        } else {
            result.push(body)
        }
        if module && tiny {
            compatible: string
            compatible.reserve(result.len)
            hot_rewrite(*compatible, &result, HotRewrite.Tiny)
            result = compatible
        }
        return cli_save(path, &result) && cli_save(tc_native_text("{target}.hot"), "{schema}\n")
    }

    export fun kc_prepare_hot(path, output, options, driver, labels: int, verify, tiny, clang: bool) -> bool {
        config := cc_configuration(options)
        module := config.module
        config.hot = false
        config.module = false
        config.shared = false
        cmd := kc_cli_args()
        defer kc_cli_release(cmd)
        cc_arguments(cmd, driver, 0, CcMode(kc_cc_mode(options)), &config, tc_text(13, 0), verify, tiny, clang && tc_text(14, 0) == "arm64")
        includes: list[int]
        flags := kc_native_word(cmd, -1)
        for i in 0..flags {
            arg := tr_text(kc_native_word(cmd, i))
            if arg.len > 2 && sh_starts(&arg, "-I") {
                includes.push(tc_native_text(arg[2..]))
            }
        }
        pre := tc_native_text("{tr_text(path)}.hot.i")
        cli_word(cmd, "-fPIC")
        cli_word(cmd, "-E")
        kc_cli_push(cmd, path)
        cli_word(cmd, "-o")
        kc_cli_push(cmd, pre)
        run := kc_cli_capture(cmd, 0)
        if kc_cli_result(run, 0) != 0 {
            cli_write("hotreload: C preprocessing failed:\n{tr_text(kc_cli_result(run, 1))}{tr_text(kc_cli_result(run, 2))}", true)
            _ = kc_sh_fs(11, pre, 0)
            return false
        }
        input := cli_text(pre)
        _ = kc_sh_fs(11, pre, 0)
        if input.data == 0 || input.nul {
            return false
        }
        text := tr_text(input.data)
        if text.len != 0 {
            kc_cli_drop_binary(input.data)
        }
        return hot_source(path, output, labels, cmd, flags, &includes, &text, module, tiny)
    }
}
