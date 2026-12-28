    // A diagnostics-only hit may skip an expression when the complete input is a
    // scalar signature and its parameters. Calls, captures, lookups and proofs
    // must go through the checker. A build additionally needs typed replay.
    @safe extern fun kc_ir_discard(digest: int)

    @safe extern fun kc_ir_hash_mode(digest, p, i: int)

    @safe extern fun kc_ir_key_store(p, key: int, loops: bool)

    @safe extern fun kc_ir_restored(p, code: int, runtime, relative: bool)

    fun ir_leaf_expression(e, p: int) -> bool {
        if e == 0 {
            return false
        }
        switch tc_expr_kind(e) {
        case ExprKind.Integer, ExprKind.Float, ExprKind.Boolean:
            return true
        case ExprKind.Ident:
            if tc_text(1, e).len != 0 {
                return false
            }
            name := kc_vn_expr_text(e, 0)
            for i in 0..kc_tc_proc(p, 6) {
                if kc_bf_text_equal(kc_call_proc(p, 2, i), name) {
                    return true
                }
            }
        case ExprKind.Unary:
            op := LexKind(kc_tc_expr(e, 1))
            return (op == LexKind.Plus || op == LexKind.Minus || op == LexKind.Bang || op == LexKind.Tilde) &&
            ir_leaf_expression(cg_left(e), p)
        case ExprKind.Binary:
            return ir_leaf_expression(cg_left(e), p) && ir_leaf_expression(cg_right(e), p)
        case ExprKind.Conditional:
            return ir_leaf_expression(kc_tc_expr(e, 5), p) && ir_leaf_expression(cg_left(e), p) &&
            ir_leaf_expression(cg_right(e), p)
        default:
            return false
        }
        return false
    }

    fun ir_leaf_type(t: int) -> bool = t == builtins.bool_id || tc_numeric(t)

    fun ir_leaf_hit(p: int) -> bool {
        result := kc_tc_proc(p, 1)
        if cp_prove(p) || kc_tc_proc(p, 19) != 1 || !ir_leaf_type(result) ||
        kc_tc_proc(p, 5) != 0 || kc_ts_proc(p, 5, 0) != 0 || kc_sp_proc(p, 1) != 0 ||
        kc_ts_proc(p, 0, 0) != 0 || kc_tc_proc(p, 7) != 0 || kc_sp_proc(p, 4) != 0 || kc_tc_proc(p, 0) != 0 {
            return false
        }
        body := kc_tc_proc(p, 17)
        end := kc_sc_position(3, body)
        file := kc_ts_proc(p, 6, 0)
        if kc_vs_read(4, end, 0) != file {
            return false
        }
        ret := kc_task_item(5, body, 0)
        if StmtKind(kc_sc_statement(ret, 0)) != StmtKind.Return || kc_sc_statement(ret, 9) != 1 ||
        !ir_leaf_expression(kc_task_item(4, ret, 0), p) {
            return false
        }
        count := kc_tc_proc(p, 6)
        for i in 0..count {
            // An added import or declaration can now shadow the parameter.
            if tc_lookup_name(kc_call_proc(p, 2, i), file, false) != 0 ||
            ParameterMode(kc_tc_parameter(p, i, 1)) == ParameterMode.Mutate || kc_tc_parameter(p, i, 2) != 0 ||
            kc_ts_proc(p, 8, i) != 0 || !ir_leaf_type(kc_tc_parameter(p, i, 0)) {
                return false
            }
        }
        digest := kc_ir_digest()
        kc_ir_hash_text(digest, kc_call_proc(p, 3, 0))
        kc_ir_hash_text(digest, kc_ir_type_data(result, 0))
        for i in 0..count {
            kc_ir_hash_text(digest, kc_call_proc(p, 2, i))
            kc_ir_hash_text(digest, kc_ir_type_data(kc_tc_parameter(p, i, 0), 0))
            kc_ir_hash_mode(digest, p, i)
        }
        if !kc_ir_hash_lines(digest, file, kc_sp_proc(p, 5) - 1, kc_vs_read(4, end, 1)) {
            kc_ir_discard(digest)
            return false
        }
        return check_match(kc_ir_finish(digest))
    }

    fun ir_restore_scalar(p: int) -> bool {
        if !ir_settings.active || ir_settings.require_body || cp_prove(p) {
            return false
        }
        context := ir_settings.context
        if context == 0 {
            return false
        }
        digest := kc_ir_digest()
        flags := ir_body_key(digest, context, p)
        if flags < 0 {
            kc_ir_discard(digest)
            kc_ir_key_store(p, 0, false)
            return false
        }
        key := kc_ir_finish(digest)
        kc_ir_key_store(p, key, (flags & 2) != 0)
        artifact := ir_load(key)
        if artifact.code == 0 {
            return false
        }
        runtime := replay_restore(p, artifact.certificate)
        if runtime == -2 {
            kc_cli_fatal(tc_native_text("kontur IR: inconsistent semantic replay"))
        }
        if runtime < 0 {
            return false
        }
        kc_ir_restored(p, artifact.code, runtime != 0, !kc_gg_checked_math() && runtime == 0)
        build_metrics.semantic_hits += 1
        return true
    }
