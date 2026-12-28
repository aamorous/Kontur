    // Lower checked HIR to scalar SSA. Blocks, values and lexical environments
    // are owned by this pass.
    struct SsaNode {
        op: SsaOp
        type: SsaType
        a, b, c, next, place, loop, literal, hint: int
        schedule: bool
    }

    struct SsaPlace {
        type: SsaType
        extent: int
        mutable_reference, owned: bool
    }

    struct SsaValue {
        op: SsaOp
        type: SsaType
        origin: int
        a, b, c, block, inputs, arguments, extent, literal: int
        mutable_reference: bool
    }

    struct SsaBlock {
        values: list[int]
        term: SsaOp
        origin, value, yes, no, preheader: int
        reachable: bool
    }

    struct SsaInput {
        predecessor, value: int
    }

    struct SsaInduction {
        value, first, last, guard, body: int
        inclusive: bool
    }

    struct SsaJoin {
        block, incoming: int
        places: list[int]
    }

    struct SsaCleanup {
        body, origin, drop, previous: int
        on_error: bool
    }

    struct SsaLoop {
        id, break_target, continue_target, outer, cleanup: int
    }

    struct SsaFlow {
        block, loop, cleanup: int
        places: list[int]
    }

    struct SsaBuilder {
        nodes: list[TypedHirNode]
        places: list[TypedHirPlace]
        arity: list[int]
        blocks: list[SsaBlock]
        values: list[SsaValue]
        phis: list[list[SsaInput]]
        calls: list[list[int]]
        induction: list[SsaInduction]
        joins: list[SsaJoin]
        cleanups: list[SsaCleanup]
        loops: list[SsaLoop]
        result: SsaType
        params: int
        too_large: bool
    }

    // The native driver handles one function at a time. Metadata for the cache
    // and positions goes to the driver, the actual node arrays move directly
    // to the builder. A cache hit discards the pending input on the next call.
    const ListReserveBytes = 64 * 1024 * 1024

    ssa_pending: SsaBuilder

    fun ssa_address(type_id: SsaType) -> bool {
        return ssa_channel_view(type_id) || ssa_map(type_id) || ssa_text(type_id) || verify_element(type_id) != Ssa_No_Type || verify_pointee(type_id) != Ssa_No_Type
    }

    fun ssa_result(type_id: SsaType) -> bool {
        if int(type_id) > int(Ssa_Type_Count) {
            entry := ssa_aggregate(type_id)
            return entry.shape == SsaShape.Result || (entry.shape == SsaShape.Owned_Tagged && entry.error_type != Ssa_No_Type)
        }
        return int(type_id) >= int(Ssa_Result_Void_Int) && int(type_id) <= int(Ssa_Result_Bool_Bool)
    }

    fun ssa_error(type_id: SsaType) -> SsaType {
        if int(type_id) > int(Ssa_Type_Count) {
            return ssa_aggregate(type_id).error_type
        }
        return type_id == Ssa_Result_Void_Bool || type_id == Ssa_Result_Int_Bool ||
        type_id == Ssa_Result_Bool_Bool ? Ssa_Bool : Ssa_Int
    }

    fun ssa_block(b: *SsaBuilder) -> int {
        id := b.blocks.len
        b.blocks.push(SsaBlock{})
        return id
    }

    fun ssa_value(b: *SsaBuilder, flow: &SsaFlow, value: SsaValue) -> int {
        id := b.values.len
        value.block = flow.block
        b.values.push(value)
        b.blocks[flow.block].values.push(id)
        return id
    }

    fun ssa_end(b: *SsaBuilder, flow: &SsaFlow, term: SsaOp, origin: int,
        value: int = 0, yes: int = 0, no: int = 0) {
        b.blocks[flow.block].term = term
        b.blocks[flow.block].origin = origin
        b.blocks[flow.block].value = value
        b.blocks[flow.block].yes = yes
        b.blocks[flow.block].no = no
    }

    fun ssa_literal(b: *SsaBuilder, flow: &SsaFlow, type_id: SsaType, origin, literal: int) -> int {
        if type_id == Ssa_Text_View {
            return ssa_value(*b, flow, SsaValue{op: SsaOp.Text_View_Empty, type: type_id, origin: origin})
        }
        if ssa_map(type_id) {
            return ssa_value(*b, flow, SsaValue{op: SsaOp.Map_Empty, type: type_id, origin: origin})
        }
        if ssa_record(type_id) {
            return ssa_value(*b, flow, SsaValue{op: SsaOp.Record_Zero, type: type_id, origin: origin})
        }
        if ssa_packet(type_id) {
            return ssa_value(*b, flow, SsaValue{op: SsaOp.Packet_Zero, type: type_id, origin: origin})
        }
        return ssa_value(*b, flow, SsaValue{
            op: ssa_float(type_id) || type_id == Ssa_F16 ? SsaOp.Float_Bits : ssa_integer(type_id) ? SsaOp.Integer : SsaOp.Boolean,
            type: type_id, origin: origin, literal: literal})
    }

    fun ssa_phi_new(b: *SsaBuilder, flow: &SsaFlow, type_id: SsaType, origin: int) -> int {
        index := b.phis.len
        b.phis.push({})
        return ssa_value(*b, flow, SsaValue{op: SsaOp.Phi, type: type_id, origin: origin, inputs: index})
    }

    fun ssa_phi_add(b: *SsaBuilder, phi, predecessor, value: int) {
        index := b.values[phi].inputs
        b.phis[index].push(SsaInput{predecessor: predecessor, value: value})
    }

    fun ssa_phi(b: *SsaBuilder, flow: &SsaFlow, type_id: SsaType, origin, a, c, pred_a, pred_c: int) -> int {
        if a == c {
            return a
        }
        phi := ssa_phi_new(*b, flow, type_id, origin)
        ssa_phi_add(*b, phi, pred_a, a)
        ssa_phi_add(*b, phi, pred_c, c)
        return phi
    }

    fun ssa_join_new(b: *SsaBuilder, flow: &SsaFlow, origin: int) -> int {
        dest: SsaFlow = {block: ssa_block(*b)}
        join: SsaJoin = {block: dest.block}
        for _ in 0..b.places.len {
            join.places.push(0)
        }
        for i in 1..b.places.len {
            if flow.places[i] == 0 {
                continue
            }
            type_id := b.places[i].value.type
            address := ssa_address(type_id) && (type_id != Ssa_Text_View || i <= b.params)
            join.places[i] = address ? flow.places[i] : ssa_phi_new(*b, &dest, type_id, origin)
        }
        id := b.joins.len
        b.joins.push(join)
        return id
    }

    fun ssa_join_input(b: *SsaBuilder, flow: &SsaFlow, join: int) {
        for i in 1..b.places.len {
            phi := b.joins[join].places[i]
            if phi != 0 && b.values[phi].op == SsaOp.Phi && b.values[phi].block == b.joins[join].block {
                ssa_phi_add(*b, phi, flow.block, flow.places[i])
            }
        }
        b.joins[join].incoming += 1
    }

    fun ssa_join_jump(b: *SsaBuilder, flow: *SsaFlow, join, origin: int) {
        if flow.block == 0 {
            return
        }
        dest := b.joins[join].block
        ssa_end(*b, flow, SsaOp.Jump, origin, yes: dest)
        ssa_join_input(*b, flow, join)
        flow.block = 0
    }

    fun ssa_join_enter(b: *SsaBuilder, flow: *SsaFlow, join, origin: int) {
        flow.block = b.joins[join].block
        flow.places = b.joins[join].places.clone()
        if b.joins[join].incoming == 0 {
            ssa_end(*b, flow, SsaOp.Unreachable, origin)
            flow.block = 0
        }
    }

    fun ssa_expression(b: *SsaBuilder, flow: *SsaFlow, id: int) -> int {
        n := b.nodes[id].value
        value := SsaValue{op: n.op, type: n.type, origin: id, literal: n.literal}
        part switch n.op {
        case SsaOp.Read:
            return flow.places[n.a]
        case SsaOp.Map_Empty, SsaOp.Record_Zero, SsaOp.Record_Local, SsaOp.Packet_Zero, SsaOp.Text_Empty, SsaOp.Text_Literal, SsaOp.Float_Bits, SsaOp.Integer, SsaOp.Boolean, SsaOp.List_Empty, SsaOp.None, SsaOp.Procedure_Address, SsaOp.Channel_Empty:
            return ssa_value(*b, flow, value)
        case SsaOp.Propagate, SsaOp.Coalesce:
            tagged := ssa_expression(*b, *flow, n.a)
            tag := ssa_value(*b, flow, SsaValue{op: SsaOp.Tag, type: Ssa_Bool, origin: id, a: tagged})
            yes := ssa_block(*b)
            no := ssa_block(*b)
            ssa_end(*b, flow, SsaOp.Branch, id, tag, yes, no)
            failure := flow.clone()
            failure.block = no
            flow.block = yes
            owned := ssa_owned_tagged(b.values[tagged].type)
            payload := 0
            if n.type != Ssa_No_Type {
                op := owned && ssa_owned_type(n.type) ? SsaOp.Tagged_Take : SsaOp.Payload
                payload = ssa_value(*b, flow, SsaValue{op: op, type: n.type, origin: id, a: tagged})
            }
            if owned {
                _ = ssa_value(*b, flow, SsaValue{op: SsaOp.Drop, origin: id, a: tagged})
            }
            if n.op == SsaOp.Coalesce {
                other := ssa_expression(*b, *failure, n.b)
                join := ssa_block(*b)
                ssa_end(*b, flow, SsaOp.Jump, id, yes: join)
                ssa_end(*b, &failure, SsaOp.Jump, id, yes: join)
                from := flow.block
                flow.block = join
                return ssa_phi(*b, flow, n.type, id, payload, other, from, failure.block)
            }
            if n.literal != 0 {
                error_type := ssa_error(b.result)
                take := owned && ssa_owned_type(error_type)
                error := ssa_value(*b, &failure, SsaValue{op: take ? SsaOp.Tagged_Take : SsaOp.Error,
                    type: error_type, origin: id, a: tagged, literal: take ? 1 : 0})
                if owned {
                    _ = ssa_value(*b, &failure, SsaValue{op: SsaOp.Drop, origin: id, a: tagged})
                }
                result_type := b.result
                op := ssa_owned_tagged(result_type) ? SsaOp.Tagged_Make : SsaOp.Fail
                result := ssa_value(*b, &failure, SsaValue{op: op, type: result_type, origin: id, a: error})
                ssa_return(*b, *failure, result, id, -1)
            } else {
                if owned {
                    _ = ssa_value(*b, &failure, SsaValue{op: SsaOp.Drop, origin: id, a: tagged})
                }
                ssa_statement(*b, *failure, n.b)
                if failure.block != 0 {
                    b.too_large = true
                }
            }
            return payload
        case SsaOp.Ok, SsaOp.Tagged_Make:
            if n.a != 0 {
                value.a = ssa_expression(*b, *flow, n.a)
            }
            return ssa_value(*b, flow, value)
        case SsaOp.Call, SsaOp.Call_Indirect, SsaOp.Task_Start:
            args: list[int]
            count := 0
            if n.op == SsaOp.Call_Indirect {
                value.a = ssa_expression(*b, *flow, n.b)
                count = ssa_aggregate(b.values[value.a].type).count
            } else {
                count = b.arity[n.literal]
            }
            for _ in 0..count {
                args.push(0)
            }
            arg := n.a
            for arg != 0 {
                item := b.nodes[arg].value
                args[item.literal] = ssa_expression(*b, *flow, item.a)
                arg = item.next
            }
            value.arguments = b.calls.len
            b.calls.push(args)
            return ssa_value(*b, flow, value)
        case SsaOp.List_Make:
            args: list[int]
            arg := n.a
            for arg != 0 {
                args.push(ssa_expression(*b, *flow, arg))
                arg = b.nodes[arg].value.next
            }
            value.arguments = b.calls.len
            b.calls.push(args)
            return ssa_value(*b, flow, value)
        case SsaOp.Block:
            flow.places[n.place] = ssa_literal(*b, flow, n.type, id, 0)
            ssa_statement(*b, *flow, n.a)
            selected := ssa_expression(*b, *flow, n.b)
            flow.places[n.place] = 0
            return selected
        case SsaOp.Choose, SsaOp.And, SsaOp.Or:
            condition := ssa_expression(*b, *flow, n.a)
            yes := ssa_block(*b)
            no := ssa_block(*b)
            join := ssa_block(*b)
            ssa_end(*b, flow, SsaOp.Branch, id, condition, yes, no)
            flow.block = yes
            a := n.op == SsaOp.Or ? ssa_literal(*b, flow, Ssa_Bool, id, 1) : ssa_expression(*b, *flow, n.b)
            pred_a := flow.block
            ssa_end(*b, flow, SsaOp.Jump, id, yes: join)
            flow.block = no
            c := n.op == SsaOp.And ? ssa_literal(*b, flow, Ssa_Bool, id, 0) :
            ssa_expression(*b, *flow, n.op == SsaOp.Or ? n.b : n.c)
            pred_c := flow.block
            ssa_end(*b, flow, SsaOp.Jump, id, yes: join)
            flow.block = join
            return ssa_phi(*b, flow, n.type, id, a, c, pred_a, pred_c)
        }
        value.a = ssa_expression(*b, *flow, n.a)
        if n.b != 0 {
            value.b = ssa_expression(*b, *flow, n.b)
        }
        if n.c != 0 {
            value.c = ssa_expression(*b, *flow, n.c)
        }
        if ssa_packet(n.type) {
            part switch n.op {
            case SsaOp.Checked_Add, SsaOp.Checked_Sub, SsaOp.Checked_Mul, SsaOp.Checked_Neg,
                SsaOp.Div, SsaOp.Div_Checked, SsaOp.Rem:
                // Evaluate both packets once. Preserve source order and report
                // the first failing lane with the ordinary scalar diagnostics.
                result := ssa_literal(*b, flow, n.type, id, 0)
                lane := ssa_lane(n.type)
                for i in 0..ssa_lanes(n.type) {
                    x := ssa_value(*b, flow, SsaValue{op: SsaOp.Lane_Get, type: lane, origin: id, a: value.a, literal: i})
                    y := 0
                    if value.b != 0 {
                        y = ssa_value(*b, flow, SsaValue{op: SsaOp.Lane_Get, type: lane, origin: id, a: value.b, literal: i})
                    }
                    z := ssa_value(*b, flow, SsaValue{op: n.op, type: lane, origin: id, a: x, b: y})
                    result = ssa_value(*b, flow, SsaValue{op: SsaOp.Lane_Put, type: n.type, origin: id, a: result, b: z, literal: i})
                }
                return result
            }
        }
        return ssa_value(*b, flow, value)
    }

    fun ssa_cleanup_add(b: *SsaBuilder, flow: *SsaFlow, item: SsaCleanup) {
        item.previous = flow.cleanup
        flow.cleanup = b.cleanups.len
        b.cleanups.push(item)
    }

    fun ssa_cleanup_to(b: *SsaBuilder, flow: *SsaFlow, scope, failure: int) {
        for flow.cleanup != scope {
            assert(flow.cleanup != 0)
            item := b.cleanups[flow.cleanup]
            flow.cleanup = item.previous
            if flow.block == 0 {
                continue
            }
            if item.drop != 0 {
                _ = ssa_value(*b, flow, SsaValue{op: SsaOp.Drop, origin: item.origin, a: item.drop})
            } else if !item.on_error || failure < 0 {
                ssa_statement(*b, *flow, item.body)
            } else if failure != 0 {
                join := ssa_join_new(*b, flow, item.origin)
                body := ssa_block(*b)
                destination := b.joins[join].block
                ssa_end(*b, flow, SsaOp.Branch, item.origin, failure, body, destination)
                ssa_join_input(*b, flow, join)
                flow.block = body
                ssa_statement(*b, *flow, item.body)
                ssa_join_jump(*b, *flow, join, item.origin)
                ssa_join_enter(*b, *flow, join, item.origin)
            }
        }
    }

    fun ssa_return(b: *SsaBuilder, flow: *SsaFlow, value, origin, failure: int) {
        if failure == 0 && ssa_result(b.result) {
            item := flow.cleanup
            for item != 0 {
                if b.cleanups[item].on_error {
                    tag := ssa_value(*b, flow, SsaValue{op: SsaOp.Tag, type: Ssa_Bool, origin: origin, a: value})
                    failure = ssa_value(*b, flow, SsaValue{op: SsaOp.Not, type: Ssa_Bool, origin: origin, a: tag})
                    break
                }
                item = b.cleanups[item].previous
            }
        }
        ssa_cleanup_to(*b, *flow, 0, failure)
        if flow.block != 0 {
            ssa_end(*b, flow, SsaOp.Return, origin, value)
        }
        flow.block = 0
    }

    fun ssa_binary(b: *SsaBuilder, flow: &SsaFlow, op: SsaOp, type_id: SsaType, origin, a, c: int) -> int {
        return ssa_value(*b, flow, SsaValue{op: op, type: type_id, origin: origin, a: a, b: c})
    }

    fun ssa_loop_statement(b: *SsaBuilder, flow: *SsaFlow, id: int) {
        n := b.nodes[id].value
        range := n.op == SsaOp.For_Range
        first, last := 0, 0
        if range {
            first = ssa_expression(*b, *flow, n.a)
            last = ssa_expression(*b, *flow, n.b)
            if n.hint != 0 {
                _ = ssa_value(*b, flow, SsaValue{op: SsaOp.List_Hint, origin: id,
                    a: flow.places[n.hint], b: last, literal: ListReserveBytes})
            }
        }
        budget := n.schedule ? ssa_value(*b, flow, SsaValue{op: SsaOp.Give_Init, type: Ssa_Give_State, origin: id}) : 0
        exit := ssa_join_new(*b, flow, id)
        if range {
            flow.places[n.place] = first
        }
        head := ssa_join_new(*b, flow, id)
        b.blocks[b.joins[head].block].preheader = flow.block
        ssa_join_jump(*b, *flow, head, id)
        ssa_join_enter(*b, *flow, head, id)
        if budget != 0 && !range {
            _ = ssa_value(*b, flow, SsaValue{op: SsaOp.Give_Poll, a: budget, origin: id})
        }
        condition := 0
        if range {
            index := flow.places[n.place]
            condition = ssa_binary(*b, flow, n.literal != 0 ? SsaOp.Le : SsaOp.Lt, Ssa_Bool, id, index, last)
        } else if n.a != 0 {
            condition = ssa_expression(*b, *flow, n.a)
        }
        body := ssa_block(*b)
        if range {
            b.induction.push(SsaInduction{value: flow.places[n.place], first: first, last: last,
                guard: flow.block, body: body, inclusive: n.literal != 0})
        }
        destination := b.joins[exit].block
        if condition != 0 {
            ssa_end(*b, flow, SsaOp.Branch, id, condition, body, destination)
            ssa_join_input(*b, flow, exit)
        } else {
            ssa_end(*b, flow, SsaOp.Jump, id, yes: body)
        }
        latch := range ? ssa_join_new(*b, flow, id) : 0
        loop := SsaLoop{id: n.loop, break_target: exit, continue_target: range ? latch : head,
            outer: flow.loop, cleanup: flow.cleanup}
        flow.loop = b.loops.len
        b.loops.push(loop)
        flow.block = body
        if budget != 0 && range {
            _ = ssa_value(*b, flow, SsaValue{op: SsaOp.Give_Poll, a: budget, origin: id})
        }
        ssa_statement(*b, *flow, n.c)
        ssa_join_jump(*b, *flow, loop.continue_target, id)
        flow.loop = loop.outer
        if range {
            ssa_join_enter(*b, *flow, latch, id)
            if flow.block != 0 {
                index := flow.places[n.place]
                if n.literal != 0 {
                    finished := ssa_binary(*b, flow, SsaOp.Eq, Ssa_Bool, id, index, last)
                    next := ssa_block(*b)
                    destination = b.joins[exit].block
                    ssa_end(*b, flow, SsaOp.Branch, id, finished, destination, next)
                    ssa_join_input(*b, flow, exit)
                    flow.block = next
                }
                one := ssa_literal(*b, flow, Ssa_Int, id, 1)
                flow.places[n.place] = ssa_binary(*b, flow, SsaOp.Add, Ssa_Int, id, index, one)
                ssa_join_jump(*b, *flow, head, id)
            }
        }
        ssa_join_enter(*b, *flow, exit, id)
    }

    fun ssa_switch_result(b: *SsaBuilder, flow: *SsaFlow, id, subject: int) {
        n := b.nodes[id].value
        exit := ssa_join_new(*b, flow, id)
        tag := ssa_value(*b, flow, SsaValue{op: SsaOp.Tag, type: Ssa_Bool, origin: id, a: subject})
        ok := ssa_block(*b)
        fail := ssa_block(*b)
        ssa_end(*b, flow, SsaOp.Branch, id, tag, ok, fail)
        owned := ssa_owned_tagged(b.values[subject].type)
        branch := n.b
        for branch != 0 {
            clause := b.nodes[branch].value
            success := clause.literal == 1
            handler := flow.clone()
            handler.block = success ? ok : fail
            scope := handler.cleanup
            if owned {
                ssa_cleanup_add(*b, *handler, SsaCleanup{drop: subject, origin: id})
            }
            if clause.place != 0 {
                payload := b.places[clause.place].value
                move_payload := owned && ssa_owned_type(payload.type)
                op := move_payload ? SsaOp.Tagged_Take : success ? SsaOp.Payload : SsaOp.Error
                value := ssa_value(*b, &handler, SsaValue{op: op, type: payload.type, origin: branch,
                    a: subject, literal: move_payload && !success ? 1 : 0})
                handler.places[clause.place] = value
                if payload.owned {
                    ssa_cleanup_add(*b, *handler, SsaCleanup{drop: value, origin: branch})
                }
            }
            ssa_statement(*b, *handler, clause.b)
            if handler.block != 0 {
                ssa_cleanup_to(*b, *handler, scope, 0)
            }
            ssa_join_jump(*b, *handler, exit, branch)
            branch = clause.next
        }
        ssa_join_enter(*b, *flow, exit, id)
    }

    fun ssa_switch_statement(b: *SsaBuilder, flow: *SsaFlow, id: int) {
        n := b.nodes[id].value
        subject := ssa_expression(*b, *flow, n.a)
        if n.op == SsaOp.Result_Switch {
            ssa_switch_result(*b, *flow, id, subject)
            return
        }
        exit := ssa_join_new(*b, flow, id)
        otherwise := 0
        clause := n.b
        for clause != 0 {
            branch_id := clause
            branch := b.nodes[clause].value
            clause = branch.next
            if branch.a == 0 {
                otherwise = branch.b
                continue
            }
            hit := ssa_block(*b)
            pattern_id := branch.a
            for pattern_id != 0 {
                pattern := b.nodes[pattern_id].value
                next := ssa_block(*b)
                low := ssa_expression(*b, *flow, pattern.a)
                match := 0
                if pattern.b != 0 {
                    ordered := ssa_binary(*b, flow, SsaOp.Ge, Ssa_Bool, pattern_id, subject, low)
                    upper := ssa_block(*b)
                    ssa_end(*b, flow, SsaOp.Branch, pattern_id, ordered, upper, next)
                    flow.block = upper
                    high := ssa_expression(*b, *flow, pattern.b)
                    match = ssa_binary(*b, flow, pattern.literal != 0 ? SsaOp.Le : SsaOp.Lt, Ssa_Bool, pattern_id, subject, high)
                } else {
                    match = ssa_binary(*b, flow, SsaOp.Eq, Ssa_Bool, pattern_id, subject, low)
                }
                ssa_end(*b, flow, SsaOp.Branch, pattern_id, match, hit, next)
                flow.block = next
                pattern_id = pattern.next
            }
            handler := flow.clone()
            handler.block = hit
            ssa_statement(*b, *handler, branch.b)
            ssa_join_jump(*b, *handler, exit, branch_id)
        }
        ssa_statement(*b, *flow, otherwise)
        ssa_join_jump(*b, *flow, exit, id)
        ssa_join_enter(*b, *flow, exit, id)
    }

    fun ssa_statement(b: *SsaBuilder, flow: *SsaFlow, id: int) {
        if id == 0 || flow.block == 0 {
            return
        }
        if b.too_large || b.blocks.len > 256 || b.values.len > 8192 {
            b.too_large = true
            return
        }
        n := b.nodes[id].value
        part switch n.op {
        case SsaOp.Block:
            scope := flow.cleanup
            outer := flow.places.clone()
            child := n.a
            for child != 0 && flow.block != 0 {
                ssa_statement(*b, *flow, child)
                child = b.nodes[child].value.next
            }
            if flow.block != 0 {
                ssa_cleanup_to(*b, *flow, scope, 0)
            }
            flow.cleanup = scope
            for i in 1..b.places.len {
                if outer[i] == 0 {
                    flow.places[i] = 0
                }
            }
        case SsaOp.Defer, SsaOp.Errdefer:
            ssa_cleanup_add(*b, *flow, SsaCleanup{body: n.a, origin: id, on_error: n.op == SsaOp.Errdefer})
        case SsaOp.Declare, SsaOp.Write:
            place := b.places[n.a].value
            value := n.b != 0 ? ssa_expression(*b, *flow, n.b) : ssa_literal(*b, flow, place.type, id, 0)
            if (place.owned || place.mutable_reference) && ssa_owned_type(place.type) && n.op == SsaOp.Write {
                // Keep the place stable across joins. Write consumes the fresh RHS.
                _ = ssa_value(*b, flow, SsaValue{op: SsaOp.Write, origin: id, a: flow.places[n.a], b: value})
                return
            }
            if place.type == Ssa_Text_View && n.b != 0 {
                // Rebinding is a value operation, not a write to the owner.
                // Preserve the origin of the saved view for verification.
                value = ssa_value(*b, flow, SsaValue{op: SsaOp.Copy, type: place.type, origin: id, a: value})
            }
            flow.places[n.a] = value
            if place.owned {
                ssa_cleanup_add(*b, *flow, SsaCleanup{drop: value, origin: id})
            }
            if n.op == SsaOp.Declare && n.c != 0 {
                // The fresh record already owns any fields written by the
                // initializer. A failure unwinds that owner with the scope.
                ssa_statement(*b, *flow, n.c)
            }
        case SsaOp.Discard:
            value := ssa_expression(*b, *flow, n.a)
            if ssa_owned_tagged(b.values[value].type) && b.nodes[n.a].value.op != SsaOp.Read {
                _ = ssa_value(*b, flow, SsaValue{op: SsaOp.Drop, origin: id, a: value})
            }
        case SsaOp.Map_Set:
            base := ssa_expression(*b, *flow, n.a)
            key := ssa_expression(*b, *flow, n.b)
            key_scope := flow.cleanup
            snapshot := 0
            if ssa_map_key(b.values[base].type) == Ssa_Text_View && b.values[key].op != SsaOp.Text_Literal && (n.hint & 2) == 0 {
                // Assignment must retain the key before computing its RHS.
                // Register the temporary before lowering a fallible expression.
                snapshot = ssa_value(*b, flow, SsaValue{op: SsaOp.Clone, type: Ssa_Text, origin: id, a: key})
                ssa_cleanup_add(*b, *flow, SsaCleanup{drop: snapshot, origin: id})
                key = ssa_value(*b, flow, SsaValue{op: SsaOp.Borrow_Text, type: Ssa_Text_View, origin: id, a: snapshot})
            }
            old, slot := 0, 0
            element := verify_payload(b.values[base].type)
            if n.literal != 0 {
                if (n.hint & 1) != 0 {
                    slot = ssa_value(*b, flow, SsaValue{op: SsaOp.Map_Slot, type: ssa_reference(element), origin: id, a: base, b: key})
                    old = ssa_value(*b, flow, SsaValue{op: SsaOp.Read_Ref, type: element, origin: id, a: slot})
                } else {
                    old = ssa_value(*b, flow, SsaValue{op: SsaOp.Map_Default, type: element, origin: id, a: base, b: key})
                }
            }
            item := ssa_expression(*b, *flow, n.c)
            if old != 0 {
                item = ssa_value(*b, flow, SsaValue{op: SsaOp(n.literal), type: element, origin: id, a: old, b: item})
            }
            if slot != 0 {
                _ = ssa_value(*b, flow, SsaValue{op: SsaOp.Write_Ref, origin: id, a: slot, b: item})
            } else {
                _ = ssa_value(*b, flow, SsaValue{op: n.op, origin: id, a: base, b: key, c: item})
            }
            if snapshot != 0 {
                _ = ssa_value(*b, flow, SsaValue{op: SsaOp.Drop, origin: id, a: snapshot})
                flow.cleanup = key_scope
            }
        case SsaOp.Write_Ref:
            // Assignment snapshots the index, computes the RHS, then checks
            // the final location. A compound RHS already reads the old field.
            // Only a constant or an immutable SSA index can be replayed here.
            item := ssa_expression(*b, *flow, n.b)
            address := ssa_expression(*b, *flow, n.a)
            _ = ssa_value(*b, flow, SsaValue{op: n.op, origin: id, a: address, b: item})
        case SsaOp.Field_List_Replace, SsaOp.Field_Text_Replace, SsaOp.Record_Replace:
            replacement := ssa_expression(*b, *flow, n.b)
            address := ssa_expression(*b, *flow, n.a)
            _ = ssa_value(*b, flow, SsaValue{op: n.op, origin: id, a: address, b: replacement})
            if n.op == SsaOp.Record_Replace && b.nodes[n.b].value.op != SsaOp.Read {
                // End the temporary after its contents move to the destination.
                _ = ssa_value(*b, flow, SsaValue{op: SsaOp.Drop, origin: id, a: replacement})
            }
        case SsaOp.Store_Checked, SsaOp.Field_List_Store:
            address := ssa_expression(*b, *flow, n.a)
            second := ssa_expression(*b, *flow, n.b)
            third := ssa_expression(*b, *flow, n.c)
            _ = ssa_value(*b, flow, SsaValue{op: n.op, origin: id, a: address, b: second, c: third, literal: n.literal})
        case SsaOp.Return:
            value := n.a != 0 ? ssa_expression(*b, *flow, n.a) : 0
            ssa_return(*b, *flow, b.result != Ssa_No_Type ? value : 0, id, 0)
        case SsaOp.If, SsaOp.If_Present:
            source := ssa_expression(*b, *flow, n.a)
            condition := n.op == SsaOp.If ? source :
            ssa_value(*b, flow, SsaValue{op: SsaOp.Tag, type: Ssa_Bool, origin: id, a: source})
            yes := flow.clone()
            no := flow.clone()
            yes.block = ssa_block(*b)
            no.block = ssa_block(*b)
            ssa_end(*b, flow, SsaOp.Branch, id, condition, yes.block, no.block)
            owned := n.op == SsaOp.If_Present && ssa_owned_tagged(b.values[source].type)
            scope := flow.cleanup
            if owned {
                ssa_cleanup_add(*b, *yes, SsaCleanup{drop: source, origin: id})
                ssa_cleanup_add(*b, *no, SsaCleanup{drop: source, origin: id})
            }
            if n.place != 0 {
                place := b.places[n.place].value
                op := owned ? SsaOp.Tagged_Take : SsaOp.Payload
                value := ssa_value(*b, &yes, SsaValue{op: op, type: place.type, origin: id, a: source})
                yes.places[n.place] = value
                if place.owned {
                    ssa_cleanup_add(*b, *yes, SsaCleanup{drop: value, origin: id})
                }
            }
            ssa_statement(*b, *yes, n.b)
            if n.place != 0 {
                yes.places[n.place] = 0
            }
            ssa_statement(*b, *no, n.c)
            if owned {
                if yes.block != 0 {
                    ssa_cleanup_to(*b, *yes, scope, 0)
                }
                if no.block != 0 {
                    ssa_cleanup_to(*b, *no, scope, 0)
                }
            }
            if yes.block == 0 || no.block == 0 {
                flow = yes.block != 0 ? yes : no
                return
            }
            flow.block = ssa_block(*b)
            ssa_end(*b, &yes, SsaOp.Jump, id, yes: flow.block)
            ssa_end(*b, &no, SsaOp.Jump, id, yes: flow.block)
            for i in 1..b.places.len {
                if flow.places[i] != 0 {
                    type_id := b.places[i].value.type
                    flow.places[i] = ssa_phi(*b, flow, type_id, id, yes.places[i], no.places[i], yes.block, no.block)
                }
            }
        case SsaOp.Switch, SsaOp.Result_Switch:
            ssa_switch_statement(*b, *flow, id)
        case SsaOp.While, SsaOp.For_Range:
            ssa_loop_statement(*b, *flow, id)
        case SsaOp.Break, SsaOp.Continue:
            loop := flow.loop
            for loop != 0 && b.loops[loop].id != n.loop {
                loop = b.loops[loop].outer
            }
            assert(loop != 0)
            target := b.loops[loop]
            ssa_cleanup_to(*b, *flow, target.cleanup, 0)
            ssa_join_jump(*b, *flow, n.op == SsaOp.Break ? target.break_target : target.continue_target, id)
        }
    }

    fun kc_ssa_lower(procedure: int) -> bool {
        if procedure != hir_owner || scalar_meta.root <= 0 || scalar_meta.root >= ssa_pending.nodes.len {
            return false
        }
        b := ssa_pending.take()
        _ = ssa_block(*b)
        b.values.push(SsaValue{})
        b.cleanups.push(SsaCleanup{})
        b.loops.push(SsaLoop{})
        flow := SsaFlow{block: ssa_block(*b)}
        for _ in 0..b.places.len {
            flow.places.push(0)
        }
        for i in 1..=b.params {
            place := b.places[i].value
            flow.places[i] = ssa_value(*b, &flow, SsaValue{op: SsaOp.Param, type: place.type, origin: -i,
                literal: i - 1, extent: place.extent, mutable_reference: place.mutable_reference})
        }
        ssa_statement(*b, *flow, scalar_meta.root)
        if flow.block != 0 && b.result == Ssa_No_Type {
            ssa_end(*b, &flow, SsaOp.Return, scalar_meta.root)
            flow.block = 0
        }
        if flow.block != 0 || b.too_large || b.blocks.len > 256 || b.values.len > 8192 {
            return false
        }
        if !mir_from_ssa(*b) {
            return false
        }
        ssa_pending = b.take()
        return true
    }

