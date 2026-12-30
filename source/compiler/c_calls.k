fun cg_collections(e, recv, rt: int, kind: CallKind) -> string {
    name := cp_type(rt)
    switch kind {
    case CallKind.MapHas, CallKind.MapGet, CallKind.MapRemove, CallKind.PoolHas, CallKind.PoolGet, CallKind.PoolRemove:
        a := cg_arg(e, 0)
        key := tc_kind(rt) == TcTypeKind.Map ? cg_value(a, kc_typecheck_map_key_argument(rt)) : cg_expr(a)
        if kind == CallKind.MapHas {
            return "({name}_ref({cg_address_temp(recv)}, {key}) != NULL)"
        }
        if kind == CallKind.PoolHas {
            return "{name}_has({cg_address_temp(recv)}, {key})"
        }
        if kind == CallKind.MapGet || kind == CallKind.PoolGet {
            return cg_get_view(e, "{name}_get({cg_address_temp(recv)}, {key})")
        }
        return "{name}_remove({cg_address(recv)}, {key})"
    case CallKind.MapClear, CallKind.PoolClear, CallKind.ListClear:
        return "{name}_clear({cg_address(recv)})"
    case CallKind.PoolAdd, CallKind.ListPush:
        push := kind == CallKind.ListPush
        address := push ? cg_list_address(recv) : cg_address(recv)
        value := cg_value(cg_arg(e, 0), cg_elem(rt))
        operation := push ? "push" : "add"
        return "{name}_{operation}({address}, {value})"
    case CallKind.ListInsert, CallKind.ListSwap:
        address := cg_list_address(recv)
        index := cg_expr(cg_arg(e, 0))
        insert := kind == CallKind.ListInsert
        other := insert ? cg_value(cg_arg(e, 1), cg_elem(rt)) : cg_expr(cg_arg(e, 1))
        operation := insert ? "insert" : "swap"
        return "{name}_{operation}({address}, (k_int)({index}), {other}, {cg_where(e)})"
    case CallKind.MapReserve, CallKind.ListReserve:
        address := cg_list_address(recv)
        count := cg_expr(cg_arg(e, 0))
        return "{name}_reserve({address}, (k_int)({count}), {cg_where(e)})"
    case CallKind.ListPop:
        return "{name}_pop({cg_address(recv)})"
    case CallKind.ListRemove, CallKind.ListSwapRemove:
        operation := kind == CallKind.ListRemove ? "remove" : "swap_remove"
        address := cg_address(recv)
        index := cg_expr(cg_arg(e, 0))
        return "{name}_{operation}({address}, (k_int)({index}), {cg_where(e)})"
    case CallKind.SetHas:
        set_value := cg_expr(recv)
        bit := cg_expr(cg_arg(e, 0))
        return "((((u64)({set_value})) >> ({bit}) & 1) != 0)"
    case CallKind.ListGet:
        index := cg_expr(cg_arg(e, 0))
        return cg_get_view(e, "{name}_get({cg_address_temp(recv)}, (k_int)({index}))")
    case CallKind.ListCopy:
        a := cg_arg(e, 0)
        d := cg_fresh("cd")
        cg_pre("{name} *{d};")
        src := cg_fresh("cs")
        cg_pre("{cp_type(cg_type(a))} {src};")
        raw := tc_expr_kind(recv) == ExprKind.Index && tc_kind(cg_type(cg_left(recv))) == TcTypeKind.Pointer
        destination := raw ? cg_address_temp(recv) : cg_list_address(recv)
        source := cg_expr(a)
        return "({d} = {destination}, {src} = {source}, k_mem_copy({d}->data, {d}->len, {src}.data, {src}.len, sizeof *{d}->data))"
    default:
        kc_cli_fatal(tc_native_text("kontur: invalid collection operation"))
        return ""
    }
}

