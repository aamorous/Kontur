    // The proof builder and scalar lowering use the same checked AST. IDs are
    // local to one procedure. They keep loop targets stable across repeated visits.
    enum HirSiteKind {
        Expression,
        Statement,
        Clause
    }

    struct HirSite {
        native: int
        kind: HirSiteKind
    }

    struct HirFormal {
        native, symbol: int
        type_id: SsaType
        mode: ParameterMode
    }

    hir_sites: list[HirSite]
    hir_ids: map[int, int]

    fun hir_site(native: int, kind: HirSiteKind) -> int {
        if native == 0 {
            return 0
        }
        if id := hir_ids.get(native) {
            assert(hir_sites[id].kind == kind)
            return id
        }
        id := hir_sites.len
        hir_sites.push(HirSite{native: native, kind: kind})
        hir_ids[native] = id
        return id
    }

    fun hir_native(id: int, kind: HirSiteKind) -> int {
        assert(id > 0 && id < hir_sites.len && hir_sites[id].kind == kind)
        return hir_sites[id].native
    }

    fun hir_at_expr(e: int) -> int = hir_site(e, HirSiteKind.Expression)

    fun hir_at_stmt(s: int) -> int = hir_site(s, HirSiteKind.Statement)

    fun hir_e(id: int) -> int = hir_native(id, HirSiteKind.Expression)

    fun hir_s(id: int) -> int = hir_native(id, HirSiteKind.Statement)

    fun hir_arm(id: int) -> int = hir_native(id, HirSiteKind.Clause)

    fun hir_position(id: int) -> int {
        assert(id > 0 && id < hir_sites.len)
        site := hir_sites[id]
        return kc_sc_position(int(site.kind), site.native)
    }

    fun hir_formal(procedure, index: int) -> HirFormal {
        t := kc_tc_parameter(procedure, index, 0)
        mode := ParameterMode(kc_tc_parameter(procedure, index, 1))
        return HirFormal{native: t, mode: mode, symbol: kc_tc_item(4, procedure, index), type_id: hir_parameter(t, mode)}
    }

    fun hir_callable(procedure: int) -> bool {
        pkg := kc_tc_proc(procedure, 4)
        return pkg != 0 && kc_sp_package(pkg, 0) == 0 && kc_sp_package(pkg, 1) == 0 && hir_signature(procedure)
    }

    fun hir_symbol_flags(symbol: int) -> int {
        return (cg_reference(symbol) ? 1 : 0) | (kc_tc_symbol(symbol, 3) != 0 ? 2 : 0) |
        (kc_tc_symbol(symbol, 30) != 0 ? 4 : 0) | (kc_tc_symbol(symbol, 4) != 0 ? 8 : 0) |
        (kc_tc_type(cg_symbol_type(symbol), 17) != 0 ? 16 : 0)
    }

    fun hir_extent(symbol: int) -> int {
        t := cg_symbol_type(symbol)
        return tc_kind(t) == TcTypeKind.Array ? kc_tc_type(t, 8) : 0
    }

    fun hir_call_kind(kind: CallKind) -> TypedCall {
        // Keep detached tasks on the scheduler path even when they return void.
        part switch kind {
        case CallKind.ResultOk:
            return TypedCall.Ok
        case CallKind.ResultFail:
            return TypedCall.Fail
        case CallKind.ListPush, CallKind.StringPush:
            return TypedCall.Push
        case CallKind.ListClear, CallKind.StringClear:
            return TypedCall.Clear
        case CallKind.ListReserve, CallKind.StringReserve:
            return TypedCall.Reserve
        case CallKind.Clone:
            return TypedCall.Clone
        case CallKind.Proc:
            return TypedCall.Procedure
        case CallKind.ProcValue:
            return TypedCall.Indirect
        case CallKind.ChanTryRecv:
            return TypedCall.Channel_Try_Receive
        case CallKind.ChanClose:
            return TypedCall.Channel_Close
        case CallKind.ChanRecv:
            return TypedCall.Channel_Receive
        case CallKind.ChanSend:
            return TypedCall.Channel_Send
        case CallKind.TaskRun:
            return TypedCall.Other
        case CallKind.FutureWait:
            return TypedCall.Task_Wait
        case CallKind.FutureReady:
            return TypedCall.Task_Ready
        case CallKind.TaskChannel:
            return TypedCall.Channel_New
        case CallKind.Take:
            return TypedCall.Take
        case CallKind.Convert:
            return TypedCall.Convert
        case CallKind.MapGet:
            return TypedCall.Map_Get
        case CallKind.MapHas:
            return TypedCall.Map_Has
        case CallKind.MapRemove:
            return TypedCall.Map_Remove
        case CallKind.MapClear:
            return TypedCall.Map_Clear
        case CallKind.MapReserve:
            return TypedCall.Map_Reserve
        }
        return TypedCall.Other
    }

    fun hir_expression_flags(e: int) -> int {
        return (kc_tc_expr(e, 55) != 0 ? 1 : 0) | (kc_tc_expr(e, 53) != 0 ? 2 : 0) |
        (kc_tc_expr(e, 48) != 0 ? 4 : 0) | (kc_vm_read(2, e, 0) != 0 ? 8 : 0) |
        (kc_sc_extra_expr(e, 3) != 0 ? 16 : 0) | (kc_sc_extra_expr(e, 1) != 0 ? 32 : 0) |
        (kc_tc_expr(e, 59) != 0 ? 64 : 0) | (kc_tc_expr(e, 40) != 0 ? 128 : 0) |
        (kc_lane_expr_checked(e) ? 256 : 0) | (kc_tc_expr(e, 27) != 0 ? 512 : 0)
    }

    @safe extern fun kc_hir_f32_bits(value: f32) -> int

    fun hir_literal(e, t: int, kind: ExprKind) -> int {
        if kind == ExprKind.Boolean {
            return kc_tc_expr(e, 31)
        }
        value := kc_tc_expr(e, 17)
        if kind == ExprKind.Float || kind == ExprKind.Integer {
            if t == builtins.f32_id || t == builtins.f16_id {
                x := kind == ExprKind.Integer ? f32(value as u64) : f32(kc_cv_expression_real(e))
                return kc_hir_f32_bits(x)
            }
            if t == builtins.f64_id {
                x := kind == ExprKind.Integer ? f64(value as u64) : kc_cv_expression_real(e)
                return kc_cv_float_bits(x) as int
            }
        }
        return value
    }

    fun typed_hir_expression(source: int) -> HirExpression {
        e := hir_e(source)
        kind := tc_expr_kind(e)
        t := cg_type(e)
        category := tc_kind(t)
        value := hir_value(t)
        wrapped := category == TcTypeKind.Result || category == TcTypeKind.Option
        name := tr_text(kc_vc_read(3, e, 0))
        return HirExpression{kind: kind, type: value, scalar: wrapped ? Ssa_No_Type : value,
            void: t == builtins.void_id, flags: hir_expression_flags(e), left: hir_at_expr(cg_left(e)),
            right: hir_at_expr(cg_right(e)), condition: hir_at_expr(kc_tc_expr(e, 5)), body: hir_at_stmt(kc_tc_expr(e, 16)),
            symbol: cg_symbol(e), token: kc_tc_expr(e, 1), call: hir_call_kind(tc_call_kind(e)),
            literal: hir_literal(e, t, kind), length: name == "len", discard: name == "_",
            callee: kc_tc_expr(e, 7), list_literal: category == TcTypeKind.List, integer_range: t == builtins.int_id}
    }

    fun hir_lane(source: int) -> int {
        e := hir_e(source)
        t := kc_tc_expr(e, 13)
        if t == 0 {
            return 0
        }
        if tc_kind(t) == TcTypeKind.List {
            return -1
        }
        lane := kc_vm_clone_expr(e)
        kc_tc_expr_set(lane, 2, t)
        kc_tc_expr_set(lane, 13, 0)
        return hir_at_expr(lane)
    }

    fun hir_math(source: int) -> int {
        procedure := kc_tc_expr(hir_e(source), 7)
        pkg := kc_tc_proc(procedure, 4)
        if pkg == 0 || kc_sp_package(pkg, 0) == 0 || kc_tc_proc(procedure, 6) == 0 || !task_text_equals(procedure, 0, "math") {
            return 0
        }
        return procedure
    }

    fun hir_restricted(s: int) -> bool = kb_s(s, 18) != 0 || kb_s(s, 17) != 0 || kb_s(s, 9) != 0 || kb_s(s, 26) != 0

    fun typed_hir_statement(source: int) -> HirStatement {
        s := hir_s(source)
        value := kb_s(s, 30)
        return HirStatement{kind: cg_statement_kind(s), restricted: kc_cg_temporary(s, 0, 0) != 0 || hir_restricted(s),
            expression: hir_at_expr(kb_s(s, 1)), iterator: hir_at_expr(kb_s(s, 7)), yes: hir_at_stmt(kb_s(s, 12)),
            no: hir_at_stmt(kb_s(s, 13)), body: hir_at_stmt(kb_s(s, 8)), target: hir_at_stmt(kc_sc_statement(s, 13)),
            binding: kb_s(s, 23), value: value, key: kb_s(s, 31), constant: kb_s(s, 29), token: kb_s(s, 16),
            bound: kb_s(s, 22) != 0, reference: kb_s(s, 20) != 0, borrowed: kb_s(s, 19) != 0, arena: kb_s(s, 5) != 0,
            result_switch: kc_sc_statement(s, 27) != 0, on_error: kc_sc_statement(s, 10) != 0,
            gives: kc_task_statement(s, 14) != 0, mutable_value: kc_tc_symbol(value, 6) != 0}
    }

    fun hir_temporary(source: int) -> int {
        s := hir_s(source)
        if kc_cg_temporary(s, 0, 0) != 1 || kb_s(s, 2) != 1 || hir_restricted(s) {
            return 0
        }
        e := kc_bnd_item(3, s, 0)
        if kc_cg_temporary(s, 0, 3) != 0 || kc_cg_temporary(s, 0, 2) != kc_tc_expr(e, 48) || kc_cg_temporary(s, 0, 1) != cg_type(e) {
            return 0
        }
        return hir_at_expr(e)
    }

    fun hir_field_index(source, index: int) -> int {
        e := hir_e(source)
        argument := cg_arg(e, index)
        for i in 0..cg_full_count(e) {
            if cg_full(e, i) == argument {
                return i
            }
        }
        return -1
    }

    fun hir_local_plan(source, symbol: int, record: bool) -> int {
        s := hir_s(source)
        stepped := kc_task_procedure(hir_owner, 9) != 0
        // Keep producer/consumer fusion when it eliminates the entire list.
        // Probe the same legality conditions without recording an emitter plan.
        if cg_can_fold(stepped) && cg_plan_fold(s, symbol, 0, 0, probe: true) != 0 {
            return 1
        }
        kb_plan_storage(s, symbol, !stepped && !kc_task_give_on(), kc_tc_proc(hir_owner, 4))
        storage := cg_storage(symbol)
        packed := storage != 0 && cg_storage_field(storage, CgStorage.PackedType) != 0 || storage != 0 && cg_storage_field(storage, CgStorage.Bits) != 0
        local := !stepped && kb_local_buffer(s, symbol, record)
        return (packed ? 1 : 0) | (local ? 2 : 0)
    }

    fun hir_fill_loop(symbol, source: int) -> bool {
        storage := cg_storage(symbol)
        return storage != 0 && cg_storage_field(storage, CgStorage.Fill) == hir_s(source)
    }

    fun hir_argument_safe(source, index: int, t: SsaType, aggregate: bool) -> bool {
        e := hir_e(source)
        procedure := kc_tc_expr(e, 7)
        assert(procedure != 0 && index >= 0 && index < kc_tc_proc(procedure, 6))
        argument := cg_full(e, index)
        return !(aggregate && !hir_address_type(t) && kc_expression_has_effect(argument)) &&
        !(kc_cp_indirect(procedure, index) && cg_snapshot(e, argument))
    }
