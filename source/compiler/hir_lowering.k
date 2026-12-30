    // Typed HIR construction consumes checked semantic AST records. All source
    // references are opaque checked handles; the resulting nodes carry no C names.
    struct TypedHirNode {
        value: SsaNode
        source: int
    }

    struct TypedHirPlace {
        value: SsaPlace
        symbol, index_source: int
        // A mutable range binding names the current element, not a delayed
        // write-back copy. Reads and stores use the same index SSA value.
        collection, index: int
    }

    struct TypedHirLoop {
        source, outer, id: int
    }

    struct TypedHir {
        nodes: list[TypedHirNode]
        places: list[TypedHirPlace]
        bindings: map[int, int]
        targets: list[int]
        loops: list[TypedHirLoop]
        result: SsaType
        root, params, loop, loop_count, local_buffers, specialized: int
        unsupported, checked, scheduled: bool
    }

    @safe extern fun kc_hir_runtime(procedure: int)

    fun typed_hir_push(h: *TypedHir, source: int, node: SsaNode) -> int {
        if node.op == SsaOp.Bad || h.nodes.len >= 8192 {
            h.unsupported = true
            return 0
        }
        id := h.nodes.len
        h.nodes.push(TypedHirNode{source: source, value: node})
        return id
    }

    fun typed_hir_find(h: &TypedHir, symbol: int) -> int {
        if symbol == 0 {
            return 0
        }
        return h.bindings.get(symbol) or 0
    }

    fun typed_hir_declare(h: *TypedHir, symbol: int, type_id: SsaType, snapshot: bool = false) -> int {
        if symbol == 0 || type_id == Ssa_No_Type || h.places.len >= 256 {
            h.unsupported = true
            return 0
        }
        // Symbols expose kind/mode/ownership as semantic facts, not ABI choices.
        kind := kc_tc_symbol(symbol, 0)
        mode := ParameterMode(kc_ob_read(3, symbol, 2))
        flags := hir_symbol_flags(symbol)
        mutable_reference := kind == 1 && mode == ParameterMode.Mutate
        readonly_reference := kind == 1 && mode == ParameterMode.Read && ssa_read_reference(type_id)
        owned := kind == 0 && (flags & 8) != 0 && (flags & 16) == 0 &&
        (ssa_owned_type(type_id) || ssa_local_record(verify_pointee(type_id)))
        // A by-value scalar or packet taken from an iterator has an alias
        // path in the borrow checker but becomes a fresh SSA value on load.
        if ((flags & 1) != 0 && !mutable_reference && !readonly_reference) || (flags & 2) != 0 ||
        ((flags & 4) != 0 && !snapshot) || ((flags & 8) != 0 && !owned) {
            h.unsupported = true
            return 0
        }
        id := h.places.len
        h.places.push(TypedHirPlace{symbol: symbol,
            value: SsaPlace{type: type_id, extent: hir_extent(symbol), mutable_reference: mutable_reference, owned: owned}})
        h.bindings[symbol] = id
        return id
    }

    fun typed_hir_read(h: *TypedHir, place, source: int) -> int {
        return typed_hir_push(*h, source, SsaNode{op: SsaOp.Read, type: h.places[place].value.type, a: place})
    }

    fun typed_hir_mutable(place: &SsaPlace) -> bool = place.mutable_reference || place.owned

    fun typed_hir_publish(h: *TypedHir) {
        if h.root <= 0 || h.root >= h.nodes.len || h.loop_count < 0 || h.loop_count >= 8192 ||
        h.local_buffers < 0 || h.local_buffers > MirInlineOwners || !kc_ssa_valid_type(int(h.result)) {
            panic("invalid typed HIR root")
        }
        scalar_meta = ScalarMetadata{root: h.root, loops: h.loop_count, buffers: h.local_buffers, specialized: h.specialized}
        runtime := false
        for i in 1..h.nodes.len {
            n := h.nodes[i]
            v := n.value
            if int(v.op) < 0 || int(v.op) >= int(SsaOp.Op_Count) || !kc_ssa_valid_type(int(v.type)) ||
            v.a < 0 || v.a >= 8192 || v.b < 0 || v.b >= 8192 || v.c < 0 || v.c >= 8192 ||
            v.next < 0 || v.next >= 8192 || v.place < 0 || v.place >= 256 || v.loop < 0 || v.loop >= 8192 ||
            v.hint < 0 || v.hint >= 256 {
                panic("invalid typed HIR node")
            }
            if v.op == SsaOp.Text_Literal {
                h.nodes[i].value.literal = scalar_meta.texts.len
                scalar_meta.texts.push(kc_tc_expr(hir_e(n.source), 49))
            }
            runtime = runtime || hir_uses_runtime(v)
        }
        for i in 1..h.places.len {
            p := h.places[i]
            if (p.symbol != 0) == (p.index_source != 0) || p.value.extent < 0 || p.value.extent > 2147483647 ||
            !kc_ssa_valid_type(int(p.value.type)) {panic("invalid typed HIR place")}
        }
        ssa_pending = SsaBuilder{nodes: h.nodes.take(), places: h.places.take(), result: h.result, params: h.params}
        for target in &h.targets {
            count := kc_tc_proc(target, 6)
            readonly := kc_tc_proc(target, 8) == 0 && kc_ep_read(11, target, 1) == 0 && kc_ep_read(1, ep_effect_paths(target), 0) == 0
            ssa_pending.arity.push(count)
            result := hir_return(kc_tc_proc(target, 1))
            scalar_meta.targets.push(ScalarTarget{procedure: target, result: result, readonly: readonly})
            kc_ir_call_append(hir_owner, target)
        }
        if runtime {
            kc_hir_runtime(hir_owner)
        }
    }

    fun kc_scalar_clear() {
        ssa_pending = {}
        scalar_meta = {}
        mir_verified = {}
        hir_sites.clear()
        hir_ids.clear()
        hir_owner = 0
    }

    enum TypedCall {
        Other,
        Ok,
        Fail,
        Push,
        Clear,
        Reserve,
        Clone,
        Procedure,
        Convert,
        Map_Get,
        Map_Has,
        Map_Remove,
        Map_Clear,
        Map_Reserve,
        Indirect,
        Channel_Try_Receive,
        Channel_Close,
        Channel_Receive,
        Channel_Send,
        Task_Start,
        Task_Wait,
        Task_Ready,
        Channel_New,
        Take
    }

    struct HirExpression {
        kind: ExprKind
        type, scalar: SsaType
        flags, left, right, condition, body, symbol, token, literal, callee: int
        call: TypedCall
        void, length, discard, list_literal, integer_range: bool
    }

    fun typed_hir_operator(token: LexKind, unary, check_int: bool, floating: bool = false) -> SsaOp {
        checked := check_int && !floating
        if floating && token == LexKind.Slash {
            return SsaOp.Float_Div
        }
        part switch token {
        case LexKind.Plus:
            return unary ? SsaOp.Copy : checked ? SsaOp.Checked_Add : SsaOp.Add
        case LexKind.Minus:
            return unary ? (checked ? SsaOp.Checked_Neg : SsaOp.Neg) : (checked ? SsaOp.Checked_Sub : SsaOp.Sub)
        case LexKind.Star:
            return checked ? SsaOp.Checked_Mul : SsaOp.Mul
        case LexKind.Slash:
            return checked ? SsaOp.Div_Checked : SsaOp.Div
        case LexKind.Percent:
            return SsaOp.Rem
        case LexKind.Shl:
            return checked ? SsaOp.Shl_Checked : SsaOp.Shl
        case LexKind.Shr:
            return checked ? SsaOp.Shr_Checked : SsaOp.Shr
        case LexKind.PlusWrap:
            return SsaOp.Add
        case LexKind.MinusWrap:
            return SsaOp.Sub
        case LexKind.StarWrap:
            return SsaOp.Mul
        case LexKind.Amp:
            return unary ? SsaOp.Bad : SsaOp.Bit_And
        case LexKind.Pipe:
            return SsaOp.Bit_Or
        case LexKind.Caret:
            return SsaOp.Bit_Xor
        case LexKind.Tilde:
            return SsaOp.Bit_Not
        case LexKind.Bang:
            return SsaOp.Not
        case LexKind.Eq:
            return SsaOp.Eq
        case LexKind.Ne:
            return SsaOp.Ne
        case LexKind.Lt:
            return SsaOp.Lt
        case LexKind.Le:
            return SsaOp.Le
        case LexKind.Gt:
            return SsaOp.Gt
        case LexKind.Ge:
            return SsaOp.Ge
        case LexKind.AndAnd:
            return SsaOp.And
        case LexKind.OrOr:
            return SsaOp.Or
        }
        return SsaOp.Bad
    }

    // Half is a storage format. Arithmetic and comparisons always widen first.
    fun ssa_numeric(t: SsaType) -> bool = ssa_integer(t) || ssa_float(t) || t == Ssa_F16

    fun typed_hir_conversion(h: *TypedHir, origin, source: int, to: SsaType, checked: bool) -> int {
        from := typed_hir_expression(source).type
        if !ssa_numeric(from) || !ssa_numeric(to) {
            return typed_hir_push(*h, origin, SsaNode{})
        }
        argument := typed_hir_expr(*h, source)
        if from == to {
            return argument
        }
        narrow := ssa_integer(to) && ssa_integer(from) &&
        (ssa_bits(from) > ssa_bits(to) || (ssa_unsigned(from) && !ssa_unsigned(to) && ssa_bits(from) == ssa_bits(to)) ||
            (!ssa_unsigned(from) && ssa_unsigned(to)))
        op := checked && narrow ? SsaOp.Convert_Checked : SsaOp.Convert
        return typed_hir_push(*h, origin, SsaNode{op: op, type: to, a: argument})
    }

    fun typed_hir_math(token: LexKind, unary, checked: bool, t: SsaType) -> SsaOp {
        if ssa_packet(t) {
            lane := ssa_lane(t)
            return typed_hir_operator(token, unary, checked && lane == Ssa_I32, ssa_float(lane))
        }
        shift := token == LexKind.Shl || token == LexKind.Shr
        return typed_hir_operator(token, unary, checked && (!ssa_unsigned(t) || shift), ssa_float(t))
    }

    fun typed_hir_expected(h: *TypedHir, source: int, type_id: SsaType) -> int {
        e := typed_hir_expression(source)
        if type_id == Ssa_Text_View && e.type == Ssa_Text {
            value := typed_hir_expr(*h, source)
            return typed_hir_push(*h, source, SsaNode{op: SsaOp.Borrow_Text, type: Ssa_Text_View, a: value})
        }
        if ssa_packet(type_id) && e.type == ssa_lane(type_id) {
            item := typed_hir_expr(*h, source)
            return typed_hir_push(*h, source, SsaNode{op: SsaOp.Broadcast, type: type_id, a: item})
        }
        if e.type != type_id && ssa_numeric(e.type) && ssa_numeric(type_id) {
            return typed_hir_conversion(*h, source, source, type_id, h.checked)
        }
        if verify_option(type_id) {
            if e.kind == ExprKind.None {
                return typed_hir_push(*h, source, SsaNode{op: SsaOp.None, type: type_id})
            }
            if e.type == verify_payload(type_id) {
                value := typed_hir_expr(*h, source)
                return typed_hir_push(*h, source, SsaNode{op: SsaOp.Some, type: type_id, a: value})
            }
        }
        return typed_hir_expr(*h, source)
    }

    fun typed_hir_collection(h: &TypedHir, source: int) -> int {
        if source == 0 {
            return 0
        }
        e := typed_hir_expression(source)
        if e.kind != ExprKind.Ident {
            return 0
        }
        place := typed_hir_find(h, e.symbol)
        if place == 0 {
            return 0
        }
        t := h.places[place].value.type
        return ssa_map(t) || ssa_text(t) || verify_element(t) != Ssa_No_Type ? place : 0
    }

    fun typed_hir_recover(h: *TypedHir, e: &HirExpression, node: *SsaNode) {
        type_id := typed_hir_expression(e.left).type
        if (!verify_option(type_id) && !ssa_result(type_id)) ||
        verify_payload(type_id) != node.type || (e.flags & 16) != 0 {
            return
        }
        node.a = ssa_owned_tagged(type_id) ? typed_hir_owned(*h, type_id, e.left, e.left) : typed_hir_expr(*h, e.left)
        if e.kind == ExprKind.Fallback {
            if node.type == Ssa_No_Type || ssa_owned_tagged(type_id) {
                return
            }
            node.op = SsaOp.Coalesce
            node.b = typed_hir_expected(*h, e.right, node.type)
        } else {
            if (e.flags & 32) != 0 {
                if !ssa_result(type_id) || verify_error(type_id) != verify_error(h.result) {
                    return
                }
                node.literal = 1
            } else {
                node.b = typed_hir_stmt(*h, e.body)
            }
            node.op = SsaOp.Propagate
        }
    }

    fun typed_hir_owned(h: *TypedHir, type_id: SsaType, source, origin: int) -> int {
        node := SsaNode{type: type_id}
        expression := source != 0 ? typed_hir_expression(source) : HirExpression{}
        if expression.kind == ExprKind.Catch && ssa_owned_tagged(typed_hir_expression(expression.left).type) {
            typed_hir_recover(*h, expression, *node)
            return typed_hir_push(*h, source, node)
        }
        if ssa_channel_owner(type_id) {
            if source == 0 {
                node.op = SsaOp.Channel_Empty
            } else if expression.kind == ExprKind.Call && expression.call == TypedCall.Channel_New &&
            cg_args(hir_e(source)) == 1 {
                node.op = SsaOp.Channel_New
                node.a = typed_hir_expected(*h, hir_at_expr(cg_arg(hir_e(source), 0)), Ssa_Int)
            } else if expression.kind == ExprKind.Ident && (expression.flags & 15) == 1 {
                place := typed_hir_find(h, expression.symbol)
                if place != 0 && h.places[place].value.owned && h.places[place].value.type == type_id {
                    node.op = SsaOp.Move
                    node.a = typed_hir_read(*h, place, source)
                }
            } else if expression.kind == ExprKind.Call && expression.call == TypedCall.Take && cg_args(hir_e(source)) <= 1 {
                receiver := typed_hir_expression(expression.left).left
                channel := typed_hir_channel(*h, receiver)
                if channel != 0 && h.nodes[channel].value.type == type_id {
                    node.op = SsaOp.Channel_Take
                    node.a = channel
                    if cg_args(hir_e(source)) == 1 {
                        node.b = typed_hir_owned(*h, type_id, hir_at_expr(cg_arg(hir_e(source), 0)), origin)
                    }
                }
            } else if expression.kind == ExprKind.Call && expression.call == TypedCall.Clone {
                receiver := typed_hir_expression(expression.left).left
                channel := typed_hir_channel(*h, receiver)
                if channel != 0 && verify_payload(h.nodes[channel].value.type) == verify_payload(type_id) {
                    node.op = SsaOp.Channel_Clone
                    node.a = channel
                }
            }
            return typed_hir_push(*h, source == 0 ? origin : source, node)
        }
        if ssa_task(type_id) {
            if expression.kind == ExprKind.Call && expression.call == TypedCall.Task_Start && expression.type == type_id {
                typed_hir_call(*h, source, expression, *node)
            }
            return typed_hir_push(*h, source == 0 ? origin : source, node)
        }
        if ssa_owned_tagged(type_id) {
            if expression.kind == ExprKind.Call && expression.type == type_id {
                typed_hir_call(*h, source, expression, *node)
            } else if expression.kind == ExprKind.Ident && expression.type == type_id && (expression.flags & 15) == 1 {
                place := typed_hir_find(h, expression.symbol)
                if place != 0 && h.places[place].value.owned && h.places[place].value.type == type_id {
                    node.op = SsaOp.Tagged_Move
                    node.a = typed_hir_read(*h, place, source)
                }
            } else if verify_option(type_id) && (source == 0 || expression.kind == ExprKind.None) {
                node.op = SsaOp.Tagged_Make
            } else if verify_option(type_id) && expression.type != type_id {
                node.op = SsaOp.Tagged_Make
                node.literal = 1
                node.a = typed_hir_owned(*h, verify_payload(type_id), source, origin)
            }
            return typed_hir_push(*h, source == 0 ? origin : source, node)
        }
        if ssa_owned_record(type_id) {
            if expression.kind == ExprKind.Call && expression.call == TypedCall.Procedure &&
            expression.callee != 0 && (expression.flags & 6) == 0 &&
            hir_return(kc_tc_proc(expression.callee, 1)) == type_id {
                typed_hir_call(*h, source, expression, *node)
            } else if expression.kind == ExprKind.Ident && (expression.flags & 15) == 1 {
                place := typed_hir_find(h, expression.symbol)
                if place != 0 && h.places[place].value.owned &&
                verify_pointee(h.places[place].value.type) == verify_pointee(type_id) {
                    node.op = SsaOp.Record_Take
                    node.a = typed_hir_read(*h, place, source)
                }
            }
            return typed_hir_push(*h, source, node)
        }
        if source == 0 || (ssa_map(type_id) && expression.kind == ExprKind.Literal && cg_args(hir_e(source)) == 0) {
            node.op = ssa_map(type_id) ? SsaOp.Map_Empty : type_id == Ssa_Text ? SsaOp.Text_Empty : SsaOp.List_Empty
        } else {
            e := expression
            if type_id == Ssa_Text && e.kind == ExprKind.String && e.type == Ssa_Text_View {
                node.op = SsaOp.Text_Static
                node.a = typed_hir_push(*h, source, SsaNode{op: SsaOp.Text_Literal, type: Ssa_Text_View})
            } else if e.kind == ExprKind.Literal && e.list_literal && verify_list(type_id) && (e.flags & 6) == 0 {
                count := cg_args(hir_e(source))
                node.op = count != 0 ? SsaOp.List_Make : SsaOp.List_Empty
                last := 0
                for i in 0..count {
                    if h.unsupported {
                        break
                    }
                    argument := hir_at_expr(cg_arg(hir_e(source), i))
                    if typed_hir_expression(argument).type != verify_element(type_id) {
                        return typed_hir_push(*h, origin, SsaNode{})
                    }
                    item := typed_hir_expr(*h, argument)
                    if last != 0 {
                        h.nodes[last].value.next = item
                    } else {
                        node.a = item
                    }
                    last = item
                }
            } else if e.kind == ExprKind.Call && e.call == TypedCall.Procedure && e.callee != 0 &&
            (e.flags & 6) == 0 && hir_return(kc_tc_proc(e.callee, 1)) == type_id {
                typed_hir_call(*h, source, e, *node)
            } else {
                clone := e.kind == ExprKind.Call && e.call == TypedCall.Clone && (e.flags & 12) == 0
                from := clone ? typed_hir_expression(e.left).left : source
                if clone && verify_list(type_id) && typed_hir_expression(from).kind == ExprKind.Field {
                    address := typed_hir_list_address(*h, from)
                    if address != 0 && verify_pointee(h.nodes[address].value.type) == type_id {
                        node.op = SsaOp.Clone
                        node.a = address
                    }
                    return typed_hir_push(*h, origin, node)
                }
                if type_id == Ssa_Text && clone && typed_hir_expression(from).kind == ExprKind.Field {
                    address := typed_hir_address(*h, from)
                    if address != 0 && verify_pointee(h.nodes[address].value.type) == Ssa_Text {
                        node.op = SsaOp.Clone
                        node.a = address
                    }
                    return typed_hir_push(*h, origin, node)
                }
                if type_id == Ssa_Text && clone && typed_hir_expression(from).kind == ExprKind.String {
                    node.op = SsaOp.Clone
                    node.a = typed_hir_expr(*h, from)
                    return typed_hir_push(*h, origin, node)
                }
                place := typed_hir_collection(h, from)
                if place == 0 {
                    return typed_hir_push(*h, origin, node)
                }
                if type_id == Ssa_Text && ssa_text(h.places[place].value.type) &&
                (clone || (e.flags & 10) != 0) && (e.flags & 1) == 0 {
                    node.op = SsaOp.Clone
                    node.a = typed_hir_read(*h, place, from)
                    return typed_hir_push(*h, origin, node)
                }
                if h.places[place].value.type != type_id ||
                (!clone && ((e.flags & 1) == 0 || (e.flags & 2) != 0 || !h.places[place].value.owned)) {
                    return typed_hir_push(*h, origin, node)
                }
                node.op = clone ? SsaOp.Clone : SsaOp.Move
                node.a = typed_hir_read(*h, place, from)
            }
        }
        return typed_hir_push(*h, origin, node)
    }

    // A borrowed subfield is a location. Never rebuild and store its entire
    // parent after evaluating the right hand side: a call may update siblings.
    fun typed_hir_address(h: *TypedHir, source: int, indexed: bool = false) -> int {
        e := typed_hir_expression(source)
        if (e.flags & 7) != 0 {
            return 0
        }
        // Element addresses are temporary. They may only feed this field
        // access, never an argument whose evaluation can resize the list.
        if indexed && ssa_record(e.type) {
            collection, index := 0, 0
            if e.kind == ExprKind.Ident {
                place := typed_hir_find(h, e.symbol)
                if place != 0 && h.places[place].collection != 0 {
                    collection = h.places[place].collection
                    index = typed_hir_read(*h, h.places[place].index, source)
                }
            } else if e.kind == ExprKind.Index {
                data := typed_hir_expression(e.left)
                key := typed_hir_expression(e.right)
                slot := key.kind == ExprKind.Ident ? typed_hir_find(h, key.symbol) : 0
                stable := slot != 0 && h.places[slot].collection == 0 && h.places[slot].value.type == Ssa_Int
                if data.kind == ExprKind.Ident && key.scalar == Ssa_Int && (key.kind == ExprKind.Integer || stable) {
                    collection = typed_hir_find(h, data.symbol)
                    if collection != 0 && typed_hir_mutable(h.places[collection].value) {
                        index = typed_hir_expr(*h, e.right)
                    }
                }
            }
            if collection != 0 && index != 0 && verify_element(h.places[collection].value.type) == e.type {
                base := typed_hir_read(*h, collection, source)
                return typed_hir_push(*h, source, SsaNode{op: SsaOp.Element_Address_Checked, type: ssa_reference(e.type), a: base, b: index})
            }
        }
        if e.kind == ExprKind.Ident {
            place := typed_hir_find(h, e.symbol)
            if place != 0 && (h.places[place].value.mutable_reference || ssa_read_reference(h.places[place].value.type) ||
                (h.places[place].value.owned && ssa_memory_record(e.type))) &&
            verify_pointee(h.places[place].value.type) == e.type && e.type != Ssa_No_Type {
                return typed_hir_read(*h, place, source)
            }
            return 0
        }
        if e.kind != ExprKind.Field || e.type == Ssa_No_Type {
            return 0
        }
        base := typed_hir_expression(e.left).type
        index := kc_tc_expr(hir_e(source), 26)
        member := ssa_field(base, index)
        field_type := e.type == Ssa_Text_View && member == Ssa_Text ? Ssa_Text : e.type
        if member != field_type {
            return 0
        }
        pointer := typed_hir_address(*h, e.left, indexed)
        if pointer == 0 {
            return 0
        }
        ref := ssa_reference(field_type, readonly: ssa_read_reference(h.nodes[pointer].value.type))
        if ref == Ssa_No_Type {
            return 0
        }
        return typed_hir_push(*h, source, SsaNode{op: SsaOp.Field_Address, type: ref, a: pointer, literal: index})
    }

    // A projection names a descriptor in borrowed storage. It neither loads
    // the descriptor nor transfers ownership.
    fun typed_hir_list_address(h: *TypedHir, source: int, mutate: bool = false) -> int {
        field := typed_hir_expression(source)
        parent := typed_hir_expression(field.left).type
        index := kc_tc_expr(hir_e(source), 26)
        member := ssa_field(parent, index)
        if !verify_list(member) || (field.flags & 7) != 0 {
            return 0
        }
        root := typed_hir_address(*h, field.left)
        if root == 0 || (mutate && ssa_read_reference(h.nodes[root].value.type)) {
            return 0
        }
        ref := ssa_reference(member, readonly: !mutate)
        if ref == Ssa_No_Type {
            return 0
        }
        return typed_hir_push(*h, source, SsaNode{op: SsaOp.Field_Address, type: ref, a: root, literal: index})
    }

    fun typed_hir_list_field(h: *TypedHir, access: &HirExpression, node: *SsaNode) {
        length := access.kind == ExprKind.Field && access.length && access.type == Ssa_Int
        load := access.kind == ExprKind.Index && (access.flags & 64) == 0 &&
        typed_hir_expression(access.right).scalar == Ssa_Int
        if !length && !load {
            return
        }
        address := typed_hir_list_address(*h, access.left)
        if address == 0 || (load && verify_element(verify_pointee(h.nodes[address].value.type)) != access.type) {
            return
        }
        node.a = address
        node.op = length ? SsaOp.Field_List_Length : SsaOp.Field_List_Load
        if load {
            node.b = typed_hir_expr(*h, access.right)
        }
    }

    fun typed_hir_argument(h: *TypedHir, source: int, parameter: HirFormal, type_id: SsaType) -> int {
        if !ssa_address(type_id) || (type_id == Ssa_Text_View &&
            (typed_hir_expression(source).kind == ExprKind.String || typed_hir_expression(source).type == Ssa_Text_View)) {
            return typed_hir_expected(*h, source, type_id)
        }
        original := source
        from := source
        mode := parameter.mode
        if mode == ParameterMode.Mutate {
            e := typed_hir_expression(from)
            if e.kind != ExprKind.Unary || LexKind(e.token) != LexKind.Amp {
                return typed_hir_push(*h, original, SsaNode{})
            }
            from = e.left
        }
        e := typed_hir_expression(from)
        if (mode == ParameterMode.Mutate || ssa_read_reference(type_id)) && e.kind == ExprKind.Field && verify_pointee(type_id) == e.type &&
        e.type != Ssa_No_Type && cg_type(hir_e(from)) == parameter.native {
            address := typed_hir_address(*h, from)
            if address != 0 && h.nodes[address].value.type == type_id {
                return address
            }
        }
        if e.kind == ExprKind.Ident && type_id == Ssa_Text_View {
            place := typed_hir_find(h, e.symbol)
            if place != 0 && h.places[place].value.type == Ssa_Text && (e.flags & 7) == 0 {
                value := typed_hir_read(*h, place, original)
                return typed_hir_push(*h, original, SsaNode{op: SsaOp.Borrow_Text, type: type_id, a: value})
            }
        }
        if e.kind == ExprKind.Ident && cg_type(hir_e(from)) == parameter.native {
            place := typed_hir_find(h, e.symbol)
            if place != 0 {
                binding := h.places[place].value
                if binding.type == type_id && (mode != ParameterMode.Mutate || typed_hir_mutable(binding)) {
                    return typed_hir_read(*h, place, original)
                }
                storage := verify_pointee(type_id)
                if binding.owned && ssa_memory_record(storage) && !ssa_owned_record(type_id) &&
                verify_pointee(binding.type) == storage &&
                (mode == ParameterMode.Read || mode == ParameterMode.Mutate) {
                    owner := typed_hir_read(*h, place, original)
                    return typed_hir_push(*h, original, SsaNode{op: SsaOp.Record_Borrow, type: type_id, a: owner})
                }
            }
        }
        return typed_hir_push(*h, original, SsaNode{})
    }

    // Only resolved overloads from std:math have these semantics. In
    // particular a user procedure or a foreign sqrt is an ordinary call.
    fun typed_hir_math_intrinsic(source, callee: int) -> SsaOp {
        procedure := hir_math(source)
        if procedure == 0 {
            return SsaOp.Bad
        }
        name := tc_text(6, procedure)
        first := hir_parameter_at(callee, 0)
        if !ssa_packet(first) {
            return ssa_float(first) && name == "sqrt" ? SsaOp.Float_Sqrt : SsaOp.Bad
        }
        switch name {
        case "sqrt":
            return SsaOp.Packet_Sqrt
        case "min":
            return SsaOp.Packet_Min
        case "max":
            return SsaOp.Packet_Max
        case "abs":
            return SsaOp.Packet_Abs
        case "clamp":
            return SsaOp.Packet_Clamp
        case "select":
            return SsaOp.Packet_Select
        case "all":
            return SsaOp.Packet_All
        case "any":
            return SsaOp.Packet_Any
        case "shuffle":
            return SsaOp.Packet_Shuffle
        }
        return SsaOp.Bad
    }

    fun typed_hir_channel(h: *TypedHir, receiver: int) -> int {
        expression := typed_hir_expression(receiver)
        if expression.kind != ExprKind.Ident || (expression.flags & 7) != 0 {
            return 0
        }
        place := typed_hir_find(h, expression.symbol)
        if place == 0 {
            return 0
        }
        t := h.places[place].value.type
        return ssa_channel(t) ? typed_hir_read(*h, place, receiver) : 0
    }

    // Specialize a small total helper at its call site. Keep exactly one
    // evaluation of each operand in the original argument order. A literal
    // flag may choose a branch, but never discard evaluation of an argument.
    // The resulting HIR (including the chosen op) is part of the cache key.
    fun hir_parameter_slot(p, e: int) -> int {
        if !cg_simple_read(e) {
            return -1
        }
        symbol := cg_symbol(e)
        for i in 0..kc_tc_proc(p, 6) {
            if kc_tc_item(4, p, i) == symbol && kc_tc_parameter(p, i, 0) == cg_type(e) {
                return i
            }
        }
        return -1
    }

    fun hir_specialize(h: &TypedHir, p, first, count: int) -> SsaNode {
        if (count != 2 && count != 3) || first == 0 || h.checked || h.scheduled || h.unsupported ||
        measure_destination.len != 0 || cp_prove(hir_owner) || cp_prove(p) || kc_tc_proc(p, 1) != builtins.int_id {
            return {}
        }
        body := kc_tc_proc(p, 17)
        if body == 0 || kb_kind(body) != StmtKind.Block || kb_s(body, 11) != 1 ||
        kb_s(body, 17) != 0 || kb_s(body, 18) != 0 {
            return {}
        }
        ret := kb_block_item(body, 0)
        if kb_kind(ret) != StmtKind.Return || kb_s(ret, 10) != 1 {
            return {}
        }
        e := kc_bnd_item(5, ret, 0)
        if !cg_plain(e) || cg_type(e) != builtins.int_id {
            return {}
        }
        slots: int[3]
        positions: int[3]
        id := first
        known := false
        for k in 0..count {
            if id == 0 {
                return {}
            }
            arg := h.nodes[id].value
            i := arg.literal
            if arg.op != SsaOp.Argument || i < 0 || i >= count || slots[i] != 0 || arg.a == 0 ||
            ParameterMode(kc_tc_parameter(p, i, 1)) == ParameterMode.Mutate {
                return {}
            }
            slots[i] = arg.a
            positions[i] = k
            op := h.nodes[arg.a].value.op
            known = known || op == SsaOp.Boolean || op == SsaOp.Integer
            id = arg.next
        }
        if !known || id != 0 {
            return {}
        }
        omitted := -1
        if count == 3 {
            if tc_expr_kind(e) != ExprKind.Conditional {
                return {}
            }
            omitted = hir_parameter_slot(p, kc_tc_expr(e, 5))
            if omitted < 0 || kc_tc_parameter(p, omitted, 0) != builtins.bool_id {
                return {}
            }
            flag := h.nodes[slots[omitted]].value
            if flag.op != SsaOp.Boolean || flag.type != Ssa_Bool {
                return {}
            }
            e = flag.literal != 0 ? cg_left(e) : cg_right(e)
        }
        if !cg_plain(e) || tc_expr_kind(e) != ExprKind.Binary || cg_type(e) != builtins.int_id {
            return {}
        }
        op := typed_hir_operator(cg_op(e), false, false)
        if !mir_lanes_op(op) {
            return {}
        }
        a := hir_parameter_slot(p, cg_left(e))
        b := hir_parameter_slot(p, cg_right(e))
        if a < 0 || b < 0 || a == b || a == omitted || b == omitted ||
        positions[a] > positions[b] || kc_tc_parameter(p, a, 0) != builtins.int_id ||
        kc_tc_parameter(p, b, 0) != builtins.int_id || h.nodes[slots[a]].value.type != Ssa_Int ||
        h.nodes[slots[b]].value.type != Ssa_Int {
            return {}
        }
        return SsaNode{op: op, type: Ssa_Int, a: slots[a], b: slots[b]}
    }

    fun typed_hir_call(h: *TypedHir, source: int, e: &HirExpression, node: *SsaNode) {
        if e.call == TypedCall.Task_Wait || e.call == TypedCall.Task_Ready {
            receiver := typed_hir_expression(e.left).left
            expression := typed_hir_expression(receiver)
            if expression.kind != ExprKind.Ident || !ssa_task(expression.type) || cg_args(hir_e(source)) != 0 {
                return
            }
            place := typed_hir_find(h, expression.symbol)
            if place != 0 && h.places[place].value.owned && h.places[place].value.type == expression.type {
                node.op = e.call == TypedCall.Task_Wait ? SsaOp.Task_Wait : SsaOp.Task_Ready
                node.a = typed_hir_read(*h, place, receiver)
            }
            return
        }
        if int(e.call) >= int(TypedCall.Channel_Try_Receive) && int(e.call) <= int(TypedCall.Channel_Send) {
            receiver := typed_hir_expression(e.left).left
            send := e.call == TypedCall.Channel_Send
            channel := typed_hir_channel(*h, receiver)
            if channel != 0 && cg_args(hir_e(source)) == (send ? 1 : 0) {
                part switch e.call {
                case TypedCall.Channel_Try_Receive:
                    node.op = SsaOp.Channel_Try_Receive
                case TypedCall.Channel_Close:
                    node.op = SsaOp.Channel_Close
                case TypedCall.Channel_Receive:
                    node.op = SsaOp.Channel_Receive
                case TypedCall.Channel_Send:
                    node.op = SsaOp.Channel_Send
                }
                node.a = channel
                if send {
                    t := h.nodes[channel].value.type
                    node.b = typed_hir_expected(*h, hir_at_expr(cg_arg(hir_e(source), 0)), verify_payload(t))
                }
            }
            return
        }
        if int(e.call) >= int(TypedCall.Map_Get) && int(e.call) <= int(TypedCall.Map_Reserve) {
            receiver := typed_hir_expression(e.left).left
            place := typed_hir_collection(h, receiver)
            if place == 0 || !ssa_map(h.places[place].value.type) {
                return
            }
            read := e.call == TypedCall.Map_Get || e.call == TypedCall.Map_Has
            if !read && !typed_hir_mutable(h.places[place].value) {
                return
            }
            clear := e.call == TypedCall.Map_Clear
            if cg_args(hir_e(source)) != (clear ? 0 : 1) {
                return
            }
            node.op = e.call == TypedCall.Map_Get ? SsaOp.Map_Get :
            e.call == TypedCall.Map_Has ? SsaOp.Map_Has :
            e.call == TypedCall.Map_Remove ? SsaOp.Map_Remove :
            clear ? SsaOp.Map_Clear : SsaOp.Map_Reserve
            node.a = typed_hir_read(*h, place, receiver)
            if !clear {
                argument := e.call == TypedCall.Map_Reserve ? Ssa_Int : ssa_map_key(h.places[place].value.type)
                node.b = typed_hir_expected(*h, hir_at_expr(cg_arg(hir_e(source), 0)), argument)
            }
            return
        }
        if e.call == TypedCall.Ok || e.call == TypedCall.Fail {
            if !ssa_result(node.type) {
                return
            }
            node.op = e.call == TypedCall.Ok ? SsaOp.Ok : SsaOp.Fail
            payload := node.op == SsaOp.Ok ? verify_payload(node.type) : verify_error(node.type)
            if cg_args(hir_e(source)) != (payload != Ssa_No_Type ? 1 : 0) {
                node.op = SsaOp.Bad
                return
            }
            if ssa_owned_tagged(node.type) {
                node.literal = node.op == SsaOp.Ok ? 1 : 0
                node.op = SsaOp.Tagged_Make
            }
            if payload != Ssa_No_Type {
                value := hir_at_expr(cg_arg(hir_e(source), 0))
                node.a = ssa_owned_type(payload) ? typed_hir_owned(*h, payload, value, source) :
                typed_hir_expected(*h, value, payload)
            }
            return
        }
        if e.call == TypedCall.Push || e.call == TypedCall.Clear || e.call == TypedCall.Reserve {
            receiver := typed_hir_expression(e.left).left
            place := typed_hir_collection(h, receiver)
            if !e.void {
                return
            }
            address := 0
            collection := Ssa_No_Type
            if place != 0 && ssa_owned_type(h.places[place].value.type) && typed_hir_mutable(h.places[place].value) {
                address = typed_hir_read(*h, place, receiver)
                collection = h.places[place].value.type
            } else if typed_hir_expression(receiver).kind == ExprKind.Field {
                if ssa_text(typed_hir_expression(receiver).type) {
                    address = typed_hir_address(*h, receiver)
                    if address == 0 || verify_pointee(h.nodes[address].value.type) != Ssa_Text ||
                    ssa_read_reference(h.nodes[address].value.type) {
                        return
                    }
                    collection = Ssa_Text
                } else {
                    address = typed_hir_list_address(*h, receiver, mutate: true)
                    if address != 0 {
                        collection = verify_pointee(h.nodes[address].value.type)
                    }
                }
            }
            if address == 0 {
                return
            }
            node.a = address
            if collection == Ssa_Text {
                if e.call == TypedCall.Clear {
                    node.op = SsaOp.Text_Clear
                } else if cg_args(hir_e(source)) == 1 {
                    arg := hir_at_expr(cg_arg(hir_e(source), 0))
                    data := typed_hir_expression(arg)
                    if e.call == TypedCall.Reserve && data.scalar == Ssa_Int {
                        node.op = SsaOp.Text_Reserve
                    } else if e.call == TypedCall.Push && ssa_text(data.type) &&
                    (place != 0 || data.kind == ExprKind.String) {
                        node.op = SsaOp.Text_Push
                    }
                    node.b = typed_hir_expr(*h, arg)
                }
                return
            }
            node.op = e.call == TypedCall.Push ? SsaOp.List_Push :
            e.call == TypedCall.Clear ? SsaOp.List_Clear : SsaOp.List_Reserve
            if node.op != SsaOp.List_Clear {
                if cg_args(hir_e(source)) != 1 {
                    node.op = SsaOp.Bad
                    return
                }
                argument := hir_at_expr(cg_arg(hir_e(source), 0))
                expected := node.op == SsaOp.List_Push ? verify_element(collection) : Ssa_Int
                if typed_hir_expression(argument).type != expected {
                    node.op = SsaOp.Bad
                    return
                }
                node.b = typed_hir_expr(*h, argument)
            }
            return
        }
        if e.call == TypedCall.Procedure && e.callee != 0 {
            intrinsic := typed_hir_math_intrinsic(source, e.callee)
            if intrinsic != SsaOp.Bad {
                count := cg_full_count(hir_e(source))
                order := tc_call_argument_order(hir_e(source), e.callee)
                if count < 1 || count > 3 || count != order.len {
                    return
                }
                values: int[3]
                for i in 0..count {
                    // A reordered named argument could change side-effect order.
                    if order[i] != i {
                        return
                    }
                    param := hir_formal(e.callee, i)
                    values[i] = typed_hir_expected(*h, hir_at_expr(cg_full(hir_e(source), i)), param.type_id)
                }
                node.op = intrinsic
                if intrinsic == SsaOp.Packet_Abs && node.type == Ssa_I32x4 && h.checked {
                    node.literal = 1
                }
                node.a = values[0]
                node.b = values[1]
                node.c = values[2]
                return
            }
        }
        indirect := e.call == TypedCall.Indirect
        start := e.call == TypedCall.Task_Start
        if e.callee == 0 || (!indirect &&
            ((e.call != TypedCall.Procedure && !start) || !hir_callable(e.callee))) {
            return
        }
        if start {
            target_result := hir_return(kc_tc_proc(e.callee, 1))
            if (e.flags & 512) != 0 ||
            (node.type == Ssa_No_Type ? target_result != Ssa_No_Type :
                !ssa_task(node.type) || verify_payload(node.type) != target_result) {
                return
            }
        }
        if indirect {
            signature := typed_hir_expression(e.left).type
            if !ssa_procedure(signature) || ssa_aggregate(signature).payload != node.type {
                return
            }
            value := typed_hir_expr(*h, e.left)
            node.b = typed_hir_push(*h, source, SsaNode{op: SsaOp.Procedure_Check, type: signature, a: value})
        }
        arguments := start ? e.right : source
        count := kc_tc_proc(e.callee, 6)
        if arguments == 0 || cg_full_count(hir_e(arguments)) != count {
            return
        }
        aggregate := false
        for i in 0..count {
            p := hir_formal(e.callee, i)
            param_type := p.type_id
            channel := ssa_channel_view(param_type)
            if start && param_type != Ssa_Int && param_type != Ssa_Bool && !channel {
                return
            }
            // The spawn bridge retains the channels after evaluating the
            // arguments. Leave calls with effectful mixed arguments to C.
            aggregate = aggregate || ssa_text(param_type) || verify_element(param_type) != Ssa_No_Type ||
            (start && channel)
        }
        previous := 0
        order := tc_call_argument_order(hir_e(arguments), e.callee)
        for k in 0..order.len {
            if h.unsupported {
                break
            }
            i := order[k]
            argument := hir_at_expr(cg_full(hir_e(arguments), i))
            parameter := hir_formal(e.callee, i)
            // A single view argument has no earlier or later argument whose
            // descriptor could need a snapshot while this expression runs.
            single_view := count == 1 && parameter.type_id == Ssa_Text_View &&
            typed_hir_expression(argument).type == Ssa_Text_View
            parameter_type := parameter.type_id
            if !hir_argument_safe(arguments, i, parameter_type, aggregate && !single_view) {
                h.unsupported = true
                break
            }
            value := 0
            if start && ssa_channel_view(parameter_type) {
                value = typed_hir_channel(*h, argument)
                if value == 0 || verify_payload(h.nodes[value].value.type) != verify_payload(parameter_type) {
                    h.unsupported = true
                    break
                }
            } else {
                value = typed_hir_argument(*h, argument, parameter, parameter_type)
            }
            id := typed_hir_push(*h, argument, SsaNode{op: SsaOp.Argument, a: value, literal: i})
            if previous != 0 {
                h.nodes[previous].value.next = id
            } else {
                node.a = id
            }
            previous = id
        }
        if indirect {
            node.op = SsaOp.Call_Indirect
        } else {
            if !start && node.type == Ssa_Int {
                specialized := hir_specialize(h, e.callee, node.a, count)
                if specialized.op != SsaOp.Bad {
                    node = specialized
                    h.specialized += 1
                    return
                }
            }
            node.literal = h.targets.len
            h.targets.push(e.callee)
            node.op = start ? SsaOp.Task_Start : SsaOp.Call
        }
    }

    fun typed_hir_procedure(h: *TypedHir, source: int, e: &HirExpression) -> int {
        node := SsaNode{type: e.type}
        if ssa_procedure(e.type) && e.callee != 0 && hir_callable(e.callee) {
            node.op = SsaOp.Procedure_Address
            node.literal = h.targets.len
            h.targets.push(e.callee)
        }
        return typed_hir_push(*h, source, node)
    }

    // Resolve literal constants at their use site, including qualified names
    // and aliases. Leave target binding expressions and implicit conversions to
    // their regular path. Floating-point payloads retain their exact bits.
    fun typed_hir_constant(source: int, original: &HirExpression) -> HirExpression {
        native := cg_type(hir_e(source))
        current := original
        for _ in 0..64 {
            if (current.kind != ExprKind.Ident && current.kind != ExprKind.Field) || current.symbol == 0 {
                break
            }
            if cg_symbol_kind(current.symbol) != TcSymbolKind.Constant {
                break
            }
            pkg := kc_tc_symbol(current.symbol, 19)
            literal := kc_tc_symbol(current.symbol, 20)
            if pkg == 0 || kc_tc_binding_package(pkg) || literal == 0 || cg_type(literal) != native {
                break
            }
            current = typed_hir_expression(hir_at_expr(literal))
            if current.type != original.type || (current.flags & 7) != 0 {
                break
            }
            if current.kind == ExprKind.Float || current.kind == ExprKind.Integer || current.kind == ExprKind.Boolean {
                return current
            }
            if current.kind == ExprKind.Unary && LexKind(current.token) == LexKind.Minus {
                child := typed_hir_expression(current.left)
                if child.type == current.type && (child.kind == ExprKind.Float || child.kind == ExprKind.Integer) {
                    return current
                }
            }
        }
        return original
    }

    fun typed_hir_expr(h: *TypedHir, source: int) -> int {
        if h.unsupported || source == 0 {
            h.unsupported = true
            return 0
        }
        e := typed_hir_expression(source)
        if (e.type == Ssa_No_Type && !e.void) || (e.flags & 7) != 0 {
            h.unsupported = true
            return 0
        }
        if (e.kind == ExprKind.Ident || e.kind == ExprKind.Field) && (ssa_numeric(e.type) || e.type == Ssa_Bool) {
            e = typed_hir_constant(source, e)
        }
        node := SsaNode{type: e.type}
        if ssa_record(e.type) && e.kind == ExprKind.Literal {
            // full_args gives field identities, args gives evaluation order.
            // Missing fields have the default value of the corresponding type.
            value := typed_hir_push(*h, source, SsaNode{op: SsaOp.Record_Zero, type: e.type})
            for i in 0..cg_args(hir_e(source)) {
                field := hir_field_index(source, i)
                t := ssa_field(e.type, field)
                if t == Ssa_No_Type {
                    return typed_hir_push(*h, source, node)
                }
                arg := hir_at_expr(cg_arg(hir_e(source), i))
                item := typed_hir_expected(*h, arg, t)
                value = typed_hir_push(*h, arg, SsaNode{op: SsaOp.Field_Put, type: e.type, a: value, b: item, literal: field})
            }
            return value
        }
        if ssa_packet(e.type) {
            scalar := hir_lane(source)
            if scalar < 0 {
                return typed_hir_push(*h, source, node)
            }
            if scalar > 0 {
                item := typed_hir_expected(*h, scalar, ssa_lane(e.type))
                return typed_hir_push(*h, source, SsaNode{op: SsaOp.Broadcast, type: e.type, a: item})
            }
            if e.kind == ExprKind.Literal {
                count := cg_args(hir_e(source))
                if count > ssa_lanes(e.type) {
                    return typed_hir_push(*h, source, node)
                }
                value := typed_hir_push(*h, source, SsaNode{op: SsaOp.Packet_Zero, type: e.type})
                for i in 0..count {
                    item := typed_hir_expected(*h, hir_at_expr(cg_arg(hir_e(source), i)), ssa_lane(e.type))
                    value = typed_hir_push(*h, source, SsaNode{op: SsaOp.Lane_Put, type: e.type, a: value, b: item, literal: i})
                }
                return value
            }
        }
        if e.type == Ssa_F16 && (e.kind == ExprKind.Float || e.kind == ExprKind.Integer) {
            // The source literal rounds to f32 before the binary16 conversion.
            value := typed_hir_push(*h, source, SsaNode{op: SsaOp.Float_Bits, type: Ssa_F32, literal: e.literal})
            return typed_hir_push(*h, source, SsaNode{op: SsaOp.Convert, type: e.type, a: value})
        }
        part switch e.kind {
        case ExprKind.String:
            if e.type == Ssa_Text_View {
                node.op = SsaOp.Text_Literal
            }
        case ExprKind.Float:
            if ssa_float(e.type) {
                node.op = SsaOp.Float_Bits
                node.literal = e.literal
            }
        case ExprKind.Integer:
            node.op = ssa_float(e.type) ? SsaOp.Float_Bits : SsaOp.Integer
            node.literal = e.literal
        case ExprKind.Boolean:
            node.op = SsaOp.Boolean
            node.literal = e.literal
        case ExprKind.None:
            if verify_option(node.type) {
                node.op = SsaOp.None
            }
        case ExprKind.Fallback, ExprKind.Catch:
            typed_hir_recover(*h, e, *node)
        case ExprKind.Cast:
            return typed_hir_conversion(*h, source, e.left, e.type, false)
        case ExprKind.Call:
            if e.call == TypedCall.Convert && cg_args(hir_e(source)) == 1 {
                return typed_hir_conversion(*h, source, hir_at_expr(cg_arg(hir_e(source), 0)), e.type, h.checked || (e.flags & 256) != 0)
            }
            typed_hir_call(*h, source, e, *node)
        case ExprKind.Procedure:
            return typed_hir_procedure(*h, source, e)
        case ExprKind.Ident:
            place := typed_hir_find(h, e.symbol)
            if place == 0 {
                return typed_hir_procedure(*h, source, e)
            }
            binding := h.places[place]
            if binding.collection != 0 {
                node.op = SsaOp.Load_Checked
                node.a = typed_hir_read(*h, binding.collection, source)
                node.b = typed_hir_read(*h, binding.index, source)
            } else if verify_pointee(binding.value.type) != Ssa_No_Type {
                if ssa_memory_record(verify_pointee(binding.value.type)) {
                    return typed_hir_push(*h, source, node)
                }
                node.op = SsaOp.Read_Ref
                node.a = typed_hir_read(*h, place, source)
            } else {
                node.op = SsaOp.Read
                node.a = place
            }
        case ExprKind.Unary:
            token := LexKind(e.token)
            node.op = typed_hir_math(token, true, h.checked, node.type)
            if token == LexKind.Minus && typed_hir_expression(e.left).kind == ExprKind.Integer && ssa_integer(node.type) {
                node.op = SsaOp.Neg
            }
            node.a = typed_hir_expr(*h, e.left)
        case ExprKind.Binary:
            if ssa_packet(node.type) {
                first := typed_hir_expression(e.left).type
                packet := ssa_packet(first) ? first : typed_hir_expression(e.right).type
                if !ssa_packet(packet) {
                    return typed_hir_push(*h, source, node)
                }
                node.op = typed_hir_math(LexKind(e.token), false, h.checked, packet)
                node.a = typed_hir_expected(*h, e.left, packet)
                node.b = typed_hir_expected(*h, e.right, packet)
                return typed_hir_push(*h, source, node)
            }
            node.op = typed_hir_math(LexKind(e.token), false, h.checked, node.type)
            node.a = typed_hir_expr(*h, e.left)
            node.b = typed_hir_expr(*h, e.right)
        case ExprKind.Index, ExprKind.Field:
            left := typed_hir_expression(e.left)
            if ssa_map(left.type) && left.kind == ExprKind.Ident {
                place := typed_hir_collection(h, e.left)
                if place == 0 {
                    return typed_hir_push(*h, source, node)
                }
                node.a = typed_hir_read(*h, place, e.left)
                if e.kind == ExprKind.Field && e.length {
                    node.op = SsaOp.Map_Length
                } else if e.kind == ExprKind.Index && (typed_hir_expression(e.right).type == ssa_map_key(left.type) || ssa_map_key(left.type) == Ssa_Text_View &&
                    typed_hir_expression(e.right).type == Ssa_Text) && e.type == verify_payload(left.type) {
                    node.op = SsaOp.Map_Read
                    node.b = typed_hir_expected(*h, e.right, ssa_map_key(left.type))
                }
                return typed_hir_push(*h, source, node)
            }
            if ssa_record_storage(left.type) && e.kind == ExprKind.Field {
                address := typed_hir_address(*h, source, indexed: true)
                if address != 0 {
                    op := verify_pointee(h.nodes[address].value.type) == Ssa_Text ? SsaOp.Read_Text_View : SsaOp.Read_Ref
                    return typed_hir_push(*h, source, SsaNode{op: op, type: e.type, a: address})
                }
                field := kc_tc_expr(hir_e(source), 26)
                if ssa_record(left.type) && ssa_field(left.type, field) == e.type {
                    node.op = SsaOp.Field_Get
                    node.a = typed_hir_expr(*h, e.left)
                    node.literal = field
                }
                return typed_hir_push(*h, source, node)
            }
            if ssa_packet(left.type) && e.kind == ExprKind.Index && typed_hir_expression(e.right).scalar == Ssa_Int {
                node.op = SsaOp.Lane_Load
                node.a = typed_hir_expr(*h, e.left)
                node.b = typed_hir_expr(*h, e.right)
                return typed_hir_push(*h, source, node)
            }
            if left.kind == ExprKind.Field && ssa_text(left.type) &&
            e.kind == ExprKind.Field && e.length && e.scalar == Ssa_Int {
                address := typed_hir_address(*h, e.left)
                if address != 0 && verify_pointee(h.nodes[address].value.type) == Ssa_Text {
                    node.op = SsaOp.Field_Text_Length
                    node.a = address
                    return typed_hir_push(*h, source, node)
                }
            }
            if left.kind != ExprKind.Ident && left.type == Ssa_Text_View {
                if e.kind == ExprKind.Field && e.length && e.scalar == Ssa_Int {
                    node.op = SsaOp.Length
                    node.a = typed_hir_expr(*h, e.left)
                } else if e.kind == ExprKind.Index && node.type == Ssa_U8 &&
                typed_hir_expression(e.right).scalar == Ssa_Int {
                    node.op = SsaOp.Load_Checked
                    node.literal = (e.flags & 64) != 0 ? 1 : 0
                    node.a = typed_hir_expr(*h, e.left)
                    node.b = typed_hir_expr(*h, e.right)
                }
                return typed_hir_push(*h, source, node)
            }
            if left.kind != ExprKind.Ident {
                if left.kind == ExprKind.Field && left.type == Ssa_No_Type {
                    typed_hir_list_field(*h, e, *node)
                }
                return typed_hir_push(*h, source, node)
            }
            place := typed_hir_find(h, left.symbol)
            if place == 0 {
                return typed_hir_push(*h, source, node)
            }
            base := h.places[place].value.type
            if e.kind == ExprKind.Field {
                if e.scalar != Ssa_Int || !e.length || (!verify_list(base) && !ssa_text(base)) {
                    return typed_hir_push(*h, source, node)
                }
                node.op = SsaOp.Length
            } else {
                element := ssa_text(base) ? Ssa_U8 : verify_element(base)
                if typed_hir_expression(e.right).scalar != Ssa_Int || node.type != element {
                    return typed_hir_push(*h, source, node)
                }
                node.op = SsaOp.Load_Checked
                node.literal = (e.flags & 64) != 0 ? 1 : 0
                node.b = typed_hir_expr(*h, e.right)
            }
            node.a = typed_hir_read(*h, place, e.left)
        case ExprKind.Switch:
            if e.scalar == Ssa_No_Type {
                return typed_hir_push(*h, source, node)
            }
            place := typed_hir_declare(*h, e.symbol, e.scalar)
            node.op = SsaOp.Block
            node.place = place
            node.a = typed_hir_stmt(*h, e.body)
            node.b = typed_hir_read(*h, place, source)
        case ExprKind.Conditional:
            node.op = SsaOp.Choose
            node.a = typed_hir_expr(*h, e.condition)
            node.b = typed_hir_expected(*h, e.left, node.type)
            node.c = typed_hir_expected(*h, e.right, node.type)
        }
        return typed_hir_push(*h, source, node)
    }

    struct HirStatement {
        kind: StmtKind
        expression, iterator, yes, no, body, target, binding, value, key, constant, token: int
        restricted, bound, reference, borrowed, arena, result_switch, on_error, gives, mutable_value: bool
    }

    fun typed_hir_assignment_rhs(h: *TypedHir, value: int, target: SsaType, token: LexKind) -> int {
        // A shift count has its own integer width, just as in a binary shift.
        if token == LexKind.ShlAssign || token == LexKind.ShrAssign {
            return typed_hir_expr(*h, value)
        }
        return typed_hir_expected(*h, value, target)
    }

    fun typed_hir_compound(token: LexKind) -> LexKind {
        part switch token {
        case LexKind.PlusAssign:
            return LexKind.Plus
        case LexKind.MinusAssign:
            return LexKind.Minus
        case LexKind.StarAssign:
            return LexKind.Star
        case LexKind.SlashAssign:
            return LexKind.Slash
        case LexKind.PercentAssign:
            return LexKind.Percent
        case LexKind.ShlAssign:
            return LexKind.Shl
        case LexKind.ShrAssign:
            return LexKind.Shr
        case LexKind.AmpAssign:
            return LexKind.Amp
        case LexKind.PipeAssign:
            return LexKind.Pipe
        case LexKind.CaretAssign:
            return LexKind.Caret
        case LexKind.PlusWrapAssign:
            return LexKind.PlusWrap
        case LexKind.MinusWrapAssign:
            return LexKind.MinusWrap
        case LexKind.StarWrapAssign:
            return LexKind.StarWrap
        }
        return LexKind.EOF
    }

    fun typed_hir_record_initializer(h: *TypedHir, source, address: int, storage: SsaType) -> int {
        expression := typed_hir_expression(source)
        if expression.kind != ExprKind.Literal || expression.type != storage || (expression.flags & 6) != 0 {
            return typed_hir_push(*h, source, SsaNode{})
        }
        sequence := SsaNode{op: SsaOp.Block}
        tail := 0
        for i in 0..cg_args(hir_e(source)) {
            if h.unsupported {
                return 0
            }
            initializer := hir_at_expr(cg_arg(hir_e(source), i))
            field := hir_field_index(source, i)
            child := ssa_field(storage, field)
            reference := ssa_reference(child)
            if initializer == 0 || reference == Ssa_No_Type {
                return typed_hir_push(*h, source, SsaNode{})
            }
            slot := typed_hir_push(*h, initializer, SsaNode{op: SsaOp.Field_Address, type: reference,
                a: address, literal: field})
            statement := 0
            if ssa_memory_record(child) {
                statement = typed_hir_record_initializer(*h, initializer, slot, child)
            } else if verify_list(child) || child == Ssa_Text {
                value := typed_hir_owned(*h, child, initializer, source)
                op := child == Ssa_Text ? SsaOp.Field_Text_Replace : SsaOp.Field_List_Replace
                statement = typed_hir_push(*h, initializer, SsaNode{op: op, a: slot, b: value})
            } else {
                value := typed_hir_expected(*h, initializer, child)
                statement = typed_hir_push(*h, initializer, SsaNode{op: SsaOp.Write_Ref, a: slot, b: value})
            }
            if tail == 0 {
                sequence.a = statement
            } else {
                h.nodes[tail].value.next = statement
            }
            tail = statement
        }
        return typed_hir_push(*h, source, sequence)
    }

    fun typed_hir_declaration(h: *TypedHir, source: int, s: &HirStatement, node: *SsaNode) {
        if kb_s(hir_s(source), 3) != 1 || kb_s(hir_s(source), 2) > 1 || s.arena {
            return
        }
        node.op = SsaOp.Declare
        symbol := cg_declaration(hir_s(source), 0)
        if symbol == 0 {
            return
        }
        collection := hir_collection(cg_symbol_type(symbol))
        flags := hir_symbol_flags(symbol)
        count := kb_s(hir_s(source), 2)
        value := count != 0 ? hir_at_expr(kc_bnd_item(3, hir_s(source), 0)) : 0
        if s.borrowed {
            if hir_value(cg_symbol_type(symbol)) != Ssa_Text_View {
                node.op = SsaOp.Bad
                return
            }
            node.a = typed_hir_declare(*h, symbol, Ssa_Text_View, snapshot: true)
            node.b = value == 0 ? 0 : typed_hir_expected(*h, value, Ssa_Text_View)
            return
        }
        owner_type := hir_value(cg_symbol_type(symbol))
        if ssa_owned_tagged(owner_type) || ssa_task(owner_type) || ssa_channel_owner(owner_type) {
            node.a = typed_hir_declare(*h, symbol, owner_type)
            node.b = typed_hir_owned(*h, owner_type, value, source)
            return
        }
        if value != 0 && collection == Ssa_No_Type && (flags & 8) != 0 {
            expression := typed_hir_expression(value)
            if expression.kind == ExprKind.Call && expression.callee != 0 {
                result := hir_return(kc_tc_proc(expression.callee, 1))
                if ssa_owned_record(result) {
                    node.a = typed_hir_declare(*h, symbol, result)
                    node.b = typed_hir_owned(*h, result, value, source)
                    return
                }
            }
        }
        if collection == Ssa_No_Type && (flags & 8) != 0 &&
        (value == 0 || typed_hir_expression(value).kind == ExprKind.Literal) {
            storage := ssa_intern_memory_record(cg_symbol_type(symbol), 0)
            if ssa_local_record(storage) {
                reference := ssa_reference(storage)
                node.a = typed_hir_declare(*h, symbol, reference)
                node.b = typed_hir_push(*h, source, SsaNode{op: SsaOp.Record_Local, type: reference})
                if value != 0 && !h.unsupported {
                    address := typed_hir_read(*h, node.a, value)
                    node.c = typed_hir_record_initializer(*h, value, address, storage)
                }
                return
            }
        }
        if kc_tc_symbol(symbol, 0) == 0 && (flags & 8) != 0 && ssa_owned_type(collection) {
            element := verify_element(collection)
            record := ssa_record(element) && ce_layout(ssa_aggregate(element).native).size <= 64
            plan := verify_list(collection) ? hir_local_plan(source, symbol, record) : 0
            if (plan & 1) != 0 {
                h.unsupported = true
                return
            }
            node.b = typed_hir_owned(*h, collection, value, source)
            node.a = typed_hir_declare(*h, symbol, collection)
            limit := collection == Ssa_Int_List || collection == Ssa_Bool_List ? MirInlineOwners : 8
            if node.b != 0 && h.nodes[node.b].value.op == SsaOp.List_Empty && h.local_buffers < limit && (plan & 2) != 0 {
                h.nodes[node.b].value.literal = 8
                h.local_buffers += 1
            }
        } else {
            type_id := hir_value(cg_symbol_type(symbol))
            node.a = typed_hir_declare(*h, symbol, type_id)
            if value != 0 {
                node.b = typed_hir_expected(*h, value, type_id)
            } else if verify_option(type_id) {
                node.b = typed_hir_push(*h, source, SsaNode{op: SsaOp.None, type: type_id})
            } else if ssa_result(type_id) {
                node.op = SsaOp.Bad
            }
        }
    }

    fun typed_hir_write(h: *TypedHir, place, left: int, node: *SsaNode) {
        binding := h.places[place]
        if binding.collection != 0 {
            node.op = SsaOp.Store_Checked
            node.c = node.b
            node.a = typed_hir_read(*h, binding.collection, left)
            node.b = typed_hir_read(*h, binding.index, left)
            return
        }
        ref := verify_pointee(binding.value.type) != Ssa_No_Type
        node.op = ref ? SsaOp.Write_Ref : SsaOp.Write
        node.a = ref ? typed_hir_read(*h, place, left) : place
    }

    // Rebuild only the path from the assigned field to a local SSA value.
    // Addressable expressions and indexing need a different memory operation.
    fun typed_hir_field_write(h: *TypedHir, source, left, value: int, token: LexKind, node: *SsaNode) {
        path: list[int]
        root := left
        target := typed_hir_expression(left)
        base := target
        for base.kind == ExprKind.Field {
            parent := typed_hir_expression(base.left)
            if base.type == Ssa_No_Type || ssa_field(parent.type, kc_tc_expr(hir_e(root), 26)) != base.type {
                return
            }
            path.push(root)
            root = base.left
            base = parent
        }
        if base.kind != ExprKind.Ident && base.kind != ExprKind.Index {
            return
        }
        place := base.kind == ExprKind.Ident ? typed_hir_find(h, base.symbol) : 0
        indexed := base.kind == ExprKind.Index || (place != 0 && h.places[place].collection != 0)
        address := typed_hir_address(*h, left, indexed)
        if address == 0 && (indexed || place == 0 || h.places[place].value.type != base.type) {
            return
        }
        start := h.nodes.len
        item := typed_hir_assignment_rhs(*h, value, target.type, token)
        if indexed {
            for i in start..h.nodes.len {
                part switch h.nodes[i].value.op {
                case SsaOp.Block:
                    // A statement block can rebind the captured index.
                    return
                }
            }
        }
        if token != LexKind.Assign {
            op := typed_hir_compound(token)
            if op == LexKind.EOF || !ssa_numeric(target.type) {
                return
            }
            previous := typed_hir_expr(*h, left)
            item = typed_hir_push(*h, source, SsaNode{op: typed_hir_math(op, false, h.checked, target.type),
                type: target.type, a: previous, b: item})
        }
        if address != 0 {
            node.op = SsaOp.Write_Ref
            node.a = address
            node.b = item
            return
        }
        for access in &path {
            enclosing := typed_hir_expression(access).left
            prior := typed_hir_expr(*h, enclosing)
            item = typed_hir_push(*h, access, SsaNode{op: SsaOp.Field_Put, type: typed_hir_expression(enclosing).type,
                a: prior, b: item, literal: kc_tc_expr(hir_e(access), 26)})
        }
        node.b = item
        typed_hir_write(*h, place, root, *node)
    }

    fun typed_hir_assignment(h: *TypedHir, source: int, s: &HirStatement, node: *SsaNode) {
        if kb_s(hir_s(source), 4) != 1 || kb_s(hir_s(source), 2) != 1 {
            return
        }
        left := hir_at_expr(kc_bnd_item(4, hir_s(source), 0))
        value := hir_at_expr(kc_bnd_item(3, hir_s(source), 0))
        lhs := typed_hir_expression(left)
        token := LexKind(s.token)
        if lhs.kind == ExprKind.Field {
            if token == LexKind.Assign && lhs.type == Ssa_No_Type {
                descriptor := typed_hir_list_address(*h, left, mutate: true)
                if descriptor != 0 {
                    node.op = SsaOp.Field_List_Replace
                    node.a = descriptor
                    node.b = typed_hir_owned(*h, verify_pointee(h.nodes[descriptor].value.type), value, source)
                    return
                }
            }
            if token == LexKind.Assign && ssa_text(lhs.type) {
                address := typed_hir_address(*h, left)
                if address != 0 && verify_pointee(h.nodes[address].value.type) == Ssa_Text &&
                !ssa_read_reference(h.nodes[address].value.type) {
                    node.op = SsaOp.Field_Text_Replace
                    node.a = address
                    node.b = typed_hir_owned(*h, Ssa_Text, value, source)
                    return
                }
            }
            typed_hir_field_write(*h, source, left, value, token, *node)
            return
        }
        if lhs.kind == ExprKind.Index && ssa_map(typed_hir_expression(lhs.left).type) {
            place := typed_hir_collection(h, lhs.left)
            if place != 0 && typed_hir_mutable(h.places[place].value) && lhs.type == verify_payload(h.places[place].value.type) &&
            (typed_hir_expression(lhs.right).type == ssa_map_key(h.places[place].value.type) ||
                ssa_map_key(h.places[place].value.type) == Ssa_Text_View && typed_hir_expression(lhs.right).type == Ssa_Text) {
                if token != LexKind.Assign {
                    op := typed_hir_compound(token)
                    if op == LexKind.EOF {
                        return
                    }
                    node.literal = int(typed_hir_math(op, false, h.checked, lhs.type))
                    rhs := typed_hir_constant(value, typed_hir_expression(value))
                    stable := rhs.kind == ExprKind.Integer
                    if rhs.kind == ExprKind.Ident {
                        scalar := typed_hir_find(h, rhs.symbol)
                        stable = scalar != 0 && h.places[scalar].collection == 0 &&
                        !h.places[scalar].value.mutable_reference && h.places[scalar].value.type == lhs.type
                    }
                    node.hint = stable ? 1 : 0
                }
                key := typed_hir_expression(lhs.right)
                if ssa_map_key(h.places[place].value.type) == Ssa_Text_View &&
                typed_hir_expression(value).kind == ExprKind.Integer && !kc_expression_has_effect(hir_e(lhs.right)) {
                    source := key.kind == ExprKind.Ident ? typed_hir_find(h, key.symbol) : 0
                    independent := h.places[place].value.owned
                    stable_owner := source != 0 && h.places[source].value.owned && h.places[source].value.type == Ssa_Text
                    if independent || stable_owner {
                        node.hint |= 2
                    }
                }
                node.op = SsaOp.Map_Set
                node.a = typed_hir_read(*h, place, lhs.left)
                node.b = typed_hir_expected(*h, lhs.right, ssa_map_key(h.places[place].value.type))
                node.c = typed_hir_assignment_rhs(*h, value, lhs.type, token)
            }
            return
        }
        if lhs.kind == ExprKind.Index && token == LexKind.Assign {
            base := typed_hir_expression(lhs.left)
            if base.kind == ExprKind.Field && base.type == Ssa_No_Type && (lhs.flags & 64) == 0 &&
            typed_hir_expression(lhs.right).scalar == Ssa_Int {
                address := typed_hir_list_address(*h, lhs.left, mutate: true)
                if address != 0 && verify_element(verify_pointee(h.nodes[address].value.type)) == lhs.type {
                    node.op = SsaOp.Field_List_Store
                    node.a = address
                    node.b = typed_hir_expr(*h, lhs.right)
                    node.c = typed_hir_expected(*h, value, lhs.type)
                }
                return
            }
            if base.kind == ExprKind.Ident && typed_hir_expression(lhs.right).scalar == Ssa_Int {
                place := typed_hir_find(h, base.symbol)
                if ssa_packet(base.type) && place != 0 {
                    // Do not snapshot a borrowed packet across an aliasing call.
                    if kc_expression_has_effect(hir_e(lhs.right)) || kc_expression_has_effect(hir_e(value)) {
                        return
                    }
                    old := typed_hir_expr(*h, lhs.left)
                    index := typed_hir_expr(*h, lhs.right)
                    item := typed_hir_expected(*h, value, lhs.scalar)
                    node.b = typed_hir_push(*h, left, SsaNode{op: SsaOp.Lane_Store, type: base.type, a: old, b: index, c: item})
                    typed_hir_write(*h, place, lhs.left, *node)
                    return
                }
                if place == 0 || !typed_hir_mutable(h.places[place].value) ||
                verify_element(h.places[place].value.type) != lhs.type {
                    return
                }
                node.op = SsaOp.Store_Checked
                node.literal = (lhs.flags & 64) != 0 ? 1 : 0
                node.a = typed_hir_read(*h, place, lhs.left)
                node.b = typed_hir_expr(*h, lhs.right)
                node.c = typed_hir_expr(*h, value)
                return
            }
        }
        if lhs.kind != ExprKind.Ident {
            return
        }
        if token == LexKind.Assign && lhs.discard {
            node.op = SsaOp.Discard
            t := typed_hir_expression(value).type
            node.a = ssa_owned_tagged(t) ? typed_hir_owned(*h, t, value, source) : typed_hir_expr(*h, value)
            return
        }
        place := typed_hir_find(h, lhs.symbol)
        if place == 0 {
            return
        }
        type_id := h.places[place].value.type
        if ssa_owned_tagged(type_id) {
            if token == LexKind.Assign && h.places[place].value.owned {
                node.op = SsaOp.Write
                node.a = place
                node.b = typed_hir_owned(*h, type_id, value, source)
            }
            return
        }
        pointee := verify_pointee(type_id)
        if token == LexKind.Assign && typed_hir_mutable(h.places[place].value) && ssa_local_record(pointee) {
            expression := typed_hir_expression(value)
            incoming := 0
            if expression.kind == ExprKind.Ident && (expression.flags & 15) == 1 {
                from := typed_hir_find(h, expression.symbol)
                if from != 0 && from != place && h.places[from].value.owned &&
                verify_pointee(h.places[from].value.type) == pointee {
                    incoming = typed_hir_read(*h, from, value)
                }
            } else if expression.kind == ExprKind.Call && expression.callee != 0 {
                result := hir_return(kc_tc_proc(expression.callee, 1))
                if ssa_owned_record(result) && verify_pointee(result) == pointee {
                    incoming = typed_hir_owned(*h, result, value, source)
                }
            }
            if incoming != 0 {
                node.op = SsaOp.Record_Replace
                node.a = typed_hir_read(*h, place, left)
                node.b = incoming
            }
            return
        }
        if token == LexKind.Assign && typed_hir_mutable(h.places[place].value) && ssa_owned_type(type_id) {
            node.op = SsaOp.Write
            node.a = place
            node.b = typed_hir_owned(*h, type_id, value, source)
            return
        }
        if type_id == Ssa_Text_View && token == LexKind.Assign {
            node.op = SsaOp.Write
            node.a = place
            node.b = typed_hir_expected(*h, value, type_id)
            return
        }
        if ssa_map(type_id) || ssa_text(type_id) || verify_element(type_id) != Ssa_No_Type ||
        ((verify_option(type_id) || ssa_result(type_id)) && token != LexKind.Assign) {
            return
        }
        target_type := pointee != Ssa_No_Type ? pointee : type_id
        node.b = typed_hir_assignment_rhs(*h, value, target_type, token)
        if token != LexKind.Assign {
            op := typed_hir_compound(token)
            if op == LexKind.EOF {
                return
            }
            load := typed_hir_expr(*h, left)
            node.b = typed_hir_push(*h, source, SsaNode{op: typed_hir_math(op, false, h.checked, target_type),
                type: target_type, a: load, b: node.b})
        }
        typed_hir_write(*h, place, left, *node)
    }

    fun typed_hir_sequence(h: *TypedHir, source: int, clause: bool = false) -> int {
        node := SsaNode{op: SsaOp.Block}
        previous := 0
        count := clause ? kc_sc_count(2, hir_arm(source)) : cg_count(hir_s(source))
        for i in 0..count {
            if h.unsupported {
                break
            }
            statement := clause ? kc_sc_item(4, hir_arm(source), i) : cg_child(hir_s(source), i)
            child := typed_hir_stmt(*h, hir_at_stmt(statement))
            if previous != 0 {
                h.nodes[previous].value.next = child
            } else {
                node.a = child
            }
            previous = child
        }
        return typed_hir_push(*h, source, node)
    }

    fun typed_hir_pattern(h: *TypedHir, source: int) -> int {
        e := typed_hir_expression(source)
        if e.kind == ExprKind.Integer || e.kind == ExprKind.Boolean ||
        (e.kind == ExprKind.Unary && LexKind(e.token) == LexKind.Minus && typed_hir_expression(e.left).kind == ExprKind.Integer) {
            return typed_hir_expr(*h, source)
        }
        h.unsupported = true
        return 0
    }

    fun typed_hir_switch(h: *TypedHir, source: int, s: &HirStatement) -> int {
        if s.expression == 0 {
            return typed_hir_push(*h, source, SsaNode{})
        }
        value := typed_hir_expression(s.expression)
        node := SsaNode{op: SsaOp.Switch}
        if s.result_switch && ssa_result(value.type) {
            node.op = SsaOp.Result_Switch
        } else if s.bound || value.scalar == Ssa_No_Type {
            return typed_hir_push(*h, source, SsaNode{})
        }
        owned := ssa_owned_tagged(value.type)
        node.a = owned ? typed_hir_owned(*h, value.type, s.expression, source) : typed_hir_expr(*h, s.expression)
        last := 0
        for i in 0..cg_case_count(hir_s(source)) {
            if h.unsupported {
                break
            }
            clause := hir_site(cg_case(hir_s(source), i), HirSiteKind.Clause)
            branch := SsaNode{op: SsaOp.Case}
            if node.op == SsaOp.Result_Switch {
                branch.literal = kc_sc_case(hir_arm(clause), 0)
                symbol := kc_sc_case(hir_arm(clause), 2)
                if symbol != 0 {
                    payload := owned ? (branch.literal == 1 ? verify_payload(value.type) : verify_error(value.type)) :
                    hir_value(cg_symbol_type(symbol))
                    branch.place = typed_hir_declare(*h, symbol, payload)
                }
            }
            previous := 0
            for j in 0..kc_sc_case(hir_arm(clause), 5) {
                if h.unsupported {
                    break
                }
                expr := hir_at_expr(kc_sc_item(3, hir_arm(clause), j))
                e := typed_hir_expression(expr)
                pattern := SsaNode{op: SsaOp.Pattern}
                if e.kind == ExprKind.Range {
                    pattern.a = typed_hir_pattern(*h, e.left)
                    pattern.b = typed_hir_pattern(*h, e.right)
                    pattern.literal = (e.flags & 128) != 0 ? 1 : 0
                } else {
                    pattern.a = typed_hir_pattern(*h, expr)
                }
                id := typed_hir_push(*h, expr, pattern)
                if previous != 0 {
                    h.nodes[previous].value.next = id
                } else {
                    branch.a = id
                }
                previous = id
            }
            branch.b = typed_hir_sequence(*h, clause, true)
            id := typed_hir_push(*h, clause, branch)
            if last != 0 {
                h.nodes[last].value.next = id
            } else {
                node.b = id
            }
            last = id
        }
        return typed_hir_push(*h, source, node)
    }

    // Lower ordinary collection iteration to an exclusive range whose upper
    // bound is evaluated once. The private index cannot be reassigned by the
    // body. A value binding is initialized at the start of each iteration.
    fun typed_hir_iteration(h: *TypedHir, source: int, s: &HirStatement, iter: &HirExpression, node: *SsaNode) -> int {
        place := typed_hir_find(h, iter.symbol)
        // A consuming loop must drop every remaining element even on an early exit.
        if kc_sc_iteration_info(hir_s(source), 11) != 0 || (iter.flags & 7) != 0 ||
        place == 0 || iter.kind != ExprKind.Ident || s.value == 0 || h.places.len >= 252 {
            h.unsupported = true
            return 0
        }
        storage := h.places[place].value
        packet := ssa_packet(iter.type)
        element := packet ? ssa_lane(iter.type) : verify_element(storage.type)
        if element == Ssa_No_Type || (s.reference && (packet || !typed_hir_mutable(storage))) ||
        (!s.reference && s.mutable_value) || hir_value(cg_symbol_type(s.value)) != element {
            h.unsupported = true
            return 0
        }
        // The index is private to HIR and cannot be named or mutated by user code.
        node.op = SsaOp.For_Range
        node.place = h.places.len
        h.places.push(TypedHirPlace{index_source: source, value: SsaPlace{type: Ssa_Int}})
        node.a = typed_hir_push(*h, s.iterator, SsaNode{op: SsaOp.Integer, type: Ssa_Int})
        if verify_list(storage.type) {
            base := typed_hir_read(*h, place, s.iterator)
            node.b = typed_hir_push(*h, s.iterator, SsaNode{op: SsaOp.Length, type: Ssa_Int, a: base})
        } else {
            extent := packet ? ssa_lanes(iter.type) : storage.extent
            node.b = typed_hir_push(*h, s.iterator, SsaNode{op: SsaOp.Integer, type: Ssa_Int, literal: extent})
        }
        first := 0
        if s.key != 0 {
            key := typed_hir_declare(*h, s.key, Ssa_Int)
            index := typed_hir_read(*h, node.place, s.iterator)
            first = typed_hir_push(*h, source, SsaNode{op: SsaOp.Declare, a: key, b: index})
        }
        if s.reference {
            // No owner and no copy. Every write is visible immediately even
            // across a return, break, continue or deferred action.
            h.bindings[s.value] = h.places.len
            h.places.push(TypedHirPlace{symbol: s.value, value: SsaPlace{type: element},
                collection: place, index: node.place})
            return first
        }
        item := typed_hir_declare(*h, s.value, element, snapshot: true)
        base := packet ? typed_hir_expr(*h, s.iterator) : typed_hir_read(*h, place, s.iterator)
        index := typed_hir_read(*h, node.place, s.iterator)
        value := typed_hir_push(*h, s.iterator, SsaNode{op: packet ? SsaOp.Lane_Load : SsaOp.Load_Checked,
            type: element, a: base, b: index})
        declaration := typed_hir_push(*h, source, SsaNode{op: SsaOp.Declare, a: item, b: value})
        if first == 0 {
            return declaration
        }
        h.nodes[first].value.next = declaration
        return first
    }

    fun typed_hir_stmt(h: *TypedHir, source: int) -> int {
        if h.unsupported || source == 0 {
            return 0
        }
        s := typed_hir_statement(source)
        if s.restricted {
            temporary := hir_temporary(source)
            if s.kind != StmtKind.Assign || LexKind(s.token) != LexKind.Assign || temporary == 0 ||
            kb_s(hir_s(source), 4) != 1 || !typed_hir_expression(hir_at_expr(kc_bnd_item(4, hir_s(source), 0))).discard ||
            !ssa_owned_tagged(typed_hir_expression(temporary).type) {
                h.unsupported = true
                return 0
            }
        }
        node: SsaNode
        part switch s.kind {
        case StmtKind.Block:
            return typed_hir_sequence(*h, source)
        case StmtKind.Switch:
            return typed_hir_switch(*h, source, s)
        case StmtKind.Variable:
            typed_hir_declaration(*h, source, s, *node)
        case StmtKind.Assign:
            typed_hir_assignment(*h, source, s, *node)
        case StmtKind.Expression:
            if s.expression != 0 {
                e := typed_hir_expression(s.expression)
                if e.kind == ExprKind.Call || e.kind == ExprKind.Catch {
                    node.op = SsaOp.Discard
                    node.a = typed_hir_expr(*h, s.expression)
                }
            }
        case StmtKind.If:
            if s.expression == 0 {
                return typed_hir_push(*h, source, node)
            }
            if s.bound {
                option := typed_hir_expression(s.expression)
                if !verify_option(option.type) || s.reference || s.borrowed || s.binding == 0 {
                    return typed_hir_push(*h, source, node)
                }
                owned := ssa_owned_tagged(option.type)
                // A local option can still be observed on the absent edge.
                // Only fresh call results are owned by both edges of this region.
                if owned && option.kind != ExprKind.Call {
                    return typed_hir_push(*h, source, node)
                }
                node.op = SsaOp.If_Present
                node.a = owned ? typed_hir_owned(*h, option.type, s.expression, source) : typed_hir_expr(*h, s.expression)
                payload := owned ? verify_payload(option.type) : hir_value(cg_symbol_type(s.binding))
                node.place = typed_hir_declare(*h, s.binding, payload)
                node.b = typed_hir_stmt(*h, s.yes)
                node.c = typed_hir_stmt(*h, s.no)
            } else if s.constant != 0 {
                node.op = SsaOp.Block
                node.a = typed_hir_stmt(*h, s.constant == 2 ? s.yes : s.no)
            } else {
                node.op = SsaOp.If
                node.a = typed_hir_expr(*h, s.expression)
                node.b = typed_hir_stmt(*h, s.yes)
                node.c = typed_hir_stmt(*h, s.no)
            }
        case StmtKind.Range, StmtKind.While:
            prefix := 0
            if s.kind == StmtKind.Range {
                if s.iterator == 0 {
                    return typed_hir_push(*h, source, node)
                }
                iter := typed_hir_expression(s.iterator)
                if iter.kind != ExprKind.Range {
                    prefix = typed_hir_iteration(*h, source, s, iter, *node)
                } else {
                    if !iter.integer_range || s.value == 0 ||
                    s.key != 0 || s.reference || s.mutable_value {
                        return typed_hir_push(*h, source, node)
                    }
                    node.op = SsaOp.For_Range
                    node.place = typed_hir_declare(*h, s.value, Ssa_Int)
                    node.a = typed_hir_expr(*h, iter.left)
                    node.b = typed_hir_expr(*h, iter.right)
                    node.literal = (iter.flags & 128) != 0 ? 1 : 0
                    for i in 1..h.places.len {
                        if hir_fill_loop(h.places[i].symbol, source) {
                            node.hint = i
                        }
                    }
                }
            } else {
                node.op = SsaOp.While
                node.a = s.expression != 0 ? typed_hir_expr(*h, s.expression) : 0
            }
            h.loop_count += 1
            loop := h.loops.len
            h.loops.push(TypedHirLoop{source: source, outer: h.loop, id: h.loop_count})
            h.loop = loop
            node.loop = h.loop_count
            node.schedule = s.gives && h.scheduled
            node.c = typed_hir_stmt(*h, s.body)
            if prefix != 0 && !h.unsupported {
                last := h.nodes[prefix].value.next
                if last == 0 {
                    last = prefix
                }
                h.nodes[last].value.next = node.c
                node.c = typed_hir_push(*h, s.body, SsaNode{op: SsaOp.Block, a: prefix})
            }
            h.loop = h.loops[loop].outer
        case StmtKind.Break, StmtKind.Continue:
            loop := h.loop
            for loop != 0 {
                if s.target == 0 || s.target == h.loops[loop].source {
                    node.op = s.kind == StmtKind.Break ? SsaOp.Break : SsaOp.Continue
                    node.loop = h.loops[loop].id
                    break
                }
                loop = h.loops[loop].outer
            }
        case StmtKind.Return:
            count := kb_s(hir_s(source), 10)
            if count > 1 || (count == 0 && h.result != Ssa_No_Type) {
                return typed_hir_push(*h, source, node)
            }
            node.op = SsaOp.Return
            if ssa_owned_type(h.result) {
                node.a = typed_hir_owned(*h, h.result, hir_at_expr(kc_bnd_item(5, hir_s(source), 0)), source)
            } else {
                node.a = count != 0 ? typed_hir_expected(*h, hir_at_expr(kc_bnd_item(5, hir_s(source), 0)), h.result) : 0
            }
        case StmtKind.Defer:
            if s.on_error && !ssa_result(h.result) {
                return typed_hir_push(*h, source, node)
            }
            node.op = s.on_error ? SsaOp.Errdefer : SsaOp.Defer
            node.a = typed_hir_stmt(*h, s.body)
        }
        // Indexed writes diagnose at the indexed expression, not the assignment.
        indexed_store := node.op == SsaOp.Store_Checked || node.op == SsaOp.Field_List_Store
        origin := indexed_store ? hir_at_expr(kc_bnd_item(4, hir_s(source), 0)) : source
        return typed_hir_push(*h, origin, node)
    }

    fun kc_lower_hir(procedure: int, checked, scheduled, check_source: bool) -> bool {
        if !hir_signature(procedure) {
            return false
        }
        hir_owner = procedure
        mir_verified = {}
        hir_sites.clear()
        hir_ids.clear()
        hir_sites.push(HirSite{})
        if check_source {
            prove_source(procedure)
        }
        ssa_pending = {}
        h := TypedHir{params: kc_tc_proc(procedure, 6), result: hir_return(kc_tc_proc(procedure, 1)),
            checked: checked, scheduled: scheduled}
        h.nodes.push(TypedHirNode{})
        h.places.push(TypedHirPlace{})
        h.loops.push(TypedHirLoop{})
        for i in 0..h.params {
            parameter := hir_formal(procedure, i)
            _ = typed_hir_declare(*h, parameter.symbol, parameter.type_id)
        }
        h.root = typed_hir_stmt(*h, hir_at_stmt(kc_tc_proc(procedure, 17)))
        if h.unsupported || h.root == 0 {
            return false
        }
        typed_hir_publish(*h)
        return true
    }

