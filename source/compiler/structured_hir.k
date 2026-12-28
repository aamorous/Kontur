    // Freeze the checked syntax tree in source order. The native store maintains
    // the links used by existing code emitters. Node identities are table indices.
    // Every procedure owns one ordered HIR tree. Child roles and symbol indices
    // are stable across lowering, scheduling and replay. Native handles only
    // identify checked syntax and labels and never enter the portable encoding.
    struct HgNode {
        kind: RegionKind
        role: RegionRole
        parent, first, last, next: int
        code, token, op, role_name, name, position: int
        place, temporary, argument, condition, depth, flags, effects: int
        operation, scalar, intrinsic, field, size, literal: int
        text, type_name, type_id, target: int
        ordinary: bool
        bindings, drops, captures: list[int]
        expression, statement, clause: int
    }

    struct HgPlace {
        type_id, origin, scope, bits: int
        own, borrowed, scalar, argument, reserve, flat: bool
    }

    hg_nodes: list[HgNode]
    hg_places: list[HgPlace]
    hg_symbols: map[int, int]
    hg_root: int

    fun hg_role(name: &string) -> RegionRole = switch name {
    case "left":
        RegionRole.Left
    case "right":
        RegionRole.Right
    case "condition":
        RegionRole.Condition
    case "error-context":
        RegionRole.Context
    case "handler":
        RegionRole.Handler
    case "expression":
        RegionRole.Expression
    case "then":
        RegionRole.Then
    case "else":
        RegionRole.Else
    case "iterator":
        RegionRole.Iterator
    case "body":
        RegionRole.Body
    case "select":
        RegionRole.Select
    case "pattern":
        RegionRole.Pattern
    case "cleanup":
        RegionRole.Cleanup
    case "destination":
        RegionRole.Destination
    case "receiver":
        RegionRole.Receiver
    case "statement":
        RegionRole.Statement
    default:
        RegionRole.Other
    }

    fun hg_insert(node: HgNode, role: &string) -> int {
        id := hg_nodes.len
        parent := node.parent
        if parent != 0 {
            previous := hg_nodes[parent].last
            if previous != 0 {
                hg_nodes[previous].next = id
            }
            else {
                hg_nodes[parent].first = id
            }
            hg_nodes[parent].last = id
        }
        node.role = hg_role(role)
        node.role_name = hg_word(role)
        hg_nodes.push(node.take())
        return id
    }

    fun hg_variants(id: int) -> int {
        clause := hg_nodes[id].clause
        return clause == 0 ? 0 : kc_sc_case(clause, 8)
    }

    fun hg_place(symbol: int) -> int = hg_symbols.get(symbol) or 0

    fun rg_call(node: int) -> CallKind = CallKind(hg_nodes[node].intrinsic)

    fun rg_role(node: int, role: RegionRole) -> bool = hg_nodes[node].role == role

    fun kc_parent(node: int) -> int = hg_nodes[node].parent

    fun kc_first(node: int) -> int = hg_nodes[node].first

    fun kc_next(node: int) -> int = hg_nodes[node].next

    fun kc_has_role(node: int) -> bool = hg_nodes[node].role_name != 0 && hg_nodes[node].op != 0

    fun kc_place(node: int) -> int = hg_nodes[node].place

    fun kc_bindings(node: int) -> int = hg_nodes[node].bindings.len

    fun kc_binding(node, slot: int) -> int = hg_nodes[node].bindings[slot]

    fun kc_statement(node: int) -> bool = hg_nodes[node].role == RegionRole.Statement

    fun rg_c_name(node: int, index: int = -1) -> string {
        e := hg_nodes[node].expression
        if index == -1 {
            return tr_text(kc_bnd_type_c(cg_type(e)))
        }
        if index == -2 {
            return cg_field_name(cg_type(cg_left(e)), hg_nodes[node].field)
        }
        if index < 0 || index >= kc_tc_type(cg_type(e), 23) {
            return ""
        }
        return cg_field_name(cg_type(e), index)
    }

    struct HirWalk {
        procedure, output: int
        checked, schedule, plan_storage: bool
    }

    const RG_RETURN_ERROR = 1 << 12
    const RG_UNSAFE = 1 << 14
    const RG_SIMD = 1 << 15
    const RG_CONTEXT = 1 << 17

    // Roles and opcodes come from the finite vocabulary below. Share one
    // stable spelling per label, regardless of procedure or compilation unit.
    hg_words: map[string, int]

    fun hg_word(label: &string) -> int {
        if saved := hg_words.get(label) {
            return saved
        }
        id := tc_native_text(label)
        hg_words[label.clone()] = id
        return id
    }

    fun hg_intrinsic(op: CallKind) -> int = switch op {
    case CallKind.Convert:
        hg_word("convert")
    case CallKind.TypeIs:
        hg_word("type.is")
    case CallKind.Print:
        hg_word("print")
    case CallKind.Debug:
        hg_word("debug")
    case CallKind.Len:
        hg_word("length")
    case CallKind.ListPush:
        hg_word("list.push")
    case CallKind.ListInsert:
        hg_word("list.insert")
    case CallKind.ListSwap:
        hg_word("list.swap")
    case CallKind.ListPop:
        hg_word("list.pop")
    case CallKind.ListRemove:
        hg_word("list.remove")
    case CallKind.ListSwapRemove:
        hg_word("list.swap_remove")
    case CallKind.ListGet:
        hg_word("list.get")
    case CallKind.ListClear:
        hg_word("list.clear")
    case CallKind.ListCopy:
        hg_word("list.copy")
    case CallKind.ListReserve:
        hg_word("list.reserve")
    case CallKind.Clone:
        hg_word("clone")
    case CallKind.Take:
        hg_word("take")
    case CallKind.BoxNew:
        hg_word("box.new")
    case CallKind.ResultOk:
        hg_word("result.ok")
    case CallKind.ResultFail:
        hg_word("result.fail")
    case CallKind.ErrorNew:
        hg_word("error.new")
    case CallKind.ProcValue:
        hg_word("call.indirect")
    case CallKind.Panic:
        hg_word("panic")
    case CallKind.Assert:
        hg_word("assert")
    case CallKind.Addr:
        hg_word("address")
    case CallKind.ThreadRun:
        hg_word("thread.run")
    case CallKind.ThreadWait:
        hg_word("thread.wait")
    case CallKind.TaskRun:
        hg_word("task.run")
    case CallKind.TaskChannel:
        hg_word("channel.new")
    case CallKind.ChanSend:
        hg_word("channel.send")
    case CallKind.ChanRecv:
        hg_word("channel.receive")
    case CallKind.ChanTryRecv:
        hg_word("channel.try_receive")
    case CallKind.ChanClose:
        hg_word("channel.close")
    case CallKind.FutureWait:
        hg_word("task.wait")
    case CallKind.FutureReady:
        hg_word("task.ready")
    case CallKind.MapGet:
        hg_word("map.get")
    case CallKind.MapHas:
        hg_word("map.has")
    case CallKind.MapRemove:
        hg_word("map.remove")
    case CallKind.MapClear:
        hg_word("map.clear")
    case CallKind.MapReserve:
        hg_word("map.reserve")
    case CallKind.PoolAdd:
        hg_word("pool.add")
    case CallKind.PoolGet:
        hg_word("pool.get")
    case CallKind.PoolHas:
        hg_word("pool.has")
    case CallKind.PoolRemove:
        hg_word("pool.remove")
    case CallKind.PoolClear:
        hg_word("pool.clear")
    case CallKind.UnionGet:
        hg_word("union.get")
    case CallKind.UnionTake:
        hg_word("union.take")
    case CallKind.AtomicOp:
        hg_word("atomic")
    case CallKind.New:
        hg_word("foreign.allocate")
    case CallKind.Free:
        hg_word("foreign.free")
    default:
        hg_word("intrinsic")
    }

    fun hg_expression_label(kind: ExprKind) -> int = switch kind {
    case ExprKind.Ident:
        hg_word("name")
    case ExprKind.Integer:
        hg_word("int")
    case ExprKind.Float:
        hg_word("float")
    case ExprKind.String:
        hg_word("string")
    case ExprKind.Boolean:
        hg_word("bool")
    case ExprKind.Binary:
        hg_word("binary")
    case ExprKind.Unary:
        hg_word("unary")
    case ExprKind.Call:
        hg_word("call")
    case ExprKind.Field:
        hg_word("field")
    case ExprKind.OptionalField:
        hg_word("optional.field")
    case ExprKind.Cast:
        hg_word("cast")
    case ExprKind.Index:
        hg_word("index")
    case ExprKind.Literal:
        hg_word("aggregate")
    case ExprKind.Conditional:
        hg_word("choose")
    case ExprKind.Range:
        hg_word("range")
    case ExprKind.Variadic:
        hg_word("variadic")
    case ExprKind.Catch:
        hg_word("propagate")
    case ExprKind.Fallback:
        hg_word("or")
    case ExprKind.None:
        hg_word("none")
    case ExprKind.Nil:
        hg_word("nil")
    case ExprKind.Group:
        hg_word("task.group")
    case ExprKind.Unbox:
        hg_word("unbox")
    case ExprKind.Procedure:
        hg_word("closure")
    case ExprKind.Switch:
        hg_word("switch.value")
    }

    fun hg_statement_label(kind: StmtKind) -> int = switch kind {
    case StmtKind.Block:
        hg_word("scope")
    case StmtKind.Variable:
        hg_word("declare")
    case StmtKind.Assign:
        hg_word("store")
    case StmtKind.Expression:
        hg_word("evaluate")
    case StmtKind.Assembly:
        hg_word("foreign.asm")
    case StmtKind.If:
        hg_word("if")
    case StmtKind.Range:
        hg_word("for.range")
    case StmtKind.While:
        hg_word("for.condition")
    case StmtKind.Switch:
        hg_word("switch")
    case StmtKind.Select:
        hg_word("select")
    case StmtKind.Return:
        hg_word("return")
    case StmtKind.Break:
        hg_word("break")
    case StmtKind.Continue:
        hg_word("continue")
    case StmtKind.Defer:
        hg_word("defer")
    }

    fun hg_effects(kind: ExprKind, call: CallKind, token: LexKind, flags: int, scalar, checked: bool) -> int {
        effects := 0
        if flags & RG_MOVE != 0 {
            effects |= MEMORY_LIFETIME | MEMORY_WRITE
        }
        if flags & RG_COPY != 0 {
            effects |= MEMORY_LIFETIME | MEMORY_PANIC
        }
        switch kind {
        case ExprKind.Call:
            switch call {
            case CallKind.ChanSend, CallKind.ChanRecv, CallKind.ChanTryRecv, CallKind.ChanClose,
                CallKind.ThreadRun, CallKind.ThreadWait, CallKind.TaskRun, CallKind.TaskChannel,
                CallKind.FutureWait, CallKind.FutureReady, CallKind.AtomicOp:
                return effects | RG_SYNC
            case CallKind.Len:
                return effects | RG_READ
            case CallKind.Clone, CallKind.Take, CallKind.BoxNew, CallKind.New, CallKind.Free:
                return effects | RG_RELEASE
            default:
                return effects | RG_BARRIER
            }
        case ExprKind.Index, ExprKind.Unbox:
            return effects | RG_READ | MEMORY_PANIC
        case ExprKind.Ident, ExprKind.Field, ExprKind.OptionalField:
            return effects | RG_READ
        case ExprKind.Group:
            return effects | RG_SYNC
        case ExprKind.Catch, ExprKind.Fallback, ExprKind.Conditional, ExprKind.Switch,
            ExprKind.Boolean, ExprKind.Integer, ExprKind.Float, ExprKind.Nil, ExprKind.None,
            ExprKind.Procedure, ExprKind.Range, ExprKind.Cast:
            return effects
        case ExprKind.Binary, ExprKind.Unary:
            if !scalar {
                return effects | RG_BARRIER
            }
            if token == LexKind.Slash || token == LexKind.Percent || checked {
                effects |= MEMORY_PANIC
            }
            if kind == ExprKind.Unary && (token == LexKind.Star || token == LexKind.Amp) {
                effects |= RG_READ
            }
            return effects
        default:
            return effects | RG_BARRIER
        }
    }

    fun hg_scalar(t: int) -> SsaType = t == builtins.int_id ? Ssa_Int : t == builtins.bool_id ? Ssa_Bool : Ssa_No_Type

    fun hg_operation(e: int, kind: ExprKind, flags: int, checked: bool) -> SsaOp {
        unary := kind == ExprKind.Unary
        if !unary && kind != ExprKind.Binary || flags & (RG_MOVE | RG_COPY) != 0 ||
        kc_tc_expr(e, 13) != 0 || kc_tc_expr(e, 48) != 0 || kc_tc_expr(e, 30) != 0 {
            return SsaOp.Bad
        }
        left := cg_left(e)
        if left == 0 || hg_scalar(cg_type(left)) == Ssa_No_Type ||
        !unary && (cg_right(e) == 0 || cg_type(cg_right(e)) != cg_type(left)) {
            return SsaOp.Bad
        }
        // A sign on a literal is part of the value, including the most
        // negative representable integer.
        token := cg_op(e)
        if unary && token == LexKind.Minus && tc_expr_kind(left) == ExprKind.Integer && cg_type(e) == builtins.int_id {
            return SsaOp.Neg
        }
        return typed_hir_operator(token, unary, checked)
    }

    fun hg_expression_flags(e: int, kind: ExprKind, place: int) -> int {
        flags := 0
        callee := kc_tc_expr(e, 7)
        if callee != 0 && kc_tc_proc(callee, 5) != 0 {
            flags |= RG_FOREIGN
        }
        if kc_tc_expr(e, 55) != 0 || kc_tc_expr(e, 64) != 0 {
            flags |= RG_MOVE
        }
        if kc_tc_expr(e, 53) != 0 || kc_vm_read(2, e, 0) != 0 {
            flags |= RG_COPY
        }
        if kc_tc_expr(e, 32) != 0 || kc_tc_expr(e, 33) != 0 || kc_sc_extra_expr(e, 5) != 0 ||
        kc_mh_expression(e, 3, 0, false) != 0 || kc_tc_expr(e, 38) != 0 || kind == ExprKind.Unary && cg_op(e) == LexKind.Amp {
            flags |= RG_BORROW
        }
        if kc_tc_type(cg_type(e), 5) != 0 || kc_tc_expr(e, 13) != 0 || kc_da_read(1, e, 1) != 0 {
            flags |= RG_SIMD
        }
        if kind == ExprKind.Index && kc_tc_expr(e, 59) != 0 {
            flags |= RG_PROVEN
        }
        if kc_tc_expr(e, 40) != 0 {
            flags |= RG_INCLUSIVE
        }
        if kc_sc_extra_expr(e, 0) != 0 {
            flags |= RG_RETURN_ERROR
        }
        if kc_sc_extra_expr(e, 1) != 0 {
            flags |= RG_PROPAGATE
        }
        if kc_tc_expr(e, 39) != 0 {
            flags |= RG_DROP_ERROR
        }
        if kind == ExprKind.Call && tc_call_kind(e) == CallKind.ProcValue {
            flags |= RG_INDIRECT
        }
        if kind == ExprKind.Ident && place == 0 && cg_symbol(e) != 0 && cg_symbol_kind(cg_symbol(e)) != TcSymbolKind.Procedure {
            flags |= RG_CONTEXT
        }
        return flags
    }

    fun hg_expression(h: &HirWalk, e, parent: int, role: &string, arg: int = 0, offer: bool = false) {
        if e == 0 {
            return
        }
        kind := tc_expr_kind(e)
        call := tc_call_kind(e)
        t := cg_type(e)
        left := cg_left(e)
        right := cg_right(e)
        callee := kc_tc_expr(e, 7)
        place := hg_place(cg_symbol(e))
        flags := hg_expression_flags(e, kind, place)
        scalar := hg_scalar(t)
        operation := scalar != Ssa_No_Type ? hg_operation(e, kind, flags, h.checked) : SsaOp.Bad
        effects := 0
        label := 0
        if operation != SsaOp.Bad {
            effects = mir_op_effects(operation)
            label = hg_word(mir_op_label(operation))
        } else {
            effects = hg_effects(kind, call, cg_op(e), flags, scalar != Ssa_No_Type, h.checked)
            label = kind == ExprKind.Call && call != CallKind.Proc ? hg_intrinsic(call) : hg_expression_label(kind)
        }
        if role == "select" && left != 0 && tc_text(0, left).len != 0 {
            send := tc_text(0, left) == "send"
            flags |= send ? RG_SEND : RG_RECEIVE
            label = send ? hg_word("channel.send.offer") : hg_word("channel.receive.offer")
            effects = 0
        }
        // Merely considering an offer does not move the value. Exactly one
        // selected send commits the transfer.
        if offer && flags & RG_MOVE != 0 {
            flags = (flags & ~RG_MOVE) | RG_TRANSFER
            effects &= ~(MEMORY_LIFETIME | MEMORY_WRITE)
        }
        literal := kind == ExprKind.Integer ? kc_tc_expr(e, 17) : kind == ExprKind.Boolean ? kc_tc_expr(e, 31) : 0
        text := kind == ExprKind.String || kind == ExprKind.Float ? kc_tc_expr(e, 49) : 0
        size := tc_kind(t) == TcTypeKind.Array && kc_tc_type(t, 5) == 0 ? kc_tc_type(t, 8) : 0
        is_list := tc_kind(t) == TcTypeKind.List
        ordinary := is_list && kc_tc_type(t, 17) == 0 && kc_tc_type(t, 18) == 0 && kc_gu_type(t, 2, 0) == 0
        id := hg_insert(HgNode{kind: RegionKind.Expression, parent: parent, expression: e,
            code: int(kind), token: int(cg_op(e)), intrinsic: int(call), field: kc_tc_expr(e, 26),
            op: label, name: kc_vn_expr_text(e, 0), position: cg_position(e),
            flags: flags, effects: effects, place: place, temporary: kc_tc_expr(e, 48), argument: arg,
            operation: int(operation), scalar: int(scalar), literal: literal, text: text, size: size, ordinary: ordinary,
            type_name: t == 0 ? 0 : kc_rf_text(t, 0, false), type_id: t == 0 ? 0 : kc_hg_type_id(t),
            target: callee == 0 ? 0 : kc_hg_identity(callee)}, role)
        if h.output != 0 {
            hg_dump_expression(h, id, e, parent, role, label, arg, flags, place, literal, text)
        }
        hg_expression(h, kc_tc_expr(e, 5), id, "condition")

        // A spawn wraps an already checked call. Visit its operands once in
        // caller order, preserving the original parameter numbers.
        is_call := kind == ExprKind.Call
        spawn := is_call && (call == CallKind.TaskRun || call == CallKind.ThreadRun) && right != 0
        direct := is_call && call == CallKind.Proc && callee != 0
        args := spawn ? right : e
        if !is_call || call == CallKind.ProcValue {
            hg_expression(h, left, id, "left")
        } else if !direct && !spawn && left != 0 && tc_expr_kind(left) == ExprKind.Field && cg_type(cg_left(left)) != 0 {
            hg_expression(h, cg_left(left), id, "receiver")
        }
        if !spawn {
            hg_expression(h, right, id, "right")
        }
        sending := flags & RG_SEND != 0
        if is_call && callee != 0 && cg_full_count(args) == kc_tc_proc(callee, 6) &&
        (direct || spawn || call == CallKind.ProcValue) {
            for index in tc_call_argument_order(args, callee) {
                hg_expression(h, cg_full(args, index), id, "argument", index + 1, sending)
            }
        } else {
            full := cg_full_count(args) != 0
            count := full ? cg_full_count(args) : cg_args(args)
            for i in 0..count {
                hg_expression(h, full ? cg_full(args, i) : cg_arg(args, i), id, "argument", i + 1, sending)
            }
        }
        hg_expression(h, kc_sc_extra_expr(e, 3), id, "error-context")
        hg_statement(h, kc_tc_expr(e, 16), id, "handler")
    }

    fun hg_statement_flags(s: int, schedule: bool) -> int {
        flags := 0
        if kc_sc_statement(s, 10) != 0 {
            flags |= RG_ERROR_ONLY
        }
        if kb_s(s, 9) != 0 {
            flags |= RG_PARALLEL
        }
        if kb_s(s, 18) != 0 {
            flags |= RG_LOCK
        }
        if kb_s(s, 17) != 0 {
            flags |= RG_UNSAFE
        }
        if schedule && kc_task_statement(s, 14) != 0 {
            flags |= RG_SCHEDULE
        }
        if kb_s(s, 19) != 0 || kb_s(s, 20) != 0 || kc_sc_statement(s, 28) != 0 {
            flags |= RG_BORROW
        }
        if kb_s(s, 23) != 0 {
            flags |= RG_BINDING
        }
        if kc_sc_iteration_info(s, 2) != 0 {
            flags |= RG_ITERATOR
        }
        if kc_sc_statement(s, 35) != 0 || kc_sc_statement(s, 24) != 0 {
            flags |= RG_NIL_PANICS
        }
        return flags
    }

    fun hg_bind(id, symbol: int) {
        place := hg_place(symbol)
        if place != 0 {
            hg_nodes[id].bindings.push(place)
            if kc_tc_symbol(symbol, 4) != 0 {
                hg_nodes[id].drops.push(place)
            }
        }
    }

    fun hg_storage(h: &HirWalk, s, symbol: int) {
        kb_plan_storage(s, symbol, h.plan_storage, kc_tc_proc(h.procedure, 4))
        place := hg_place(symbol)
        storage := cg_storage(symbol)
        if place == 0 || storage == 0 {
            return
        }
        reserve := cg_storage_field(storage, CgStorage.Fill) != 0
        flat := cg_storage_field(storage, CgStorage.RowType) != 0
        bits := 0
        if !flat && cg_storage_field(storage, CgStorage.PackedType) != 0 {
            bits = cg_storage_field(storage, CgStorage.Bits) != 0 ? 1 : cg_storage_text(storage, CgStorage.PackedType) == "u8" ? 8 : 16
        }
        hg_places[place].bits = bits
        hg_places[place].reserve = reserve
        hg_places[place].flat = flat
    }

    fun hg_case(h: &HirWalk, arm, parent: int) {
        result := kc_sc_case(arm, 0)
        selection := kc_sc_case(arm, 9)
        count := kc_sc_case(arm, 5)
        matched := count != 0 || selection != 0 || kc_sc_case(arm, 8) != 0
        label := result == 1 ? "ok" : result == 2 ? "fail" : kc_sc_case(arm, 7) != 0 ? "nil" : matched ? "match" : "default"
        id := hg_insert(HgNode{kind: RegionKind.Case, parent: parent, clause: arm, position: kc_sc_position(2, arm), op: hg_word(&label)}, "case")
        hg_bind(id, kc_sc_case(arm, 2))
        if h.output != 0 {
            hg_dump_case(h, id, arm, parent, &label)
        }
        hg_expression(h, selection, id, "select")
        for i in 0..count {
            hg_expression(h, kc_sc_item(3, arm, i), id, "pattern")
        }
        for i in 0..kc_sc_count(2, arm) {
            hg_statement(h, kc_sc_item(4, arm, i), id, "statement")
        }
    }

    fun hg_statement(h: &HirWalk, s, parent: int, role: &string) {
        if s == 0 {
            return
        }
        kind := cg_statement_kind(s)
        flags := hg_statement_flags(s, h.schedule)
        label := 0
        if flags & RG_ERROR_ONLY != 0 {
            label = hg_word("errdefer")
        } else if flags & RG_PARALLEL != 0 {
            label = hg_word("parallel.for")
        } else if flags & RG_LOCK != 0 {
            label = kb_s(s, 19) != 0 ? hg_word("lock.view") : hg_word("lock")
        } else {
            label = hg_statement_label(kind)
        }
        effects := 0
        if kind == StmtKind.Assign || kind == StmtKind.Variable {
            effects = MEMORY_WRITE
            if kind == StmtKind.Assign && LexKind(kb_s(s, 16)) != LexKind.Assign {
                effects |= RG_READ | MEMORY_PANIC
            }
        }
        if kind == StmtKind.Assembly {
            flags |= RG_FOREIGN
            effects = RG_BARRIER
        }
        if kind == StmtKind.Select || flags & (RG_PARALLEL | RG_LOCK) != 0 {
            effects |= RG_MEMORY | MEMORY_PANIC | MEMORY_SCHEDULE
        }
        id := hg_insert(HgNode{kind: RegionKind.Statement, parent: parent, statement: s, code: int(kind),
            position: kc_sc_statement_position(s), token: kc_sc_statement(s, 30), condition: kc_sc_statement(s, 11),
            depth: kc_sc_statement(s, 14), name: kc_sc_statement(s, 33) != 0 ? kc_sc_text(1, s) : 0,
            op: label, flags: flags, effects: effects}, role)
        if parent == 0 && role == "body" {
            hg_root = id
        }
        for i in 0..kb_s(s, 3) {
            symbol := cg_declaration(s, i)
            if kind == StmtKind.Variable && symbol != 0 {
                hg_storage(h, s, symbol)
            }
            hg_bind(id, symbol)
        }
        hg_bind(id, kb_s(s, 23))
        hg_bind(id, cg_iterator_key(s))
        hg_bind(id, cg_iterator_value(s))
        for i in 0..kc_cg_temporary(s, 0, 0) {
            hg_nodes[id].drops.push(-kc_cg_temporary(s, i, 2))
        }
        for i in 0..kc_sc_count(3, s) {
            place := hg_place(kc_sc_item(6, s, i))
            if place != 0 {
                hg_nodes[id].captures.push(place)
            }
        }
        if h.output != 0 {
            hg_dump_statement(h, id, s, parent, role, label, flags)
        }
        hg_expression(h, kb_s(s, 1), id, "expression")
        hg_expression(h, kb_s(s, 7), id, "iterator")
        hg_expression(h, kb_s(s, 5), id, "arena")
        for i in 0..kb_s(s, 4) {
            hg_expression(h, kc_task_item(2, s, i), id, "destination")
        }
        for i in 0..kb_s(s, 2) {
            hg_expression(h, kc_task_item(1, s, i), id, "value")
        }
        for i in 0..kb_s(s, 10) {
            hg_expression(h, kc_task_item(4, s, i), id, "result")
        }
        for i in 0..cg_count(s) {
            hg_statement(h, cg_child(s, i), id, "statement")
        }
        hg_statement(h, kb_s(s, 12), id, "then")
        hg_statement(h, kb_s(s, 13), id, "else")
        hg_statement(h, kb_s(s, 8), id, kind == StmtKind.Defer ? "cleanup" : "body")
        for i in 0..kb_s(s, 6) {
            hg_case(h, cg_case(s, i), id)
        }
    }

    fun kc_structured_hir(procedure, output: int) {
        hg_root = 0
        hg_nodes.clear()
        hg_places.clear()
        hg_symbols.clear()
        hg_nodes.push(HgNode{})
        hg_places.push(HgPlace{})
        schedule := kc_task_give_on()
        h := HirWalk{procedure: procedure, output: output, checked: kc_gg_checked_math(),
            schedule: schedule, plan_storage: !schedule && kc_task_procedure(procedure, 9) == 0}
        count := kc_task_procedure(procedure, 7)
        // Assign all indices before resolving aliases, including forward links.
        for i in 0..count {
            hg_symbols[kc_task_item(14, procedure, i)] = i + 1
        }
        for i in 0..count {
            symbol := kc_task_item(14, procedure, i)
            t := cg_symbol_type(symbol)
            argument := cg_symbol_kind(symbol) == TcSymbolKind.Parameter
            origin := hg_place(ast_alias_root(symbol))
            borrowed := kc_tc_symbol(symbol, 3) != 0 || cg_reference(symbol) || kc_tc_symbol(symbol, 30) != 0 ||
            kc_tc_symbol(symbol, 31) != 0 || kc_tc_symbol(symbol, 32) != 0 ||
            argument && ParameterMode(kc_da_read(2, symbol, 2)) == ParameterMode.Read && kc_tc_type(t, 12) != 0
            hg_places.push(HgPlace{origin: origin, argument: argument, borrowed: borrowed,
                type_id: t == 0 ? 0 : kc_hg_type_id(t), own: kc_tc_symbol(symbol, 4) != 0,
                scope: kc_vs_read(1, symbol, 2), scalar: hg_scalar(t) != Ssa_No_Type})
        }
        for i in 0..kc_tc_proc(procedure, 6) {
            if output != 0 {
                hg_dump_parameter(output, procedure, i)
            }
            hg_expression(&h, kc_ts_proc(procedure, 8, i), 0, "default-argument", i + 1)
        }
        if output != 0 {
            hg_dump_places(&h, count)
        }
        hg_statement(&h, kc_tc_proc(procedure, 17), 0, "body")
    }

