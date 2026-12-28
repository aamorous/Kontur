    // A certificate carries scalar types and control-flow facts for one parsed
    // procedure. Resolve the direct calls again in the current package graph.
    // Match consumes the entire record before Apply touches symbols or scopes.
    enum ReplayMode {
        Probe,
        Record,
        Match,
        Apply
    }

    struct ReplayLocal {
        name, native, symbol: int
    }

    struct Replay {
        mode: ReplayMode
        procedure, digest, at: int
        certificate: string
        locals: list[ReplayLocal]
        runtime, loops: bool
    }

    @safe extern fun kc_ir_hash_text(digest, text: int)

    @safe extern fun kc_ir_call_append(procedure, target: int)

    fun replay_byte(r: *Replay) -> int {
        if r.at >= r.certificate.len {
            return -1
        }
        value := int(r.certificate[r.at])
        r.at += 1
        return value
    }

    fun replay_tag(r: *Replay, tag: int) -> bool {
        if r.mode == ReplayMode.Probe {
            return true
        }
        if r.mode == ReplayMode.Record {
            r.certificate.push(u8(tag))
            return true
        }
        return replay_byte(*r) == tag
    }

    fun replay_type(r: *Replay, checked: int) -> int {
        if r.mode == ReplayMode.Probe {
            return builtins.int_id
        }
        if r.mode == ReplayMode.Record {
            if hg_scalar(checked) == Ssa_No_Type {
                return 0
            }
            r.certificate.push(checked == builtins.int_id ? u8('i') : u8('b'))
            return checked
        }
        tag := replay_byte(*r)
        if tag == int('i') {
            return builtins.int_id
        }
        return tag == int('b') ? builtins.bool_id : 0
    }

    fun replay_local(r: &Replay, name: int) -> int {
        i := r.locals.len
        for i > 0 {
            i -= 1
            if kc_bf_text_equal(r.locals[i].name, name) {
                return i
            }
        }
        return -1
    }

    fun replay_signature(procedure: int) -> bool {
        if procedure == 0 || kc_sp_proc(procedure, 4) != 0 || !hir_callable(procedure) ||
        hg_scalar(kc_tc_proc(procedure, 1)) == Ssa_No_Type {
            return false
        }
        name := tc_text(6, procedure)
        if name.len == 0 || name[0] == u8('#') {
            return false
        }
        for i in 0..kc_tc_proc(procedure, 6) {
            id := kc_call_proc(procedure, 2, i)
            if hg_scalar(kc_tc_parameter(procedure, i, 0)) == Ssa_No_Type ||
            ParameterMode(kc_tc_parameter(procedure, i, 1)) == ParameterMode.Mutate ||
            kc_ti_lookup(id) != 0 || tr_text(id) == "_" {
                return false
            }
        }
        return true
    }

    fun replay_target(r: &Replay, e: int) -> int {
        callee := cg_left(e)
        if callee == 0 || tc_expr_kind(callee) != ExprKind.Ident {
            return 0
        }
        name := kc_vn_expr_text(callee, 0)
        qualifier := kc_vn_expr_text(callee, 1)
        qualified := tr_text(qualifier).len != 0
        root := qualified ? qualifier : name
        if replay_local(r, root) >= 0 {
            return 0
        }
        target := 0
        if r.mode == ReplayMode.Record {
            if tc_call_kind(e) != CallKind.Proc {
                return 0
            }
            target = kc_tc_expr(e, 7)
        } else {
            symbol := tc_lookup_name(root, kc_ts_proc(r.procedure, 6, 0), false)
            if qualified {
                owner := kc_tc_symbol(symbol, 16)
                if symbol == 0 || cg_symbol_kind(symbol) != TcSymbolKind.Package || owner == 0 || kc_sp_package(owner, 4) == 0 {
                    return 0
                }
                symbol = kc_sp_scope_get(kc_sp_package(owner, 4), name)
            }
            if symbol == 0 || cg_symbol_kind(symbol) != TcSymbolKind.Procedure || kc_tc_symbol(symbol, 7) != 1 {
                return 0
            }
            target = kc_tc_item(2, symbol, 0)
            if r.mode == ReplayMode.Apply {
                kc_tc_expr_set(callee, 8, symbol)
            }
        }
        if !replay_signature(target) || (kc_tc_proc(target, 4) != kc_tc_proc(r.procedure, 4) && kc_tc_proc(target, 3) == 0) ||
        kc_tc_proc(target, 6) != cg_args(e) || kc_tc_expr(e, 35) != cg_args(e) {
            return 0
        }
        for i in 0..cg_args(e) {
            if tc_text(18, e, i).len != 0 || kc_ga_expr(cg_arg(e, i), 1, 0) != 0 {
                return 0
            }
        }
        if r.mode == ReplayMode.Probe {
            native := kc_gi_c_name(target)
            if native == 0 {
                return 0
            }
            kc_ir_hash_text(r.digest, kc_hg_identity(target))
            kc_ir_hash_text(r.digest, native)
        }
        return target
    }

    fun replay_expr(r: *Replay, e: int) -> bool {
        if e == 0 || !replay_tag(*r, int('A') + int(tc_expr_kind(e))) {
            return false
        }
        t := replay_type(*r, cg_type(e))
        if t == 0 {
            return false
        }
        apply := r.mode == ReplayMode.Apply
        if apply {
            kc_tc_expr_set(e, 2, t)
            kc_tc_expr_set(e, 15, -1)
        }
        op := LexKind(kc_tc_expr(e, 1))
        part switch tc_expr_kind(e) {
        case ExprKind.Integer:
            return t == builtins.int_id
        case ExprKind.Boolean:
            return r.mode == ReplayMode.Probe || t == builtins.bool_id
        case ExprKind.Ident:
            local := replay_local(r, kc_vn_expr_text(e, 0))
            if local < 0 || tc_text(1, e).len != 0 || r.mode != ReplayMode.Probe && r.locals[local].native != t ||
            r.mode == ReplayMode.Record && r.locals[local].symbol != cg_symbol(e) {
                return false
            }
            if apply {
                kc_tc_expr_set(e, 8, r.locals[local].symbol)
            }
            return true
        case ExprKind.Unary:
            return (op == LexKind.Plus || op == LexKind.Minus || op == LexKind.Bang || op == LexKind.Tilde) &&
            replay_expr(*r, cg_left(e))
        case ExprKind.Binary:
            r.runtime = r.runtime || op == LexKind.Slash || op == LexKind.Percent
            return replay_expr(*r, cg_left(e)) && replay_expr(*r, cg_right(e))
        case ExprKind.Conditional:
            return replay_expr(*r, kc_tc_expr(e, 5)) && replay_expr(*r, cg_left(e)) && replay_expr(*r, cg_right(e))
        case ExprKind.Call:
            target := replay_target(r, e)
            if target == 0 || (r.mode != ReplayMode.Probe && kc_tc_proc(target, 1) != t) {
                return false
            }
            for i in 0..cg_args(e) {
                if !replay_expr(*r, cg_arg(e, i)) {
                    return false
                }
            }
            if apply {
                kc_tc_expr_set(e, 7, target)
                tc_set_call_kind(e, CallKind.Proc)
                kc_ca_full_reset(e, cg_args(e))
                for i in 0..cg_args(e) {
                    kc_ca_full_set(e, i, cg_arg(e, i))
                }
                kc_tc_proc_set(target, 24, 1)
                kc_ca_callee_add(r.procedure, target)
                kc_ir_call_append(r.procedure, target)
            }
            return true
        }
        return false
    }

    fun replay_declare(r: *Replay, s: int) -> bool {
        if kc_ob_read(4, s, 0) != 1 || kb_s(s, 2) > 1 || r.locals.len >= 256 {
            return false
        }
        name := kc_ob_item(1, s, 0)
        pos := kc_sc_position(1, s)
        if tr_text(name) == "_" || (r.mode == ReplayMode.Probe && kc_local_name_conflict(name, pos) != 0) {
            return false
        }
        decl := kc_vf_statement_type(s)
        if decl != 0 {
            spelling := tr_text(kc_tr_node(decl, 1, 0))
            if kc_tr_node(decl, 3, 0) != 0 || tr_text(kc_tr_node(decl, 2, 0)).len != 0 ||
            (spelling != "int" && spelling != "bool") {
                return false
            }
        }
        if kb_s(s, 2) != 0 && !replay_expr(*r, kc_bnd_item(3, s, 0)) {
            return false
        }
        symbol := kb_s(s, 3) == 1 ? cg_declaration(s, 0) : 0
        t := replay_type(*r, cg_symbol_type(symbol))
        if t == 0 {
            return false
        }
        if r.mode == ReplayMode.Apply {
            symbol = kc_declare_local(name, pos, t)
            kc_da_append(0, s, symbol)
        }
        r.locals.push(ReplayLocal{name: name, native: t, symbol: symbol})
        return true
    }

    fun replay_if(r: *Replay, s: int) -> bool {
        if kb_s(s, 22) != 0 || !replay_expr(*r, kb_s(s, 1)) {
            return false
        }
        if r.mode == ReplayMode.Record {
            r.certificate.push(u8(int('0') + kb_s(s, 29) + 3 * kb_s(s, 24)))
        } else if r.mode != ReplayMode.Probe {
            flags := replay_byte(*r) - int('0')
            if flags < 0 || flags >= 6 {
                return false
            }
            if r.mode == ReplayMode.Apply {
                kc_sc_statement_set(s, 11, flags % 3)
                kc_sc_statement_set(s, 12, flags >= 3 ? 1 : 0)
            }
        }
        return replay_stmt(*r, kb_s(s, 12)) && (kb_s(s, 13) == 0 || replay_stmt(*r, kb_s(s, 13)))
    }

    fun replay_range(r: *Replay, s: int) -> bool {
        it := cg_iterator(s)
        if r.locals.len >= 256 || kc_sc_iteration_info(s, 0) != 0 || it == 0 || tc_expr_kind(it) != ExprKind.Range ||
        !replay_expr(*r, cg_left(it)) || !replay_expr(*r, cg_right(it)) {
            return false
        }
        name := kc_ob_read(4, s, 6)
        position := kc_sc_position(5, s)
        if r.mode == ReplayMode.Probe && kc_local_name_conflict(name, position) != 0 {
            return false
        }
        symbol := cg_iterator_value(s)
        if r.mode == ReplayMode.Record && (symbol == 0 || cg_symbol_type(symbol) != builtins.int_id || cg_type(it) != builtins.int_id) {
            return false
        }
        if r.mode == ReplayMode.Apply {
            kc_sc_statement_set(s, 31, kc_push_local_scope(true))
            kc_tc_expr_set(it, 2, builtins.int_id)
            symbol = ast_variable(name, position, builtins.int_id)
            kc_ob_write(3, symbol, 6, kc_local_c_name(name))
            kc_sc_symbol_set(symbol, 3, sc_context(4) + 1)
            kc_sc_symbol_set(symbol, 2, sc_context(10))
            if tr_text(name) != "_" {
                kc_sp_scope_put(ob_context(0), name, symbol)
            }
            kc_sc_statement_set(s, 48, symbol)
        }
        r.locals.push(ReplayLocal{name: name, native: builtins.int_id, symbol: symbol})
        return true
    }

    fun replay_loop(r: *Replay, s: int, counted: bool) -> bool {
        r.loops = true
        if counted {
            if !replay_range(*r, s) {
                return false
            }
        } else if kb_s(s, 1) != 0 && !replay_expr(*r, kb_s(s, 1)) {
            return false
        }
        if r.mode == ReplayMode.Apply {
            loop := kc_lc_loop_new()
            kc_lc_write(1, loop, 3, s)
            kc_lc_loop_append(loop)
            kc_enter_borrow_loop()
            kc_note_borrow_loop(s)
            if counted {
                kc_sc_symbol_loops(cg_iterator_value(s))
            }
        }
        valid := replay_stmt(*r, cg_inner(s))
        if r.mode == ReplayMode.Apply {
            kc_leave_borrow_loop()
            kc_lc_write(0, 0, 2, sc_context(4) - 1)
            if counted {
                kc_pop_local_scope()
            }
        }
        return valid
    }

    fun replay_stmt(r: *Replay, s: int) -> bool {
        if s == 0 || hir_restricted(s) || kc_sc_statement(s, 33) != 0 || kb_s(s, 5) != 0 ||
        kb_s(s, 19) != 0 || kb_s(s, 20) != 0 || kc_cg_temporary(s, 0, 0) != 0 ||
        !replay_tag(*r, int('a') + int(cg_statement_kind(s))) {
            return false
        }
        saved := r.locals.len
        kind := cg_statement_kind(s)
        part switch kind {
        case StmtKind.Block:
            if r.mode == ReplayMode.Apply {
                kc_sc_statement_set(s, 31, kc_push_local_scope(false))
            }
            valid := true
            for i in 0..cg_count(s) {
                if !replay_stmt(*r, cg_child(s, i)) {
                    valid = false
                    break
                }
            }
            if r.mode == ReplayMode.Apply {
                kc_pop_local_scope()
            }
            if !valid {
                return false
            }
        case StmtKind.Variable:
            return replay_declare(*r, s)
        case StmtKind.Assign:
            op := LexKind(kb_s(s, 16))
            r.runtime = r.runtime || op == LexKind.SlashAssign || op == LexKind.PercentAssign
            return kb_s(s, 4) == 1 && kb_s(s, 2) == 1 && tc_expr_kind(kc_bnd_item(4, s, 0)) == ExprKind.Ident &&
            replay_expr(*r, kc_bnd_item(4, s, 0)) && replay_expr(*r, kc_bnd_item(3, s, 0))
        case StmtKind.If:
            return replay_if(*r, s)
        case StmtKind.Range, StmtKind.While:
            if !replay_loop(*r, s, kind == StmtKind.Range) {
                return false
            }
        case StmtKind.Break, StmtKind.Continue:
            return true
        case StmtKind.Return:
            return kb_s(s, 10) == 1 && replay_expr(*r, kc_bnd_item(5, s, 0))
        default:
            return false
        }
        for r.locals.len > saved {
            _ = r.locals.pop()
        }
        return true
    }

    fun replay_body(r: *Replay) -> bool {
        r.locals.clear()
        r.at = 0
        r.runtime = false
        r.loops = false
        p := r.procedure
        count := kc_tc_proc(p, 6)
        if count >= 256 {
            return false
        }
        for i in 0..count {
            r.locals.push(ReplayLocal{name: kc_call_proc(p, 2, i), native: kc_tc_parameter(p, i, 0), symbol: kc_tc_item(4, p, i)})
        }
        return replay_stmt(*r, kc_tc_proc(p, 17))
    }

    fun kc_replay_probe(procedure, digest: int) -> int {
        if !replay_signature(procedure) {
            return -1
        }
        r := Replay{mode: ReplayMode.Probe, procedure: procedure, digest: digest}
        if !replay_body(*r) {
            return -1
        }
        return (r.runtime ? 1 : 0) | (r.loops ? 2 : 0)
    }

    fun kc_replay_record(out, procedure: int) -> bool {
        r := Replay{mode: ReplayMode.Record, procedure: procedure}
        if !replay_body(*r) {
            return false
        }
        cp_put(out, &r.certificate)
        return true
    }

    fun replay_restore(procedure, input: int) -> int {
        r := Replay{mode: ReplayMode.Match, procedure: procedure, certificate: tr_text(input)}
        if !replay_body(*r) || r.at != r.certificate.len {
            return -1
        }
        runtime := r.runtime
        r.mode = ReplayMode.Apply
        if !replay_body(*r) || r.at != r.certificate.len || runtime != r.runtime {
            return -2
        }
        return runtime ? 1 : 0
    }
