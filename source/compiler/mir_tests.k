    fun verify_memory_expect(g: &MirGraph, id: int, expected: bool) -> int {
        assert(verify_instruction(g, id, 1) == expected)
        return 1
    }

    // Exercise malformed storage operations without the frontend or a C ABI.
    // Only projection addresses may name this storage; the owners are external.
    fun kc_verify_memory_records() -> int {
        ssa_begin_types()
        memory := SsaType(int(Ssa_Type_Count) + 1)
        ssa_fields.push(Ssa_No_Type)
        ssa_fields.push(Ssa_Int)
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Record_Memory, first: 0, count: 2})
        ref := ssa_reference(memory)
        g := MirGraph{params: 1, result: Ssa_Int}
        g.blocks.push(MirBlock{})
        g.blocks.push(MirBlock{code: {1, 2, 3}, term: SsaOp.Return, value: 3})
        g.values.push(MirValue{})
        g.values.push(MirValue{op: SsaOp.Param, type: ref, block: 1, live: true, mutable_reference: true})
        g.values.push(MirValue{op: SsaOp.Field_Address, type: Ssa_Int_Ref, a: 1, literal: 1, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Read_Ref, type: Ssa_Int, a: 2, block: 1, live: true})
        assert(verify_structure(*g))
        checks := verify_memory_expect(&g, 1, true) + verify_memory_expect(&g, 2, true) + verify_memory_expect(&g, 3, true)
        field := g.values[2]
        for index in & {
            -1, 0, 2
        } {
            g.values[2].literal = index
            checks += verify_memory_expect(&g, 2, false)
        }
        g.values[2] = field
        g.values[2].type = Ssa_Bool_Ref
        checks += verify_memory_expect(&g, 2, false)
        g.values[2] = field
        g.values[1].mutable_reference = false
        checks += verify_memory_expect(&g, 2, false)
        checks += verify_memory_expect(&g, 3, false)
        g.values[1].mutable_reference = true
        g.values[1].type = memory
        checks += verify_memory_expect(&g, 1, false)
        g.values[1].type = ref
        for op in & {
            SsaOp.Record_Zero, SsaOp.Copy, SsaOp.Field_Get, SsaOp.Field_Put
        } {
            g.values[2] = MirValue{op: op, type: memory, a: 1, block: 1, live: true}
            checks += verify_memory_expect(&g, 2, false)
        }
        g.values[2] = MirValue{op: SsaOp.Read_Ref, type: memory, a: 1, block: 1, live: true}
        checks += verify_memory_expect(&g, 2, false)
        g.values[2] = MirValue{op: SsaOp.Write_Ref, a: 1, b: 3, block: 1, live: true}
        checks += verify_memory_expect(&g, 2, false)
        for op in & {
            SsaOp.Drop, SsaOp.Move, SsaOp.Clone
        } {
            g.values[2] = MirValue{op: op, type: ref, a: 1, block: 1, live: true}
            checks += verify_memory_expect(&g, 2, false)
        }
        g.values[2] = field
        read_ref := ssa_reference(memory, readonly: true)
        read_int := ssa_reference(Ssa_Int, readonly: true)
        g.values[1].type = read_ref
        g.values[1].mutable_reference = false
        g.values[2].type = read_int
        checks += verify_memory_expect(&g, 1, true) + verify_memory_expect(&g, 2, true) + verify_memory_expect(&g, 3, true)
        g.values[2].type = Ssa_Int_Ref
        checks += verify_memory_expect(&g, 2, false)
        g.values[2].type = read_int
        g.values[1].mutable_reference = true
        checks += verify_memory_expect(&g, 1, false)
        g.values[1].mutable_reference = false
        g.values[3] = MirValue{op: SsaOp.Write_Ref, a: 2, b: 3, block: 1, live: true}
        checks += verify_memory_expect(&g, 3, false)
        g.values[3] = MirValue{op: SsaOp.Read_Ref, type: memory, a: 1, block: 1, live: true}
        checks += verify_memory_expect(&g, 3, false)
        g.values[2].type = ssa_reference(Ssa_Bool, readonly: true)
        checks += verify_memory_expect(&g, 2, false)
        g.values[2].type = read_int
        g.values[2].literal = 0
        checks += verify_memory_expect(&g, 2, false)
        g.values[2].literal = 1
        g.targets.push(MirTarget{arguments: {read_int}})
        g.calls.push({2})
        g.values[3] = MirValue{op: SsaOp.Call, a: 0, arguments: 0, literal: 0, block: 1, live: true}
        checks += verify_memory_expect(&g, 3, true)
        g.targets[0].arguments[0] = Ssa_Int_Ref
        checks += verify_memory_expect(&g, 3, false)
        ssa_begin_types()
        return checks + mir_verify_rewrites() + rg_verify_numbers()
    }

    fun kc_verify_record_lists() -> int {
        ssa_begin_types()
        memory := SsaType(int(Ssa_Type_Count) + 1)
        ssa_fields.push(Ssa_Bool_List)
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Record_Memory, first: 0, count: 1})
        borrow := ssa_reference(memory, readonly: true)
        list_ref := ssa_reference(Ssa_Bool_List, readonly: true)
        g := MirGraph{params: 1, result: Ssa_Bool}
        g.blocks.push(MirBlock{})
        g.blocks.push(MirBlock{code: {1, 2, 3, 4, 5, 6}, term: SsaOp.Return, value: 4})
        g.values.push(MirValue{})
        g.values.push(MirValue{op: SsaOp.Param, type: borrow, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Field_Address, type: list_ref, a: 1, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Integer, type: Ssa_Int, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Field_List_Load, type: Ssa_Bool, a: 2, b: 3, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Field_List_Length, type: Ssa_Int, a: 2, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Field_List_Store, a: 2, b: 3, c: 4, block: 1, live: true})
        assert(verify_structure(*g))
        checks := verify_memory_expect(&g, 2, true) + verify_memory_expect(&g, 4, true) + verify_memory_expect(&g, 5, true)
        load := g.values[4]
        for op in & {
            SsaOp.Load, SsaOp.Load_Checked, SsaOp.Read_Ref, SsaOp.Move, SsaOp.Clone, SsaOp.Drop
        } {
            g.values[4].op = op
            checks += verify_memory_expect(&g, 4, false)
        }
        g.values[4] = load
        g.values[4].literal = 1
        checks += verify_memory_expect(&g, 4, false)
        g.values[4] = load
        g.values[4].b = 1
        checks += verify_memory_expect(&g, 4, false)
        g.values[4] = load
        g.targets.push(MirTarget{result: Ssa_Bool, arguments: {list_ref}})
        g.calls.push({2})
        g.values[4] = MirValue{op: SsaOp.Call, type: Ssa_Bool, block: 1, live: true}
        checks += verify_memory_expect(&g, 4, false)
        g.values[4] = load
        g.values[1].type = list_ref
        checks += verify_memory_expect(&g, 1, false)
        g.values[1].type = borrow
        checks += verify_memory_expect(&g, 6, false)
        g.values[2].type = ssa_reference(Ssa_Bool_List)
        checks += verify_memory_expect(&g, 2, false)
        g.values[1].type = ssa_reference(memory)
        g.values[1].mutable_reference = true
        checks += verify_memory_expect(&g, 2, true) + verify_memory_expect(&g, 6, true)
        g.values[6].c = 3
        checks += verify_memory_expect(&g, 6, false)
        g.values[6].c = 4
        g.values[6].literal = 1
        checks += verify_memory_expect(&g, 6, false)
        mutable_list := ssa_reference(Ssa_Bool_List)
        for op in & {
            SsaOp.List_Reserve, SsaOp.List_Clear, SsaOp.List_Push
        } {
            operand := op == SsaOp.List_Reserve ? 3 : op == SsaOp.List_Push ? 4 : 0
            g.values[6] = MirValue{op: op, a: 2, b: operand, block: 1, live: true}
            g.values[2].type = mutable_list
            checks += verify_memory_expect(&g, 6, true)
            g.values[2].type = list_ref
            checks += verify_memory_expect(&g, 6, false)
        }
        g.values[5] = MirValue{op: SsaOp.Clone, type: Ssa_Bool_List, a: 2, block: 1, live: true}
        checks += verify_memory_expect(&g, 5, true)
        g.values[5].type = Ssa_Int_List
        checks += verify_memory_expect(&g, 5, false)
        g.values[2].type = mutable_list
        g.values[5] = MirValue{op: SsaOp.List_Empty, type: Ssa_Bool_List, block: 1, live: true}
        g.values[6] = MirValue{op: SsaOp.Field_List_Replace, a: 2, b: 5, block: 1, live: true}
        checks += verify_memory_expect(&g, 5, true) + verify_memory_expect(&g, 6, true)
        g.values[5].literal = 8
        checks += verify_memory_expect(&g, 6, false)
        g.values[5].literal = 0
        g.values[2].type = list_ref
        checks += verify_memory_expect(&g, 6, false)
        g.values[2].type = ssa_reference(Ssa_Bool_List)
        g.values[6].b = 3
        checks += verify_memory_expect(&g, 6, false)
        g.values[6].b = 5
        assert(verify_lifetimes(&g))
        replacement := g.values[6]
        g.values.push(replacement)
        g.blocks[1].code.push(7)
        assert(!verify_lifetimes(&g))
        checks += 2
        ssa_begin_types()
        return checks
    }

    fun kc_verify_local_records() -> int {
        ssa_begin_types()
        memory := SsaType(int(Ssa_Type_Count) + 1)
        ssa_fields.push(Ssa_Int_List)
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Record_Memory, first: 0, count: 1})
        reference := ssa_reference(memory)
        list_ref := ssa_reference(Ssa_Int_List, readonly: true)
        g := MirGraph{result: Ssa_Int}
        g.blocks.push(MirBlock{})
        g.blocks.push(MirBlock{code: {1, 2, 3, 4}, term: SsaOp.Return, value: 3})
        g.values.push(MirValue{})
        g.values.push(MirValue{op: SsaOp.Record_Local, type: reference, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Field_Address, type: list_ref, a: 1, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Field_List_Length, type: Ssa_Int, a: 2, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Drop, a: 1, block: 1, live: true})
        assert(verify_structure(*g))
        checks := 0
        for id in 1..5 {
            checks += verify_memory_expect(&g, id, true)
        }
        assert(verify_lifetimes(&g))
        g.blocks[1].code = {1, 2, 4, 3}
        assert(!verify_lifetimes(&g))
        g.blocks[1].code = {1, 2, 3, 4}
        g.result = reference
        g.blocks[1].value = 1
        assert(!verify_lifetimes(&g))
        ssa_fields[0] = Ssa_Int_Array
        checks += verify_memory_expect(&g, 1, false)
        ssa_begin_types()
        return checks + 3
    }

    fun kc_verify_record_transfers() -> int {
        ssa_begin_types()
        memory := SsaType(int(Ssa_Type_Count) + 1)
        ssa_fields.push(Ssa_Int_List)
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Record_Memory, first: 0, count: 1})
        reference := ssa_reference(memory)
        list_ref := ssa_reference(Ssa_Int_List, readonly: true)
        g := MirGraph{result: Ssa_Int}
        g.blocks.push(MirBlock{})
        g.blocks.push(MirBlock{code: {1, 2, 3, 4, 5, 6, 7}, term: SsaOp.Return, value: 4})
        g.values.push(MirValue{})
        g.values.push(MirValue{op: SsaOp.Record_Local, type: reference, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Record_Local, type: reference, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Field_Address, type: list_ref, a: 1, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Field_List_Length, type: Ssa_Int, a: 3, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Record_Replace, a: 2, b: 1, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Drop, a: 1, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Drop, a: 2, block: 1, live: true})
        assert(verify_structure(*g))
        checks := verify_memory_expect(&g, 5, true)
        g.values[5].b = 2
        checks += verify_memory_expect(&g, 5, false)
        g.values[5].b = 1
        g.values[1].op = SsaOp.Param
        checks += verify_memory_expect(&g, 5, false)
        g.values[1].op = SsaOp.Record_Local
        assert(verify_lifetimes(&g))
        g.blocks[1].code = {1, 2, 3, 5, 4, 6, 7}
        assert(!verify_lifetimes(&g))
        g.blocks[1].code = {1, 2, 3, 4, 5, 5, 6, 7}
        assert(!verify_lifetimes(&g))
        ssa_begin_types()
        return checks + 3
    }

    fun kc_verify_record_returns() -> int {
        ssa_begin_types()
        memory := SsaType(int(Ssa_Type_Count) + 1)
        owner := SsaType(int(Ssa_Type_Count) + 2)
        ssa_fields.push(Ssa_Int_List)
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Record_Memory, first: 0, count: 1})
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Owned_Record, payload: memory})
        reference := ssa_reference(memory)
        g := MirGraph{result: owner}
        g.blocks.push(MirBlock{})
        g.blocks.push(MirBlock{code: {1, 2, 3}, term: SsaOp.Return, value: 2})
        g.values.push(MirValue{})
        g.values.push(MirValue{op: SsaOp.Record_Local, type: reference, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Record_Take, type: owner, a: 1, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Drop, a: 1, block: 1, live: true})
        assert(verify_structure(*g))
        checks := verify_memory_expect(&g, 2, true)
        g.values[2].type = reference
        checks += verify_memory_expect(&g, 2, false)
        g.values[2].type = owner
        g.values[1].op = SsaOp.Param
        checks += verify_memory_expect(&g, 2, false)
        g.values[1].op = SsaOp.Record_Local
        assert(verify_lifetimes(&g))
        g.values.push(MirValue{op: SsaOp.Drop, a: 2, block: 1, live: true})
        g.blocks[1].code.push(4)
        assert(!verify_lifetimes(&g))
        readonly := ssa_reference(memory, readonly: true)
        borrowed: MirGraph
        borrowed.blocks.push(MirBlock{})
        borrowed.blocks.push(MirBlock{code: {1, 2, 3, 4}, term: SsaOp.Return})
        borrowed.values.push(MirValue{})
        borrowed.values.push(MirValue{op: SsaOp.Record_Local, type: reference, block: 1, live: true})
        borrowed.values.push(MirValue{op: SsaOp.Record_Borrow, type: readonly, a: 1, block: 1, live: true})
        borrowed.values.push(MirValue{op: SsaOp.Call, block: 1, live: true})
        borrowed.values.push(MirValue{op: SsaOp.Drop, a: 1, block: 1, live: true})
        borrowed.targets.push(MirTarget{arguments: {readonly}})
        borrowed.calls.push({2})
        assert(verify_structure(*borrowed))
        assert(verify_lifetimes(&borrowed))
        checks += verify_memory_expect(&borrowed, 2, true) + verify_memory_expect(&borrowed, 3, true)
        borrowed.values[2].type = ssa_reference(Ssa_Int, readonly: true)
        checks += verify_memory_expect(&borrowed, 2, false)
        borrowed.values[2].type = readonly
        borrowed.blocks[1].code = {1, 2, 4, 3}
        borrowed.order.clear()
        assert(verify_structure(*borrowed))
        assert(!verify_lifetimes(&borrowed))
        borrowed.result = readonly
        borrowed.blocks[1].value = 2
        borrowed.blocks[1].code = {1, 2, 3, 4}
        borrowed.order.clear()
        assert(verify_structure(*borrowed))
        assert(!verify_lifetimes(&borrowed))
        ssa_begin_types()
        return checks + 5
    }

    fun kc_verify_tagged_owners() -> int {
        ssa_begin_types()
        t := SsaType(int(Ssa_Type_Count) + 1)
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Owned_Tagged, payload: Ssa_Int_List, error_type: Ssa_Int})
        g := MirGraph{result: t}
        g.blocks.push(MirBlock{})
        g.blocks.push(MirBlock{code: {1, 2}, term: SsaOp.Return, value: 2})
        g.values.push(MirValue{})
        g.values.push(MirValue{op: SsaOp.List_Empty, type: Ssa_Int_List, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Tagged_Make, type: t, a: 1, literal: 1, block: 1, live: true})
        assert(verify_structure(*g))
        assert(verify_lifetimes(&g))
        checks := verify_memory_expect(&g, 2, true)
        g.values[2].literal = 0
        checks += verify_memory_expect(&g, 2, false)
        g.values[2].literal = 1
        g.values[1].literal = 8
        checks += verify_memory_expect(&g, 2, false)
        g.values[1].literal = 0
        g.values.push(g.values[2])
        g.blocks[1].code.push(3)
        g.order.clear()
        assert(verify_structure(*g))
        assert(!verify_lifetimes(&g))
        take := MirGraph{result: Ssa_Int}
        take.blocks.push(MirBlock{})
        take.blocks.push(MirBlock{code: {1, 2, 3}, term: SsaOp.Branch, value: 3, yes: 2, no: 3})
        take.blocks.push(MirBlock{code: {4, 5, 6, 7}, term: SsaOp.Return, value: 7})
        take.blocks.push(MirBlock{code: {8, 9}, term: SsaOp.Return, value: 8})
        take.values.push(MirValue{})
        take.values.push(g.values[1])
        take.values.push(g.values[2])
        take.values.push(MirValue{op: SsaOp.Tag, type: Ssa_Bool, a: 2, block: 1, live: true})
        take.values.push(MirValue{op: SsaOp.Tagged_Take, type: Ssa_Int_List, a: 2, block: 2, live: true})
        take.values.push(MirValue{op: SsaOp.Drop, a: 4, block: 2, live: true})
        take.values.push(MirValue{op: SsaOp.Drop, a: 2, block: 2, live: true})
        take.values.push(MirValue{op: SsaOp.Integer, type: Ssa_Int, block: 2, live: true})
        take.values.push(MirValue{op: SsaOp.Error, type: Ssa_Int, a: 2, block: 3, live: true})
        take.values.push(MirValue{op: SsaOp.Drop, a: 2, block: 3, live: true})
        assert(verify_structure(*take))
        assert(verify_lifetimes(&take))
        assert(verify_instruction(&take, 4, 2))
        assert(verify_instruction(&take, 8, 3))
        take.blocks[1].yes = 3
        take.blocks[1].no = 2
        assert(!verify_instruction(&take, 4, 2))
        assert(!verify_instruction(&take, 8, 3))
        take.blocks[1].yes = 2
        take.blocks[1].no = 3
        stale := take.clone()
        stale.values.push(MirValue{op: SsaOp.Integer, type: Ssa_Int, block: 2, live: true})
        stale.values.push(MirValue{op: SsaOp.Tagged_Make, type: t, a: 10, block: 2, live: true})
        stale.values.push(MirValue{op: SsaOp.Write, a: 2, b: 11, block: 2, live: true})
        stale.blocks[2].code = {10, 11, 12, 4, 5, 6, 7}
        stale.order.clear()
        assert(verify_structure(*stale))
        assert(verify_lifetimes(&stale))
        assert(!verify_instruction(&stale, 4, 2))
        take.values.push(take.values[4])
        take.blocks[2].code = {4, 10, 5, 6, 7}
        take.order.clear()
        assert(verify_structure(*take))
        assert(!verify_lifetimes(&take))
        ssa_aggregates[0].error_type = Ssa_Int_List
        assert(!verify_instruction(&take, 8, 3))
        take.values[8] = MirValue{op: SsaOp.Tagged_Take, type: Ssa_Int_List, a: 2, literal: 1, block: 3, live: true}
        assert(verify_instruction(&take, 8, 3))
        take.values[8].literal = 0
        assert(!verify_instruction(&take, 8, 3))
        ssa_aggregates[0].error_type = Ssa_Int
        moved := MirGraph{result: t}
        moved.blocks.push(MirBlock{})
        moved.blocks.push(MirBlock{code: {1, 2, 3, 4, 5, 6}, term: SsaOp.Return, value: 5})
        moved.values.push(MirValue{})
        moved.values.push(g.values[1])
        moved.values.push(g.values[2])
        moved.values.push(MirValue{op: SsaOp.Tagged_Move, type: t, a: 2, block: 1, live: true})
        moved.values.push(MirValue{op: SsaOp.Write, a: 2, b: 3, block: 1, live: true})
        moved.values.push(moved.values[3])
        moved.values.push(MirValue{op: SsaOp.Drop, a: 2, block: 1, live: true})
        assert(verify_structure(*moved))
        assert(verify_lifetimes(&moved))
        assert(verify_instruction(&moved, 3, 1))
        assert(verify_instruction(&moved, 4, 1))
        moved.values[5].a = 3
        assert(!verify_lifetimes(&moved))
        moved.values[3].a = 1
        assert(!verify_instruction(&moved, 3, 1))
        moved.values[4].b = 2
        assert(!verify_instruction(&moved, 4, 1))
        ssa_begin_types()
        return checks + 18
    }

    fun kc_verify_channel_views() -> int {
        ssa_begin_types()
        channel := SsaType(int(Ssa_Type_Count) + 1)
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Channel_View, payload: Ssa_Int})
        g := MirGraph{params: 1, result: Ssa_Option_Int}
        g.blocks.push(MirBlock{})
        g.blocks.push(MirBlock{code: {1, 2}, term: SsaOp.Return, value: 2})
        g.values.push(MirValue{})
        g.values.push(MirValue{op: SsaOp.Param, type: channel, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Channel_Try_Receive, type: Ssa_Option_Int, a: 1, block: 1, live: true})
        assert(verify_structure(*g))
        checks := verify_memory_expect(&g, 2, true)
        g.values[2].type = Ssa_Option_Bool
        checks += verify_memory_expect(&g, 2, false)
        g.values[2].type = Ssa_Option_Int
        g.values[1].mutable_reference = true
        checks += verify_memory_expect(&g, 2, false)
        g.values[1].mutable_reference = false
        g.values[1].type = Ssa_Int
        checks += verify_memory_expect(&g, 2, false)
        g.values[1].type = channel
        g.values[2].op = SsaOp.Channel_Close
        checks += verify_memory_expect(&g, 2, false)
        g.values[2].type = Ssa_No_Type
        checks += verify_memory_expect(&g, 2, true)
        g.values[2].b = 1
        checks += verify_memory_expect(&g, 2, false)
        g.values[2] = MirValue{op: SsaOp.Channel_Receive, type: Ssa_Option_Int, a: 1, block: 1, live: true}
        checks += verify_memory_expect(&g, 2, true)
        send := MirGraph{params: 2}
        send.blocks.push(MirBlock{})
        send.blocks.push(MirBlock{code: {1, 2, 3}, term: SsaOp.Return})
        send.values.push(MirValue{})
        send.values.push(g.values[1])
        send.values.push(MirValue{op: SsaOp.Param, type: Ssa_Int, literal: 1, block: 1, live: true})
        send.values.push(MirValue{op: SsaOp.Channel_Send, a: 1, b: 2, block: 1, live: true})
        assert(verify_structure(*send))
        checks += verify_memory_expect(&send, 3, true)
        send.values[3].b = 0
        checks += verify_memory_expect(&send, 3, false)
        send.values[3].b = 2
        send.values[3].type = Ssa_Bool
        checks += verify_memory_expect(&send, 3, false)
        send.values[3].type = Ssa_No_Type
        send.values[2].type = Ssa_Bool
        checks += verify_memory_expect(&send, 3, false)
        ssa_begin_types()
        return checks
    }

    fun kc_verify_channel_owners() -> int {
        ssa_begin_types()
        channel := SsaType(int(Ssa_Type_Count) + 1)
        bool_channel := SsaType(int(Ssa_Type_Count) + 2)
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Channel_Owner, payload: Ssa_Int})
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Channel_Owner, payload: Ssa_Bool})
        g := MirGraph{result: Ssa_Option_Int}
        g.blocks.push(MirBlock{})
        g.blocks.push(MirBlock{code: {1, 2, 3, 4, 5, 6}, term: SsaOp.Return, value: 5})
        g.values.push(MirValue{})
        g.values.push(MirValue{op: SsaOp.Integer, type: Ssa_Int, literal: 1, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Channel_New, type: channel, a: 1, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Channel_Clone, type: channel, a: 2, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Drop, a: 2, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Channel_Receive, type: Ssa_Option_Int, a: 3, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Drop, a: 3, block: 1, live: true})
        assert(verify_structure(*g) && verify_lifetimes(&g))
        checks := verify_memory_expect(&g, 2, true) + verify_memory_expect(&g, 3, true) +
        verify_memory_expect(&g, 4, true) + verify_memory_expect(&g, 5, true) + verify_memory_expect(&g, 6, true) + 1
        g.values[2].a = 0
        checks += verify_memory_expect(&g, 2, false)
        g.values[2].op = SsaOp.Channel_Empty
        checks += verify_memory_expect(&g, 2, true)
        g.values[3].type = bool_channel
        checks += verify_memory_expect(&g, 3, false)
        g.values[3].type = channel
        g.values[5].type = Ssa_Option_Bool
        checks += verify_memory_expect(&g, 5, false)
        g.values[5].type = Ssa_Option_Int
        g.values[5].a = 2
        assert(!verify_lifetimes(&g))
        g.values[5].a = 3
        g.values[6].live = false
        assert(!verify_lifetimes(&g))
        checks += 2
        g.values[6].live = true
        g.values[3].op = SsaOp.Channel_Take
        checks += verify_memory_expect(&g, 3, true)
        g.values[3].a = 1
        checks += verify_memory_expect(&g, 3, false)
        g.values[3].a = 2
        g.values[5].a = 2
        g.blocks[1].code[3] = 6
        g.blocks[1].code[5] = 4
        assert(verify_lifetimes(&g))
        g.values[3].op = SsaOp.Move
        checks += verify_memory_expect(&g, 3, true)
        assert(!verify_lifetimes(&g))
        checks += 2
        g.blocks[1].code[3] = 4
        g.blocks[1].code[5] = 6
        g.values[4].op = SsaOp.Write
        g.values[4].b = 3
        g.values[6].a = 2
        checks += verify_memory_expect(&g, 4, true)
        assert(verify_lifetimes(&g))
        g.values[4].b = 2
        checks += verify_memory_expect(&g, 4, false)
        swap := MirGraph{}
        swap.blocks.push(MirBlock{})
        swap.blocks.push(MirBlock{code: {1, 2, 3, 4, 5}, term: SsaOp.Return})
        swap.values.push(MirValue{})
        swap.values.push(MirValue{op: SsaOp.Channel_Empty, type: channel, block: 1, live: true})
        swap.values.push(MirValue{op: SsaOp.Channel_Empty, type: channel, block: 1, live: true})
        swap.values.push(MirValue{op: SsaOp.Channel_Take, type: channel, a: 1, b: 2, block: 1, live: true})
        swap.values.push(MirValue{op: SsaOp.Drop, a: 3, block: 1, live: true})
        swap.values.push(MirValue{op: SsaOp.Drop, a: 1, block: 1, live: true})
        assert(verify_structure(*swap) && verify_lifetimes(&swap))
        checks += verify_memory_expect(&swap, 3, true) + 1
        swap.values[3].b = 1
        checks += verify_memory_expect(&swap, 3, false)
        swap.values[3].b = 2
        swap.values[2].type = bool_channel
        checks += verify_memory_expect(&swap, 3, false)
        swap.values[2].type = channel
        swap.values[5].a = 2
        assert(!verify_lifetimes(&swap))
        ssa_begin_types()
        return checks + 2
    }

    fun kc_verify_detached_tasks() -> int {
        ssa_begin_types()
        owner := SsaType(int(Ssa_Type_Count) + 1)
        channel := SsaType(int(Ssa_Type_Count) + 2)
        flags := SsaType(int(Ssa_Type_Count) + 3)
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Channel_Owner, payload: Ssa_Int})
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Channel_View, payload: Ssa_Int})
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Channel_View, payload: Ssa_Bool})
        g := MirGraph{}
        g.blocks.push(MirBlock{})
        g.blocks.push(MirBlock{code: {1, 2, 3, 4}, term: SsaOp.Return})
        g.values.push(MirValue{})
        g.values.push(MirValue{op: SsaOp.Channel_Empty, type: owner, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Task_Start, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Drop, a: 1, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Task_Start, literal: 1, arguments: 1, block: 1, live: true})
        g.calls.push({1})
        g.calls.push({})
        g.targets.push(MirTarget{arguments: {channel}})
        g.targets.push(MirTarget{})
        assert(verify_structure(*g) && verify_lifetimes(&g))
        checks := verify_memory_expect(&g, 2, true) + verify_memory_expect(&g, 4, true) + 1
        g.targets[0].result = Ssa_Int
        checks += verify_memory_expect(&g, 2, false)
        g.targets[0].result = Ssa_No_Type
        g.targets[0].arguments[0] = flags
        checks += verify_memory_expect(&g, 2, false)
        g.targets[0].arguments[0] = owner
        checks += verify_memory_expect(&g, 2, false)
        g.targets[0].arguments[0] = channel
        g.blocks[1].code[1] = 3
        g.blocks[1].code[2] = 2
        assert(!verify_lifetimes(&g))
        ssa_begin_types()
        return checks + 1
    }

    fun kc_verify_task_owners() -> int {
        ssa_begin_types()
        handle := SsaType(int(Ssa_Type_Count) + 1)
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Task_Owner, payload: Ssa_Int})
        g := MirGraph{result: Ssa_Int}
        g.blocks.push(MirBlock{})
        g.blocks.push(MirBlock{code: {1, 2, 3, 4, 5}, term: SsaOp.Return, value: 4})
        g.values.push(MirValue{})
        g.values.push(MirValue{op: SsaOp.Integer, type: Ssa_Int, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Task_Start, type: handle, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Task_Ready, type: Ssa_Bool, a: 2, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Task_Wait, type: Ssa_Int, a: 2, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Drop, a: 2, block: 1, live: true})
        g.calls.push({1})
        g.targets.push(MirTarget{result: Ssa_Int, arguments: {Ssa_Int}})
        assert(verify_structure(*g) && g.blocks[1].reachable && verify_lifetimes(&g))
        checks := verify_memory_expect(&g, 2, true) + verify_memory_expect(&g, 3, true) +
        verify_memory_expect(&g, 4, true) + verify_memory_expect(&g, 5, true) + 1
        g.targets[0].result = Ssa_Bool
        checks += verify_memory_expect(&g, 2, false)
        g.targets[0].result = Ssa_Int
        g.values[2].op = SsaOp.Call
        checks += verify_memory_expect(&g, 2, false)
        g.values[2].op = SsaOp.Task_Start
        g.values[3].a = 1
        checks += verify_memory_expect(&g, 3, false)
        g.values[3].a = 2
        g.values[4].type = Ssa_Bool
        checks += verify_memory_expect(&g, 4, false)
        g.values[4].type = Ssa_Int
        g.values[5].live = false
        assert(!verify_lifetimes(&g))
        checks += 1
        g.values[5].live = true
        g.blocks[1].code[3] = 5
        g.blocks[1].code[4] = 4
        assert(!verify_lifetimes(&g))
        ssa_begin_types()
        return checks + 1
    }

    fun kc_verify_procedure_calls() -> int {
        ssa_begin_types()
        signature := SsaType(int(Ssa_Type_Count) + 1)
        ssa_fields.push(Ssa_Int)
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Procedure, payload: Ssa_Int, count: 1})
        g := MirGraph{params: 2, result: Ssa_Int}
        g.blocks.push(MirBlock{})
        g.blocks.push(MirBlock{code: {1, 2, 3, 4}, term: SsaOp.Return, value: 4})
        g.values.push(MirValue{})
        g.values.push(MirValue{op: SsaOp.Param, type: signature, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Param, type: Ssa_Int, literal: 1, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Procedure_Check, type: signature, a: 1, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Call_Indirect, type: Ssa_Int, a: 3, block: 1, live: true})
        g.calls.push({2})
        assert(verify_structure(*g))
        checks := verify_memory_expect(&g, 3, true) + verify_memory_expect(&g, 4, true)
        mir_known_procedures(*g)
        assert(g.values[3].op == SsaOp.Procedure_Check && g.values[4].op == SsaOp.Call_Indirect)
        checks += 1
        g.values[4].a = 1
        checks += verify_memory_expect(&g, 4, false)
        g.values[4].a = 3
        g.calls[0][0] = 1
        checks += verify_memory_expect(&g, 4, false)
        g.calls[0].clear()
        checks += verify_memory_expect(&g, 4, false)
        g.calls[0].push(2)
        g.values[4].type = Ssa_Bool
        checks += verify_memory_expect(&g, 4, false)
        g.values[3].a = 2
        checks += verify_memory_expect(&g, 3, false)
        address := MirGraph{result: signature}
        address.blocks.push(MirBlock{})
        address.blocks.push(MirBlock{code: {1}, term: SsaOp.Return, value: 1})
        address.values.push(MirValue{})
        address.values.push(MirValue{op: SsaOp.Procedure_Address, type: signature, block: 1, live: true})
        address.targets.push(MirTarget{result: Ssa_Int, arguments: {Ssa_Int}})
        assert(verify_structure(*address))
        checks += verify_memory_expect(&address, 1, true)
        address.targets[0].arguments[0] = Ssa_Bool
        checks += verify_memory_expect(&address, 1, false)
        address.targets[0].arguments[0] = Ssa_Int
        address.targets[0].result = Ssa_Bool
        checks += verify_memory_expect(&address, 1, false)
        address.values[1].literal = 1
        checks += verify_memory_expect(&address, 1, false)
        direct := MirGraph{params: 1, result: Ssa_Int}
        direct.blocks.push(MirBlock{})
        direct.blocks.push(MirBlock{code: {1, 2, 3, 4}, term: SsaOp.Return, value: 4})
        direct.values.push(MirValue{})
        direct.values.push(MirValue{op: SsaOp.Param, type: Ssa_Int, block: 1, live: true})
        direct.values.push(MirValue{op: SsaOp.Procedure_Address, type: signature, block: 1, live: true})
        direct.values.push(MirValue{op: SsaOp.Procedure_Check, type: signature, a: 2, block: 1, live: true})
        direct.values.push(MirValue{op: SsaOp.Call_Indirect, type: Ssa_Int, a: 3, block: 1, live: true})
        direct.targets.push(MirTarget{result: Ssa_Int, arguments: {Ssa_Int}})
        direct.calls.push({1})
        assert(verify_structure(*direct))
        checks += verify_memory_expect(&direct, 4, true)
        mir_known_procedures(*direct)
        assert(direct.values[3].op == SsaOp.Copy)
        assert(direct.values[4].op == SsaOp.Call && direct.values[4].a == 0 && direct.values[4].literal == 0)
        checks += verify_memory_expect(&direct, 4, true) + 2
        ssa_begin_types()
        return checks
    }

    fun verify_record_view_expect(g: &MirGraph, expected: bool) -> int {
        assert(verify_view_returns(g) == expected)
        return 1
    }

    fun kc_verify_record_text() -> int {
        ssa_begin_types()
        memory := SsaType(int(Ssa_Type_Count) + 1)
        ssa_fields.push(Ssa_Text)
        ssa_fields.push(Ssa_Int)
        ssa_aggregates.push(SsaAggregate{shape: SsaShape.Record_Memory, first: 0, count: 2})
        root_ref := ssa_reference(memory, readonly: true)
        text_ref := ssa_reference(Ssa_Text, readonly: true)
        g := MirGraph{params: 1, result: Ssa_Text_View, view_checked: true, view_from: 1}
        g.blocks.push(MirBlock{})
        g.blocks.push(MirBlock{code: {1, 2, 3}, term: SsaOp.Return, value: 3})
        g.values.push(MirValue{})
        g.values.push(MirValue{op: SsaOp.Param, type: root_ref, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Field_Address, type: text_ref, a: 1, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Read_Text_View, type: Ssa_Text_View, a: 2, block: 1, live: true})
        assert(verify_structure(*g))
        checks := verify_memory_expect(&g, 1, true) + verify_memory_expect(&g, 2, true) +
        verify_memory_expect(&g, 3, true) + verify_record_view_expect(&g, true)
        g.view_from = 0
        checks += verify_record_view_expect(&g, false)
        g.view_from = 1
        g.view_checked = false
        checks += verify_record_view_expect(&g, false)
        g.view_checked = true
        g.values[2].literal = 1
        checks += verify_memory_expect(&g, 2, false)
        g.values[2].literal = 0
        view := g.values[3]
        g.values[3].a = 1
        checks += verify_memory_expect(&g, 3, false)
        for op in & {
            SsaOp.Read_Ref, SsaOp.Write_Ref, SsaOp.Borrow_Text
        } {
            g.values[3] = MirValue{op: op, type: op == SsaOp.Write_Ref ? Ssa_No_Type : Ssa_Text_View,
                a: 2, block: 1, live: true}
            checks += verify_memory_expect(&g, 3, false)
        }
        g.values[3] = view
        g.targets.push(MirTarget{result: Ssa_Text_View, arguments: {root_ref},
            view_checked: true, view_from: 1, readonly: true})
        g.calls.push({1})
        g.values[3] = MirValue{op: SsaOp.Call, type: Ssa_Text_View, arguments: 0, block: 1, live: true}
        checks += verify_memory_expect(&g, 3, true) + verify_record_view_expect(&g, true)
        g.targets[0].readonly = false
        checks += verify_record_view_expect(&g, false)
        g.targets[0].readonly = true
        g.targets[0].view_from = 2
        checks += verify_record_view_expect(&g, false)
        g.targets[0].view_from = 1
        g.targets[0].view_checked = false
        checks += verify_record_view_expect(&g, false)
        g.values[3] = view
        g.values.push(MirValue{op: SsaOp.Give_Init, type: Ssa_Give_State, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Give_Poll, a: 4, block: 1, live: true, effects: MEMORY_SCHEDULE})
        g.blocks[1].code.push(4)
        g.blocks[1].code.push(5)
        g.order.push(4)
        g.order.push(5)
        checks += verify_memory_expect(&g, 4, true) + verify_memory_expect(&g, 5, true) + verify_record_view_expect(&g, false)
        g.values[4].live = false
        g.values[5].live = false
        g.blocks[1].term = SsaOp.Jump
        g.blocks[1].value = 0
        g.blocks[1].yes = 1
        checks += verify_record_view_expect(&g, true)
        owned := MirGraph{result: Ssa_Int}
        owned.blocks.push(MirBlock{})
        owned.blocks.push(MirBlock{code: {1, 2, 3, 4, 5, 6, 7, 8}, term: SsaOp.Return, value: 5})
        owned.values.push(MirValue{})
        owned.values.push(MirValue{op: SsaOp.Record_Local, type: ssa_reference(memory), block: 1, live: true})
        owned.values.push(MirValue{op: SsaOp.Field_Address, type: ssa_reference(Ssa_Text), a: 1, block: 1, live: true})
        owned.values.push(MirValue{op: SsaOp.Text_Empty, type: Ssa_Text, block: 1, live: true})
        owned.values.push(MirValue{op: SsaOp.Field_Text_Replace, a: 2, b: 3, block: 1, live: true})
        owned.values.push(MirValue{op: SsaOp.Field_Text_Length, type: Ssa_Int, a: 2, block: 1, live: true})
        owned.values.push(MirValue{op: SsaOp.Clone, type: Ssa_Text, a: 2, block: 1, live: true})
        owned.values.push(MirValue{op: SsaOp.Drop, a: 6, block: 1, live: true})
        owned.values.push(MirValue{op: SsaOp.Drop, a: 1, block: 1, live: true})
        assert(verify_structure(*owned))
        assert(verify_lifetimes(&owned))
        for id in 4..7 {
            checks += verify_memory_expect(&owned, id, true)
        }
        owned.values[2].type = text_ref
        checks += verify_memory_expect(&owned, 4, false)
        owned.values[2].type = ssa_reference(Ssa_Int)
        checks += verify_memory_expect(&owned, 5, false)
        checks += verify_memory_expect(&owned, 6, false)
        owned.values[2].type = ssa_reference(Ssa_Text)
        owned.order.clear()
        owned.blocks[1].code = {1, 2, 3, 4, 8, 5, 6, 7}
        assert(verify_structure(*owned))
        assert(!verify_lifetimes(&owned))
        owned.values[4] = MirValue{op: SsaOp.Text_Clear, a: 2, block: 1, live: true}
        checks += verify_memory_expect(&owned, 4, true)
        owned.values[2].type = text_ref
        checks += verify_memory_expect(&owned, 4, false)
        owned.values[2].type = ssa_reference(Ssa_Text)
        owned.values[4].op = SsaOp.Text_Push
        owned.values[4].b = 3
        checks += verify_memory_expect(&owned, 4, false)
        owned.values[3] = MirValue{op: SsaOp.Text_Literal, type: Ssa_Text_View, block: 1, live: true}
        checks += verify_memory_expect(&owned, 4, true)
        owned.values[4].op = SsaOp.Text_Reserve
        checks += verify_memory_expect(&owned, 4, false)
        owned.values[3] = MirValue{op: SsaOp.Integer, type: Ssa_Int, literal: 23, block: 1, live: true}
        checks += verify_memory_expect(&owned, 4, true)
        ssa_begin_types()
        return checks + 2
    }

