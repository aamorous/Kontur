    fun fixture_views() -> int {
        checks := 0
        g := fixture_graph(2, 2, 1, Ssa_Text_View)
        g.view_checked = true
        g.view_from = 1
        g.blocks[1] = {term: SsaOp.Return, value: 1, code: {1}}
        g.values[1] = {op: SsaOp.Param, type: Ssa_Text_View, block: 1, live: true}
        checks += fixture_expect(*g, true, "view return borrows its declared parameter")
        g.view_checked = false
        checks += fixture_expect(*g, false, "view return requires a checked contract")
        g.view_checked = true
        g.view_from = 0
        checks += fixture_expect(*g, false, "view return cannot omit its parameter origin")
        g.view_from = 2
        checks += fixture_expect(*g, false, "view return cannot name a missing parameter")

        g.view_from = 1
        g.calls.push({1})
        g.targets.push({result: Ssa_Text_View, arguments: {Ssa_Text_View}, view_checked: true, view_from: 1, readonly: true})
        g.values.push(MirValue{})
        g.values[2] = {op: SsaOp.Call, type: Ssa_Text_View, block: 1, live: true}
        g.blocks[1].code.push(2)
        g.blocks[1].value = 2
        checks += fixture_expect(*g, true, "view call propagates argument origins")
        g.targets[0].view_checked = false
        checks += fixture_expect(*g, false, "view call requires a checked callee")
        g.targets[0].view_checked = true
        g.targets[0].view_from = 2
        checks += fixture_expect(*g, false, "view call rejects a nonexistent argument origin")
        g.targets[0].view_from = 1
        g.targets[0].readonly = false
        checks += fixture_expect(*g, false, "borrowed view rejects an invalidating call")
        g.targets[0].view_from = 0
        g.view_from = 0
        checks += fixture_expect(*g, true, "static result remains independent of call effects")

        g.calls.clear()
        g.targets.clear()
        g.view_from = 1
        g.values[1].type = Ssa_Text
        g.values[1].mutable_reference = true
        g.values[2] = {op: SsaOp.Borrow_Text, type: Ssa_Text_View, a: 1, block: 1, live: true}
        checks += fixture_expect(*g, true, "view return borrows caller-owned text bytes")
        g.values.push(MirValue{})
        g.values[3] = {op: SsaOp.Text_Clear, a: 1, block: 1, live: true}
        g.blocks[1].code.push(3)
        checks += fixture_expect(*g, false, "view cannot survive text invalidation")
        g.values[1] = {op: SsaOp.Text_Empty, type: Ssa_Text, block: 1, live: true}
        g.values[3] = {op: SsaOp.Drop, a: 1, block: 1, live: true}
        g.params = 0
        g.view_from = 0
        checks += fixture_expect(*g, false, "view return cannot escape a dropped local owner")

        g = fixture_graph(5, 5, 3, Ssa_Text_View)
        g.view_checked = true
        g.view_from = 6
        g.values[1] = {op: SsaOp.Param, type: Ssa_Bool, block: 1, live: true}
        g.values[2] = {op: SsaOp.Param, type: Ssa_Text_View, literal: 1, block: 1, live: true}
        g.values[3] = {op: SsaOp.Param, type: Ssa_Text_View, literal: 2, block: 1, live: true}
        g.values[4] = {op: SsaOp.Phi, type: Ssa_Text_View, block: 4, live: true}
        g.phis.push({{predecessor: 2, value: 2}, {predecessor: 3, value: 3}})
        g.blocks[1] = {term: SsaOp.Branch, value: 1, yes: 2, no: 3, code: {1, 2, 3}}
        g.blocks[2] = {term: SsaOp.Jump, yes: 4}
        g.blocks[3] = {term: SsaOp.Jump, yes: 4}
        g.blocks[4] = {term: SsaOp.Return, value: 4, code: {4}}
        checks += fixture_expect(*g, true, "view phi unites both predecessor origins")
        g.view_from = 2
        checks += fixture_expect(*g, false, "view phi cannot conceal another origin")

        g = fixture_graph(2, 65, 64, Ssa_Text_View)
        g.view_checked = true
        g.view_from = u64(1) << 63
        g.blocks[1] = {term: SsaOp.Return, value: 64}
        for i in 1..=64 {
            g.blocks[1].code.push(i)
            g.values[i] = {op: SsaOp.Param, type: Ssa_Text_View, block: 1, literal: i - 1, live: true}
        }
        checks += fixture_expect(*g, true, "view origin preserves the sixty-fourth parameter bit")
        g.view_from = 1
        checks += fixture_expect(*g, false, "view origin checks the high parameter bit")
        return checks
    }

    fun fixture_view_loops() -> int {
        checks := 0
        g := fixture_graph(4, 3, 1, Ssa_Text_View)
        g.view_checked = true
        g.calls.push({})
        g.targets.push({result: Ssa_Text_View, view_checked: true, readonly: true})
        g.values[1] = {op: SsaOp.Param, type: Ssa_Bool, block: 1, live: true}
        g.values[2] = {op: SsaOp.Call, type: Ssa_Text_View, block: 2, live: true}
        g.blocks[1] = {term: SsaOp.Jump, yes: 2, code: {1}}
        g.blocks[2] = {term: SsaOp.Branch, value: 1, yes: 2, no: 3, code: {2}}
        g.blocks[3] = {term: SsaOp.Return, value: 2}
        checks += fixture_expect(*g, true, "view call yields an independent value on each backedge")
        g.blocks[2] = {term: SsaOp.Jump, yes: 3, code: {2}}
        checks += fixture_expect(*g, true, "view call returns a descriptor value")

        g = fixture_graph(4, 6, 3, Ssa_Text_View)
        g.view_checked = true
        g.view_from = 6
        g.calls.push({4, 3})
        g.targets.push({result: Ssa_Text_View, arguments: {Ssa_Text_View, Ssa_Text_View}, view_checked: true, view_from: 3, readonly: true})
        g.phis.push({{predecessor: 1, value: 2}, {predecessor: 2, value: 5}})
        g.values[1] = {op: SsaOp.Param, type: Ssa_Bool, block: 1, live: true}
        g.values[2] = {op: SsaOp.Param, type: Ssa_Text_View, block: 1, literal: 1, live: true}
        g.values[3] = {op: SsaOp.Param, type: Ssa_Text_View, block: 1, literal: 2, live: true}
        g.values[4] = {op: SsaOp.Phi, type: Ssa_Text_View, block: 2, live: true}
        g.values[5] = {op: SsaOp.Call, type: Ssa_Text_View, block: 2, live: true}
        g.blocks[1] = {term: SsaOp.Jump, yes: 2, code: {1, 2, 3}}
        g.blocks[2] = {term: SsaOp.Branch, value: 1, yes: 2, no: 3, code: {4, 5}}
        g.blocks[3] = {term: SsaOp.Return, value: 4}
        checks += fixture_expect(*g, true, "view phi joins entry and transitive backedge origins")
        g.view_from = 2
        checks += fixture_expect(*g, false, "view phi cannot hide a parameter introduced by a backedge call")
        g.view_from = 6
        g.targets[0].readonly = false
        checks += fixture_expect(*g, false, "view backedge does not bypass lifetime effect checks")
        return checks
    }
