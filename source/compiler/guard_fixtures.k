    // Enumerate both boundaries, both neighbours and both extremes independently
    // of the optimizer. A comparison is constant between adjacent boundaries.
    fun fixture_points(a, b: int) -> list[int] {
        points: list[int] = {-9223372036854775808, 0, 9223372036854775807}
        for value in & {a, b} {
            points.push(value)
            if value > -9223372036854775808 {
                points.push(value - 1)
            }
            if value < 9223372036854775807 {
                points.push(value + 1)
            }
        }
        return points
    }

    fun fixture_execute(g: &MirGraph, argument: int) -> int {
        id := 1
        for _ in 0..6 {
            block := &g.blocks[id]
            v := g.values[block.value]
            if block.term == SsaOp.Return {
                return v.literal
            }
            take := block.term == SsaOp.Jump || reference_compare(v.op, argument, g.values[v.b].literal)
            id = take ? block.yes : block.no
        }
        panic("unexpected guard cycle")
    }

    fun fixture_decision(block: &MirBlock, value, yes, no, mask: int) -> int {
        if mask == 1 || mask == 2 {
            assert(block.term == SsaOp.Jump && block.yes == (mask == 1 ? yes : no))
            assert(block.value == 0 && block.no == 0)
            return 1
        }
        assert(block.term == SsaOp.Branch && block.value == value)
        assert(block.yes == yes && block.no == no)
        return 0
    }

    fun fixture_guard(first, second: SsaOp, a, b, edge: int, samples: &list[int]) {
        yes := edge == 1 ? 5 : 2
        no := edge == 0 ? 5 : 2
        g := fixture_graph(6, 9, 1)
        g.blocks[1] = {term: SsaOp.Branch, value: 3, yes: yes, no: no, code: {1, 2, 3}}
        g.blocks[2] = {term: SsaOp.Branch, value: 5, yes: 3, no: 4, code: {4, 5}}
        g.values[1] = {op: SsaOp.Param, type: Ssa_Int, block: 1, live: true}
        g.values[2] = {op: SsaOp.Integer, type: Ssa_Int, block: 1, literal: a, live: true}
        g.values[3] = {op: first, type: Ssa_Bool, block: 1, a: 1, b: 2, live: true}
        g.values[4] = {op: SsaOp.Integer, type: Ssa_Int, block: 2, literal: b, live: true}
        g.values[5] = {op: second, type: Ssa_Bool, block: 2, a: 1, b: 4, live: true}
        for i in 3..6 {
            g.blocks[i] = {term: SsaOp.Return, value: i + 3, code: {i + 3}}
            g.values[i + 3] = {op: SsaOp.Integer, type: Ssa_Int, block: i, literal: (i + 3) * 10, live: true}
        }
        assert(mir_check(*g) == (edge != 2))
        // A same-target branch is malformed. Exercise the guard pass defensively
        // and do not infer either condition merely from arriving at block 2.
        if edge == 2 {
            for i in 1..5 {
                g.blocks[i].reachable = true
            }
        }

        entry, body: int
        expected: list[int]
        for x in &samples {
            condition := reference_compare(first, x, a)
            entry |= condition ? 1 : 2
            if (condition ? yes : no) == 2 {
                body |= reference_compare(second, x, b) ? 1 : 2
            }
            expected.push(fixture_execute(&g, x))
        }

        original: SsaBuilder
        for block in &g.blocks {
            original.blocks.push({term: block.term, value: block.value, yes: block.yes, no: block.no, reachable: block.reachable})
        }
        mir_guard_facts(*g)
        branches := fixture_decision(&g.blocks[1], 3, yes, no, entry)
        branches += fixture_decision(&g.blocks[2], 5, 3, 4, body)
        assert(branches == g.branches)
        if edge != 2 {
            assert(guard_replay(&g, &original))
            assert(mir_check(*g))
        }
        for i, x in &samples {
            if fixture_execute(&g, x) != expected[i] {
                panic("guard changed result: {int(first)} {a}, {int(second)} {b}, edge {edge}, x={x}")
            }
        }
        if edge == 1 && first == SsaOp.Eq && second == SsaOp.Eq && a == b {
            assert(g.blocks[2].term == SsaOp.Jump && g.blocks[2].yes == 4)
            g.blocks[2].yes = 3
            assert(!guard_replay(&g, &original))
            g.blocks[2].yes = 4
            mir_jump(*g, 1, false)
            assert(!guard_replay(&g, &original))
        }
    }

    fun verify_guard_facts() -> int {
        limits: list[int] = {-9223372036854775808, -9223372036854775807, -10, -1, 0, 1, 10, 9223372036854775806, 9223372036854775807}
        checks := 0
        for a in &limits {
            for b in &limits {
                samples := fixture_points(a, b)
                for first in int(SsaOp.Eq)..=int(SsaOp.Ge) {
                    for second in int(SsaOp.Eq)..=int(SsaOp.Ge) {
                        for edge in 0..3 {
                            fixture_guard(SsaOp(first), SsaOp(second), a, b, edge, &samples)
                            checks += 1
                        }
                    }
                }
            }
        }
        return checks
    }
