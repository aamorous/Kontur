    // Vector plans are derived from verified MIR. Keep the original blocks
    // as the scalar tail and as the complete implementation on other targets.
    // Never coalesce checked arithmetic, effects, traps or scheduler polls.
    struct MirLanes {
        ready: bool
        index, limit, body, fold, update: int
    }

    fun mir_lanes_op(op: SsaOp) -> bool =
    op == SsaOp.Add || op == SsaOp.Sub || op == SsaOp.Mul ||
    op == SsaOp.Bit_And || op == SsaOp.Bit_Or || op == SsaOp.Bit_Xor

    fun mir_lanes_value(g: &MirGraph, plan: MirLanes, id: int) -> bool {
        v := g.values[id]
        return id != 0 && v.live && v.type == Ssa_Int && id != plan.fold &&
        id != plan.update && !c_pointer(v)
    }

    fun mir_lanes_plan(g: &MirGraph, loop: SsaInduction) -> MirLanes {
        if loop.inclusive || loop.guard == 0 || loop.body == 0 || loop.value == 0 {
            return {}
        }
        head := &g.blocks[loop.guard]
        body := &g.blocks[loop.body]
        first := head.preheader
        latch := body.yes
        if first == 0 || latch == 0 || head.term != SsaOp.Branch || head.yes != loop.body ||
        head.no == loop.body || body.term != SsaOp.Jump || body.code.len > 48 ||
        g.blocks[latch].term != SsaOp.Jump || g.blocks[latch].yes != loop.guard ||
        first == latch || !head.reachable || !body.reachable {
            return {}
        }
        test := g.values[head.value]
        index := g.values[loop.value]
        if test.op != SsaOp.Lt || test.a != loop.value || index.op != SsaOp.Phi ||
        index.type != Ssa_Int || index.block != loop.guard || !index.live ||
        g.values[test.b].block == loop.guard || g.values[test.b].type != Ssa_Int || c_pointer(g.values[test.b]) {
            return {}
        }
        start := g.values[c_phi(g, index, first)]
        next := c_phi(g, index, latch)
        step := g.values[next]
        if start.op != SsaOp.Integer || start.literal != 0 || step.op != SsaOp.Add ||
        step.a != loop.value || step.block != latch || g.values[step.b].op != SsaOp.Integer ||
        g.values[step.b].literal != 1 {
            return {}
        }
        for id in &g.blocks[latch].code {
            v := g.values[id]
            if v.live && id != next && v.op != SsaOp.Integer {
                return {}
            }
        }
        plan := MirLanes{index: loop.value, limit: test.b, body: loop.body}
        for id in &head.code {
            v := g.values[id]
            if !v.live || id == head.value || id == loop.value {
                continue
            }
            if v.op != SsaOp.Phi || v.type != Ssa_Int || plan.fold != 0 {
                return {}
            }
            update := c_phi(g, v, latch)
            add := g.values[update]
            if add.op != SsaOp.Add || add.block != loop.body || !add.live ||
            (add.a == id) == (add.b == id) {
                return {}
            }
            plan.fold = id
            plan.update = update
        }
        // Each accessed element is exactly base[i]. Read-only inputs may
        // alias. With any store all accesses must have the same base.
        base := 0
        different, writes := false, false
        for id in &body.code {
            v := g.values[id]
            if !v.live {
                continue
            }
            if v.op == SsaOp.Load || v.op == SsaOp.Store {
                owner := g.values[v.a]
                if owner.type != Ssa_Int_List || owner.op != SsaOp.Param ||
                c_pointer(owner) && !owner.header_stable || v.b != loop.value {
                    return {}
                }
                different = different || base != 0 && base != v.a
                base = v.a
                if v.op == SsaOp.Store {
                    writes = true
                    if !mir_lanes_value(g, plan, v.c) {
                        return {}
                    }
                }
                continue
            }
            if v.type != Ssa_Int {
                return {}
            }
            if v.op == SsaOp.Integer {
                continue
            }
            if id == plan.update {
                if !mir_lanes_value(g, plan, v.a == plan.fold ? v.b : v.a) {
                    return {}
                }
            } else if !mir_lanes_op(v.op) || !mir_lanes_value(g, plan, v.a) || !mir_lanes_value(g, plan, v.b) {
                return {}
            }
        }
        plan.ready = base != 0 && (!writes || !different) && (writes || plan.fold != 0)
        return plan
    }

    // Join an in-place map with an immediately following reduction. Both
    // kernels visit *the same* list at i. The second may not observe a
    // previous iteration, a different header or a modified outer scalar.
    fun mir_join_lanes(g: &MirGraph, a, b: SsaInduction) -> MirLanes {
        if a.guard == 0 || b.guard == 0 || a.guard == b.guard {
            return {}
        }
        first := &g.blocks[a.guard]
        bridge := first.no
        if bridge == 0 || bridge != g.blocks[b.guard].preheader || first.preheader == 0 ||
        g.blocks[bridge].term != SsaOp.Jump || g.blocks[bridge].yes != b.guard {
            return {}
        }
        left := mir_lanes_plan(g, a)
        right := mir_lanes_plan(g, b)
        if !left.ready || !right.ready || left.fold != 0 || right.fold == 0 {
            return {}
        }
        m := g.values[left.limit]
        n := g.values[right.limit]
        if left.limit != right.limit && !(m.op == SsaOp.Length && n.op == SsaOp.Length && m.a == n.a) {
            return {}
        }
        for i in 1..g.blocks.len {
            block := &g.blocks[i]
            if !block.reachable {
                continue
            }
            if (block.yes == bridge || block.no == bridge) && i != a.guard {
                return {}
            }
            if (block.yes == a.guard || block.no == a.guard) && i != first.preheader && i != g.blocks[left.body].yes {
                return {}
            }
        }
        if !mir_dominates(g, first.preheader, a.guard) || !mir_dominates(g, a.guard, bridge) {
            return {}
        }
        for id in &g.blocks[bridge].code {
            v := g.values[id]
            if v.live && v.op != SsaOp.Integer && v.op != SsaOp.Length && v.op != SsaOp.Copy {
                return {}
            }
        }
        base := 0
        for id in &g.blocks[left.body].code {
            v := g.values[id]
            if v.live && v.op == SsaOp.Store {
                base = v.a
            }
        }
        if base == 0 {
            return {}
        }
        for id in &g.blocks[right.body].code {
            v := g.values[id]
            if !v.live || v.op == SsaOp.Integer {
                continue
            }
            if v.op == SsaOp.Load {
                if v.a != base {
                    return {}
                }
                continue
            }
            if v.op == SsaOp.Store {
                return {}
            }
            for operand in & {v.a, v.b} {
                if operand == right.index || operand == right.fold || g.values[operand].block == right.body {
                    continue
                }
                if !verify_operand(g, operand, first.preheader, 0) {
                    return {}
                }
            }
        }
        return right
    }

    // Only the first loop writes, only the second reduces. Pairs therefore
    // cannot overlap. Do not change the proof backend or the scalar tails.
    fun mir_fused_lanes(g: &MirGraph, from, to: int, second: bool) -> MirLanes {
        if g.induction.len < 2 || g.blocks[to].preheader != from || cp_prove(hir_owner) {
            return {}
        }
        for outer in &g.induction {
            if outer.guard != to {
                continue
            }
            for other in &g.induction {
                if other.guard == 0 {
                    continue
                }
                left := second ? other : outer
                right := second ? outer : other
                if g.blocks[left.guard].no == g.blocks[right.guard].preheader {
                    pair := mir_join_lanes(g, left, right)
                    if pair.ready {
                        return pair
                    }
                }
            }
        }
        return {}
    }

    fun c_lane_operand(g: &MirGraph, plan: MirLanes, i, id: int) -> string {
        if id == plan.fold {
            return "pairs"
        }
        if id == plan.index {
            return "((KPair){{ (uint64_t)v{i}, (uint64_t)v{i} + 1 }})"
        }
        if g.values[id].block == plan.body {
            return "q{id}"
        }
        return "((KPair){{ (uint64_t)v{id}, (uint64_t)v{id} }})"
    }

    fun c_lane_body(out: *string, g: &MirGraph, plan: MirLanes, i, prior: int) -> int {
        last := prior
        for id in &g.blocks[plan.body].code {
            v := g.values[id]
            if !v.live {
                continue
            }
            if v.op == SsaOp.Load || v.op == SsaOp.Store {
                prefix := c_pointer(g.values[v.a]) ? "header" : "v"
                address := "&{prefix}{v.a}.data[v{i}]"
                // All addresses in a writable kernel use exactly base[i].
                // The joined reduction reads that same pair after its last store.
                if v.op == SsaOp.Load && last != 0 && g.values[last].a == v.a {
                    out.push("\t\tKPair q{id} = q{last};\n")
                } else if v.op == SsaOp.Load {
                    out.push("\t\tKPair q{id}; __builtin_memcpy(&q{id}, {address}, sizeof(KPair));\n")
                } else {
                    value := c_lane_operand(g, plan, i, v.c)
                    out.push("\t\tKPair q{id} = {value}; __builtin_memcpy({address}, &q{id}, sizeof(KPair));\n")
                }
                last = id
            } else if v.op == SsaOp.Integer {
                out.push("\t\tconst uint64_t t{id} = (uint64_t)")
                _ = c_plain(*out, v)
                out.push("; KPair q{id} = {{ t{id}, t{id} }};\n")
            } else {
                lhs := id == plan.update ? "pairs" : "KPair q{id}"
                a := c_lane_operand(g, plan, i, v.a)
                b := c_lane_operand(g, plan, i, v.b)
                out.push("\t\t{lhs} = {a} {c_infix(v.op)} {b};\n")
            }
        }
        return last
    }

    // Two adjacent i64 lanes. Only access memory using memcpy: no wider
    // alignment, type punning, padding or extra readable elements assumed.
    fun c_lane_loop(out: *string, g: &MirGraph, plan, next: MirLanes) {
        i, n := plan.index, plan.limit
        sum := next.ready ? next.fold : plan.fold
        if next.ready {
            out.push("v{next.index} = 0; v{next.fold} = 0; ")
        }
        out.push("\n#if (defined(__clang__) || defined(__GNUC__)) && !defined(__TINYC__) && !defined(__OPTIMIZE_SIZE__) && (defined(__SSE2__) || defined(__aarch64__) || defined(__wasm_simd128__))\n")
        out.push("\t{{ typedef uint64_t KPair __attribute__((vector_size(16)));\n")
        if sum != 0 {
            out.push("\tKPair pairs = {{ (uint64_t)v{sum}, 0 }};\n")
        }
        out.push("\tfor (; v{n} >= 2 && v{i} <= v{n} - 2; v{i} += 2) {{\n")
        last := c_lane_body(*out, g, plan, i, 0)
        if next.ready {
            _ = c_lane_body(*out, g, next, i, last)
        }
        out.push("\t}}\n")
        if sum != 0 {
            out.push("\tv{sum} = (int64_t)(pairs[0] + pairs[1]);\n")
        }
        if next.ready {
            out.push("\tv{next.index} = v{i};\n")
        }
        out.push("\t}}\n#endif\n\t")
    }

    fun c_vector_edge(out: *string, g: &MirGraph, from, to: int, fused: bool) {
        if fused || g.blocks[to].preheader != from || cp_prove(hir_owner) {
            return
        }
        for loop in &g.induction {
            if loop.guard == to {
                plan := mir_lanes_plan(g, loop)
                if plan.ready {
                    c_lane_loop(*out, g, plan, mir_fused_lanes(g, from, to, false))
                }
                return
            }
        }
    }
