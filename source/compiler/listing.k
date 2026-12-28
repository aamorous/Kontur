    export fun kc_ir_hint_attributes(procedure: int) -> bool {
        for index in 0..kc_ts_proc(procedure, 0, 0) {
            attr := tc_text(11, kc_ts_proc(procedure, 1, index))
            if attr != "inline" && !sh_stage_name(&attr) {
                return false
            }
        }
        return true
    }

    // Lay out a copy of the topology. The verified CFG never changes when an
    // assembly listing prefers a fallthrough edge or a shorter block name.
    struct ListingBlock {
        yes, no, incoming, argument, formal, position: int
        reachable, label, placed: bool
        compare: SsaOp
        name, code, test: string
    }

    fun listing_op(out: *string, op: &string, operands: bool) {
        out.push("    ")
        out.push(op)
        if operands {
            out.push(" ")
            for i in op.len..4 {
                out.push(" ")
            }
        }
    }

    fun listing_line(out: *string, position: int) {
        if ir_settings.positions {
            file := tr_text(kc_hg_path(position))
            out.push(" @ \"{file}\":{kc_vs_read(4, position, 1)}:{kc_vs_read(4, position, 2)}")
        }
        out.push("\n")
    }

    fun listing_header(out: *string, p: int) {
        external := kc_tc_proc(p, 5) != 0
        if external {
            out.push("extern ")
        }
        out.push("{listing_name(p)}(")
        for i in 0..kc_tc_proc(p, 6) {
            if i != 0 {
                out.push(", ")
            }
            out.push("{listing_parameter(p, i)}: {listing_parameter_type(p, i, false)}")
        }
        out.push(external ? ")" : "):")
        listing_line(*out, kc_sp_position(2, p))
    }

    fun listing_jump(op: SsaOp, inverted: bool) -> string {
        if op == SsaOp.Bad {
            return inverted ? "jz" : "jnz"
        }
        test := inverted ? guard_negate(op) : op
        switch test {
        case SsaOp.Eq:
            return "je"
        case SsaOp.Ne:
            return "jne"
        case SsaOp.Lt:
            return "jl"
        case SsaOp.Le:
            return "jle"
        case SsaOp.Gt:
            return "jg"
        case SsaOp.Ge:
            return "jge"
        default:
            return inverted ? "jz" : "jnz"
        }
    }

    fun listing_emit(out: *string, blocks: &list[ListingBlock], id, following: int) {
        b := &blocks[id]
        if b.label {
            out.push(b.name)
            if b.formal != 0 {
                out.push("(v{b.formal})")
            }
            out.push(":\n")
        }
        out.push(b.code)
        if b.yes == 0 {
            return
        }
        dest := b.yes
        if b.no != 0 {
            invert := b.yes == following
            listing_op(*out, listing_jump(b.compare, invert), true)
            if b.test.len != 0 {
                out.push("{b.test}, ")
            }
            out.push(blocks[invert ? b.no : b.yes].name)
            listing_line(*out, b.position)
            if invert {
                return
            }
            dest = b.no
        }
        if dest != following || b.argument != 0 {
            listing_op(*out, "jmp", true)
            out.push(blocks[dest].name)
            if b.argument != 0 {
                out.push("(v{b.argument})")
            }
            listing_line(*out, b.position)
        }
    }

    fun listing_layout(out: *string, blocks: *list[ListingBlock]) {
        count := blocks.len
        for i in 1..count {
            yes := blocks[i].yes
            no := blocks[i].no
            if yes != 0 {
                blocks[yes].incoming += 1
            }
            if no != 0 {
                blocks[no].incoming += 1
            }
            blocks[i].name = ".b{i}"
        }
        labels: string[6] = {"equal", "unequal", "less", "at_most", "greater", "at_least"}
        used: int[6]
        for i in 1..count {
            op := blocks[i].compare
            if int(op) < int(SsaOp.Eq) || int(op) > int(SsaOp.Ge) {
                continue
            }
            yes := blocks[i].yes
            if blocks[yes].label || blocks[yes].incoming != 1 {
                continue
            }
            test := int(op) - int(SsaOp.Eq)
            used[test] += 1
            blocks[yes].name = ".{labels[test]}"
            if used[test] > 1 {
                blocks[yes].name.push("{used[test]}")
            }
        }
        order: list[int]
        for start in 1..count {
            id := start
            for id != 0 && blocks[id].reachable && !blocks[id].placed {
                blocks[id].placed = true
                order.push(id)
                no := blocks[id].no
                id = no != 0 && !blocks[no].placed ? no : blocks[id].yes
            }
        }
        order.push(0)
        for i in 0..order.len - 1 {
            id := order[i]
            next := order[i + 1]
            yes := blocks[id].yes
            no := blocks[id].no
            if yes != 0 && (yes != next || blocks[id].argument != 0) {
                blocks[yes].label = true
            }
            if no != 0 && no != next {
                blocks[no].label = true
            }
        }
        for i in 1..count {
            assert(blocks[i].reachable == blocks[i].placed)
        }
        for i in 0..order.len - 1 {
            listing_emit(*out, blocks, order[i], order[i + 1])
        }
    }

    // A comparison can share one branch when its boolean result has exactly one
    // use. Keep a separate SSA value for a shared test or a loop-carried operand.
    struct ListingUses {
        names: list[string]
        uses: list[int]
    }

    fun listing_live(g: &MirGraph, input: SsaInput, dest: int) -> bool {
        b := &g.blocks[input.predecessor]
        return b.reachable && verify_edge(b, dest)
    }

    fun listing_registers(g: &MirGraph, p: int, blocks: *list[ListingBlock]) -> ListingUses {
        refs: ListingUses
        refs.names.reserve(g.values.len)
        refs.uses.reserve(g.values.len)
        for id, v in &g.values {
            refs.uses.push(0)
            if !v.live || v.type == Ssa_No_Type {
                refs.names.push("")
            } else if v.op == SsaOp.Param {
                refs.names.push(listing_parameter(p, v.literal))
            } else if v.op == SsaOp.Integer {
                refs.names.push("{v.literal}")
            } else if v.op == SsaOp.Boolean {
                refs.names.push(v.literal != 0 ? "true" : "false")
            } else {
                refs.names.push("v{id}")
            }
        }
        for i in 1..g.blocks.len {
            b := &g.blocks[i]
            if !b.reachable {
                continue
            }
            if b.value != 0 {
                refs.uses[b.value] += 1
            }
            for id in &b.code {
                v := g.values[id]
                if !v.live {
                    continue
                }
                if v.op == SsaOp.Phi {
                    for input in &g.phis[v.inputs] {
                        if listing_live(g, input, i) {
                            refs.uses[input.value] += 1
                            blocks[input.predecessor].label = true
                        }
                    }
                } else if v.op == SsaOp.Call || v.op == SsaOp.List_Make || v.op == SsaOp.Call_Indirect {
                    if v.op == SsaOp.Call_Indirect {
                        refs.uses[v.a] += 1
                    }
                    for arg in &g.calls[v.arguments] {
                        refs.uses[arg] += 1
                    }
                } else {
                    if v.a != 0 {
                        refs.uses[v.a] += 1
                    }
                    if v.b != 0 {
                        refs.uses[v.b] += 1
                    }
                    if v.c != 0 {
                        refs.uses[v.c] += 1
                    }
                }
            }
        }
        return refs
    }

    fun listing_scalar_value(out: *string, g: &MirGraph, names: &list[string], id, block: int, compare: bool) {
        v := g.values[id]
        dest := v.type != Ssa_No_Type && !compare
        name := compare ? "cmp" : scalar_numeric_op(v.op, v.type)
        listing_op(*out, &name, dest || v.a != 0 || v.op == SsaOp.Call)
        if dest {
            out.push(names[id])
        }
        if v.op == SsaOp.Float_Bits {
            out.push(", {scalar_real(v.type, v.literal, false)}")
        }
        if v.op == SsaOp.Phi {
            for input in &g.phis[v.inputs] {
                if listing_live(g, input, block) {
                    out.push(", [.b{input.predecessor}: {names[input.value]}]")
                }
            }
        } else if v.op == SsaOp.Procedure_Address {
            out.push(", {listing_name(scalar_meta.targets[v.literal].procedure)}")
        } else if v.op == SsaOp.Call || v.op == SsaOp.List_Make || v.op == SsaOp.Call_Indirect {
            if v.op == SsaOp.Call_Indirect {
                if dest {
                    out.push(", ")
                }
                out.push(names[v.a])
            }
            if v.op == SsaOp.Call {
                if dest {
                    out.push(", ")
                }
                out.push(listing_name(scalar_meta.targets[v.literal].procedure))
            }
            for arg in &g.calls[v.arguments] {
                out.push(", {names[arg]}")
            }
        } else if v.a != 0 {
            if dest {
                out.push(", ")
            }
            out.push(names[v.a])
            if v.b != 0 {
                out.push(", {names[v.b]}")
            }
            if v.c != 0 {
                out.push(", {names[v.c]}")
            }
        }
        if v.op == SsaOp.List_Empty && v.literal != 0 {
            out.push(" inline={v.literal}")
        }
        if v.op == SsaOp.List_Hint {
            out.push(" bytes={v.literal}")
        }
        if v.storage != 0 {
            out.push(" slot={v.storage}")
        }
        if v.header_stable {
            out.push(" header.stable")
        }
        if (v.op == SsaOp.Load_Checked || v.op == SsaOp.Store_Checked) && v.literal != 0 {
            out.push(" bounds.proven")
        }
        listing_line(*out, scalar_value_position(id))
    }

    fun listing_scalar(out: *string, p: int, g: &MirGraph) {
        blocks: list[ListingBlock]
        blocks.reserve(g.blocks.len)
        for _ in &g.blocks {
            blocks.push(ListingBlock{})
        }
        refs := listing_registers(g, p, *blocks)
        for i in 1..g.blocks.len {
            b := &g.blocks[i]
            if !b.reachable {
                continue
            }
            blocks[i].reachable = true
            position := scalar_origin(ssa_pending.blocks[i].origin)
            blocks[i].position = position
            blocks[i].yes = b.yes
            blocks[i].no = b.no
            if b.term == SsaOp.Branch {
                blocks[i].test = refs.names[b.value].clone()
                j := b.code.len
                for j > 0 {
                    j -= 1
                    id := b.code[j]
                    v := g.values[id]
                    if !v.live || mir_constant(&v) || v.op == SsaOp.Param {
                        continue
                    }
                    if id == b.value && refs.uses[id] == 1 && int(v.op) >= int(SsaOp.Eq) && int(v.op) <= int(SsaOp.Ge) {
                        blocks[i].compare = v.op
                        blocks[i].test = ""
                    }
                    break
                }
            }
            code: string
            for id in &b.code {
                v := g.values[id]
                if !v.live || mir_constant(&v) || v.op == SsaOp.Param {
                    continue
                }
                cmp := blocks[i].compare != SsaOp.Bad && id == b.value
                listing_scalar_value(*code, g, &refs.names, id, i, cmp)
            }
            if b.term == SsaOp.Return || b.term == SsaOp.Unreachable {
                listing_op(*code, b.term == SsaOp.Return ? "ret" : "trap", b.value != 0)
                if b.value != 0 {
                    code.push(refs.names[b.value])
                }
                listing_line(*code, position)
            }
            blocks[i].code = code.take()
        }
        listing_layout(*out, *blocks)
    }
