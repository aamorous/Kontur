    struct OwnershipState {
        active, moved: list[u64]
        visited: bool
    }

    fun ownership_operand(slots: &list[int], active, moved: &list[u64], value: int, ending: bool) -> bool {
        slot := slots[value]
        return slot < 0 || (ownership_bit(active, slot) && (ending || !ownership_bit(moved, slot)))
    }

    fun verify_lifetimes(g: &MirGraph) -> bool {
        count := 0
        for v in &g.values {
            if verify_owner(v.op, v.type) {
                count += 1
            }
        }
        if count == 0 {
            return !ssa_owned_type(g.result)
        }
        slots: list[int]
        next_slot := 0
        for v in &g.values {
            if verify_owner(v.op, v.type) {
                slots.push(next_slot)
                next_slot += 1
            } else {
                slots.push(-1)
            }
        }
        words := (count + 63) / 64
        incoming: list[OwnershipState]
        for _ in &g.blocks {
            incoming.push(OwnershipState{})
        }
        for _ in 0..words {
            incoming[1].active.push(0)
            incoming[1].moved.push(0)
        }
        incoming[1].visited = true
        queue: list[int] = {1}
        at := 0
        for at < queue.len {
            block := queue[at]
            active := incoming[block].active.clone()
            moved := incoming[block].moved.clone()
            for id in &g.blocks[block].code {
                v := g.values[id]
                if !v.live {
                    continue
                }
                if v.a != 0 && mir_field_projection(g.values[v.a].op) &&
                !ownership_operand(&slots, &active, &moved, mir_field_root(g, v.a), false) {
                    return false
                }
                if v.op == SsaOp.Write || v.op == SsaOp.Field_List_Replace ||
                v.op == SsaOp.Field_Text_Replace || v.op == SsaOp.Record_Replace {
                    if !ownership_operand(&slots, &active, &moved, v.a, true) || !ownership_operand(&slots, &active, &moved, v.b, false) {
                        return false
                    }
                    if v.op == SsaOp.Record_Replace {
                        ownership_set(*moved, slots[v.b], true)
                    } else {
                        ownership_set(*active, slots[v.b], false)
                    }
                    // A mutable parameter lives in the caller. Only a local
                    // destination has a tracked moved-from state to reset.
                    if slots[v.a] >= 0 {
                        ownership_set(*moved, slots[v.a], false)
                    }
                    continue
                }
                ending := v.op == SsaOp.Drop || v.op == SsaOp.End_Lifetime
                if v.op == SsaOp.Call || v.op == SsaOp.Call_Indirect || v.op == SsaOp.Task_Start || v.op == SsaOp.List_Make {
                    for value in &g.calls[v.arguments] {
                        root := mir_field_root(g, value)
                        if !ownership_operand(&slots, &active, &moved, root, ending) {
                            return false
                        }
                    }
                } else if v.a != 0 && !ownership_operand(&slots, &active, &moved, v.a, ending) {
                    return false
                }
                if v.b != 0 && !ownership_operand(&slots, &active, &moved, v.b, false) {
                    return false
                }
                if verify_owner(v.op, v.type) {
                    slot := slots[id]
                    if ownership_bit(&active, slot) {
                        return false
                    }
                    if v.storage != 0 {
                        for other in 1..g.values.len {
                            if other != id && g.values[other].storage == v.storage && slots[other] >= 0 &&
                            ownership_bit(&active, slots[other]) {
                                return false
                            }
                        }
                    }
                    ownership_set(*active, slot, true)
                    if v.op == SsaOp.Tagged_Make && v.a != 0 && ssa_owned_type(g.values[v.a].type) {
                        ownership_set(*active, slots[v.a], false)
                    } else if v.op == SsaOp.Channel_Take && v.b != 0 {
                        ownership_set(*active, slots[v.b], false)
                    } else if v.op == SsaOp.Move || v.op == SsaOp.Record_Take || v.op == SsaOp.Tagged_Take || v.op == SsaOp.Tagged_Move {
                        ownership_set(*moved, slots[v.a], true)
                    }
                } else if ending {
                    ownership_set(*active, slots[v.a], false)
                    ownership_set(*moved, slots[v.a], false)
                }
            }
            if g.blocks[block].term == SsaOp.Return {
                result := g.blocks[block].value
                if result != 0 && !ssa_owned_record(g.result) {
                    root := g.values[mir_field_root(g, result)]
                    if root.op == SsaOp.Record_Local || ssa_owned_record(root.type) {
                        return false
                    }
                }
                if ssa_owned_type(g.result) {
                    v := g.values[result]
                    if slots[result] < 0 || !ownership_operand(&slots, &active, &moved, result, false) ||
                    (v.op == SsaOp.List_Empty && v.literal != 0) {
                        return false
                    }
                    ownership_set(*active, slots[result], false)
                }
                for word in &active {
                    if word != 0 {
                        return false
                    }
                }
            }
            nexts: int[2] = {g.blocks[block].yes, g.blocks[block].no}
            for next in &nexts {
                if next == 0 {
                    continue
                }
                if incoming[next].visited {
                    if incoming[next].active != active || incoming[next].moved != moved {
                        return false
                    }
                } else {
                    incoming[next].active = active.clone()
                    incoming[next].moved = moved.clone()
                    incoming[next].visited = true
                    queue.push(next)
                }
            }
            at += 1
        }
        return true
    }

    // A descriptor snapshot can serve loads, stores and length queries up to
    // the last such access. Calls still receive the caller's original argument.
    // Only permit calls in a return block with no subsequent descriptor use.
    fun mir_field_root(g: &MirGraph, pointer: int) -> int {
        root := pointer
        for mir_field_projection(g.values[root].op) {
            root = g.values[root].a
        }
        return root
    }

    fun mir_header_safe(g: &MirGraph) -> bool {
        for block in 1..g.blocks.len {
            b := &g.blocks[block]
            if !b.reachable {
                continue
            }
            called := false
            for id in &b.code {
                v := g.values[id]
                if !v.live {
                    continue
                }
                part switch v.op {
                case SsaOp.Call:
                    if b.term != SsaOp.Return {
                        return false
                    }
                    called = true
                case SsaOp.Length, SsaOp.Load, SsaOp.Load_Checked, SsaOp.Store, SsaOp.Store_Checked, SsaOp.Element_Address, SsaOp.Element_Address_Checked:
                    if called {
                        return false
                    }
                case SsaOp.Field_List_Store, SsaOp.Field_List_Replace, SsaOp.Field_Text_Replace, SsaOp.Record_Replace, SsaOp.Record_Take:
                    return false
                case SsaOp.Write_Ref:
                    if !mir_element_address(g.values[mir_field_root(g, v.a)].op) {
                        return false
                    }
                case SsaOp.Map_Empty, SsaOp.Map_Set, SsaOp.Map_Clear, SsaOp.Map_Reserve, SsaOp.Map_Remove, SsaOp.Map_Default, SsaOp.Map_Slot:
                    return false
                case SsaOp.Text_Static, SsaOp.Text_Empty, SsaOp.Text_Push, SsaOp.Text_Clear, SsaOp.Text_Reserve,
                    SsaOp.Give_Init, SsaOp.Give_Poll, SsaOp.Write, SsaOp.List_Empty,
                    SsaOp.List_Make, SsaOp.List_Push, SsaOp.List_Clear, SsaOp.List_Reserve,
                    SsaOp.List_Hint, SsaOp.Move, SsaOp.Clone, SsaOp.Drop, SsaOp.End_Lifetime:
                    return false
                }
            }
        }
        return true
    }

    fun verify_headers(g: &MirGraph) -> bool {
        annotated := false
        for v in &g.values {
            if !v.live || !v.header_stable {
                continue
            }
            if v.op != SsaOp.Param || !verify_list(v.type) {
                return false
            }
            annotated = true
        }
        return !annotated || mir_header_safe(g)
    }

    // Only a complete successful verification populates this slot. The driver
    // runs the verifier again on the lowered, optimized, storage-planned MIR
    // before emitting C. No compiler addresses are stored in these graphs.
    mir_verified: MirGraph

    // Keep lowering and optimisation in the same Kontur graph. The immutable
    // SSA operands act as the reference for the rewrite checks below. Instruction
    // order moves into the graph and stays fixed until checked hoists commit.
    fun mir_from_ssa(b: *SsaBuilder) -> bool {
        mir_verified = {}
        if !mir_limits(b.blocks.len, b.values.len, b.phis.len, b.calls.len, scalar_meta.targets.len,
            b.params, int(b.result), 0) {return false}
        g := MirGraph{result: b.result, params: b.params,
            view_checked: kc_ob_read(2, hir_owner, 2) != 0, view_from: kc_vc_view_from(hir_owner, false)}
        g.values.reserve(b.values.len)
        for id, v in &b.values {
            if v.origin <= -b.places.len || v.origin >= b.nodes.len ||
            int(v.op) < 0 || int(v.op) >= int(SsaOp.Op_Count) || !kc_ssa_valid_type(int(v.type)) ||
            v.extent < 0 || v.extent > 2147483647 || v.block < 0 || v.block >= b.blocks.len ||
            v.inputs < 0 || v.inputs >= 8192 || v.arguments < 0 || v.arguments >= 8192 ||
            v.a < 0 || v.a >= b.values.len || v.b < 0 || v.b >= b.values.len || v.c < 0 || v.c >= b.values.len {
                return false
            }
            if v.op == SsaOp.Text_Literal && (v.literal < 0 || v.literal >= scalar_meta.texts.len) {
                return false
            }
            g.values.push(MirValue{op: v.op, type: v.type, a: v.a, b: v.b, c: v.c, block: v.block,
                inputs: v.inputs, arguments: v.arguments, literal: v.literal, extent: v.extent,
                live: id != 0, mutable_reference: v.mutable_reference, effects: mir_op_effects(v.op)})
        }
        g.blocks.reserve(b.blocks.len)
        for block in *b.blocks {
            if block.origin <= -b.places.len || block.origin >= b.nodes.len || block.values.len > 8192 ||
            block.preheader < 0 || block.preheader >= b.blocks.len || block.value < 0 || block.value >= b.values.len {
                return false
            }
            g.blocks.push(MirBlock{term: block.term, value: block.value, yes: block.yes, no: block.no,
                preheader: block.preheader, code: block.values.take()})
        }
        for group in &b.phis {
            if group.len > 256 {
                return false
            }
            inputs: list[SsaInput]
            inputs.reserve(group.len)
            for input in &group {
                if input.predecessor < 0 || input.predecessor >= b.blocks.len || input.value < 0 || input.value >= b.values.len {
                    return false
                }
                inputs.push(input)
            }
            g.phis.push(inputs.take())
        }
        for group in &b.calls {
            if group.len > 8192 {
                return false
            }
            arguments: list[int]
            arguments.reserve(group.len)
            for value in &group {
                if value < 0 || value >= b.values.len {
                    return false
                }
                arguments.push(value)
            }
            g.calls.push(arguments.take())
        }
        for fact in &b.induction {
            if fact.value < 0 || fact.value >= b.values.len || fact.first < 0 || fact.first >= b.values.len ||
            fact.last < 0 || fact.last >= b.values.len || fact.guard < 0 || fact.guard >= b.blocks.len ||
            fact.body < 0 || fact.body >= b.blocks.len {return false}
        }
        g.induction = b.induction.take()
        for i, target in &scalar_meta.targets {
            p := target.procedure
            count := b.arity[i]
            if count < 0 || count > 8192 || !kc_ssa_valid_type(int(target.result)) {
                return false
            }
            entry := MirTarget{result: target.result, readonly: target.readonly,
                view_checked: kc_ob_read(2, p, 2) != 0, view_from: kc_vc_view_from(p, false)}
            for k in 0..count {
                param := hir_parameter_at(p, k)
                if !kc_ssa_valid_type(int(param)) {
                    return false
                }
                entry.arguments.push(param)
            }
            g.targets.push(entry.take())
        }
        if !mir_check(*g) {
            return false
        }
        for i in 1..g.blocks.len {
            b.blocks[i].reachable = g.blocks[i].reachable
        }
        mir_verified = g.take()
        return true
    }

    fun mir_limits(blocks, values, phis, calls, targets, params, result_type, inline_slots: int) -> bool =
    blocks >= 2 && blocks <= 256 && values >= 1 && values <= 8192 &&
    phis >= 0 && phis <= 8192 && calls >= 0 && calls <= 8192 && targets >= 0 && targets <= 8192 &&
    params >= 0 && params < values && inline_slots >= 0 && inline_slots <= MirInlineOwners &&
    kc_ssa_valid_type(result_type)

    fun mir_check(g: *MirGraph) -> bool {
        g.order.clear()
        g.dominators.clear()
        for block in *g.blocks {
            block.reachable = false
        }
        if !verify_structure(*g) {
            return false
        }
        for block in 1..g.blocks.len {
            if !g.blocks[block].reachable {
                continue
            }
            for id in &g.blocks[block].code {
                if !verify_instruction(g, id, block) {
                    return false
                }
            }
        }
        return verify_lifetimes(g) && verify_headers(g) && verify_view_returns(g)
    }

    fun mir_ready(procedure: int) -> bool = procedure == hir_owner && mir_verified.blocks.len >= 2

    fun kc_scalar_metric(branches: bool) -> int {
        n := 0
        for b in &mir_verified.blocks {
            if !b.reachable {
                continue
            }
            if branches {
                if b.term == SsaOp.Branch {
                    n += 1
                }
            } else {
                for id in &b.code {
                    v := mir_verified.values[id]
                    if v.live && (v.op == SsaOp.Load_Checked || v.op == SsaOp.Store_Checked) {
                        n += 1
                    }
                }
            }
        }
        return n
    }

