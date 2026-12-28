    // C emission consumes verified MIR. Runtime names and calling conventions
    // are supplied by the native target adapter.
    enum CName {
        Type,
        Element,
        Clone,
        Move,
        Drop,
        Push,
        Reserve,
        Clear,
        Target,
        Where,
        Path,
        Spelling
    }

    @safe extern fun kc_real_digits(literal: int, single, hex: bool) -> int

    @safe extern fun kc_c_source_path(file: int) -> int

    fun scalar_real(t: SsaType, literal: int, native: bool) -> string {
        single := t == Ssa_F32
        digits := kc_real_digits(literal, single, native)
        if digits != 0 {
            if native && single {
                return "{tr_text(digits)}f"
            }
            return tr_text(digits)
        }
        if single {
            bits := literal & 4294967295
            return "((union {{ uint32_t bits; float value; }}){{.bits={bits}U}}).value"
        }
        bits := literal as u64
        return "((union {{ uint64_t bits; double value; }}){{.bits={bits}ULL}}).value"
    }

    fun scalar_value_position(id: int) -> int = scalar_origin(ssa_pending.values[id].origin)

    fun c_scalar_type(t: SsaType) -> int = t == Ssa_Int ? builtins.int_id : t == Ssa_Bool ? builtins.bool_id : builtins.void_id

    fun c_list_type(t: SsaType) -> int {
        item := verify_element(t)
        elem := 0
        if ssa_record_storage(item) {
            elem = ssa_aggregate(item).native
        } else if ssa_packet(item) {
            lane := ti_lookup(ir_spelling(ssa_lane(item)))
            elem = ti_type(TcTypeKind.Array, lane, ssa_lanes(item), TiShape.Simd)
        } else {
            elem = ti_lookup(ir_spelling(item))
        }
        assert(elem != 0)
        return ti_type(TcTypeKind.List, elem)
    }

    fun c_ssa_type(t: SsaType) -> string {
        switch t {
        case Ssa_Rune:
            return "k_rune"
        case Ssa_Text:
            return "k_String"
        case Ssa_F16:
            return "k_f16"
        case Ssa_F32:
            return "float"
        case Ssa_F64:
            return "double"
        case Ssa_Give_State:
            return "unsigned"
        case Ssa_Int:
            return "int64_t"
        case Ssa_Bool:
            return "bool"
        }
        if ssa_fixed(t) {
            return ir_spelling(t)
        }
        if ssa_packet(t) {
            return "k_simd_{ir_spelling(ssa_lane(t))}x{ssa_lanes(t)}"
        }
        if verify_list(t) {
            return cp_type(c_list_type(t))
        }
        if verify_option(t) {
            return cp_type(ti_type(TcTypeKind.Option, c_scalar_type(verify_payload(t))))
        }
        if ssa_result(t) {
            return cp_type(ti_type(TcTypeKind.Result, c_scalar_type(verify_payload(t)), c_scalar_type(verify_error(t))))
        }
        return "void"
    }

    fun c_name(kind: CName, index: int = 0) -> string {
        t := SsaType(index)
        switch kind {
        case CName.Type:
            return c_ssa_type(t)
        case CName.Spelling:
            return ir_spelling(t)
        case CName.Element:
            return cp_type(cg_elem(c_list_type(t)))
        case CName.Clone:
            return "{cp_type(c_list_type(t))}_clone"
        case CName.Move:
            return "{cp_type(c_list_type(t))}_take"
        case CName.Drop:
            return cp_drop(c_list_type(t))
        case CName.Push:
            return "{cp_type(c_list_type(t))}_push"
        case CName.Reserve:
            return "{cp_type(c_list_type(t))}_reserve"
        case CName.Clear:
            return "{cp_type(c_list_type(t))}_clear"
        case CName.Target:
            return tr_text(kc_gi_c_name(scalar_meta.targets[index].procedure))
        case CName.Where:
            return ci_location(scalar_value_position(index))
        case CName.Path:
            return cp_escape(tr_text(kc_c_source_path(kc_ts_proc(hir_owner, 6, 0))))
        }
    }

    fun c_pointer(v: MirValue) -> bool = v.op == SsaOp.Param && ir_by_pointer(hir_owner, v.literal)

    fun c_phi(code: &MirGraph, value: MirValue, from: int) -> int {
        for input in &code.phis[value.inputs] {
            if input.predecessor == from {
                return input.value
            }
        }
        return 0
    }

    fun c_edge(out: *string, code: &MirGraph, from, to: int) {
        joined := mir_fused_lanes(code, from, to, true)
        copies := false
        for id in &code.blocks[to].code {
            value := code.values[id]
            if !value.live || value.op != SsaOp.Phi {
                continue
            }
            arg := c_phi(code, value, from)
            if arg == id {
                continue
            }
            if !copies {
                out.push("{{ ")
            }
            copies = true
            type_name := c_name(CName.Type, int(value.type))
            if joined.ready && (id == joined.fold || id == joined.index) {
                out.push("{type_name} p{id} = (int64_t)((uint64_t)v{arg} + (uint64_t)v{id}); ")
            } else {
                out.push("{type_name} p{id} = v{arg}; ")
            }
        }
        if copies {
            for id in &code.blocks[to].code {
                value := code.values[id]
                if value.live && value.op == SsaOp.Phi && c_phi(code, value, from) != id {
                    out.push("v{id} = p{id}; ")
                }
            }
            out.push("}} ")
        }
        c_vector_edge(*out, code, from, to, joined.ready)
        out.push("goto b{to};")
    }

    fun c_infix(op: SsaOp) -> &string {
        part switch op {
        case SsaOp.Add:
            return "+"
        case SsaOp.Sub:
            return "-"
        case SsaOp.Mul:
            return "*"
        case SsaOp.Bit_And:
            return "&"
        case SsaOp.Bit_Or:
            return "|"
        case SsaOp.Bit_Xor:
            return "^"
        case SsaOp.Eq:
            return "=="
        case SsaOp.Ne:
            return "!="
        case SsaOp.Lt:
            return "<"
        case SsaOp.Le:
            return "<="
        case SsaOp.Gt:
            return ">"
        case SsaOp.Ge:
            return ">="
        }
        panic("invalid C infix operation")
    }

    fun c_list(type_id: SsaType) -> bool = type_id == Ssa_Int_List || type_id == Ssa_Bool_List

    fun c_array(type_id: SsaType) -> bool = verify_element(type_id) != Ssa_No_Type && !verify_list(type_id)

    // Exact numeric conversions. The runtime functions saturate non-finite and
    // out-of-range floats before the C cast, and diagnose checked narrowing.
    fun c_convert(out: *string, code: &MirGraph, id: int) {
        v := code.values[id]
        a, t := v.a, v.type
        from := code.values[a].type
        name := c_name(CName.Type, int(t))
        bits := ssa_bits(t)
        if ssa_float(from) && ssa_integer(t) {
            if ssa_unsigned(t) {
                out.push("(({name})k_f2u(v{a}, UINT{bits}_MAX))")
            } else {
                out.push("(({name})k_f2i(v{a}, INT{bits}_MIN, INT{bits}_MAX))")
            }
        } else if v.op == SsaOp.Convert_Checked {
            where := c_name(CName.Where, id)
            spelling := c_name(CName.Spelling, int(t))
            hi := ssa_unsigned(t) ? "UINT{bits}_MAX" : "INT{bits}_MAX"
            if ssa_unsigned(from) {
                out.push("(({name})k_fit_u((uint64_t)v{a}, {hi}, \"{spelling}\", {where}))")
            } else {
                lo := ssa_unsigned(t) ? "0" : "INT{bits}_MIN"
                if t == Ssa_U64 {
                    hi = "INT64_MAX"
                }
                out.push("(({name})k_fit_s((int64_t)v{a}, {lo}, {hi}, \"{spelling}\", {where}))")
            }
        } else {
            out.push("(({name})v{a})")
        }
    }

    // Range lowering may route an unchanged value through a header phi and
    // a latch phi. Every path back to the header must carry the same value.
    fun mir_divisor_kept(g: &MirGraph, id, guard, pre: int) -> bool {
        v := g.values[id]
        if v.op == SsaOp.Integer || c_pointer(v) {
            return false
        }
        if mir_dominates(g, v.block, pre) {
            return true
        }
        if v.op != SsaOp.Phi || v.block != guard || g.phis[v.inputs].len != 2 {
            return false
        }
        for edge in &g.phis[v.inputs] {
            if edge.predecessor == pre || edge.value == id {
                continue
            }
            latch := g.values[edge.value]
            if latch.op != SsaOp.Phi || latch.block != edge.predecessor {
                return false
            }
            for path in &g.phis[latch.inputs] {
                if path.value != id {
                    return false
                }
            }
        }
        return true
    }

    // Use the existing reciprocal helper only for a lossless unsigned
    // numerator. Leave both operands and a possible zero-divisor panic at
    // their original program point, including loops with zero iterations.
    fun mir_loop_div32(g: &MirGraph, v: MirValue) -> bool {
        if !ssa_unsigned(v.type) || g.induction.len == 0 || kc_bnd_debug() || cp_prove(hir_owner) {
            return false
        }
        x := g.values[v.a]
        if x.type == Ssa_U64 && (x.op == SsaOp.Convert || x.op == SsaOp.Convert_Checked) {
            x = g.values[x.a]
        }
        if !ssa_unsigned(x.type) || ssa_bits(x.type) > 32 {
            return false
        }
        for loop in &g.induction {
            if loop.guard == 0 || loop.body == 0 || !mir_dominates(g, loop.body, v.block) {
                continue
            }
            pre := g.blocks[loop.guard].preheader
            if pre != 0 && mir_divisor_kept(g, v.b, loop.guard, pre) {
                return true
            }
        }
        return false
    }

    // Arithmetic is widened before C integer promotions can turn a u16
    // multiplication into signed int overflow. Narrow at each MIR definition.
    fun c_number(out: *string, code: &MirGraph, value: MirValue, id: int) -> bool {
        op, t, a, b := value.op, value.type, value.a, value.b
        if ssa_float(t) {
            part switch op {
            case SsaOp.Float_Bits:
                out.push(scalar_real(t, value.literal, true))
                return true
            case SsaOp.Float_Sqrt:
                root := t == Ssa_F32 ? "sqrtf" : "sqrt"
                out.push("{root}(v{a})")
                return true
            case SsaOp.Neg:
                out.push("-v{a}")
                return true
            case SsaOp.Add, SsaOp.Sub, SsaOp.Mul, SsaOp.Float_Div:
                infix := op == SsaOp.Float_Div ? "/" : c_infix(op)
                out.push("v{a} {infix} v{b}")
                return true
            }
            return false
        }
        if !ssa_fixed(t) {
            return false
        }
        name := c_name(CName.Type, int(t))
        bits := ssa_bits(t)
        part switch op {
        case SsaOp.Integer:
            out.push("(({name}){value.literal as u64}ULL)")
            return true
        case SsaOp.Neg:
            out.push("(({name})(0ULL - (uint64_t)v{a}))")
            return true
        case SsaOp.Checked_Neg:
            out.push("k_neg_i{bits}(v{a}, {c_name(CName.Where, id)})")
            return true
        case SsaOp.Checked_Add, SsaOp.Checked_Sub, SsaOp.Checked_Mul:
            operation := op == SsaOp.Checked_Add ? "add" : op == SsaOp.Checked_Sub ? "sub" : "mul"
            out.push("k_{operation}_i{bits}(v{a}, v{b}, {c_name(CName.Where, id)})")
            return true
        case SsaOp.Add, SsaOp.Sub, SsaOp.Mul:
            infix := c_infix(op)
            out.push("(({name})((uint64_t)v{a} {infix} (uint64_t)v{b}))")
            return true
        case SsaOp.Div, SsaOp.Div_Checked, SsaOp.Rem:
            where := c_name(CName.Where, id)
            if mir_loop_div32(code, value) {
                modulo := op == SsaOp.Rem ? "true" : "false"
                out.push("(({name})k_loop_div32((u32)v{a}, (u64)v{b}, {modulo}, {where}))")
            } else if op == SsaOp.Div_Checked && !ssa_unsigned(t) {
                out.push("(({name})k_sdiv_checked(v{a}, v{b}, {bits}, {where}))")
            } else {
                sign := ssa_unsigned(t) ? "u" : "s"
                operation := op == SsaOp.Rem ? "mod" : "div"
                out.push("(({name})k_{sign}{operation}(v{a}, v{b}, {where}))")
            }
            return true
        case SsaOp.Shl, SsaOp.Shr, SsaOp.Shl_Checked, SsaOp.Shr_Checked:
            amount := "(uint64_t)v{b}"
            if op == SsaOp.Shl_Checked || op == SsaOp.Shr_Checked {
                amount = "k_shift_count((int64_t)v{b}, {bits}, {c_name(CName.Where, id)})"
            }
            left := op == SsaOp.Shl || op == SsaOp.Shl_Checked
            rhs := left ? "(uint64_t)v{a} <<" : "v{a} >>"
            out.push("(({name})({rhs} (({amount}) & {bits - 1})))")
            return true
        }
        return false
    }

    // Integer and boolean expressions have identical semantics in register
    // SSA and in the address-free subset of structured MIR.
    fun c_plain(out: *string, v: MirValue) -> bool {
        a, b := v.a, v.b
        part switch v.op {
        case SsaOp.Integer:
            if v.literal == -9223372036854775808 {
                out.push("((int64_t)(-9223372036854775807LL - 1LL))")
            } else {
                out.push("((int64_t){v.literal}LL)")
            }
        case SsaOp.Boolean:
            out.push(v.literal != 0 ? "1" : "0")
        case SsaOp.Copy:
            out.push("v{a}")
        case SsaOp.Not:
            out.push("!v{a}")
        case SsaOp.Bit_Not:
            out.push("~v{a}")
        case SsaOp.Neg:
            out.push("(int64_t)((uint64_t)0 - (uint64_t)v{a})")
        case SsaOp.Add, SsaOp.Sub, SsaOp.Mul:
            infix := c_infix(v.op)
            out.push("(int64_t)((uint64_t)v{a} {infix} (uint64_t)v{b})")
        case SsaOp.Shl:
            out.push("(int64_t)((uint64_t)v{a} << ((uint64_t)v{b} & 63))")
        case SsaOp.Shr:
            out.push("v{a} >> ((uint64_t)v{b} & 63)")
        case SsaOp.Bit_And, SsaOp.Bit_Or, SsaOp.Bit_Xor, SsaOp.Eq, SsaOp.Ne, SsaOp.Lt, SsaOp.Le, SsaOp.Gt, SsaOp.Ge:
            infix := c_infix(v.op)
            out.push("v{a} {infix} v{b}")
        default:
            return false
        }
        return true
    }

    fun c_value(out: *string, code: &MirGraph, id: int) {
        v := code.values[id]
        a, b, c := v.a, v.b, v.c
        type_id := v.type
        if v.op == SsaOp.Convert || v.op == SsaOp.Convert_Checked {
            c_convert(*out, code, id)
            return
        }
        if (ssa_float(type_id) || ssa_fixed(type_id)) && c_number(*out, code, v, id) {
            return
        }
        part switch v.op {
        case SsaOp.Give_Init:
            out.push("0")
        case SsaOp.Give_Poll:
            out.push("if (__builtin_expect((++v{a} & 1023) == 0, 0)) K_GIVE()")
        case SsaOp.Call:
            target := c_name(CName.Target, v.literal)
            out.push("{target}(")
            for i, arg_id in &code.calls[v.arguments] {
                if i != 0 {
                    out.push(", ")
                }
                arg := code.values[arg_id]
                if c_array(arg.type) || c_list(arg.type) {
                    to_pointer := ir_by_pointer(scalar_meta.targets[v.literal].procedure, i)
                    if c_pointer(arg) != to_pointer {
                        out.push(to_pointer ? "&" : "*")
                    }
                }
                out.push("v{arg_id}")
            }
            out.push(")")
        case SsaOp.None, SsaOp.List_Empty:
            name := c_name(CName.Type, int(type_id))
            if v.op == SsaOp.List_Empty && v.storage != 0 {
                slot := v.storage - 1
                data := c_single_storage(code) != Ssa_No_Type ? "local_storage[{slot}].items" : "local_slot{slot}.items{id}"
                out.push("({name}){{.data = {data}, .cap = 8, .in = K_LIST_STACK}}")
            } else if v.op == SsaOp.List_Empty && v.literal != 0 {
                out.push("({name}){{.data = local_items{id}, .cap = {v.literal}, .in = K_LIST_STACK}}")
            } else {
                out.push("({name}){{0}}")
            }
        case SsaOp.List_Hint:
            base := code.values[a]
            name := c_name(CName.Type, int(base.type))
            element := c_name(CName.Element, int(base.type))
            out.push("if (v{b} > v{a}.cap && (u64)v{b} <= {v.literal}u / sizeof({element})) {name}_reserve(&v{a}, v{b}, \"list fill\")")
        case SsaOp.Some:
            name := c_name(CName.Type, int(type_id))
            out.push("({name}){{.value = v{a}, .ok = true}}")
        case SsaOp.Ok:
            name := c_name(CName.Type, int(type_id))
            if a != 0 {
                out.push("({name}){{.ok = true, .data.value = v{a}}}")
            } else {
                out.push("({name}){{.ok = true}}")
            }
        case SsaOp.Fail:
            name := c_name(CName.Type, int(type_id))
            out.push("({name}){{.ok = false, .data.error = v{a}}}")
        case SsaOp.Tag:
            out.push("v{a}.ok")
        case SsaOp.Payload:
            member := ssa_result(code.values[a].type) ? ".data" : ""
            out.push("v{a}{member}.value")
        case SsaOp.Error:
            out.push("v{a}.data.error")
        case SsaOp.Read_Ref:
            out.push("*v{a}")
        case SsaOp.Write_Ref:
            out.push("*v{a} = v{b}")
        case SsaOp.List_Make:
            name := c_name(CName.Type, int(type_id))
            element := c_name(CName.Element, int(type_id))
            out.push("{name}_of(({element}[]){{")
            for i, item in &code.calls[v.arguments] {
                if i != 0 {
                    out.push(", ")
                }
                out.push("v{item}")
            }
            size := code.calls[v.arguments].len
            out.push("}}, {size})")
        case SsaOp.Write:
            drop := c_name(CName.Drop, int(code.values[a].type))
            move := c_name(CName.Move, int(code.values[a].type))
            if c_pointer(code.values[a]) {
                out.push("{drop}(v{a}); *v{a} = {move}(&v{b})")
            } else {
                out.push("{drop}(&v{a}); v{a} = {move}(&v{b})")
            }
        case SsaOp.Move, SsaOp.Clone, SsaOp.Drop, SsaOp.List_Push, SsaOp.List_Reserve, SsaOp.List_Clear:
            base := code.values[a]
            if v.op == SsaOp.Clone {
                name := c_name(CName.Clone, int(base.type))
                prefix := c_pointer(base) ? "*" : ""
                out.push("{name}({prefix}v{a})")
            } else {
                kind := v.op == SsaOp.Move ? CName.Move : v.op == SsaOp.Drop ? CName.Drop :
                v.op == SsaOp.List_Push ? CName.Push : v.op == SsaOp.List_Reserve ? CName.Reserve : CName.Clear
                name := c_name(kind, int(base.type))
                prefix := c_pointer(base) ? "" : "&"
                out.push("{name}({prefix}v{a}")
                if b != 0 {
                    out.push(", v{b}")
                }
                if v.op == SsaOp.List_Reserve {
                    where := c_name(CName.Where, id)
                    out.push(", {where}")
                }
                out.push(")")
            }
        case SsaOp.Length:
            base := code.values[a]
            if c_pointer(base) && base.header_stable {
                out.push("header{a}.len")
            } else {
                member := c_pointer(base) ? "->" : "."
                out.push("v{a}{member}len")
            }
        case SsaOp.Load, SsaOp.Load_Checked, SsaOp.Store, SsaOp.Store_Checked:
            base := code.values[a]
            is_list := c_list(base.type)
            frozen := c_pointer(base) && base.header_stable
            prefix := frozen ? "header" : "v"
            member := c_pointer(base) && !frozen ? "->" : "."
            field := is_list ? "data" : "a"
            out.push("{prefix}{a}{member}{field}[")
            if v.op == SsaOp.Load || v.op == SsaOp.Store {
                out.push("v{b}")
            } else {
                where := c_name(CName.Where, id)
                out.push("k_check_index(v{b}, ")
                if is_list {
                    out.push("{prefix}{a}{member}len")
                } else {
                    out.push("{base.extent}")
                }
                out.push(", {where})")
            }
            out.push("]")
            if v.op == SsaOp.Store || v.op == SsaOp.Store_Checked {
                out.push(" = v{c}")
            }
        case SsaOp.Checked_Neg:
            where := c_name(CName.Where, id)
            out.push("k_neg_i64(v{a}, {where})")
        case SsaOp.Checked_Add, SsaOp.Checked_Sub, SsaOp.Checked_Mul:
            operation := v.op == SsaOp.Checked_Add ? "add" : v.op == SsaOp.Checked_Sub ? "sub" : "mul"
            where := c_name(CName.Where, id)
            out.push("k_{operation}_i64(v{a}, v{b}, {where})")
        case SsaOp.Div, SsaOp.Div_Checked, SsaOp.Rem:
            where := c_name(CName.Where, id)
            if v.op == SsaOp.Div_Checked {
                out.push("((k_int)k_sdiv_checked((i64)(v{a}), (i64)(v{b}), 64, {where}))")
            } else {
                operation := v.op == SsaOp.Rem ? "k_smod" : "k_sdiv"
                out.push("((k_int){operation}((i64)(v{a}), (i64)(v{b}), {where}))")
            }
        case SsaOp.Shl_Checked, SsaOp.Shr_Checked:
            where := c_name(CName.Where, id)
            if v.op == SsaOp.Shl_Checked {
                out.push("((k_int)((u64)(v{a}) << ((k_shift_count((i64)(v{b}), 64, {where})) & 63)))")
            } else {
                out.push("((k_int)((v{a}) >> ((k_shift_count((i64)(v{b}), 64, {where})) & 63)))")
            }
        default:
            if !c_plain(*out, v) {
                panic("invalid C expression in SSA")
            }
        }
    }

    // A short, forward-only graph of pure scalar returns can be written as
    // one lazy C expression. A phi selects its operand on the actual incoming
    // edge. A rejected graph is emitted by the general block writer below.
    struct CPath {
        inputs: int[64]
        loaded: bool[64]
        remaining: int
    }

    enum CJoin {
        Single,
        All,
        Any,
    }

    struct CChoice {
        predicate, yes, no: string
        join: CJoin
    }

    fun c_choice_text(choice: &CChoice) -> string {
        if choice.predicate.len == 0 {
            return choice.yes.clone()
        }
        return "{choice.predicate} ? {choice.yes} : {choice.no}"
    }

    fun c_operand(code: &MirGraph, path: *CPath, id: int, nested: bool = false) -> string {
        if id == 0 || path.remaining == 0 {
            return ""
        }
        path.remaining -= 1
        v := code.values[id]
        part switch v.op {
        case SsaOp.Param:
            if v.type == Ssa_Int || v.type == Ssa_Bool {
                return "v{id}"
            }
        case SsaOp.Phi:
            return c_operand(code, *path, path.inputs[id], nested)
        case SsaOp.Copy:
            return c_operand(code, *path, v.a, nested)
        case SsaOp.Integer:
            if v.literal == -9223372036854775808 {
                return "(-9223372036854775807LL - 1LL)"
            }
            return "{v.literal}LL"
        case SsaOp.Boolean:
            return v.literal != 0 ? "true" : "false"
        case SsaOp.Length, SsaOp.Load:
            if code.values[v.a].op != SsaOp.Param {
                return ""
            }
            if v.op == SsaOp.Load {
                if path.loaded[id] || code.values[v.b].op != SsaOp.Param {
                    return ""
                }
                path.loaded[id] = true
            }
            text: string
            c_value(*text, code, id)
            return text
        case SsaOp.Not:
            arg := c_operand(code, *path, v.a, true)
            if arg.len != 0 {
                return "!{arg}"
            }
        case SsaOp.Eq, SsaOp.Ne, SsaOp.Lt, SsaOp.Le, SsaOp.Gt, SsaOp.Ge:
            left := c_operand(code, *path, v.a, true)
            right := c_operand(code, *path, v.b, true)
            if left.len != 0 && right.len != 0 {
                op := c_infix(v.op)
                if nested {
                    return "({left} {op} {right})"
                }
                return "{left} {op} {right}"
            }
        }
        return ""
    }

    fun c_return_path(code: &MirGraph, path: *CPath, from, id: int) -> CChoice {
        if id <= from || path.remaining == 0 {
            return CChoice{}
        }
        path.remaining -= 1
        block := &code.blocks[id]
        for index in &block.code {
            v := code.values[index]
            if v.live && v.op == SsaOp.Phi {
                path.inputs[index] = c_phi(code, v, from)
            }
        }
        if block.term == SsaOp.Jump {
            return c_return_path(code, *path, id, block.yes)
        }
        value := c_operand(code, *path, block.value)
        if value.len == 0 || block.term == SsaOp.Return {
            return CChoice{yes: value}
        }
        if block.term != SsaOp.Branch {
            return CChoice{}
        }
        if value == "true" || value == "false" {
            return c_return_path(code, *path, id, value == "true" ? block.yes : block.no)
        }
        yes := c_return_path(code, *path, id, block.yes)
        no := c_return_path(code, *path, id, block.no)
        if yes.yes.len == 0 || no.yes.len == 0 {
            return CChoice{}
        }
        a := c_choice_text(&yes)
        b := c_choice_text(&no)
        if a == b {
            return yes
        }
        if a == "true" && b == "false" {
            return CChoice{yes: value}
        }
        if no.predicate.len != 0 && a == no.yes {
            condition := "{value} || {no.predicate}"
            if no.join == CJoin.All {
                condition = "{value} || ({no.predicate})"
            }
            return CChoice{predicate: condition, yes: a, no: no.no.clone(), join: CJoin.Any}
        }
        if yes.predicate.len != 0 && b == yes.no {
            condition := "{value} && {yes.predicate}"
            if yes.join == CJoin.Any {
                condition = "{value} && ({yes.predicate})"
            }
            return CChoice{predicate: condition, yes: yes.yes.clone(), no: b, join: CJoin.All}
        }
        if yes.predicate.len != 0 {
            a = "({a})"
        }
        return CChoice{predicate: value, yes: a, no: b}
    }

    fun c_simple_return(code: &MirGraph) -> string {
        if code.blocks.len > 17 || code.values.len > 64 {
            return ""
        }
        for i in 1..code.values.len {
            v := code.values[i]
            if v.live && (ssa_fixed(v.type) || ssa_float(v.type)) {
                return ""
            }
            if !v.live {
                continue
            }
            switch v.op {
            case SsaOp.Param, SsaOp.Integer, SsaOp.Boolean, SsaOp.Phi, SsaOp.Copy,
                SsaOp.Length, SsaOp.Load, SsaOp.Not, SsaOp.Eq, SsaOp.Ne, SsaOp.Lt, SsaOp.Le, SsaOp.Gt, SsaOp.Ge:
                continue
            default:
                return ""
            }
        }
        path := CPath{remaining: 64}
        choice := c_return_path(code, *path, 0, 1)
        return c_choice_text(&choice)
    }

    fun c_single_storage(g: &MirGraph) -> SsaType {
        one := Ssa_No_Type
        for v in &g.values {
            if v.live && v.storage != 0 {
                if one != Ssa_No_Type && v.type != one {
                    return Ssa_No_Type
                }
                one = v.type
            }
        }
        return one
    }

    // The verifier already proved that owners sharing a slot cannot
    // overlap. Let C choose the alignment for just that slot's members.
    // A bool-only slot is eight bytes and has no int64_t member.
    fun c_storage_declarations(out: *string, g: &MirGraph) {
        if g.inline_slots == 0 {
            return
        }
        one := c_single_storage(g)
        if one != Ssa_No_Type {
            element := c_name(CName.Element, int(one))
            out.push("\tstruct {{ {element} items[8]; }} local_storage[{g.inline_slots}];\n")
            return
        }
        for slot in 0..g.inline_slots {
            out.push("\tunion {{")
            for id, v in &g.values {
                if v.live && v.storage == slot + 1 {
                    out.push(" {c_name(CName.Element, int(v.type))} items{id}[8];")
                }
            }
            out.push(" }} local_slot{slot};\n")
        }
    }

    fun kc_emit_ssa(procedure, line: int, relative: bool) -> int {
        if !mir_ready(procedure) {
            panic("missing verified MIR")
        }
        code := mir_verified.take()
        path := c_name(CName.Path)
        out: string
        if !relative {
            out.push("#line {line} \"{path}\"\n")
        }
        for i in 1..code.values.len {
            v := code.values[i]
            if v.live && v.header_stable && c_pointer(v) {
                name := c_name(CName.Type, int(v.type))
                out.push("\tconst {name} header{i} = *v{i};\n")
            }
        }
        simple := c_simple_return(&code)
        if simple.len != 0 {
            out.push("\treturn {simple};\n}}\n")
            return tc_native_text(&out)
        }
        c_storage_declarations(*out, &code)
        for i in 1..code.values.len {
            v := code.values[i]
            if v.live && v.type != Ssa_No_Type && v.op != SsaOp.Param {
                name := c_name(CName.Type, int(v.type))
                out.push("\t{name} v{i};\n")
                if v.op == SsaOp.List_Empty && v.literal != 0 && v.storage == 0 {
                    element := c_name(CName.Element, int(v.type))
                    out.push("\t{element} local_items{i}[{v.literal}];\n")
                }
            }
        }
        out.push("\tgoto b1;\n")
        for i in 1..code.blocks.len {
            block := &code.blocks[i]
            if !block.reachable {
                continue
            }
            out.push("b{i}:\n")
            for id in &block.code {
                v := code.values[id]
                if !v.live || v.op == SsaOp.Phi || v.op == SsaOp.Param || v.op == SsaOp.End_Lifetime {
                    continue
                }
                if !relative && (v.effects & 4) != 0 {
                    out.push("#line {kc_vs_read(4, scalar_value_position(id), 1)} \"{path}\"\n")
                }
                if v.type != Ssa_No_Type {
                    out.push("\tv{id} = ")
                } else {
                    out.push("\t")
                }
                c_value(*out, &code, id)
                out.push(";\n")
            }
            if block.term == SsaOp.Return {
                if block.value != 0 {
                    out.push("\treturn v{block.value};\n")
                } else {
                    out.push("\treturn;\n")
                }
            } else if block.term == SsaOp.Branch {
                out.push("\tif (v{block.value}) {{ ")
                c_edge(*out, &code, i, block.yes)
                out.push(" }} else {{ ")
                c_edge(*out, &code, i, block.no)
                out.push(" }}\n")
            } else {
                out.push("\t")
                c_edge(*out, &code, i, block.yes)
                out.push("\n")
            }
        }
        out.push("}}\n")
        return tc_native_text(&out)
    }

