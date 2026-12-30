when build.os != "web" {
    // Walk the typed tree. Never infer a bottleneck, alias or allocation
    // count from the spelling of an identifier. Front-end bounds facts are
    // distinct from the rewrites accepted by the scalar MIR verifier.
    struct PerformanceAnalysis {
        active, dependencies: bool
        root: string
        local: map[int, bool]
        procedures, loops, findings, checked, proven, scalar, removed, reused, lanes, specialized: int
        seen, barriers: map[int, bool]
    }

    analysis: PerformanceAnalysis

    fun analysis_matches(p: int) -> bool {
        if !analysis.active || analysis.dependencies {
            return analysis.active
        }
        owner := kc_tc_proc(p, 4)
        if owner == 0 || kc_sp_package(owner, 2) != 0 {
            return true
        }
        if !analysis.local.has(owner) {
            folder := kc_sp_package(owner, 6)
            if folder == 0 || ir_library(p) {
                return false
            }
            full := tr_text(kc_path_full(folder))
            size := analysis.root.len
            // Respect directory boundaries, including sibling names like game-old.
            analysis.local[owner] = full == analysis.root || (size > 0 && full.len > size && sh_starts(&full, &analysis.root) &&
                (full[size] == '/' || full[size] == '\\' || full[size - 1] == '/' || full[size - 1] == '\\'))
        }
        return analysis.local[owner]
    }

    fun analysis_note(pos: int, kind, message: &string) {
        site := "{tr_text(kc_ci_file(pos))}:{kc_vs_read(4, pos, 1)}:{kc_vs_read(4, pos, 2)}"
        cli_write("{site}  [{kind}] {message}\n")
        analysis.findings += 1
    }

    fun analysis_barrier(loop, position: int, why: &string) {
        if loop == 0 || analysis.barriers.has(loop) {
            return
        }
        analysis.barriers[loop] = true
        analysis_note(position, "vector", (kc_english() ? "cannot prove iteration independence: {why}" : "независимость итераций не доказана: {why}"))
    }

    fun analyze_expression(e, parent, loop: int) {
        if e == 0 || analysis.seen.has(e) {
            return
        }
        analysis.seen[e] = true
        kind := tc_expr_kind(e)
        pos := cg_position(e)
        if kind == ExprKind.Index && kb_right(e) != 0 && tc_expr_kind(kb_right(e)) != ExprKind.Range &&
        kb_type(kb_left(e)) != 0 && tc_kind(kb_type(kb_left(e))) == TcTypeKind.List {
            if cg_unchecked(e) {
                analysis.proven += 1
            } else {
                analysis.checked += 1
                if loop != 0 {
                    analysis_note(pos, "bounds", (kc_english() ? "list bounds not proven before MIR. Check the iteration range" : "границы индекса списка не доказаны до MIR, проверьте диапазон обхода"))
                }
            }
        }
        if kind == ExprKind.Call {
            call := tc_call_kind(e)
            if call == CallKind.Clone && kb_type(e) == builtins.string_id {
                if parent != 0 && tc_expr_kind(parent) == ExprKind.Field && kc_tc_expr(parent, 26) == -1 &&
                tc_text(0, parent) == "len" && kb_left(parent) == e {
                    analysis_note(pos, "copy", (kc_english() ? "clone() is unnecessary when reading a string length" : "для чтения длины строки можно убрать clone()"))
                } else if loop != 0 {
                    analysis_note(pos, "copy", (kc_english() ? "string clone() in a loop. Check whether a separate owner is necessary" : "clone() строки в цикле, проверьте, нужен ли отдельный владелец"))
                }
            } else if loop != 0 {
                part switch call {
                case CallKind.ListPush:
                    field := kb_left(e)
                    dst := field != 0 && tc_expr_kind(field) == ExprKind.Field ? kb_left(field) : 0
                    owner := dst != 0 && tc_expr_kind(dst) == ExprKind.Ident ? kb_symbol(dst) : 0
                    if owner != 0 && cg_storage(owner) != 0 && cg_storage_field(cg_storage(owner), CgStorage.Fill) == loop {
                        analysis_note(pos, "capacity", (kc_english() ? "the loop range determines the fill size of {tc_text(4, owner)}" : "размер заполнения {tc_text(4, owner)} известен из диапазона цикла"))
                    } else if owner != 0 && kb_counted_fill(loop, owner) {
                        analysis_note(pos, "capacity", (kc_english() ? "the loop range determines how many items are appended to {tc_text(4, owner)}" : "число добавлений в {tc_text(4, owner)} можно вывести из диапазона цикла"))
                    } else {
                        analysis_note(pos, "growth", (kc_english() ? "push in a loop may grow the list when it runs out of capacity" : "push в цикле может расширять список при исчерпании ёмкости"))
                    }
                case CallKind.ListInsert, CallKind.StringPush:
                    analysis_note(pos, "growth", (kc_english() ? "changing length in a loop may grow the buffer" : "изменение длины в цикле может потребовать расширения буфера"))
                case CallKind.BoxNew, CallKind.New, CallKind.ListCopy, CallKind.JsonEncode, CallKind.JsonPretty:
                    analysis_note(pos, "allocation", (kc_english() ? "creating an owned value in a loop" : "создание владеющего значения внутри цикла"))
                case CallKind.ProcValue, CallKind.ChanRecv, CallKind.ChanSend, CallKind.AtomicOp, CallKind.Print, CallKind.Debug:
                    analysis_barrier(loop, pos, (kc_english() ? "indirect call, I/O or synchronization" : "косвенный вызов, ввод-вывод или синхронизация"))
                }
            }
        }
        analyze_expression(kb_left(e), e, loop)
        analyze_expression(kb_right(e), e, loop)
        analyze_expression(kc_tc_expr(e, 5), e, loop)
        for i in 0..cg_args(e) {
            analyze_expression(kb_arg(e, i), e, loop)
        }
        for i in 0..kc_tc_expr(e, 37) {
            analyze_expression(kc_tc_item(1, e, i), e, loop)
        }
        analyze_statement(kc_tc_expr(e, 16), loop)
    }

    fun analyze_statement(s, enclosing: int) {
        if s == 0 {
            return
        }
        kind := kb_kind(s)
        loop := enclosing
        if kind == StmtKind.Range || kind == StmtKind.While {
            analysis.loops += 1
            loop = s
        }
        if kind == StmtKind.Break || kind == StmtKind.Continue || kind == StmtKind.Return {
            analysis_barrier(loop, kc_sc_position(1, s), (kc_english() ? "early exit from an iteration" : "досрочный выход из итерации"))
        }
        analyze_expression(kb_s(s, 7), 0, enclosing)
        analyze_expression(kb_s(s, 1), 0, loop)
        analyze_expression(kb_s(s, 5), 0, loop)
        for k in 0..kb_s(s, 2) {
            analyze_expression(kb_value(s, k), 0, loop)
        }
        for k in 0..kb_s(s, 4) {
            analyze_expression(kb_lhs(s, k), 0, loop)
        }
        for k in 0..kb_s(s, 10) {
            analyze_expression(kc_bnd_item(5, s, k), 0, loop)
        }
        for k in 0..kb_s(s, 11) {
            analyze_statement(kb_block_item(s, k), loop)
        }
        analyze_statement(kb_s(s, 12), loop)
        analyze_statement(kb_s(s, 13), loop)
        analyze_statement(kb_body(s), loop)
        for k in 0..kb_s(s, 6) {
            clause := kc_bnd_item(7, s, k)
            analyze_expression(kc_bnd_expression(clause, 11), 0, loop)
            for j in 0..kc_bnd_expression(clause, 10) {
                analyze_expression(kc_bnd_item(8, clause, j), 0, loop)
            }
            for j in 0..kc_bnd_expression(clause, 12) {
                analyze_statement(kc_bnd_item(9, clause, j), loop)
            }
        }
    }

    fun analyze_source(args: int) -> int {
        count := kc_native_word(args, -1)
        if count == 3 && driver_arg(args, 2) == "--help" {
            cli_write("kontur analyze FILE.k [--all]\nStatic loop and ownership diagnostics in the source directory and its packages.\n--all includes imported packages. Does not run the program.\n")
            return 0
        }
        leading := count == 4 && driver_arg(args, 2) == "--all"
        file := inspect_arg(args, leading ? 3 : 2)
        if file == 0 || (count != 3 && !leading && (count != 4 || driver_arg(args, 3) != "--all")) {
            cli_fatal("kontur analyze FILE.k [--all]")
        }
        absolute := kc_path_full(file)
        analysis.root = tr_text(kc_path_kind(absolute) == 2 ? absolute : kc_path_parent(absolute))
        analysis.dependencies = count == 4
        analysis.active = true
        kc_inspect_ir(file)
        cli_write("kontur analyze  functions={analysis.procedures}  loops={analysis.loops}  notes={analysis.findings}\n")
        cli_write("  list bounds before MIR: proven={analysis.proven}  checked={analysis.checked}\n")
        cli_write("  optimized scalar MIR: functions={analysis.scalar}  bounds removed={analysis.removed}  storage reused={analysis.reused}  specialized={analysis.specialized}  SIMD candidates={analysis.lanes}\n")
        analysis = {}
        return 0
    }
}

