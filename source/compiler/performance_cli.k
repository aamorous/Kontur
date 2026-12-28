when build.os != "web" {
    // No counters, labels, timers or runtime header in ordinary programs.
    // Cache neither fragments nor objects for this one-off instrumented image.
    measure_destination: string

    fun measure_function(output, procedure: int, step: bool = false) {
        if measure_destination.len == 0 || ir_library(procedure) || cp_prove(procedure) {
            return
        }
        label := cp_escape(tc_text(6, procedure))
        if step {
            label.push(" [step]")
        }
        location := ci_location(kc_sp_position(2, procedure))
        cp_put(output, "\tK_MEASURE_FUNCTION(\"{label}\", {location});\n")
    }

    struct MeasuredFunction {
        nanos, calls: int
        name: string
    }

    fun measure_number(text: &string, at: *int) -> int {
        negative := at < text.len && text[at] == '-'
        if negative {
            at += 1
        }
        n := 0
        for at < text.len && digit(text[at]) {
            if n > 922337203685477579 {
                return -1
            }
            n = n * 10 + int(text[at]) - 48
            at += 1
        }
        if at < text.len && text[at] == ' ' {
            at += 1
        }
        return negative ? -n : n
    }

    fun measure_show(text: &string) {
        head := source_line(text, 0)
        row := source_text(text, head)
        at := 0
        wall := measure_number(&row, *at)
        cpu := measure_number(&row, *at)
        peak := measure_number(&row, *at)
        allocations := measure_number(&row, *at)
        resizes := measure_number(&row, *at)
        bytes := measure_number(&row, *at)
        cpu_text := cpu >= 0 ? "{f64(cpu) / 1000000:.3} ms" : "n/a"
        peak_text := peak >= 0 ? "{f64(peak) / 1048576:.2} MiB" : "n/a"
        cli_write("kontur profile  wall={f64(wall) / 1000000:.3} ms  CPU={cpu_text}  peak RSS={peak_text}\n", true)
        cli_write("  k_alloc={allocations}  k_realloc={resizes}  requested={bytes} B\n", true)
        top: list[MeasuredFunction]
        offset := head.next
        for offset < text.len {
            span := source_line(text, offset)
            line := source_text(text, span)
            offset = span.next
            i := 0
            nanos := measure_number(&line, *i)
            calls := measure_number(&line, *i)
            if calls <= 0 || i >= line.len {
                continue
            }
            pos := 0
            for pos < top.len && top[pos].nanos >= nanos {
                pos += 1
            }
            if pos < 20 {
                if top.len < 20 {
                    top.push({})
                }
                k := top.len - 1
                for k > pos {
                    top.swap(k, k - 1)
                    k -= 1
                }
                top[pos] = {nanos: nanos, calls: calls, name: line[i..].clone()}
            }
        }
        if top.len != 0 {
            cli_write("  inclusive time (waits and child calls included, do not sum)\n", true)
            for item in &top {
                cli_write("  {f64(item.nanos) / 1000000:.3} ms  calls={item.calls}  {item.name}\n", true)
            }
        }
    }

    fun measure_run(args: int, keep: bool) -> int {
        count := kc_native_word(args, -1)
        if count == 3 && driver_arg(args, 2) == "--help" {
            cli_write("kontur profile FILE.k [-- ARGS...]\nRun an instrumented native program. Timing and heap requests go to stderr. #verify functions stay uninstrumented.\n")
            return 0
        }
        file := inspect_arg(args, 2)
        if file == 0 || (count > 3 && driver_arg(args, 3) != "--") {
            cli_fatal("kontur profile FILE.k [-- ARGS...]")
        }
        kc_ed_project(tc_native_text("."))
        cli_host_only(false)
        out := cli_temp_program("kontur-profile")
        data := package_child(kc_path_parent(out), "measurements")
        kc_cli_temporary(data, false)
        measure_destination = tr_text(data)
        // The terminal release link destroys the native frontend arena.
        // Keep only owned Kontur strings across it, including every argv.
        executable := tr_text(out)
        arguments: list[string]
        for i in 4..count {
            arguments.push(driver_arg(args, i))
        }
        options := kc_cli_new_options()
        kc_cli_compile(options, false, false, false, false, false, false, false, false)
        kc_cli_link(options, false, false, false, false, false, true, false, false)
        if !kc_program_build(file, out, options, true, false, keep) {
            return 1
        }
        cmd := kc_cli_args()
        defer kc_cli_release(cmd)
        kc_cli_push(cmd, tc_native_text(&executable))
        for argument in &arguments {
            kc_cli_push(cmd, tc_native_text(argument))
        }
        code := kc_cli_here(cmd)
        result := cli_text(tc_native_text(&measure_destination))
        if result.error != 0 || result.nul || result.data == 0 {
            cli_write("kontur profile: program ended without a complete report (exit {code})\n", true)
            return code == 0 ? 1 : code
        }
        measure_show(tr_text(result.data))
        return code
    }
}
