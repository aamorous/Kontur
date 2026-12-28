when build.os != "web" {
    // These paths outlive the frontend arena. Only the probe names are
    // retained while the compiler waits for Clang to finish its analysis.
    cc_audit_headers: list[string]

    fun cc_probe_source(header: &string) -> string {
        for i in 0..header.len {
            ch := header[i]
            if ch == '\r' || ch == '\n' || ch == '"' || ch == '<' || ch == '>' {
                cli_fatal("kontur: invalid native header path")
            }
        }
        preamble := header_preamble()
        preamble.push("#ifdef _WIN32\n#include <windows.h>\n#undef near\n#undef far\n#endif\n")
        preamble.push(sh_starts(header, "/") ? "#include \"{header}\"\n" : "#include <{header}>\n")
        return preamble
    }

    fun cc_audit_directory(purpose: &string) -> int {
        work := kc_cli_workdir(kc_cli_tmp())
        if work == 0 {
            cli_fatal("kontur: cannot stage {purpose}")
        }
        kc_cli_temporary(work, true)
        return work
    }

    fun kc_prepare_native_headers(enabled: bool) {
        cc_audit_headers.clear()
        if !enabled {
            return
        }
        work := 0
        seen: map[string, bool]
        for pi in 0..cp_count(CpTable.Packages) {
            owner := cp_item(CpTable.Packages, pi)
            for language in 0..2 {
                cpp := language == 1
                ext := cpp ? "cpp" : "c"
                headers := kc_cc_header_group(owner, cpp)
                for i in 0..kc_native_word(headers, -1) {
                    raw := tr_text(kc_native_word(headers, i))
                    start := cpp && sh_starts(&raw, "cpp:") ? 4 : 0
                    end := raw.len
                    if cpp && end - start > 2 && raw[start] == '<' && raw[end - 1] == '>' {
                        start += 1
                        end -= 1
                    }
                    header := &raw[start..end]
                    key := "{ext}:{header}"
                    if seen.has(&key) {
                        continue
                    }
                    seen[key] = true
                    if work == 0 {
                        work = cc_audit_directory("native header analysis")
                    }
                    probe := package_child(work, "header-{cc_audit_headers.len}.{ext}")
                    kc_cli_temporary(probe, false)
                    if !cli_save(probe, cc_probe_source(header)) {
                        cli_fatal("kontur: cannot stage native header {header}")
                    }
                    cc_audit_headers.push(tr_text(probe))
                }
            }
        }
    }

    fun cc_audit_unit(plan: &CcInputs, index, native_count, reports: int) -> bool {
        source := kc_native_word(plan.sources, index)
        analysis := kc_cli_args()
        defer kc_cli_release(analysis)
        if import_source(tr_text(source)) == ImportSource.Cpp {
            kc_cpp_command(analysis, plan.base, plan.flags)
        } else {
            cli_append(analysis, plan.base, 0)
        }
        kc_check_driver(analysis)
        report := reports == 0 ? tc_native_text("-") : package_child(reports, "unit-{index}.plist")
        if reports != 0 {
            kc_cli_temporary(report, false)
        }
        cc_analysis_flags(analysis, source, report, index >= native_count, reports != 0)
        return kc_cli_here(analysis) == 0 && (reports == 0 || kc_path_kind(report) == 1)
    }

    // This runs before looking up native objects, even on a fully warm build.
    fun kc_audit_native_command(command, generated: int, web: bool) -> bool {
        plan := CcInputs{base: kc_cli_args(), sources: kc_cli_args(), flags: 1}
        defer kc_cli_release(plan.base)
        defer kc_cli_release(plan.sources)
        cc_partition(*plan, command, generated, web, false)
        native_count := kc_native_word(plan.sources, -1)
        for probe in &cc_audit_headers {
            cli_word(plan.sources, probe)
        }
        if plan.forced {
            work := cc_audit_directory("forced-include analysis")
            probe := package_child(work, "forced.c")
            kc_cli_temporary(probe, false)
            if !cli_save(probe, "/* native forced includes */\n") {
                cli_fatal("kontur: cannot write native analysis probe")
            }
            kc_cli_push(plan.sources, probe)
        }
        count := kc_native_word(plan.sources, -1)
        if count == 0 {
            return true
        }
        reports := web ? cc_audit_directory("web source analysis") : 0
        good := true
        for i in 0..count {
            if !cc_audit_unit(&plan, i, native_count, reports) {
                good = false
                break
            }
        }
        status := good ? "passed" : "failed"
        cli_write("kontur: native source analysis {status} ({count} C/C++ units)\n", true)
        return good
    }
}
