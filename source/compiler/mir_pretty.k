    // Both MIR representations use one readable notation. The detailed dumps
    // keep their stable identifiers, source spans, effects and memory tokens.
    pretty_owner: int

    fun listing_parameter(p, index: int) -> string {
        name := tr_text(kc_call_proc(p, 2, index))
        if name.len == 0 || name == "_" {
            return "arg.{index}"
        }
        if name.len > 1 && name[0] == u8('v') && digit(name[1]) {
            return "arg.{name}"
        }
        return name
    }

    fun listing_parameter_type(p, index: int, pretty: bool) -> string {
        t := kc_tc_parameter(p, index, 0)
        name := t != 0 ? tc_name(t) : "?"
        variadic := kc_tc_parameter(p, index, 2) != 0
        mode := ParameterMode(kc_tc_parameter(p, index, 1))
        uniform_arg := kc_tc_parameter(p, index, 3) != 0
        if pretty && variadic {
            name = "..{name}"
        }
        prefix := ""
        if uniform_arg {
            prefix = "uniform "
        } else if mode == ParameterMode.Mutate {
            prefix = "*"
        } else if mode == ParameterMode.Read && (name.len == 0 || name[0] != u8('&')) {
            prefix = "&"
        }
        if !pretty && variadic {
            return "{prefix}..{name}"
        }
        return "{prefix}{name}"
    }

    fun listing_position(position: int) -> string {
        if !ir_settings.positions {
            return ""
        }
        path := tr_text(kc_hg_path(position))
        return "{path}:{kc_vs_read(4, position, 1)}:{kc_vs_read(4, position, 2)}"
    }

    fun mir_pretty_text(field: int, id: int = 0) -> string {
        p := pretty_owner
        switch field {
        case 0:
            return listing_name(p)
        case 1:
            t := kc_tc_proc(p, 1)
            return t != 0 ? tc_name(t) : "void"
        case 2:
            return listing_parameter(p, id)
        case 3:
            return listing_parameter_type(p, id, true)
        case 4:
            return listing_position(kc_sp_position(2, p))
        case 7:
            return listing_name(scalar_meta.targets[id].procedure)
        case 8:
            return listing_position(scalar_value_position(id))
        case 9:
            return listing_position(scalar_origin(ssa_pending.blocks[id].origin))
        case 10:
            return listing_position(rg_position(id))
        default:
            assert(false)
            return ""
        }
    }

    fun mir_pretty_type(field: int, id: int = 0) -> string = pretty_type_name(mir_pretty_text(field, id))

    fun pretty_type_name(name: string) -> string {
        if name == "*int" {
            return "*i64"
        }
        if name == "int" {
            return "i64"
        }
        if name == "&int" {
            return "&i64"
        }
        return name
    }

    fun mir_pretty_end(out: *string, positions: bool, field, id: int) {
        if positions {
            pos := mir_pretty_text(field, id)
            if pos.len != 0 {
                out.push("  // {pos}")
            }
        }
        out.push("\n")
    }

    fun mir_pretty_block_id(id: int) -> string {
        if id == 1 {
            return "entry"
        }
        return "b{id}"
    }

    fun mir_pretty_label(out: *string, block, argument: int) {
        if block != 1 {
            out.push("\n")
        }
        out.push(mir_pretty_block_id(block))
        if argument != 0 {
            out.push("(v{argument})")
        }
        out.push(":\n")
    }

    fun mir_pretty_arg(out: *string, count: *int, text: &string) {
        if text.len == 0 {
            return
        }
        if count != 0 {
            out.push(", ")
        }
        out.push(text)
        count += 1
    }

    fun pretty_operator(op: SsaOp) -> &string {
        part switch op {
        case SsaOp.And:
            return "&&"
        case SsaOp.Or:
            return "||"
        case SsaOp.Choose:
            return "?"
        case SsaOp.Rem:
            return "%"
        case SsaOp.Shl:
            return "<<"
        case SsaOp.Shr:
            return ">>"
        case SsaOp.Div, SsaOp.Float_Div:
            return "/"
        }
        return c_infix(op)
    }

    fun mir_pretty_expression(out: *string, code: &MirGraph, names: &list[string], id, block: int) {
        value := code.values[id]
        op := value.op
        a, b := value.a, value.b
        part switch op {
        case SsaOp.Add, SsaOp.Sub, SsaOp.Mul, SsaOp.Bit_And, SsaOp.Bit_Or, SsaOp.Bit_Xor,
            SsaOp.Eq, SsaOp.Ne, SsaOp.Lt, SsaOp.Le, SsaOp.Gt, SsaOp.Ge,
            SsaOp.Div, SsaOp.Float_Div, SsaOp.Rem, SsaOp.Shl, SsaOp.Shr:
            out.push("{names[a]} {pretty_operator(op)} {names[b]}")
            return
        case SsaOp.Neg, SsaOp.Not, SsaOp.Bit_Not:
            prefix := op == SsaOp.Neg ? "-" : op == SsaOp.Not ? "!" : "~"
            out.push("{prefix}{names[a]}")
            return
        case SsaOp.Copy:
            out.push(names[a])
            return
        case SsaOp.Phi:
            out.push("phi(")
            count := 0
            for arg in &code.phis[value.inputs] {
                from := &code.blocks[arg.predecessor]
                if from.reachable && (from.yes == block || from.no == block) {
                    mir_pretty_arg(*out, *count, "{mir_pretty_block_id(arg.predecessor)}: {names[arg.value]}")
                }
            }
            out.push(")")
            return
        case SsaOp.Procedure_Address:
            out.push("&{mir_pretty_text(7, value.literal)}")
            return
        }
        if op == SsaOp.Call {
            out.push(mir_pretty_text(7, value.literal))
        } else if op == SsaOp.Call_Indirect {
            out.push(names[a])
        } else {
            out.push(mir_op_label(op))
        }
        out.push("(")
        count := 0
        if op == SsaOp.Call || op == SsaOp.List_Make || op == SsaOp.Call_Indirect {
            for arg in &code.calls[value.arguments] {
                mir_pretty_arg(*out, *count, names[arg])
            }
        } else {
            mir_pretty_arg(*out, *count, names[a])
            mir_pretty_arg(*out, *count, names[b])
            mir_pretty_arg(*out, *count, names[value.c])
        }
        if op == SsaOp.List_Empty && value.literal != 0 {
            mir_pretty_arg(*out, *count, "inline={value.literal}")
        }
        if op == SsaOp.List_Hint {
            mir_pretty_arg(*out, *count, "bytes={value.literal}")
        }
        if value.storage != 0 {
            mir_pretty_arg(*out, *count, "slot={value.storage}")
        }
        if value.header_stable {
            mir_pretty_arg(*out, *count, "header.stable")
        }
        if (op == SsaOp.Load_Checked || op == SsaOp.Store_Checked) && value.literal != 0 {
            mir_pretty_arg(*out, *count, "bounds.proven")
        }
        out.push(")")
    }

    fun mir_pretty_ssa(out: *string, code: &MirGraph, positions: bool) {
        names: list[string]
        names.reserve(code.values.len)
        next := 1
        for id, value in &code.values {
            if !value.live || value.type == Ssa_No_Type {
                names.push("")
                continue
            }
            switch value.op {
            case SsaOp.Param:
                names.push(mir_pretty_text(2, value.literal))
            case SsaOp.Boolean:
                names.push(value.literal != 0 ? "true" : "false")
            case SsaOp.Integer:
                names.push("{value.literal}")
            case SsaOp.Float_Bits:
                names.push(scalar_real(value.type, value.literal, false))
            default:
                names.push("v{next}")
                next += 1
            }
        }
        for index in 1..code.blocks.len {
            block := &code.blocks[index]
            if !block.reachable {
                continue
            }
            if code.blocks.len > 2 {
                mir_pretty_label(*out, index, 0)
            }
            for id in &block.code {
                value := code.values[id]
                if !value.live || value.op == SsaOp.Integer || value.op == SsaOp.Boolean ||
                value.op == SsaOp.Float_Bits || value.op == SsaOp.Param {
                    continue
                }
                out.push("    ")
                if value.type != Ssa_No_Type {
                    out.push("{pretty_type_name(ir_spelling(value.type))} {names[id]} = ")
                }
                mir_pretty_expression(*out, code, &names, id, index)
                mir_pretty_end(*out, positions, 8, id)
            }
            switch block.term {
            case SsaOp.Jump:
                out.push("    jump {mir_pretty_block_id(block.yes)}")
            case SsaOp.Branch:
                out.push("    branch {names[block.value]}, {mir_pretty_block_id(block.yes)}, {mir_pretty_block_id(block.no)}")
            case SsaOp.Return:
                out.push("    return")
                if block.value != 0 {
                    out.push(" {names[block.value]}")
                }
            default:
                out.push("    unreachable")
            }
            mir_pretty_end(*out, positions, 9, index)
        }
    }

    fun mir_pretty_region_op(out: *string, r: &RegionGraph, id: int, positions: bool) {
        v := r.values[id]
        n := v.node
        op := listing_region_op(v)
        name := pretty_type_name(rg_listing_field(12, v))
        if name == "" {
            name = "effect"
        }
        out.push("    {name} v{id} = {op}(")
        count := 0
        for field in 14..19 {
            mir_pretty_arg(*out, *count, rg_listing_field(field, v))
        }
        if v.place > 0 {
            mir_pretty_arg(*out, *count, "slot{v.place}")
        } else if v.place < 0 {
            mir_pretty_arg(*out, *count, "temp{-v.place}")
        }
        if v.action != 0 {
            mir_pretty_arg(*out, *count, mir_pretty_block_id(v.action))
        }
        if op == "parallel.fork" {
            for i in 0..hg_nodes[n].captures.len {
                mir_pretty_arg(*out, *count, "capture slot{hg_nodes[n].captures[i]}")
            }
        }
        if op == "declare" || kf_prefix(&op, 0, "bind.") {
            for i in 0..kc_bindings(n) {
                mir_pretty_arg(*out, *count, "slot{kc_binding(n, i)}")
            }
        }
        for i in 0..hg_variants(n) {
            mir_pretty_arg(*out, *count, "variant={kc_sc_item(5, hg_nodes[n].clause, i)}")
        }
        for i in 0..v.count {
            mir_pretty_arg(*out, *count, "v{rg_operand(r, id, i)}")
        }
        out.push(")")
        rg_listing_flags(*out, n)
        mir_pretty_end(*out, positions, 10, n)
    }

    fun mir_pretty_region_body(out: *string, r: &RegionGraph, positions: bool) {
        for block in 1..r.blocks.len {
            b := r.blocks[block]
            if !b.reachable {
                continue
            }
            if r.blocks.len > 2 || b.argument != 0 {
                mir_pretty_label(*out, block, b.argument)
            }
            id := b.first
            for id != 0 {
                if id != b.argument && !r.values[id].removed {
                    mir_pretty_region_op(*out, r, id, positions)
                }
                id = r.values[id].next
            }
            if b.term == Terminator.Jump {
                out.push("    jump {mir_pretty_block_id(r.edges[b.edge])}")
                if b.result != 0 {
                    out.push("(v{b.result})")
                }
            } else {
                op := b.term == Terminator.Branch ? "branch" : b.term == Terminator.Select ? "select" :
                b.term == Terminator.Return ? "return" : b.term == Terminator.Finish ? "finish" : "trap"
                out.push("    {op}")
                if b.result != 0 {
                    out.push(" v{b.result}")
                }
                for i in 0..b.successors {
                    out.push(i != 0 || b.result != 0 ? ", " : " ")
                    out.push(mir_pretty_block_id(r.edges[b.edge + i]))
                }
            }
            mir_pretty_end(*out, positions, 10, b.node)
        }
    }

    fun pretty_header(out: *string, parameters: int, body, positions: bool) {
        if !body {
            out.push("extern ")
        }
        out.push("{mir_pretty_type(1)} {mir_pretty_text(0)}(")
        for i in 0..parameters {
            if i != 0 {
                out.push(", ")
            }
            out.push("{mir_pretty_type(3, i)} {mir_pretty_text(2, i)}")
        }
        out.push(")")
        if body {
            out.push(" {{")
        }
        mir_pretty_end(*out, positions, 4, 0)
    }
