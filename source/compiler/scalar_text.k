    // Typed HIR and verified MIR use the same spelling for operations, source
    // positions and call targets. The text is also input to the build cache.
    struct ScalarTarget {
        procedure: int
        result: SsaType
        readonly: bool
    }

    struct ScalarChanges {
        folded, common, copies, dead, branches, bounds, hoisted, stores, drops, reused: int
    }

    struct ScalarMetadata {
        root, loops, buffers, specialized: int
        targets: list[ScalarTarget]
        texts: list[int]
        changes: ScalarChanges
    }

    scalar_meta: ScalarMetadata

    fun scalar_numeric_op(op: SsaOp, t: SsaType) -> string {
        if t == Ssa_F32 || t == Ssa_F64 {
            if op == SsaOp.Add {
                return "float.add"
            }
            if op == SsaOp.Sub {
                return "float.sub"
            }
            if op == SsaOp.Mul {
                return "float.mul"
            }
            if op == SsaOp.Neg {
                return "float.neg"
            }
        }
        return mir_op_label(op)
    }

    fun scalar_place_position(place: &TypedHirPlace) -> int {
        if place.symbol != 0 {
            return kc_ob_read(3, place.symbol, 5)
        }
        return hir_position(place.index_source)
    }

    fun scalar_origin(origin: int) -> int {
        if origin < 0 {
            return scalar_place_position(&ssa_pending.places[-origin])
        }
        return hir_position(ssa_pending.nodes[origin].source)
    }

    fun scalar_position(out, position, base: int) {
        line := kc_vs_read(4, position, 1)
        if base != 0 && line > 0 {
            line -= base - 1
        }
        cp_put(out, " @ \"")
        kc_cp_raw(out, kc_hg_path(position))
        cp_put(out, "\":{line}:{kc_vs_read(4, position, 2)}\n")
    }

    fun scalar_view(out: int) {
        from := kc_vc_view_from(hir_owner, false)
        cp_put(out, "  view.result checked={kc_ob_read(2, hir_owner, 2)} from={from}\n")
    }

    fun scalar_call(out: int, op: SsaOp, index: int) {
        target := scalar_meta.targets[index]
        p := target.procedure
        cp_put(out, " @")
        kc_cp_raw(out, kc_hg_identity(p))
        if op == SsaOp.Procedure_Address {
            return
        }
        if target.result == Ssa_Text_View {
            cp_put(out, " view.checked={kc_ob_read(2, p, 2)} view.from={kc_vc_view_from(p, false)}")
        }
        cp_put(out, target.readonly ? " readonly=1" : " readonly=0")
    }

    fun scalar_hints(out: int, op: SsaOp, literal: int) {
        if literal != 0 {
            if op == SsaOp.List_Empty {
                cp_put(out, " inline.capacity={literal}")
            }
            if op == SsaOp.Load_Checked || op == SsaOp.Store_Checked {
                cp_put(out, " bounds.proven")
            }
        }
    }

    fun kc_scalar_hir_text(out, base: int) {
        cp_put(out, "  result {ir_spelling(ssa_pending.result)} root {scalar_meta.root}\n")
        if ssa_pending.result == Ssa_Text_View {
            scalar_view(out)
        }
        for i in 1..ssa_pending.places.len {
            place := &ssa_pending.places[i]
            p := place.value
            role := i <= ssa_pending.params ? "arg" : "local"
            name := place.symbol != 0 ? cp_escape(tc_text(4, place.symbol)) : "$index"
            cp_put(out, "  place {i} {role} {ir_spelling(p.type)} \"{name}\"")
            if p.extent != 0 {
                cp_put(out, " extent {p.extent}")
            }
            if p.mutable_reference {
                cp_put(out, " mutable")
            }
            if p.owned {
                cp_put(out, " owned")
            }
            scalar_position(out, scalar_place_position(place), base)
        }
        for i in 1..ssa_pending.nodes.len {
            n := ssa_pending.nodes[i].value
            op := n.op
            cp_put(out, "  {i} {scalar_numeric_op(op, n.type)} {ir_spelling(n.type)} {n.a} {n.b} {n.c} next {n.next}")
            if op == SsaOp.Integer || op == SsaOp.Boolean || op == SsaOp.Float_Bits {
                cp_put(out, " = {n.literal}")
            }
            if op == SsaOp.Argument {
                cp_put(out, " param {n.literal}")
            }
            scalar_hints(out, op, n.literal)
            if n.hint != 0 {
                cp_put(out, " reserve.place={n.hint} reserve.bytes={ListReserveBytes}")
            }
            if op == SsaOp.Procedure_Address || op == SsaOp.Call || op == SsaOp.Task_Start {
                scalar_call(out, op, n.literal)
            }
            if n.loop != 0 {
                cp_put(out, " loop {n.loop}")
            }
            if n.schedule {
                cp_put(out, " schedule")
            }
            if op == SsaOp.For_Range {
                cp_put(out, " iterator {n.place}")
                if n.literal != 0 {
                    cp_put(out, " inclusive")
                }
            } else if n.place != 0 {
                cp_put(out, " bind {n.place}")
            }
            if op == SsaOp.Case && n.literal != 0 {
                cp_put(out, n.literal == 1 ? " ok" : " fail")
            }
            if op == SsaOp.Pattern && n.b != 0 {
                cp_put(out, n.literal != 0 ? " inclusive" : " exclusive")
            }
            if op == SsaOp.Propagate && n.literal != 0 {
                cp_put(out, " propagate-error")
            }
            scalar_position(out, scalar_origin(i), base)
        }
    }

    fun scalar_changes(g: &MirGraph) -> ScalarChanges {
        result := ScalarChanges{folded: g.folded, common: g.common, copies: g.copies, branches: g.branches,
            bounds: g.bounds, reused: g.inline_owners - g.inline_slots}
        for i in 1..g.values.len {
            before := ssa_pending.values[i]
            after := g.values[i]
            if !after.live {
                result.dead += 1
            }
            if before.block != after.block {
                result.hoisted += 1
            }
            if after.discarded {
                result.stores += 1
            }
            if before.op == SsaOp.Drop && after.op == SsaOp.End_Lifetime {
                result.drops += 1
            }
        }
        return result
    }

    fun ir_effects_text(out, effects: int) {
        if (effects & MEMORY_READ) != 0 {
            cp_put(out, " !read")
        }
        if (effects & MEMORY_WRITE) != 0 {
            cp_put(out, " !write")
        }
        if (effects & MEMORY_CALL) != 0 {
            cp_put(out, " !call")
        }
        if (effects & MEMORY_PANIC) != 0 {
            cp_put(out, " !panic")
        }
        if (effects & MEMORY_LIFETIME) != 0 {
            cp_put(out, " !lifetime")
        }
        if (effects & MEMORY_SCHEDULE) != 0 {
            cp_put(out, " !schedule")
        }
    }

    fun scalar_mir_value(out: int, g: &MirGraph, block, id, base: int) {
        v := g.values[id]
        op := v.op
        cp_put(out, "    %{id}: {ir_spelling(v.type)} = {scalar_numeric_op(op, v.type)}")
        if mir_constant(&v) || op == SsaOp.Float_Bits || op == SsaOp.Param {
            cp_put(out, " {v.literal}")
        } else if op == SsaOp.Procedure_Address {
            scalar_call(out, op, v.literal)
        } else if op == SsaOp.Call || op == SsaOp.List_Make || op == SsaOp.Call_Indirect || op == SsaOp.Task_Start {
            if op == SsaOp.Call_Indirect {
                cp_put(out, " %{v.a}")
            }
            if op == SsaOp.Call || op == SsaOp.Task_Start {
                scalar_call(out, op, v.literal)
            }
            for i, arg in &g.calls[v.arguments] {
                if i > 0 {
                    cp_put(out, ",")
                }
                cp_put(out, " %{arg}")
            }
        } else if op == SsaOp.Phi {
            for input in &g.phis[v.inputs] {
                pred := &g.blocks[input.predecessor]
                if pred.reachable && verify_edge(pred, block) {
                    cp_put(out, " [b{input.predecessor}, %{input.value}]")
                }
            }
        } else if v.a != 0 {
            cp_put(out, " %{v.a}")
            if v.b != 0 {
                cp_put(out, ", %{v.b}")
            }
            if v.c != 0 {
                cp_put(out, ", %{v.c}")
            }
        }
        if op == SsaOp.Field_Get || op == SsaOp.Field_Put || op == SsaOp.Field_Address {
            cp_put(out, " field {v.literal}")
        }
        if op == SsaOp.Tagged_Make {
            cp_put(out, v.literal != 0 ? " present" : " absent")
        }
        if op == SsaOp.Tagged_Take {
            cp_put(out, v.literal != 0 ? " error" : " value")
        }
        if op == SsaOp.Param && v.extent != 0 {
            cp_put(out, " extent {v.extent}")
        }
        if op == SsaOp.List_Empty {
            scalar_hints(out, op, v.literal)
        }
        if v.storage != 0 {
            cp_put(out, " storage.slot={v.storage}")
        }
        if v.header_stable {
            cp_put(out, " header.stable")
        }
        if op != SsaOp.List_Empty {
            scalar_hints(out, op, v.literal)
        }
        if op == SsaOp.List_Hint {
            cp_put(out, " budget.bytes={v.literal}")
        }
        ir_effects_text(out, mir_op_effects(op))
        scalar_position(out, scalar_origin(ssa_pending.values[id].origin), base)
    }

    fun scalar_mir_text(out: int, g: &MirGraph, base: int, summary: ScalarChanges) {
        if g.result == Ssa_Text_View {
            scalar_view(out)
        }
        if g.inline_slots != 0 {
            cp_put(out, "  storage.inline capacity=8 slots={g.inline_slots} reused={summary.reused}\n")
        }
        for i in 1..g.blocks.len {
            b := &g.blocks[i]
            if !b.reachable {
                continue
            }
            cp_put(out, "  block b{i}\n")
            for id in &b.code {
                if g.values[id].live {
                    scalar_mir_value(out, g, i, id, base)
                }
            }
            if b.term == SsaOp.Jump {
                cp_put(out, "    jump b{b.yes}")
            } else if b.term == SsaOp.Branch {
                cp_put(out, "    branch %{b.value} b{b.yes} b{b.no}")
            } else if b.value != 0 {
                cp_put(out, "    return %{b.value}")
            } else {
                cp_put(out, "    return")
            }
            scalar_position(out, scalar_origin(ssa_pending.blocks[i].origin), base)
        }
        cp_put(out, "  passes folded={summary.folded} common={summary.common} copies={summary.copies} dead={summary.dead}")
        cp_put(out, " branches={summary.branches} bounds={summary.bounds} hoisted={summary.hoisted} stores={summary.stores} drops={summary.drops}\n")
    }

    fun kc_scalar_mir_text(out, base: int, optimized: bool) {
        if optimized {
            scalar_mir_text(out, &mir_verified, base, scalar_meta.changes)
        } else {
            scalar_mir_text(out, &mir_verified, base, ScalarChanges{})
        }
    }
