    // The verifier and optimizer consume the same target-independent records.
    // Each completed stage hands its verified graph to its immediate consumer.
    // Interference sets use one bit per owner. Limit int/bool scratch
    // to 1 KiB even before coloring, including branch-heavy functions.
    const MirInlineOwners = 16

    struct MirValue {
        op: SsaOp
        type: SsaType
        a, b, c, block, inputs, arguments, literal, storage, extent: int
        live, mutable_reference, header_stable, discarded: bool
        effects: int
    }

    struct MirBlock {
        code: list[int]
        term: SsaOp
        value, yes, no, preheader: int
        reachable: bool
    }

    struct MirTarget {
        result: SsaType
        arguments: list[SsaType]
        view_checked, readonly: bool
        view_from: u64
    }

    struct MirGraph {
        blocks: list[MirBlock]
        values: list[MirValue]
        phis: list[list[SsaInput]]
        calls: list[list[int]]
        targets: list[MirTarget]
        order: list[int]
        dominators: list[u64[4]]
        result: SsaType
        params, inline_slots, inline_owners: int
        view_checked: bool
        view_from: u64
        induction: list[SsaInduction]
        folded, common, copies, bounds, branches: int
    }

    fun ssa_text(t: SsaType) -> bool = t == Ssa_Text_View || t == Ssa_Text

    fun ssa_owned_type(t: SsaType) -> bool = ssa_task(t) || ssa_channel_owner(t) || ssa_map(t) || verify_list(t) || t == Ssa_Text || ssa_owned_record(t) || ssa_owned_tagged(t)

    fun verify_list(type_id: SsaType) -> bool {
        if int(type_id) > int(Ssa_Type_Count) {
            return ssa_aggregate(type_id).shape == SsaShape.List
        }
        return (int(type_id) >= int(Ssa_F32x4_List) && int(type_id) <= int(Ssa_U64x2_List)) ||
        (int(type_id) >= int(Ssa_I8_List) && int(type_id) <= int(Ssa_Rune_List)) ||
        type_id == Ssa_Int_List || type_id == Ssa_Bool_List ||
        type_id == Ssa_F16_List || type_id == Ssa_F32_List || type_id == Ssa_F64_List
    }

    fun verify_option(type_id: SsaType) -> bool {
        if int(type_id) > int(Ssa_Type_Count) {
            entry := ssa_aggregate(type_id)
            return entry.shape == SsaShape.Optional || (entry.shape == SsaShape.Owned_Tagged && entry.error_type == Ssa_No_Type)
        }
        return type_id == Ssa_Option_Int || type_id == Ssa_Option_Bool
    }

    fun verify_owner(op: SsaOp, type_id: SsaType) -> bool {
        if ssa_channel_owner(type_id) {
            return op == SsaOp.Channel_Empty || op == SsaOp.Channel_New || op == SsaOp.Channel_Clone ||
            op == SsaOp.Channel_Take || op == SsaOp.Move
        }
        if ssa_task(type_id) {
            return op == SsaOp.Task_Start
        }
        if op == SsaOp.Tagged_Take {
            return ssa_owned_type(type_id)
        }
        if ssa_owned_tagged(type_id) {
            return op == SsaOp.Tagged_Make || op == SsaOp.Tagged_Move || op == SsaOp.Call
        }
        if op == SsaOp.Record_Take {
            return ssa_owned_record(type_id)
        }
        if op == SsaOp.Record_Local {
            return !ssa_read_reference(type_id) && ssa_memory_record(verify_pointee(type_id))
        }
        if op == SsaOp.Call {
            return ssa_owned_type(type_id)
        }
        if op == SsaOp.Text_Empty || op == SsaOp.Text_Static {
            return type_id == Ssa_Text
        }
        return op == SsaOp.Map_Empty || op == SsaOp.List_Empty || op == SsaOp.List_Make || op == SsaOp.Move || op == SsaOp.Clone
    }

    fun verify_element(type_id: SsaType) -> SsaType {
        if int(type_id) > int(Ssa_Type_Count) {
            entry := ssa_aggregate(type_id)
            return entry.shape == SsaShape.List || entry.shape == SsaShape.Array ? entry.payload : Ssa_No_Type
        }
        if int(type_id) >= int(Ssa_F32x4_Array) && int(type_id) <= int(Ssa_U64x2_List) {
            first := verify_list(type_id) ? Ssa_F32x4_List : Ssa_F32x4_Array
            return SsaType(int(Ssa_F32x4) + int(type_id) - int(first))
        }
        if int(type_id) >= int(Ssa_I8_Array) && int(type_id) <= int(Ssa_Rune_List) {
            first := verify_list(type_id) ? Ssa_I8_List : Ssa_I8_Array
            return SsaType(int(Ssa_I8) + int(type_id) - int(first))
        }
        switch type_id {
        case Ssa_F16_List, Ssa_F16_Array:
            return Ssa_F16
        case Ssa_F32_List, Ssa_F32_Array:
            return Ssa_F32
        case Ssa_F64_List, Ssa_F64_Array:
            return Ssa_F64
        case Ssa_Int_List, Ssa_Int_Array:
            return Ssa_Int
        case Ssa_Bool_List, Ssa_Bool_Array:
            return Ssa_Bool
        }
        return Ssa_No_Type
    }

    fun verify_payload(type_id: SsaType) -> SsaType {
        if int(type_id) > int(Ssa_Type_Count) {
            return ssa_aggregate(type_id).payload
        }
        switch type_id {
        case Ssa_Option_Int, Ssa_Result_Int_Int, Ssa_Result_Int_Bool:
            return Ssa_Int
        case Ssa_Option_Bool, Ssa_Result_Bool_Int, Ssa_Result_Bool_Bool:
            return Ssa_Bool
        }
        return Ssa_No_Type
    }

    fun verify_error(type_id: SsaType) -> SsaType {
        return ssa_result(type_id) ? ssa_error(type_id) : Ssa_No_Type
    }

    fun verify_pointee(type_id: SsaType) -> SsaType {
        if int(type_id) > int(Ssa_Type_Count) {
            entry := ssa_aggregate(type_id)
            return entry.shape == SsaShape.Reference || entry.shape == SsaShape.Read_Reference ||
            entry.shape == SsaShape.Owned_Record ? entry.payload : Ssa_No_Type
        }
        if int(type_id) >= int(Ssa_F32x4_Ref) && int(type_id) <= int(Ssa_U64x2_Ref) {
            return SsaType(int(type_id) - int(Ssa_F32x4_Ref) + int(Ssa_F32x4))
        }
        if int(type_id) >= int(Ssa_I8_Ref) && int(type_id) <= int(Ssa_Rune_Ref) {
            return SsaType(int(type_id) - int(Ssa_I8_Ref) + int(Ssa_I8))
        }
        return type_id == Ssa_F16_Ref ? Ssa_F16 :
        type_id == Ssa_F32_Ref ? Ssa_F32 :
        type_id == Ssa_F64_Ref ? Ssa_F64 :
        type_id == Ssa_Int_Ref ? Ssa_Int :
        type_id == Ssa_Bool_Ref ? Ssa_Bool : Ssa_No_Type
    }

    fun verify_edge(block: &MirBlock, target: int) -> bool {
        return block.yes == target || block.no == target
    }

    fun verify_operand(g: &MirGraph, argument, block, use: int) -> bool {
        if argument <= 0 || argument >= g.values.len {
            return false
        }
        definition := g.values[argument]
        if !definition.live || definition.block <= 0 || definition.block >= g.blocks.len {
            return false
        }
        if block != definition.block {
            bits := g.dominators[block][definition.block / 64]
            return ((bits >> u64(definition.block % 64)) & u64(1)) != 0
        }
        return use == 0 || g.order[argument] < g.order[use]
    }

    fun mir_incoming(g: &MirGraph) -> list[list[int]] {
        incoming: list[list[int]]
        incoming.reserve(g.blocks.len)
        for _ in &g.blocks {
            incoming.push({})
        }
        for id in 1..g.blocks.len {
            block := &g.blocks[id]
            if block.reachable {
                if block.yes != 0 {
                    incoming[block.yes].push(id)
                }
                if block.no != 0 {
                    incoming[block.no].push(id)
                }
            }
        }
        return incoming
    }

    // Both the verifier and value numbering need the same graph property.
    // Build predecessor lists once, including both successors of every branch.
    fun mir_dominators(g: *MirGraph) {
        incoming := mir_incoming(g)
        for i in 0..g.blocks.len {
            bits: u64[4]
            if i > 1 && g.blocks[i].reachable {
                for word in 0..4 {
                    bits[word] = 0xffffffffffffffff
                }
            }
            g.dominators.push(bits)
        }
        g.dominators[1][0] = 2
        changed := true
        for changed {
            changed = false
            for i in 2..g.blocks.len {
                if !g.blocks[i].reachable {
                    continue
                }
                mask: u64[4] = {0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff}
                for pred in &incoming[i] {
                    for word in 0..4 {
                        mask[word] &= g.dominators[pred][word]
                    }
                }
                mask[i / 64] |= u64(1) << u64(i % 64)
                for word in 0..4 {
                    if mask[word] != g.dominators[i][word] {
                        changed = true
                        g.dominators[i][word] = mask[word]
                    }
                }
            }
        }
    }

    fun verify_structure(g: *MirGraph) -> bool {
        if ssa_task(g.result) || ssa_channel_owner(g.result) {
            return false
        }
        for _ in &g.values {
            g.order.push(0)
        }
        for i in 1..g.blocks.len {
            b := &g.blocks[i]
            if b.term != SsaOp.Return && b.term != SsaOp.Jump &&
            b.term != SsaOp.Branch && b.term != SsaOp.Unreachable {
                return false
            }
            if b.term == SsaOp.Jump || b.term == SsaOp.Branch {
                if b.yes <= 0 || b.yes >= g.blocks.len {
                    return false
                }
            } else if b.yes != 0 || b.no != 0 {
                return false
            }
            if b.term == SsaOp.Jump && b.no != 0 {
                return false
            }
            if b.term == SsaOp.Branch && (b.no <= 0 || b.no >= g.blocks.len || b.no == b.yes) {
                return false
            }
            for j, id in &b.code {
                if id <= 0 || id >= g.values.len || g.values[id].block != i || g.order[id] != 0 {
                    return false
                }
                g.order[id] = j + 1
            }
        }
        for i in 1..g.values.len {
            v := g.values[i]
            if g.order[i] == 0 {
                return false
            }
            if i <= g.params {
                if v.op != SsaOp.Param || v.block != 1 || v.literal != i - 1 ||
                v.type == Ssa_No_Type || v.type == Ssa_Give_State {
                    return false
                }
            } else if v.op == SsaOp.Param {
                return false
            }
        }
        queue: list[int] = {1}
        g.blocks[1].reachable = true
        at := 0
        for at < queue.len {
            b := &g.blocks[queue[at]]
            nexts: int[2] = {b.yes, b.no}
            for next in &nexts {
                if next != 0 && !g.blocks[next].reachable {
                    g.blocks[next].reachable = true
                    queue.push(next)
                }
            }
            at += 1
        }
        mir_dominators(*g)
        for i in 1..g.blocks.len {
            b := &g.blocks[i]
            if !b.reachable {
                continue
            }
            if b.term == SsaOp.Return && verify_list(verify_pointee(g.result)) {
                return false
            }
            if b.term == SsaOp.Return && g.result == Ssa_No_Type {
                if b.value != 0 {
                    return false
                }
            } else if b.term != SsaOp.Jump {
                if !verify_operand(g, b.value, i, 0) ||
                g.values[b.value].type != (b.term == SsaOp.Branch ? Ssa_Bool : g.result) {
                    return false
                }
            }
        }
        return true
    }

    fun ssa_wraps(op: SsaOp) -> bool = op == SsaOp.Some || op == SsaOp.Ok || op == SsaOp.Fail

    fun verify_tagged(g: &MirGraph, value: &MirValue) -> bool {
        if ssa_owned_tagged(g.values[value.a].type) {
            // The checked variant must belong to a snapshot, not a replaceable
            // local. Otherwise a write could change the tag after the branch.
            for v in &g.values {
                if v.live && v.op == SsaOp.Write && v.a == value.a {
                    return false
                }
            }
        }
        for i in 1..g.blocks.len {
            b := &g.blocks[i]
            if !b.reachable || b.term != SsaOp.Branch || b.value == 0 {
                continue
            }
            condition := g.values[b.value]
            if condition.op != SsaOp.Tag || condition.a != value.a {
                continue
            }
            success := value.op == SsaOp.Payload || (value.op == SsaOp.Tagged_Take && value.literal == 0)
            excluded := success ? b.yes : b.no
            visited: list[bool]
            for _ in &g.blocks {
                visited.push(false)
            }
            queue: list[int] = {1}
            visited[1] = true
            at := 0
            for at < queue.len {
                id := queue[at]
                nexts: int[2] = {g.blocks[id].yes, g.blocks[id].no}
                for next in &nexts {
                    if next != 0 && !visited[next] && !(id == i && next == excluded) {
                        visited[next] = true
                        queue.push(next)
                    }
                }
                at += 1
            }
            if !visited[value.block] {
                return true
            }
        }
        return false
    }

    fun verify_packet(g: &MirGraph, id, block: int, a: SsaType) -> bool {
        v := g.values[id]
        if v.op == SsaOp.Broadcast {
            return ssa_packet(v.type) && ssa_lane(v.type) == a && v.b == 0 && v.c == 0
        }
        if !ssa_packet(a) {
            return false
        }
        if v.b != 0 && !verify_operand(g, v.b, block, id) {
            return false
        }
        if v.c != 0 && !verify_operand(g, v.c, block, id) {
            return false
        }
        b := v.b == 0 ? Ssa_No_Type : g.values[v.b].type
        c := v.c == 0 ? Ssa_No_Type : g.values[v.c].type
        lane := ssa_lane(a)
        valid_index := v.literal >= 0 && v.literal < ssa_lanes(a)
        if v.c != 0 && v.op != SsaOp.Lane_Store && v.op != SsaOp.Lane_Write_Proven && v.op != SsaOp.Packet_Select && v.op != SsaOp.Packet_Clamp {
            return false
        }
        part switch v.op {
        case SsaOp.Lane_Get:
            return valid_index && v.type == lane && v.b == 0
        case SsaOp.Lane_Put:
            return valid_index && v.type == a && b == lane
        case SsaOp.Lane_Load, SsaOp.Lane_Read_Proven:
            return v.literal == 0 && b == Ssa_Int && v.type == lane
        case SsaOp.Lane_Store, SsaOp.Lane_Write_Proven:
            return v.literal == 0 && b == Ssa_Int && c == lane && v.type == a
        case SsaOp.Packet_Sqrt:
            return v.type == a && v.b == 0 && ssa_float(lane)
        case SsaOp.Packet_Abs:
            return v.type == a && v.b == 0 && (v.literal == 0 || (v.literal == 1 && a == Ssa_I32x4))
        case SsaOp.Packet_All, SsaOp.Packet_Any:
            return v.type == Ssa_Bool && v.b == 0 && a == ssa_mask(a)
        case SsaOp.Packet_Select:
            return v.type == a && b == a && c == ssa_mask(a)
        case SsaOp.Packet_Clamp:
            return v.type == a && b == a && c == a
        case SsaOp.Packet_Shuffle:
            return v.type == a && b == ssa_mask(a)
        case SsaOp.Neg, SsaOp.Copy:
            return v.type == a && v.b == 0
        case SsaOp.Bit_Not:
            return v.type == a && v.b == 0 && ssa_integer(lane)
        case SsaOp.Add, SsaOp.Sub, SsaOp.Mul, SsaOp.Packet_Min, SsaOp.Packet_Max:
            return v.type == a && b == a
        case SsaOp.Float_Div:
            return v.type == a && b == a && ssa_float(lane)
        case SsaOp.Bit_And, SsaOp.Bit_Or, SsaOp.Bit_Xor:
            return v.type == a && b == a && ssa_integer(lane)
        case SsaOp.Eq, SsaOp.Ne, SsaOp.Lt, SsaOp.Le, SsaOp.Gt, SsaOp.Ge:
            return v.type == ssa_mask(a) && b == a
        }
        return false
    }

    fun mir_element_address(op: SsaOp) -> bool = op == SsaOp.Element_Address_Checked || op == SsaOp.Element_Address

    fun mir_field_projection(op: SsaOp) -> bool = op == SsaOp.Field_Address || op == SsaOp.Record_Borrow

    // Follow the projection back to the original borrow. A list element is
    // invalid across reallocation, owner transfer, a call or a suspension.
    // Require the complete projection and its immediate use in one block.
    fun verify_projection(g: &MirGraph, pointer, use: int, argument: bool = false) -> bool {
        root, fields := pointer, 0
        for mir_field_projection(g.values[root].op) {
            fields += 1
            if fields >= g.values.len {
                return false
            }
            parent := g.values[root].a
            if !verify_operand(g, parent, g.values[root].block, root) {
                return false
            }
            root = parent
        }
        base := g.values[root]
        if base.op == SsaOp.Param {
            return base.mutable_reference || ssa_read_reference(base.type)
        }
        if base.op == SsaOp.Record_Local || ssa_owned_record(base.type) {
            return verify_owner(base.op, base.type)
        }
        if !argument && base.op == SsaOp.Map_Slot && base.block == g.values[use].block {
            for i in g.order[root]..(g.order[use] - 1) {
                v := g.values[g.blocks[base.block].code[i]]
                if !v.live {
                    continue
                }
                switch v.op {
                case SsaOp.Read_Ref:
                    if v.a != root {
                        return false
                    }
                case SsaOp.Integer, SsaOp.Copy, SsaOp.Convert, SsaOp.Convert_Checked,
                    SsaOp.Add, SsaOp.Sub, SsaOp.Mul, SsaOp.Neg,
                    SsaOp.Checked_Add, SsaOp.Checked_Sub, SsaOp.Checked_Mul, SsaOp.Checked_Neg,
                    SsaOp.Bit_And, SsaOp.Bit_Or, SsaOp.Bit_Xor, SsaOp.Bit_Not,
                    SsaOp.Shl, SsaOp.Shr, SsaOp.Shl_Checked, SsaOp.Shr_Checked,
                    SsaOp.Div, SsaOp.Div_Checked, SsaOp.Rem:
                    continue
                default:
                    return false
                }
            }
            return true
        }
        if argument || !mir_element_address(base.op) || base.block != g.values[use].block {
            return false
        }
        // Only projections in this chain may intervene, not even a second
        // memory access. The check is also valid before effects are computed.
        return g.order[root] + fields + 1 == g.order[use]
    }

    // These projections are descriptor locations, distinct from owners and
    // ordinary list parameters. Only verified list operations can use them.
    fun verify_list_projection(g: &MirGraph, pointer, use: int, write: bool = false) -> SsaType {
        base := g.values[pointer]
        list_type := verify_pointee(base.type)
        element := verify_element(list_type)
        if base.op != SsaOp.Field_Address || !verify_list(list_type) ||
        (!ssa_numeric(element) && element != Ssa_Bool) ||
        (write && ssa_read_reference(base.type)) || !verify_projection(g, pointer, use) {
            return Ssa_No_Type
        }
        return list_type
    }

    fun verify_view_value(v: &MirValue) -> bool =
    v.type == Ssa_Text_View && (v.op == SsaOp.Call || v.op == SsaOp.Phi || v.op == SsaOp.Copy || v.op == SsaOp.Read_Text_View)

    // Track origins through value dependencies, including loop backedges.
    // All dependencies must be valid and connected to a parameter or static seed.
    struct ViewOrigin {
        seen, grounded, queued: bool
        from: u64
        first_use: int
    }

    struct ViewOriginUse {
        value, next: int
    }

    struct ViewOrigins {
        values: list[ViewOrigin]
        uses: list[ViewOriginUse]
        pending: list[int]
    }

    fun verify_view_require(origins: *ViewOrigins, id, use: int) -> bool {
        if id <= 0 || id >= origins.values.len {
            return false
        }
        if !origins.values[id].seen {
            origins.values[id].seen = true
            origins.pending.push(id)
        }
        if use != 0 {
            first := origins.values[id].first_use
            origins.values[id].first_use = origins.uses.len
            origins.uses.push(ViewOriginUse{value: use, next: first})
        }
        return true
    }

    fun verify_view_seed(origins: *ViewOrigins, id, parameter: int) -> bool {
        if parameter < 0 || parameter >= 64 {
            return false
        }
        origins.values[id].from = u64(1) << u64(parameter)
        origins.values[id].grounded = true
        return true
    }

    fun verify_view_source(g: &MirGraph, origins: *ViewOrigins, id: int) -> bool {
        v := g.values[id]
        if !v.live || !g.blocks[v.block].reachable {
            return false
        }
        if v.op == SsaOp.Param && (v.type == Ssa_Text_View || v.type == Ssa_Text || ssa_memory_record(verify_pointee(v.type))) {
            return verify_view_seed(*origins, id, v.literal)
        }
        if v.op == SsaOp.Text_Literal || v.op == SsaOp.Text_View_Empty {
            origins.values[id].grounded = true
            return true
        }
        if v.op == SsaOp.Read_Text_View {
            if !verify_projection(g, v.a, id) {
                return false
            }
            source := g.values[mir_field_root(g, v.a)]
            return source.op == SsaOp.Param && ssa_memory_record(verify_pointee(source.type)) &&
            verify_view_seed(*origins, id, source.literal)
        }
        if v.op == SsaOp.Borrow_Text || (v.op == SsaOp.Copy && v.type == Ssa_Text_View) {
            return verify_view_require(*origins, v.a, id)
        }
        if v.op == SsaOp.Phi && v.type == Ssa_Text_View {
            for input in &g.phis[v.inputs] {
                if g.blocks[input.predecessor].reachable && verify_edge(g.blocks[input.predecessor], v.block) &&
                !verify_view_require(*origins, input.value, id) {
                    return false
                }
            }
            return true
        }
        if v.op == SsaOp.Call && v.type == Ssa_Text_View {
            target := &g.targets[v.literal]
            if !target.view_checked || target.arguments.len > 64 ||
            (target.arguments.len < 64 && (target.view_from >> u64(target.arguments.len)) != 0) {
                return false
            }
            origins.values[id].grounded = target.view_from == 0
            for i, arg in &g.calls[v.arguments] {
                if (target.view_from & (u64(1) << u64(i))) != 0 &&
                !verify_view_require(*origins, arg, id) {
                    return false
                }
            }
            return true
        }
        return false
    }

    fun verify_view_propagate(origins: *ViewOrigins) {
        for id in 1..origins.values.len {
            if origins.values[id].grounded {
                origins.values[id].queued = true
                origins.pending.push(id)
            }
        }
        for origins.pending.len != 0 {
            id := origins.pending.pop() or 0
            current := origins.values[id]
            origins.values[id].queued = false
            edge := current.first_use
            for edge != 0 {
                use := origins.uses[edge]
                merged := origins.values[use.value].from | current.from
                if !origins.values[use.value].grounded || merged != origins.values[use.value].from {
                    origins.values[use.value].grounded = true
                    origins.values[use.value].from = merged
                    if !origins.values[use.value].queued {
                        origins.values[use.value].queued = true
                        origins.pending.push(use.value)
                    }
                }
                edge = use.next
            }
        }
    }

    fun verify_view_returns(g: &MirGraph) -> bool {
        returns := g.result == Ssa_Text_View
        needed := returns
        if !needed {
            for v in &g.values {
                if v.live && verify_view_value(v) {
                    needed = true
                    break
                }
            }
        }
        if !needed {
            return true
        }
        origins: ViewOrigins
        origins.uses.push(ViewOriginUse{})
        for _ in &g.values {
            origins.values.push(ViewOrigin{})
        }
        for id in 1..g.values.len {
            v := g.values[id]
            if v.live && g.blocks[v.block].reachable && verify_view_value(v) {
                _ = verify_view_require(*origins, id, 0)
            }
        }
        if returns {
            if !g.view_checked || g.params > 64 ||
            (g.params < 64 && (g.view_from >> u64(g.params)) != 0) {
                return false
            }
            for b in &g.blocks {
                if b.reachable && b.term == SsaOp.Return && !verify_view_require(*origins, b.value, 0) {
                    return false
                }
            }
        }
        for origins.pending.len != 0 {
            id := origins.pending.pop() or 0
            if !verify_view_source(g, *origins, id) {
                return false
            }
        }
        verify_view_propagate(*origins)
        if returns {
            for b in &g.blocks {
                if b.reachable && b.term == SsaOp.Return && (origins.values[b.value].from & ~g.view_from) != 0 {
                    return false
                }
            }
        }
        mask: u64
        for origin in &origins.values {
            if origin.seen && !origin.grounded {
                return false
            }
            mask |= origin.from
        }
        if mask != 0 {
            // Until regions track individual invalidations, mutable memory,
            // lifetime changes and suspension conservatively keep this body on C.
            // Effects come from opcodes even before the optimizer has run.
            for v in &g.values {
                if !v.live || !g.blocks[v.block].reachable {
                    continue
                }
                if v.op == SsaOp.Call {
                    if !g.targets[v.literal].readonly {
                        return false
                    }
                } else if (v.effects & (MEMORY_WRITE | MEMORY_LIFETIME | MEMORY_SCHEDULE)) != 0 {
                    return false
                }
            }
        }
        return true
    }

    fun verify_channel_operand(value: MirValue) -> bool =
    (ssa_channel_view(value.type) && value.op == SsaOp.Param && !value.mutable_reference) ||
    (ssa_channel_owner(value.type) && verify_owner(value.op, value.type))

    fun verify_instruction(g: &MirGraph, id, block: int) -> bool {
        v := g.values[id]
        if !v.live {
            return true
        }
        if (ssa_task(v.type) || ssa_channel_owner(v.type)) && !verify_owner(v.op, v.type) {
            return false
        }
        if ssa_memory_record(v.type) || (verify_list(verify_pointee(v.type)) && v.op != SsaOp.Field_Address) {
            return false
        }
        if (v.op == SsaOp.Load_Checked || v.op == SsaOp.Store_Checked) && v.literal != 0 && v.literal != 1 {
            return false
        }
        inline_owner := v.op == SsaOp.List_Empty && v.literal == 8
        if inline_owner && ssa_record(verify_element(v.type)) &&
        ce_layout(ssa_aggregate(verify_element(v.type)).native).size > 64 {
            return false
        }
        if v.storage < 0 || v.storage > g.inline_slots || (v.storage != 0 && !inline_owner) ||
        (g.inline_slots != 0 && inline_owner && v.storage == 0) {
            return false
        }
        statement := v.op == SsaOp.Map_Set || v.op == SsaOp.Map_Clear || v.op == SsaOp.Map_Reserve ||
        v.op == SsaOp.Text_Push || v.op == SsaOp.Text_Clear || v.op == SsaOp.Text_Reserve ||
        v.op == SsaOp.Write || v.op == SsaOp.Field_List_Replace ||
        v.op == SsaOp.Field_Text_Replace || v.op == SsaOp.Record_Replace || v.op == SsaOp.Call || v.op == SsaOp.Call_Indirect || v.op == SsaOp.Task_Start ||
        v.op == SsaOp.Write_Ref || v.op == SsaOp.Give_Poll || v.op == SsaOp.Channel_Close || v.op == SsaOp.Channel_Send ||
        v.op == SsaOp.Store || v.op == SsaOp.Store_Checked || v.op == SsaOp.Field_List_Store || v.op == SsaOp.List_Push ||
        v.op == SsaOp.List_Clear || v.op == SsaOp.List_Reserve || v.op == SsaOp.List_Hint ||
        v.op == SsaOp.Drop || v.op == SsaOp.End_Lifetime
        if (v.type == Ssa_No_Type && !statement) ||
        (v.op != SsaOp.Param && !mir_field_projection(v.op) && v.op != SsaOp.Map_Slot && !mir_element_address(v.op) && v.op != SsaOp.Text_Literal && v.op != SsaOp.Text_View_Empty && v.op != SsaOp.Borrow_Text && !verify_view_value(v) && ssa_address(v.type) && !verify_owner(v.op, v.type)) {
            return false
        }
        if v.op == SsaOp.Give_Init {
            return v.type == Ssa_Give_State && v.a == 0 && v.b == 0
        }
        if v.type == Ssa_Give_State {
            return false
        }
        if v.op == SsaOp.Give_Poll {
            return v.type == Ssa_No_Type && v.b == 0 && verify_operand(g, v.a, block, id) &&
            g.values[v.a].op == SsaOp.Give_Init
        }
        if v.op == SsaOp.Phi {
            if block == 1 || v.inputs < 0 || v.inputs >= g.phis.len {
                return false
            }
            seen: bool[256]
            for input in &g.phis[v.inputs] {
                pred := input.predecessor
                if pred <= 0 || pred >= g.blocks.len || seen[pred] {
                    return false
                }
                seen[pred] = true
                if g.blocks[pred].reachable && verify_edge(g.blocks[pred], block) &&
                (!verify_operand(g, input.value, pred, 0) || g.values[input.value].type != v.type) {
                    return false
                }
            }
            for pred in 1..g.blocks.len {
                if g.blocks[pred].reachable && verify_edge(g.blocks[pred], block) && !seen[pred] {
                    return false
                }
            }
            return true
        }
        if v.op == SsaOp.Call || v.op == SsaOp.Task_Start {
            if v.literal < 0 || v.literal >= g.targets.len || v.arguments < 0 || v.arguments >= g.calls.len {
                return false
            }
            target := &g.targets[v.literal]
            arguments := &g.calls[v.arguments]
            start := v.op == SsaOp.Task_Start
            if start && ((v.type != Ssa_No_Type && !ssa_task(v.type)) || v.a != 0 || v.b != 0 || v.c != 0) {
                return false
            }
            result := start && ssa_task(v.type) ? verify_payload(v.type) : v.type
            if target.result != result || target.arguments.len != arguments.len {
                return false
            }
            for i, argument in &arguments {
                if !verify_operand(g, argument, block, id) {
                    return false
                }
                source := g.values[argument]
                expected := target.arguments[i]
                if start && ssa_channel_view(expected) {
                    if !verify_channel_operand(source) || verify_payload(source.type) != verify_payload(expected) {
                        return false
                    }
                    continue
                }
                if source.type != expected || ssa_task(source.type) || ssa_channel_owner(source.type) ||
                (start && source.type != Ssa_Int && source.type != Ssa_Bool) {
                    return false
                }
                if mir_field_projection(source.op) &&
                (verify_list(verify_pointee(source.type)) || !verify_projection(g, argument, id, argument: true)) {
                    return false
                }
                if ssa_address(source.type) && source.op != SsaOp.Param && !mir_field_projection(source.op) && source.op != SsaOp.Text_Literal && source.op != SsaOp.Text_View_Empty && source.op != SsaOp.Borrow_Text && !verify_view_value(source) && !verify_owner(source.op, source.type) {
                    return false
                }
            }
            return true
        }
        if v.op == SsaOp.Task_Wait || v.op == SsaOp.Task_Ready {
            if !verify_operand(g, v.a, block, id) || v.b != 0 || v.c != 0 || v.literal != 0 {
                return false
            }
            handle := g.values[v.a]
            output := v.op == SsaOp.Task_Ready ? Ssa_Bool : verify_payload(handle.type)
            return ssa_task(handle.type) && verify_owner(handle.op, handle.type) && v.type == output
        }
        if v.op == SsaOp.Channel_Empty || v.op == SsaOp.Channel_New || v.op == SsaOp.Channel_Clone || v.op == SsaOp.Channel_Take {
            if !ssa_channel_owner(v.type) || (v.op != SsaOp.Channel_Take && v.b != 0) || v.c != 0 || v.literal != 0 {
                return false
            }
            if v.op == SsaOp.Channel_Empty {
                return v.a == 0
            }
            if !verify_operand(g, v.a, block, id) {
                return false
            }
            source := g.values[v.a]
            if v.op == SsaOp.Channel_New {
                return source.type == Ssa_Int
            }
            if v.op == SsaOp.Channel_Take {
                if source.type != v.type || !verify_owner(source.op, source.type) {
                    return false
                }
                if v.b == 0 {
                    return true
                }
                if v.a == v.b || !verify_operand(g, v.b, block, id) {
                    return false
                }
                replacement := g.values[v.b]
                return replacement.type == v.type && verify_owner(replacement.op, replacement.type)
            }
            return verify_channel_operand(source) && verify_payload(source.type) == verify_payload(v.type)
        }
        if int(v.op) >= int(SsaOp.Channel_Try_Receive) && int(v.op) <= int(SsaOp.Channel_Send) {
            if !verify_operand(g, v.a, block, id) || v.c != 0 || v.literal != 0 {
                return false
            }
            source := g.values[v.a]
            if !verify_channel_operand(source) {
                return false
            }
            item := verify_payload(source.type)
            if v.op == SsaOp.Channel_Send {
                return v.type == Ssa_No_Type && verify_operand(g, v.b, block, id) && g.values[v.b].type == item
            }
            return v.b == 0 && (v.op == SsaOp.Channel_Close ? v.type == Ssa_No_Type :
                verify_option(v.type) && verify_payload(v.type) == item)
        }
        if v.op == SsaOp.Procedure_Address {
            if !ssa_procedure(v.type) || v.a != 0 || v.b != 0 || v.c != 0 ||
            v.literal < 0 || v.literal >= g.targets.len {
                return false
            }
            signature := ssa_aggregate(v.type)
            target := &g.targets[v.literal]
            if target.result != signature.payload || target.arguments.len != signature.count {
                return false
            }
            for i, argument in &target.arguments {
                if argument != ssa_procedure_argument(v.type, i) {
                    return false
                }
            }
            return true
        }
        if v.op == SsaOp.Procedure_Check {
            return ssa_procedure(v.type) && v.b == 0 && v.c == 0 && v.literal == 0 &&
            verify_operand(g, v.a, block, id) && g.values[v.a].type == v.type
        }
        if v.op == SsaOp.Call_Indirect {
            if !verify_operand(g, v.a, block, id) || v.b != 0 || v.c != 0 || v.literal != 0 ||
            v.arguments < 0 || v.arguments >= g.calls.len {
                return false
            }
            callee := g.values[v.a]
            if callee.op != SsaOp.Procedure_Check || !ssa_procedure(callee.type) {
                return false
            }
            signature := ssa_aggregate(callee.type)
            arguments := &g.calls[v.arguments]
            if signature.payload != v.type || signature.count != arguments.len {
                return false
            }
            for i, argument in &arguments {
                if !verify_operand(g, argument, block, id) ||
                g.values[argument].type != ssa_procedure_argument(callee.type, i) {
                    return false
                }
            }
            return true
        }
        if v.op == SsaOp.Tagged_Take {
            if v.b != 0 || v.c != 0 || (v.literal != 0 && v.literal != 1) || !verify_operand(g, v.a, block, id) {
                return false
            }
            tagged := g.values[v.a]
            member := v.literal == 0 ? verify_payload(tagged.type) : verify_error(tagged.type)
            return ssa_owned_tagged(tagged.type) && verify_owner(tagged.op, tagged.type) &&
            ssa_owned_type(v.type) && member == v.type && verify_tagged(g, v)
        }
        if v.op == SsaOp.Tagged_Move {
            if !ssa_owned_tagged(v.type) || v.b != 0 || v.c != 0 || v.literal != 0 ||
            !verify_operand(g, v.a, block, id) {
                return false
            }
            source := g.values[v.a]
            return source.type == v.type && verify_owner(source.op, source.type)
        }
        if ssa_owned_tagged(v.type) {
            if v.op != SsaOp.Tagged_Make || v.b != 0 || v.c != 0 || (v.literal != 0 && v.literal != 1) {
                return false
            }
            member := v.literal == 1 ? verify_payload(v.type) : verify_error(v.type)
            if member == Ssa_No_Type {
                return v.a == 0
            }
            if !verify_operand(g, v.a, block, id) {
                return false
            }
            source := g.values[v.a]
            return source.type == member && (!ssa_owned_type(member) ||
                (verify_owner(source.op, source.type) && !(source.op == SsaOp.List_Empty && source.literal != 0)))
        }
        if v.op == SsaOp.Map_Empty {
            return ssa_map(v.type) && v.a == 0 && v.b == 0 && v.c == 0 && v.literal == 0
        }
        if v.op == SsaOp.List_Empty || v.op == SsaOp.List_Make {
            if !verify_list(v.type) || v.a != 0 || v.b != 0 {
                return false
            }
            if v.op == SsaOp.List_Empty {
                return v.literal == 0 || v.literal == 8
            }
            if v.arguments < 0 || v.arguments >= g.calls.len || g.calls[v.arguments].len == 0 {
                return false
            }
            for item in &g.calls[v.arguments] {
                if !verify_operand(g, item, block, id) || g.values[item].type != verify_element(v.type) {
                    return false
                }
            }
            return true
        }
        if v.op == SsaOp.Param {
            return block == 1 && v.literal >= 0 && v.literal < g.params &&
            (!ssa_read_reference(v.type) || !v.mutable_reference)
        }
        if v.op == SsaOp.Text_Empty {
            return v.type == Ssa_Text && v.a == 0 && v.b == 0
        }
        if v.op == SsaOp.Text_View_Empty || v.op == SsaOp.Text_Literal {
            return v.a == 0 && v.b == 0 && v.c == 0 && v.type == Ssa_Text_View &&
            (v.op == SsaOp.Text_View_Empty ? v.literal == 0 : v.literal >= 0)
        }
        if v.op == SsaOp.Record_Zero {
            return v.a == 0 && v.b == 0 && v.c == 0 && ssa_record(v.type)
        }
        if v.op == SsaOp.Record_Local {
            return v.a == 0 && v.b == 0 && v.c == 0 && v.literal == 0 &&
            verify_owner(v.op, v.type) && ssa_local_record(verify_pointee(v.type))
        }
        if v.op == SsaOp.Packet_Zero {
            return v.a == 0 && v.b == 0 && v.c == 0 && ssa_packet(v.type)
        }
        if v.op == SsaOp.Float_Bits {
            return v.a == 0 && v.b == 0 && (v.type == Ssa_F64 ||
                (v.type == Ssa_F16 && v.literal >= 0 && v.literal <= 65535) ||
                (v.type == Ssa_F32 && v.literal >= 0 && v.literal <= 4294967295))
        }
        if v.op == SsaOp.Integer {
            return ssa_integer(v.type) && v.a == 0 && v.b == 0
        }
        if v.op == SsaOp.Boolean {
            return v.type == Ssa_Bool && (v.literal == 0 || v.literal == 1)
        }
        if v.op == SsaOp.None || (v.op == SsaOp.Ok && v.a == 0) {
            return v.a == 0 && v.b == 0 &&
            (v.op == SsaOp.None ? verify_option(v.type) : ssa_result(v.type) && verify_payload(v.type) == Ssa_No_Type)
        }
        if !verify_operand(g, v.a, block, id) {
            return false
        }
        base := g.values[v.a]
        a := base.type
        if ssa_task(a) && v.op != SsaOp.Drop {
            return false
        }
        if ssa_channel_owner(a) && v.op != SsaOp.Drop && v.op != SsaOp.Move && v.op != SsaOp.Write {
            return false
        }
        if ssa_owned_tagged(a) && v.op != SsaOp.Tag && v.op != SsaOp.Payload && v.op != SsaOp.Error && v.op != SsaOp.Drop && v.op != SsaOp.Write {
            return false
        }
        if v.op == SsaOp.Record_Borrow {
            return !ssa_owned_record(v.type) && ssa_memory_record(verify_pointee(v.type)) &&
            verify_pointee(v.type) == verify_pointee(a) && (base.op == SsaOp.Record_Local || ssa_owned_record(a)) &&
            verify_owner(base.op, a) && v.b == 0 && v.c == 0 && v.literal == 0
        }
        if v.op == SsaOp.Record_Take {
            return ssa_owned_record(v.type) && verify_pointee(v.type) == verify_pointee(a) &&
            (base.op == SsaOp.Record_Local || ssa_owned_record(a)) && verify_owner(base.op, a) &&
            v.b == 0 && v.c == 0 && v.literal == 0
        }
        if v.op == SsaOp.Record_Replace {
            record_owner := (base.op == SsaOp.Record_Local || ssa_owned_record(a)) && verify_owner(base.op, a)
            if (!record_owner && (base.op != SsaOp.Param || !base.mutable_reference)) ||
            ssa_read_reference(a) || !ssa_local_record(verify_pointee(a)) ||
            v.type != Ssa_No_Type || v.a == v.b || v.c != 0 || v.literal != 0 ||
            !verify_operand(g, v.b, block, id) {
                return false
            }
            source := g.values[v.b]
            return (source.op == SsaOp.Record_Local || ssa_owned_record(source.type)) &&
            verify_owner(source.op, source.type) && verify_pointee(source.type) == verify_pointee(a)
        }
        if v.op == SsaOp.Copy && v.type == Ssa_Text_View {
            return a == v.type && v.b == 0 && v.c == 0
        }
        if v.op == SsaOp.Field_Address {
            member := ssa_field(verify_pointee(a), v.literal)
            return member != Ssa_No_Type && verify_pointee(v.type) == member && v.b == 0 && v.c == 0 &&
            (!ssa_read_reference(a) || ssa_read_reference(v.type)) && verify_projection(g, v.a, id)
        }
        if v.op == SsaOp.Field_List_Length || v.op == SsaOp.Field_List_Load ||
        v.op == SsaOp.Field_List_Store || v.op == SsaOp.Field_List_Replace {
            writing := v.op == SsaOp.Field_List_Store || v.op == SsaOp.Field_List_Replace
            projected := verify_list_projection(g, v.a, id, writing)
            if projected == Ssa_No_Type || v.literal != 0 {
                return false
            }
            element := verify_element(projected)
            if v.op == SsaOp.Field_List_Length {
                return v.type == Ssa_Int && v.b == 0 && v.c == 0
            }
            if !verify_operand(g, v.b, block, id) {
                return false
            }
            if v.op == SsaOp.Field_List_Replace {
                source := g.values[v.b]
                return v.type == Ssa_No_Type && v.c == 0 &&
                source.type == projected && verify_owner(source.op, source.type) &&
                !(source.op == SsaOp.List_Empty && source.literal != 0)
            }
            if g.values[v.b].type != Ssa_Int {
                return false
            }
            if v.op == SsaOp.Field_List_Store {
                return v.type == Ssa_No_Type && verify_operand(g, v.c, block, id) && g.values[v.c].type == element
            }
            return v.type == element && v.c == 0
        }
        if v.op == SsaOp.Borrow_Text {
            return a == Ssa_Text && v.type == Ssa_Text_View && v.b == 0 && v.c == 0
        }
        if v.op == SsaOp.Field_Text_Length || v.op == SsaOp.Field_Text_Replace {
            if base.op != SsaOp.Field_Address || verify_pointee(a) != Ssa_Text ||
            v.c != 0 || v.literal != 0 || !verify_projection(g, v.a, id) {
                return false
            }
            if v.op == SsaOp.Field_Text_Length {
                return v.type == Ssa_Int && v.b == 0
            }
            if ssa_read_reference(a) || v.type != Ssa_No_Type || !verify_operand(g, v.b, block, id) {
                return false
            }
            source := g.values[v.b]
            return source.type == Ssa_Text && verify_owner(source.op, source.type)
        }
        if v.op == SsaOp.Read_Text_View {
            return v.type == Ssa_Text_View && v.b == 0 && v.c == 0 &&
            base.op == SsaOp.Field_Address && verify_pointee(a) == Ssa_Text && verify_projection(g, v.a, id)
        }
        if v.op == SsaOp.Field_Get || v.op == SsaOp.Field_Put {
            member := ssa_field(a, v.literal)
            if !ssa_record(a) || member == Ssa_No_Type || v.c != 0 {
                return false
            }
            if v.op == SsaOp.Field_Get {
                return v.type == member && v.b == 0
            }
            return v.type == a && verify_operand(g, v.b, block, id) && g.values[v.b].type == member
        }
        if v.op == SsaOp.Float_Sqrt {
            return ssa_float(a) && a == v.type && v.b == 0 && v.c == 0
        }
        if ssa_wraps(v.op) {
            return (v.op == SsaOp.Some ? verify_option(v.type) : ssa_result(v.type)) &&
            v.b == 0 && v.c == 0 && a == (v.op == SsaOp.Fail ? verify_error(v.type) : verify_payload(v.type))
        }
        if ssa_packet(a) || v.op == SsaOp.Broadcast {
            return verify_packet(g, id, block, a)
        }
        if v.op == SsaOp.Map_Read || v.op == SsaOp.Map_Get || v.op == SsaOp.Map_Has ||
        v.op == SsaOp.Map_Set || v.op == SsaOp.Map_Clear || v.op == SsaOp.Map_Reserve ||
        v.op == SsaOp.Map_Remove || v.op == SsaOp.Map_Length || v.op == SsaOp.Map_Default || v.op == SsaOp.Map_Slot {
            if v.literal != 0 {
                return false
            }
            if !ssa_map(a) || (base.op != SsaOp.Param && !verify_owner(base.op, a)) {
                return false
            }
            mutating := v.op == SsaOp.Map_Set || v.op == SsaOp.Map_Clear || v.op == SsaOp.Map_Reserve || v.op == SsaOp.Map_Remove || v.op == SsaOp.Map_Default || v.op == SsaOp.Map_Slot
            if mutating && !base.mutable_reference && !verify_owner(base.op, a) {
                return false
            }
            if v.op == SsaOp.Map_Length || v.op == SsaOp.Map_Clear {
                return v.b == 0 && v.c == 0 && v.type == (v.op == SsaOp.Map_Length ? Ssa_Int : Ssa_No_Type)
            }
            if !verify_operand(g, v.b, block, id) || g.values[v.b].type != (v.op == SsaOp.Map_Reserve ? Ssa_Int : ssa_map_key(a)) {
                return false
            }
            if v.op == SsaOp.Map_Set {
                return v.type == Ssa_No_Type && verify_operand(g, v.c, block, id) && g.values[v.c].type == verify_payload(a)
            }
            if v.c != 0 {
                return false
            }
            if v.op == SsaOp.Map_Reserve {
                return v.type == Ssa_No_Type
            }
            if v.op == SsaOp.Map_Slot {
                return verify_pointee(v.type) == verify_payload(a)
            }
            if v.op == SsaOp.Map_Get || v.op == SsaOp.Map_Remove {
                return verify_option(v.type) && verify_payload(v.type) == verify_payload(a)
            }
            return v.type == (v.op == SsaOp.Map_Has ? Ssa_Bool : verify_payload(a))
        }
        if v.op == SsaOp.Text_Clear || v.op == SsaOp.Text_Push || v.op == SsaOp.Text_Reserve {
            field := base.op == SsaOp.Field_Address
            mutable := field ? verify_pointee(a) == Ssa_Text && !ssa_read_reference(a) && verify_projection(g, v.a, id) :
            a == Ssa_Text && (base.mutable_reference || verify_owner(base.op, a))
            if v.type != Ssa_No_Type || v.c != 0 || v.literal != 0 || !mutable {
                return false
            }
            if v.op == SsaOp.Text_Clear {
                return v.b == 0
            }
            if !verify_operand(g, v.b, block, id) {
                return false
            }
            argument := g.values[v.b]
            return v.op == SsaOp.Text_Push ? ssa_text(argument.type) && (!field || argument.op == SsaOp.Text_Literal) :
            argument.type == Ssa_Int
        }
        if ssa_text(a) {
            if v.op == SsaOp.Length {
                return v.type == Ssa_Int && v.b == 0
            }
            if v.op == SsaOp.Load_Checked || v.op == SsaOp.Load {
                return v.type == Ssa_U8 && verify_operand(g, v.b, block, id) && g.values[v.b].type == Ssa_Int
            }
            if v.op == SsaOp.Text_Static {
                return base.op == SsaOp.Text_Literal && v.type == Ssa_Text && v.b == 0
            }
            if v.op == SsaOp.Clone {
                return v.type == Ssa_Text && v.b == 0
            }
            if int(v.op) >= int(SsaOp.Eq) && int(v.op) <= int(SsaOp.Ge) {
                return v.type == Ssa_Bool && verify_operand(g, v.b, block, id) && ssa_text(g.values[v.b].type)
            }
            if a == Ssa_Text_View {
                return false
            }
            if v.op != SsaOp.Write && v.op != SsaOp.Drop && v.op != SsaOp.End_Lifetime && v.op != SsaOp.Move {
                return false
            }
        }
        if v.op == SsaOp.Tag || v.op == SsaOp.Payload || v.op == SsaOp.Error {
            output := v.op == SsaOp.Tag ? Ssa_Bool : v.op == SsaOp.Payload ? verify_payload(a) : verify_error(a)
            return (verify_option(a) || ssa_result(a)) && output != Ssa_No_Type &&
            v.type == output && !ssa_owned_type(output) && v.b == 0 && (v.op == SsaOp.Tag || verify_tagged(g, v))
        }
        owner := verify_owner(base.op, base.type)
        address := base.op == SsaOp.Param || owner
        mutable := base.mutable_reference || owner
        if v.op == SsaOp.Write {
            if !address || !mutable || !ssa_owned_type(a) || v.type != Ssa_No_Type || v.a == v.b || !verify_operand(g, v.b, block, id) {
                return false
            }
            source := g.values[v.b]
            return source.type == a && verify_owner(source.op, source.type) && !(source.op == SsaOp.List_Empty && source.literal != 0)
        }
        if v.op == SsaOp.Clone && base.op == SsaOp.Field_Address {
            if v.type == Ssa_Text {
                return verify_pointee(a) == Ssa_Text && verify_projection(g, v.a, id) &&
                v.b == 0 && v.c == 0 && v.literal == 0
            }
            projected := verify_list_projection(g, v.a, id)
            return projected != Ssa_No_Type && v.type == projected && v.b == 0 && v.c == 0 && v.literal == 0
        }
        if v.op == SsaOp.Move || v.op == SsaOp.Clone {
            return ssa_owned_type(a) && v.type == a && address && (v.op != SsaOp.Move || owner) && v.b == 0 &&
            !(v.op == SsaOp.Move && base.op == SsaOp.List_Empty && base.literal != 0)
        }
        if v.op == SsaOp.Drop || v.op == SsaOp.End_Lifetime {
            return owner && (ssa_owned_type(a) || base.op == SsaOp.Record_Local) &&
            v.type == Ssa_No_Type && v.b == 0 && v.c == 0
        }
        if v.op == SsaOp.List_Push || v.op == SsaOp.List_Clear ||
        v.op == SsaOp.List_Reserve || v.op == SsaOp.List_Hint {
            list_type := a
            if base.op == SsaOp.Field_Address {
                list_type = verify_list_projection(g, v.a, id, write: true)
            } else if !address || !mutable {
                return false
            }
            if !verify_list(list_type) || v.type != Ssa_No_Type || v.c != 0 {
                return false
            }
            if v.op == SsaOp.List_Hint && (!owner || v.literal != ListReserveBytes) {
                return false
            }
            if v.op == SsaOp.List_Clear {
                return v.b == 0
            }
            return verify_operand(g, v.b, block, id) &&
            g.values[v.b].type == (v.op == SsaOp.List_Push ? verify_element(list_type) : Ssa_Int)
        }
        if v.op == SsaOp.Read_Ref || v.op == SsaOp.Write_Ref {
            pointee := verify_pointee(a)
            if pointee == Ssa_No_Type || ssa_memory_record(pointee) || ssa_owned_type(pointee) || !verify_projection(g, v.a, id) ||
            (v.op == SsaOp.Write_Ref && ssa_read_reference(a)) {
                return false
            }
            if v.op == SsaOp.Read_Ref {
                return v.type == pointee && v.b == 0
            }
            return v.type == Ssa_No_Type && verify_operand(g, v.b, block, id) && g.values[v.b].type == pointee
        }
        if mir_element_address(v.op) {
            return address && mutable && ssa_plain_record(verify_element(a)) && verify_pointee(v.type) == verify_element(a) &&
            v.c == 0 && v.literal == 0 && verify_operand(g, v.b, block, id) && g.values[v.b].type == Ssa_Int
        }
        if v.op == SsaOp.Store || v.op == SsaOp.Store_Checked {
            return address && mutable && verify_element(a) != Ssa_No_Type && v.type == Ssa_No_Type &&
            verify_operand(g, v.b, block, id) && g.values[v.b].type == Ssa_Int &&
            verify_operand(g, v.c, block, id) && g.values[v.c].type == verify_element(a)
        }
        if v.op == SsaOp.Length || v.op == SsaOp.Load || v.op == SsaOp.Load_Checked {
            if !address || verify_element(a) == Ssa_No_Type {
                return false
            }
            if v.op == SsaOp.Length {
                return verify_list(a) && v.type == Ssa_Int && v.b == 0
            }
            return v.type == verify_element(a) && verify_operand(g, v.b, block, id) && g.values[v.b].type == Ssa_Int
        }
        unary := v.op == SsaOp.Copy || v.op == SsaOp.Not || v.op == SsaOp.Bit_Not ||
        v.op == SsaOp.Neg || v.op == SsaOp.Checked_Neg
        if v.op == SsaOp.Convert || v.op == SsaOp.Convert_Checked {
            return v.b == 0 && ssa_numeric(a) && ssa_numeric(v.type) &&
            (v.op != SsaOp.Convert_Checked || (ssa_integer(a) && ssa_integer(v.type)))
        }
        if int(v.op) >= int(SsaOp.Shl) && int(v.op) <= int(SsaOp.Shr_Checked) {
            return a == v.type && ssa_integer(a) && verify_operand(g, v.b, block, id) && ssa_integer(g.values[v.b].type)
        }
        if !unary && (!verify_operand(g, v.b, block, id) || g.values[v.b].type != a) {
            return false
        }
        if v.op == SsaOp.Copy {
            return a == v.type
        }
        if ssa_float(a) {
            if int(v.op) >= int(SsaOp.Eq) && int(v.op) <= int(SsaOp.Ge) {
                return v.type == Ssa_Bool
            }
            return a == v.type && (v.op == SsaOp.Add || v.op == SsaOp.Sub ||
                v.op == SsaOp.Mul || v.op == SsaOp.Neg || v.op == SsaOp.Float_Div)
        }
        if v.op == SsaOp.Eq || v.op == SsaOp.Ne {
            return v.type == Ssa_Bool && (ssa_integer(a) || a == Ssa_Bool)
        }
        if v.op == SsaOp.Not {
            return a == Ssa_Bool && v.type == Ssa_Bool
        }
        if int(v.op) >= int(SsaOp.Lt) && int(v.op) <= int(SsaOp.Ge) {
            return ssa_integer(a) && v.type == Ssa_Bool
        }
        if (int(v.op) >= int(SsaOp.Add) && int(v.op) <= int(SsaOp.Bit_Not)) ||
        (int(v.op) >= int(SsaOp.Div) && int(v.op) <= int(SsaOp.Shr_Checked)) {
            return ssa_integer(a) && v.type == a
        }
        return false
    }

