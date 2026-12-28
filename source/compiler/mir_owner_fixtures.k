    fun fixture_inline() -> int {
        checks := 0
        g := fixture_graph(2, 4)
        g.inline_slots = 1
        g.blocks[1] = {term: SsaOp.Return, value: 2, code: {1, 2, 3}}
        g.values[1] = {op: SsaOp.List_Empty, type: Ssa_Int_List, block: 1, literal: 8, storage: 1, live: true}
        g.values[2] = {op: SsaOp.Integer, type: Ssa_Int, block: 1, live: true}
        g.values[3] = {op: SsaOp.Drop, block: 1, a: 1, live: true}
        checks += fixture_expect(*g, true, "ended inline owner")
        g.values[3].op = SsaOp.Length
        g.values[3].type = Ssa_Int
        g.values.push({op: SsaOp.Drop, block: 1, a: 1, live: true})
        g.blocks[1].code = {1, 2, 4, 3}
        checks += fixture_expect(*g, false, "owner used after drop")
        g.values[1].storage = 0
        g.values[1].literal = 0
        checks += fixture_expect(*g, false, "heap owner used after drop")
        g.values[1].storage = 1
        g.values[1].literal = 8
        g.values.push(MirValue{})
        g.values[3] = {op: SsaOp.List_Empty, type: Ssa_Int_List, block: 1, literal: 8, storage: 1, live: true}
        g.values[4] = {op: SsaOp.Drop, block: 1, a: 3, live: true}
        g.values[5] = {op: SsaOp.Drop, block: 1, a: 1, live: true}
        g.blocks[1].code = {1, 2, 3, 4, 5}
        checks += fixture_expect(*g, false, "overlapping inline owners")
        g.inline_slots = 2
        g.values[3].storage = 2
        checks += fixture_expect(*g, true, "independent inline owners")
        return checks
    }

    fun fixture_headers() -> int {
        checks := 0
        g := fixture_graph(2, 6, 2)
        g.blocks[1] = {term: SsaOp.Return, value: 4, code: {1, 2, 3, 4, 5}}
        g.values[1] = {op: SsaOp.Param, type: Ssa_Int_List, block: 1, live: true, mutable_reference: true, header_stable: true}
        g.values[2] = {op: SsaOp.Param, type: Ssa_Int, literal: 1, block: 1, live: true}
        g.values[3] = {op: SsaOp.Integer, type: Ssa_Int, block: 1, live: true}
        g.values[4] = {op: SsaOp.Load_Checked, type: Ssa_Int, block: 1, a: 1, b: 3, live: true}
        g.values[5] = {op: SsaOp.Store_Checked, block: 1, a: 1, b: 3, c: 2, live: true}
        checks += fixture_expect(*g, true, "stable borrowed header with element store")
        g.values[2].type = Ssa_Int_Ref
        g.values[2].mutable_reference = true
        g.values[5] = {op: SsaOp.Write_Ref, block: 1, a: 2, b: 4, live: true}
        checks += fixture_expect(*g, false, "stable header excludes reference writes")
        g.values[2].type = Ssa_Int
        g.values[2].mutable_reference = false
        g.values[4] = {op: SsaOp.Call, type: Ssa_Int, block: 1, live: true}
        g.values[5] = {op: SsaOp.Store_Checked, block: 1, a: 1, b: 3, c: 2, live: true}
        g.calls.push({2})
        g.targets.push({result: Ssa_Int, arguments: {Ssa_Int}})
        checks += fixture_expect(*g, false, "stable header excludes a store after a call")
        g.blocks[1].code = {1, 2, 3, 5, 4}
        checks += fixture_expect(*g, true, "stable header permits a call after the final store")
        g.blocks[1].code = {1, 2, 3, 4, 5}
        g.values[1].header_stable = false
        checks += fixture_expect(*g, true, "ordinary header permits calls")
        return checks
    }

    fun fixture_owners() -> int {
        checks := 0
        g := fixture_graph(2, 145)
        g.blocks[1] = {term: SsaOp.Return, value: 71}
        for i in 1..=70 {
            g.values[i] = {op: SsaOp.List_Empty, type: Ssa_Int_List, block: 1, live: true}
            g.blocks[1].code.push(i)
        }
        g.values[71] = {op: SsaOp.Integer, type: Ssa_Int, block: 1, live: true}
        g.blocks[1].code.push(71)
        g.values[72] = {op: SsaOp.Move, type: Ssa_Int_List, block: 1, a: 70, live: true}
        g.blocks[1].code.push(72)
        // Owner 70 is tracked in the second word. Enable this read below.
        g.values[144] = {op: SsaOp.Length, type: Ssa_Int, block: 1, a: 70}
        g.blocks[1].code.push(144)
        for i in 1..=70 {
            g.values[72 + i] = {op: SsaOp.Drop, block: 1, a: i, live: true}
            g.blocks[1].code.push(72 + i)
        }
        g.values[143] = {op: SsaOp.Drop, block: 1, a: 72, live: true}
        g.blocks[1].code.push(143)
        checks += fixture_expect(*g, true, "multiple owner bitset words")
        g.values[144].live = true
        checks += fixture_expect(*g, false, "moved owner in second bitset word")
        g.values[144].live = false
        g.values[143].live = false
        checks += fixture_expect(*g, false, "live owner on return")

        g = fixture_graph(5, 6)
        g.blocks[1] = {term: SsaOp.Branch, value: 2, yes: 2, no: 3, code: {1, 2, 3}}
        g.blocks[2] = {term: SsaOp.Jump, yes: 4, code: {4}}
        g.blocks[3] = {term: SsaOp.Jump, yes: 4}
        g.blocks[4] = {term: SsaOp.Return, value: 3, code: {5}}
        g.values[1] = {op: SsaOp.List_Empty, type: Ssa_Int_List, block: 1, live: true}
        g.values[2] = {op: SsaOp.Boolean, type: Ssa_Bool, block: 1, literal: 1, live: true}
        g.values[3] = {op: SsaOp.Integer, type: Ssa_Int, block: 1, live: true}
        g.values[4] = {op: SsaOp.Drop, block: 2, a: 1}
        g.values[5] = {op: SsaOp.Drop, block: 4, a: 1, live: true}
        checks += fixture_expect(*g, true, "same owner state at join")
        g.values[4].live = true
        checks += fixture_expect(*g, false, "different owner states at join")
        return checks
    }

    fun fixture_maps() -> int {
        checks := 0
        g := fixture_graph(2, 8, 2)
        map_type := SsaType(kc_ssa_map(ti_type(TcTypeKind.Map, builtins.int_id, builtins.int_id)))
        assert(kc_ssa_valid_type(int(map_type)))
        g.blocks[1] = {term: SsaOp.Return, value: 6, code: {1, 2, 3, 4, 5, 6, 7}}
        g.values[1] = {op: SsaOp.Param, type: map_type, block: 1, live: true, mutable_reference: true}
        g.values[2] = {op: SsaOp.Param, type: Ssa_Int, literal: 1, block: 1, live: true}
        g.values[3] = {op: SsaOp.Map_Slot, type: Ssa_Int_Ref, block: 1, a: 1, b: 2, live: true}
        g.values[4] = {op: SsaOp.Read_Ref, type: Ssa_Int, block: 1, a: 3, live: true}
        g.values[5] = {op: SsaOp.Integer, type: Ssa_Int, block: 1, literal: 1, live: true}
        g.values[6] = {op: SsaOp.Checked_Add, type: Ssa_Int, block: 1, a: 4, b: 5, live: true}
        g.values[7] = {op: SsaOp.Write_Ref, block: 1, a: 3, b: 6, live: true}
        checks += fixture_expect(*g, true, "map slot survives scalar arithmetic")
        g.values[1].mutable_reference = false
        checks += fixture_expect(*g, false, "map slot requires a mutable owner")
        g.values[1].mutable_reference = true
        g.values[3].literal = 1
        checks += fixture_expect(*g, false, "map slot rejects unexpected operands")
        g.values[3].literal = 0
        g.calls.push({2})
        g.targets.push({result: Ssa_Int, arguments: {Ssa_Int}})
        g.values[5] = {op: SsaOp.Call, type: Ssa_Int, block: 1, live: true}
        checks += fixture_expect(*g, false, "map slot cannot survive a call")
        g.values[5] = {op: SsaOp.Map_Clear, block: 1, a: 1, live: true}
        g.values[6].b = 2
        checks += fixture_expect(*g, false, "map slot cannot survive clear")
        return checks
    }
