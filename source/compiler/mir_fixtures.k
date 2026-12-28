    // Use the verifier's graph directly. Slot zero is reserved in both tables.
    fun fixture_graph(blocks, values, params: int = 0, result: SsaType = Ssa_Int) -> MirGraph {
        g := MirGraph{params: params, result: result}
        g.blocks.reserve(blocks)
        g.values.reserve(values)
        for _ in 0..blocks {
            g.blocks.push(MirBlock{})
        }
        for _ in 0..values {
            g.values.push(MirValue{})
        }
        return g
    }

    fun fixture_expect(g: *MirGraph, expected: bool, label: &string) -> int {
        for value in *g.values {
            value.effects = mir_op_effects(value.op)
        }
        valid := mir_limits(g.blocks.len, g.values.len, g.phis.len, g.calls.len, g.targets.len, g.params, int(g.result), g.inline_slots) && mir_check(*g)
        if valid != expected {
            panic("SSA verifier test failed: {label}")
        }
        return 1
    }

    fun fixture_scalars() -> int {
        checks := 0
        g := fixture_graph(2, 4, 1)
        g.blocks[1] = {term: SsaOp.Return, value: 3, code: {1, 2, 3}}
        g.values[1] = {op: SsaOp.Param, type: Ssa_Int, block: 1, live: true}
        g.values[2] = {op: SsaOp.Integer, type: Ssa_Int, block: 1, literal: 7, live: true}
        g.values[3] = {op: SsaOp.Add, type: Ssa_Int, block: 1, a: 1, b: 2, live: true}
        checks += fixture_expect(*g, true, "scalar graph")
        param := g.values[1]
        integer := g.values[2]
        g.values[1].op = SsaOp.Integer
        checks += fixture_expect(*g, false, "missing parameter definition")
        g.values[1] = param
        g.values[2] = param
        checks += fixture_expect(*g, false, "duplicate parameter definition")
        g.values[2] = integer
        g.blocks[1].code.push(3)
        checks += fixture_expect(*g, false, "duplicate instruction")
        g.blocks[1].code = {1, 2}
        checks += fixture_expect(*g, false, "missing instruction")
        g.blocks[1].code.push(3)
        g.values[3].block = 0
        checks += fixture_expect(*g, false, "wrong defining block")
        g.values[3].block = 1
        g.values[3].a = 7
        checks += fixture_expect(*g, false, "unknown operand")
        g.values[3].a = 1
        g.values[3].type = Ssa_Bool
        checks += fixture_expect(*g, false, "arithmetic type")
        g.values[3].type = Ssa_Int
        g.values[2] = {op: SsaOp.Copy, type: Ssa_Int, block: 1, a: 3, live: true}
        checks += fixture_expect(*g, false, "use before definition")
        g.values[2] = integer
        g.values[3].header_stable = true
        checks += fixture_expect(*g, false, "stable header on scalar")
        g.values[3].header_stable = false
        g.blocks[1].term = SsaOp.Jump
        g.blocks[1].yes = 1
        checks += fixture_expect(*g, true, "closed loop")
        g.phis.push({{predecessor: 1, value: 2}})
        g.values[2] = {op: SsaOp.Phi, type: Ssa_Int, block: 1, live: true}
        checks += fixture_expect(*g, false, "entry phi has no initial edge")
        g.values[2] = integer
        g.phis.clear()
        g.blocks[1].no = 1
        checks += fixture_expect(*g, false, "extra successor on jump")
        g.blocks[1].no = 0
        g.blocks[1].yes = 2
        checks += fixture_expect(*g, false, "unknown successor")
        g = fixture_graph(257, 4, 1)
        checks += fixture_expect(*g, false, "block count limit")
        g = fixture_graph(2, 8193, 1)
        checks += fixture_expect(*g, false, "value count limit")
        return checks
    }

    fun fixture_phi() -> int {
        checks := 0
        g := fixture_graph(5, 5, 1)
        g.phis.push({{predecessor: 2, value: 2}, {predecessor: 3, value: 3}})
        g.blocks[1] = {term: SsaOp.Branch, value: 1, yes: 2, no: 3, code: {1}}
        g.blocks[2] = {term: SsaOp.Jump, yes: 4, code: {2}}
        g.blocks[3] = {term: SsaOp.Jump, yes: 4, code: {3}}
        g.blocks[4] = {term: SsaOp.Return, value: 4, code: {4}}
        g.values[1] = {op: SsaOp.Param, type: Ssa_Bool, block: 1, live: true}
        g.values[2] = {op: SsaOp.Integer, type: Ssa_Int, block: 2, literal: 7, live: true}
        g.values[3] = {op: SsaOp.Integer, type: Ssa_Int, block: 3, literal: 11, live: true}
        g.values[4] = {op: SsaOp.Phi, type: Ssa_Int, block: 4, live: true}
        checks += fixture_expect(*g, true, "diamond phi")
        g.phis[0][1].predecessor = 2
        checks += fixture_expect(*g, false, "duplicate phi predecessor")
        g.phis[0] = {{predecessor: 2, value: 2}}
        checks += fixture_expect(*g, false, "missing phi predecessor")
        g.phis[0].push({predecessor: 3, value: 3})
        g.phis[0][0].value = 3
        checks += fixture_expect(*g, false, "sibling value does not dominate edge")
        g.phis[0][0].value = 2
        g.blocks[1].term = SsaOp.Jump
        g.blocks[1].no = 0
        g.phis[0][1].value = 999
        checks += fixture_expect(*g, true, "pruned phi edge")

        g = fixture_graph(4, 5, 1)
        g.blocks[1] = {term: SsaOp.Branch, value: 2, yes: 2, no: 3, code: {1, 2}}
        g.blocks[2] = {term: SsaOp.Return, value: 3, code: {3}}
        g.blocks[3] = {term: SsaOp.Return, value: 4, code: {4}}
        g.values[1] = {op: SsaOp.Param, type: Ssa_Option_Int, block: 1, live: true}
        g.values[2] = {op: SsaOp.Tag, type: Ssa_Bool, block: 1, a: 1, live: true}
        g.values[3] = {op: SsaOp.Payload, type: Ssa_Int, block: 2, a: 1, live: true}
        g.values[4] = {op: SsaOp.Integer, type: Ssa_Int, block: 3, live: true}
        checks += fixture_expect(*g, true, "guarded optional payload")
        g.values[3].op = SsaOp.Error
        checks += fixture_expect(*g, false, "optional has no error payload")
        g.values[3].op = SsaOp.Payload
        g.blocks[1].yes = 3
        g.blocks[1].no = 2
        checks += fixture_expect(*g, false, "payload on absence edge")
        return checks
    }

    fun fixture_calls() -> int {
        checks := 0
        g := fixture_graph(2, 4, 1)
        g.blocks[1] = {term: SsaOp.Return, value: 3, code: {1, 2, 3}}
        g.values[1] = {op: SsaOp.Param, type: Ssa_Int, block: 1, live: true}
        g.values[2] = {op: SsaOp.Integer, type: Ssa_Int, block: 1, literal: 7, live: true}
        g.values[3] = {op: SsaOp.Call, type: Ssa_Int, block: 1, live: true}
        g.calls.push({1, 2})
        g.targets.push({result: Ssa_Int, arguments: {Ssa_Int, Ssa_Int}})
        checks += fixture_expect(*g, true, "typed call")
        g.calls[0] = {1}
        checks += fixture_expect(*g, false, "call arity")
        g.calls[0] = {999, 2}
        checks += fixture_expect(*g, false, "call operand")
        g.calls[0][0] = 1
        g.targets[0].result = Ssa_Bool
        checks += fixture_expect(*g, false, "call result type")
        g.targets[0].result = Ssa_Int
        g.targets[0].arguments[0] = Ssa_Bool
        checks += fixture_expect(*g, false, "call parameter type")
        g.targets[0].arguments[0] = Ssa_Int
        g.values[3].arguments = 1
        checks += fixture_expect(*g, false, "unknown call operands")
        g.values[3].arguments = 0
        g.values[3].literal = 1
        checks += fixture_expect(*g, false, "unknown call target")
        return checks
    }