fun cg_call(e: int, owned: bool) -> string {
    kind := tc_call_kind(e)
    t := cg_type(e)
    recv := cg_left(cg_left(e))
    rt := cg_type(recv)
    switch kind {
    case CallKind.ResultOk, CallKind.ResultFail:
        return cg_result(e, t, kind == CallKind.ResultOk)
    case CallKind.Proc, CallKind.ProcValue:
        return cg_proc_call(e)
    case CallKind.UnionGet, CallKind.UnionTake:
        address := cg_address_temp(recv)
        index := kc_tc_expr(e, 26)
        if kind == CallKind.UnionTake {
            cg_flush()
            held := cg_fresh("union")
            cg_line("{cp_type(rt)} *{held} = {address};")
            replacement := cg_value(cg_arg(e, 1), rt)
            return "{cp_type(rt)}_take{index}({held}, {replacement})"
        }
        return cg_get_view(e, "{cp_type(rt)}_get{index}({address})")
    case CallKind.TypeIs:
        known := cg_bool(kc_tc_expr(e, 31) != 0)
        if cg.constant {
            return known
        }
        operand := cg_expr(cg_arg(e, 0))
        field := kc_tc_expr(e, 26)
        if field >= 0 {
            return "(({operand}).tag == {field + 1})"
        }
        return "((void)({operand}), {known})"
    case CallKind.EnumParse:
        a := cg_arg(e, 0)
        source := cg_type(a)
        prefix := tc_string(source) ? "s" : cg_signed(source) ? "i" : "u"
        value := tc_string(source) ? cg_view(a) : cg_expr(a)
        return "kE_{cp_type(kc_tc_expr(e, 24))}_parse_{prefix}({value})"
    case CallKind.Convert:
        return cg_convert(e, t)
    case CallKind.Print, CallKind.TempFormat, CallKind.ErrorNew:
        return cg_format(e, owned)
    case CallKind.Debug:
        return cg_debug(e)
    case CallKind.New:
        target := cg_type(cg_arg(e, 0))
        name := cp_type(target)
        if kc_cp_nonzero(target) {
            p := cg_fresh("allocated")
            cg_line("{name} *{p} = k_alloc(sizeof({name}));")
            cg_line("*{p} = {cg_default(target)};")
            return p
        }
        return "(({name} *)memset(k_alloc(sizeof({name})), 0, sizeof({name})))"
    case CallKind.Free:
        return "free((void *)({cg_expr(cg_arg(e, 0))}))"
    case CallKind.TempReset:
        return "k_temp_reset()"
    case CallKind.TempReserve:
        return "k_temp_reserve({cg_expr(cg_arg(e, 0))})"
    case CallKind.TempUsed:
        return "k_temp_used()"
    case CallKind.TempCstr:
        return "k_temp_cstr({cg_view(cg_arg(e, 0))})"
    case CallKind.SizeOf:
        type_id := kc_tc_expr(e, 24)
        operation := tc_text(0, cg_left(e))
        if operation == "size_of" {
            return "((k_int)sizeof({cp_type(type_id)}))"
        }
        if operation == "align_of" {
            return "((k_int)offsetof(struct {{ char c; {cp_type(type_id)} v; }}, v))"
        }
        i := kc_tc_expr(e, 26)
        field := i >= 0 ? cg_field_name(type_id, i) : "_"
        return "((k_int)offsetof({cp_type(type_id)}, {field}))"
    case CallKind.Addr:
        return "(({cp_type(t)}){cg_address(cg_arg(e, 0))})"
    case CallKind.ThreadRun, CallKind.TaskRun:
        return cg_spawn(e, kind == CallKind.TaskRun)
    case CallKind.TaskChannel:
        return "{cp_type(t)}_new({cg_expr(cg_arg(e, 0))}, {cg_where(e)})"
    case CallKind.TaskStopping:
        return "k_task_stopping()"
    case CallKind.TaskAfter:
        return "(({cp_type(t)}){{.p = k_after((f64)({cg_expr(cg_arg(e, 0))}), {cg_where(e)})}})"
    case CallKind.ChanSend:
        channel := cg_expr(recv)
        value := cg_value(cg_arg(e, 0), cg_elem(rt))
        return "{cp_type(rt)}_send({channel}, {value}, {cg_where(e)})"
    case CallKind.ChanRecv, CallKind.ChanTryRecv, CallKind.ChanClose:
        if kind == CallKind.ChanRecv && kc_tc_expr(e, 50) != 0 {
            return tr_text(kc_tc_expr(e, 50))
        }
        action := kind == CallKind.ChanRecv ? "recv" : kind == CallKind.ChanTryRecv ? "try_recv" : "close"
        return "{cp_type(rt)}_{action}({cg_expr(recv)}, {cg_where(e)})"
    case CallKind.ThreadWait, CallKind.FutureWait:
        return "{cp_type(rt)}_wait({cg_address(recv)}, {cg_where(e)})"
    case CallKind.FutureReady:
        return "{cp_type(rt)}_ready({cg_expr(recv)})"
    case CallKind.SharedNew, CallKind.BoxNew:
        return "{cp_type(t)}_new({cg_value(cg_arg(e, 0), cg_elem(t))})"
    case CallKind.MutexHeld:
        return "{cp_type(rt)}_held({cg_expr(recv)})"
    case CallKind.MutexNew, CallKind.AtomicNew:
        element := cg_elem(t)
        value: string
        if cg_args(e) > 0 {
            value = cg_value(cg_arg(e, 0), element)
        } else if !kc_cp_by_value(element) && tc_kind(element) != TcTypeKind.String && tc_kind(element) != TcTypeKind.List {
            value = "({cp_type(element)})0"
        } else {
            value = "({cp_type(element)}){{0}}"
        }
        return "{cp_type(t)}_new({value})"
    case CallKind.AtomicOp:
        arguments: list[string]
        arguments.push(cg_expr(recv))
        for i in 0..cg_args(e) {
            arguments.push(cg_value(cg_arg(e, i), cg_elem(rt)))
        }
        arguments.push(cg_where(e))
        return "{cp_type(rt)}_{tc_text(0, cg_left(e))}({cg_join(&arguments)})"
    case CallKind.ThreadCpus:
        return "k_cpus()"
    case CallKind.EmbedProgram:
        return cg_embedded_program(e)
    case CallKind.EmbedFile:
        return cg_embed_value(kc_tc_expr(e, 17))
    case CallKind.JsonEncode, CallKind.JsonPretty:
        a := cg_arg(e, 0)
        return "kjenc_{cp_name(CpName.TypePart, cg_type(a))}({cg_address_temp(a)}, {cg_bool(kind == CallKind.JsonPretty)})"
    case CallKind.JsonDecode:
        a := cg_left(cg_arg(e, 1))
        source := cg_view(cg_arg(e, 0))
        call := "kjdec_{cp_name(CpName.TypePart, cg_type(a))}({source}, {cg_address(a)})"
        if tc_kind(t) == TcTypeKind.Result {
            return "{cp_type(t)}_from_native({call})"
        }
        return call
    case CallKind.BinaryBlob:
        return cg_binary_blob(e)
    case CallKind.BinarySend:
        return cg_send(e)
    case CallKind.BinaryEncode:
        a := cg_arg(e, 0)
        prefix := kc_tc_expr(e, 17) != 0 ? "kbc" : "kb"
        return "{prefix}encode_{cp_name(CpName.TypePart, cg_type(a))}({cg_address_temp(a)})"
    case CallKind.BinaryDecode:
        return cg_decode(e)
    case CallKind.ArenaUsed:
        return "k_arena_used({cg_expr(recv)})"
    case CallKind.ArenaReserved, CallKind.ArenaPeak, CallKind.ArenaGrowths:
        metric := kind == CallKind.ArenaReserved ? 0 : kind == CallKind.ArenaPeak ? 1 : 2
        return "k_arena_metric({cg_expr(recv)}, {metric})"
    case CallKind.ArenaTrim:
        return "k_arena_trim({cg_expr(recv)})"
    case CallKind.ArenaReserveVirtual, CallKind.ArenaReserve:
        operation := kind == CallKind.ArenaReserveVirtual ? "k_arena_reserve_virtual" : "k_arena_reserve"
        address := cg_address(recv)
        return "{operation}({address}, {cg_expr(cg_arg(e, 0))}, {cg_where(e)})"
    case CallKind.ArenaReset:
        return cg_reset_arena(e, recv)
    case CallKind.Clone:
        reason := kc_vm_read(2, e, 0)
        if reason != 0 {
            cg_log(e, tr_text(reason))
        }
        return cg_clone_view(rt, cg_expr(recv))
    case CallKind.Take:
        return cg_take(e, recv)
    case CallKind.StringClear:
        return "k_String_clear({cg_address(recv)})"
    case CallKind.StringReserve:
        receiver := cg_target(recv, false)
        capacity := cg_expr(cg_arg(e, 0))
        cg_flush()
        n := cg_fresh("str_capacity")
        cg_line("k_int {n} = (k_int)({capacity});")
        return "k_String_reserve({cg_address(receiver)}, {n})"
    case CallKind.StringPush:
        return cg_string_push(e, recv)
    case CallKind.Len:
        a := cg_arg(e, 0)
        if tc_kind(cg_type(a)) == TcTypeKind.Array {
            length := kc_tc_type(cg_type(a), 8)
            if cg.constant {
                return "((k_int){length})"
            }
            return "((void)({cg_expr(a)}), ((k_int){length}))"
        }
        return "({cg_expr(a)}).len"
    case CallKind.Panic:
        pv := cg_fresh("pv")
        cg_pre("k_str {pv};")
        return "({pv} = {cg_view(cg_arg(e, 0))}, k_panic_str({cg_where(e)}, {pv}.ptr, {pv}.len))"
    case CallKind.Assert:
        if cg_readable() && !cg.constant {
            value := cg_single(cg_arg(e, 0), builtins.bool_id)
            cg_flush()
            cg_line("if (!({cg_condition(&value)})) {{")
            cg_indent(1)
            cg_line("k_panic({cg_where(e)}, \"assert не выполнился\");")
            cg_indent(-1)
            cg_line("}}")
            return "((void)0)"
        }
        return "(({cg_expr(cg_arg(e, 0))}) ? (void)0 : k_panic({cg_where(e)}, \"assert не выполнился\"))"
    default:
        return cg_collections(e, recv, rt, kind)
    }
}
