    // Lexical places are independent from scalar SSA registers. Keep the actual
    // graph here. A native snapshot is only needed for listings and cache dumps.
    // Instructions and operands live in flat buffers. A block's linked chain can
    // skip over an intervening nested scope, defer action or parallel region.
    enum RegionOp {
        Source,
        Parameter,
        Load,
        Resolve,
        Move,
        Place,
        PlaceIndex,
        PlaceField,
        IndexChecked,
        Index,
        Foreign,
        Intrinsic,
        Integer,
        Boolean,
        Argument,
        Has,
        Payload,
        ErrorDrop,
        Failure,
        IsError,
        TempOpen,
        TempDrop,
        Drop,
        GroupBegin,
        GroupWait,
        Unlock,
        BindPayload,
        Fork,
        Chunk,
        Join,
        Iterate,
        Next,
        Schedule,
        Poll,
        BindItem,
        Select,
        Send,
        Receive,
        BindCase,
        Match,
        Lower,
        UpperInclusive,
        UpperExclusive,
        DeferRegister,
        OnErrorRegister,
        DeferRun,
        OnErrorRun,
        Return
    }

    enum RegionRole {
        Left,
        Right,
        Condition,
        Context,
        Handler,
        Expression,
        Then,
        Else,
        Iterator,
        Body,
        Select,
        Pattern,
        Cleanup,
        Destination,
        Receiver,
        Statement,
        Other
    }

    enum RegionKind {
        Expression,
        Statement,
        Case
    }

    const RG_MOVE = 1 << 0
    const RG_COPY = 1 << 1
    const RG_BORROW = 1 << 2
    const RG_PROVEN = 1 << 3
    const RG_SCHEDULE = 1 << 4
    const RG_FOREIGN = 1 << 5
    const RG_PARALLEL = 1 << 6
    const RG_LOCK = 1 << 7
    const RG_ERROR_ONLY = 1 << 8
    const RG_BINDING = 1 << 9
    const RG_INCLUSIVE = 1 << 10
    const RG_ITERATOR = 1 << 11
    const RG_INDIRECT = 1 << 13
    const RG_PROPAGATE = 1 << 18
    const RG_DROP_ERROR = 1 << 19
    const RG_NIL_PANICS = 1 << 20
    const RG_SEND = 1 << 21
    const RG_RECEIVE = 1 << 22
    const RG_TRANSFER = 1 << 23

    const RG_READ = MEMORY_READ
    const RG_MEMORY = RG_READ | MEMORY_WRITE
    const RG_BARRIER = RG_MEMORY | MEMORY_CALL | MEMORY_PANIC
    const RG_RELEASE = RG_BARRIER | MEMORY_LIFETIME
    const RG_SYNC = RG_BARRIER | MEMORY_SCHEDULE

    fun rg_child(node: int, role: RegionRole) -> int {
        child := kc_first(node)
        for child != 0 {
            if rg_role(child, role) {
                return child
            }
            child = kc_next(child)
        }
        return 0
    }

    fun rg_kind(node: int) -> RegionKind = hg_nodes[node].kind

    fun rg_expression(node: int, kind: ExprKind) -> bool =
    rg_kind(node) == RegionKind.Expression && hg_nodes[node].code == int(kind)

    fun rg_statement(node: int, kind: StmtKind) -> bool =
    rg_kind(node) == RegionKind.Statement && hg_nodes[node].code == int(kind)

    fun rg_flag(node, mask: int) -> bool = (hg_nodes[node].flags & mask) != 0

    struct RegionBlock {
        term: Terminator
        node, result, memory, argument: int
        first, last, edge, successors: int
        root, reachable: bool
    }

    struct RegionValue {
        op: RegionOp
        node, block, memory, effects, place, action: int
        base, count, next, literal: int
        address, removed, constant: bool
    }

    struct RegionCleanup {
        node, place, action: int
        op: RegionOp
        on_error: bool
    }

    struct RegionLoop {
        next, after, scope: int
    }

    struct RegionUse {
        escapes, aliases, written: bool
        uses, first, last: int
    }

    struct RegionGraph {
        blocks: list[RegionBlock]
        values: list[RegionValue]
        edges, operands, pending: list[int]
        cleanups: list[RegionCleanup]
        loops: list[RegionLoop]
        uses: list[RegionUse]
        block, floor: int
        folded, bounds, branches, dead, aliases, escapes: int
    }

    fun rg_block(r: *RegionGraph, root: bool = false) -> int {
        id := r.blocks.len
        r.blocks.push(RegionBlock{memory: -id, root: root})
        return id
    }

    fun rg_emit(r: *RegionGraph, node: int, op: RegionOp, effects, base: int) -> int {
        id := r.values.len
        block := r.block
        v := RegionValue{op: op, node: node, block: block, effects: effects, base: base, count: r.operands.len - base}
        if effects != 0 {
            v.memory = r.blocks[block].memory
            r.blocks[block].memory = id
        }
        last := r.blocks[block].last
        if last == 0 {
            r.blocks[block].first = id
        } else {
            r.values[last].next = id
        }
        r.blocks[block].last = id
        r.values.push(v)
        return id
    }

    fun rg_op(r: *RegionGraph, node: int, op: RegionOp, effects: int = 0, a: int = 0, b: int = 0) -> int {
        base := r.operands.len
        if a != 0 {
            r.operands.push(a)
        }
        if b != 0 {
            r.operands.push(b)
        }
        return rg_emit(*r, node, op, effects, base)
    }

    fun rg_end(r: *RegionGraph, node: int, term: Terminator, result: int = 0, yes: int = 0, no: int = 0) {
        id := r.block
        r.blocks[id].node = node
        r.blocks[id].term = term
        r.blocks[id].result = result
        if term != Terminator.Select {
            start := r.edges.len
            if yes != 0 {
                r.edges.push(yes)
            }
            if no != 0 {
                r.edges.push(no)
            }
            r.blocks[id].edge = start
            r.blocks[id].successors = r.edges.len - start
        }
        r.block = 0
    }

    fun rg_jump(r: *RegionGraph, node, target: int) {
        if r.block != 0 {
            rg_end(*r, node, Terminator.Jump, 0, target)
        }
    }

    fun rg_release(r: *RegionGraph, base, failure: int) {
        i := r.cleanups.len
        for i > base && r.block != 0 {
            i -= 1
            item := r.cleanups[i]
            if item.on_error && failure == 0 {
                continue
            }
            join := 0
            if item.on_error && failure > 0 {
                guard := rg_op(*r, item.node, RegionOp.IsError, 0, failure)
                run := rg_block(*r)
                join = rg_block(*r)
                rg_end(*r, item.node, Terminator.Branch, guard, run, join)
                r.block = run
            }
            sync := item.op == RegionOp.Unlock || item.op == RegionOp.GroupWait
            id := rg_op(*r, item.node, item.op, sync ? RG_RELEASE | MEMORY_SCHEDULE : RG_RELEASE)
            r.values[id].place = item.place
            r.values[id].action = item.action
            if join != 0 {
                rg_jump(*r, item.node, join)
                r.block = join
            }
        }
    }

    fun rg_close(r: *RegionGraph, base: int) {
        rg_release(*r, base, 0)
        for r.cleanups.len > base {
            _ = r.cleanups.pop()
        }
    }

    fun rg_drops(r: *RegionGraph, node: int, temporary: bool) {
        for slot in 0..hg_nodes[node].drops.len {
            place := hg_nodes[node].drops[slot]
            if temporary != (place < 0) {
                continue
            }
            op := temporary ? RegionOp.TempDrop : RegionOp.Drop
            r.cleanups.push(RegionCleanup{node: node, place: place, op: op})
            if temporary {
                id := rg_op(*r, node, RegionOp.TempOpen, MEMORY_LIFETIME)
                r.values[id].place = place
            }
        }
    }

    // Nested expressions append their own operands before the caller. Stage
    // the caller's arguments on a shared stack, then commit a contiguous span.
    fun rg_commit(r: *RegionGraph, id: int, op: RegionOp, effects, start: int) -> int {
        base := r.operands.len
        for i in start..r.pending.len {
            r.operands.push(r.pending[i])
        }
        for r.pending.len > start {
            _ = r.pending.pop()
        }
        return rg_emit(*r, id, op, effects, base)
    }

    fun rg_operand(r: &RegionGraph, id, slot: int) -> int = r.operands[r.values[id].base + slot]

    // Lazy operators introduce an argument on their continuation. Propagated
    // failures take the unwind edge, never the continuation's success edge.
    fun rg_choice(r: *RegionGraph, node: int, kind: ExprKind, token: LexKind) -> int {
        left := rg_child(node, RegionRole.Left)
        right := rg_child(node, RegionRole.Right)
        ternary := kind == ExprKind.Conditional
        logical := kind == ExprKind.Binary
        source := rg_eval(*r, ternary ? rg_child(node, RegionRole.Condition) : left)
        test := ternary || logical ? source : rg_op(*r, node, RegionOp.Has, 0, source)
        yes := rg_block(*r)
        no := rg_block(*r)
        join := rg_block(*r)
        rg_end(*r, node, Terminator.Branch, test, yes, no)
        r.block = yes
        value := 0
        if ternary {
            value = rg_eval(*r, left)
        } else if logical {
            value = token == LexKind.AndAnd ? rg_eval(*r, right) : source
        } else {
            value = rg_op(*r, node, RegionOp.Payload, hg_nodes[node].effects, source)
        }
        rg_end(*r, node, Terminator.Jump, value, join)
        r.block = no
        if rg_flag(node, RG_DROP_ERROR) {
            _ = rg_op(*r, node, RegionOp.ErrorDrop, RG_RELEASE, source)
        }
        if kind == ExprKind.Catch {
            context := rg_eval(*r, rg_child(node, RegionRole.Context))
            handler := rg_child(node, RegionRole.Handler)
            if handler != 0 && !rg_flag(node, RG_PROPAGATE) {
                rg_stmt(*r, handler)
            }
            if r.block != 0 {
                failure := rg_op(*r, node, RegionOp.Failure, context != 0 ? RG_BARRIER : 0, source, context)
                floor := r.floor
                rg_release(*r, floor, -1)
                rg_end(*r, node, Terminator.Return, failure)
            }
        } else {
            value = logical && token == LexKind.AndAnd ? source : rg_eval(*r, right)
            rg_end(*r, node, Terminator.Jump, value, join)
        }
        r.block = join
        arg := rg_op(*r, node, RegionOp.Argument)
        r.blocks[join].argument = arg
        return arg
    }

    fun rg_eval(r: *RegionGraph, node: int, address: bool = false) -> int {
        if node == 0 {
            return 0
        }
        kind := ExprKind(hg_nodes[node].code)
        token := LexKind(hg_nodes[node].token)
        if kind == ExprKind.Conditional || kind == ExprKind.Fallback || kind == ExprKind.Catch ||
        (kind == ExprKind.Binary && (token == LexKind.AndAnd || token == LexKind.OrOr)) {
            return rg_choice(*r, node, kind, token)
        }
        if kind == ExprKind.Switch {
            rg_stmt(*r, rg_child(node, RegionRole.Handler))
            value := rg_op(*r, node, RegionOp.Load, RG_READ)
            r.values[value].place = kc_place(node)
            return value
        }
        if kind == ExprKind.Group {
            timeout := rg_eval(*r, rg_child(node, RegionRole.Left))
            group := rg_op(*r, node, RegionOp.GroupBegin, RG_SYNC, timeout)
            r.cleanups.push(RegionCleanup{op: RegionOp.GroupWait, node: node})
            rg_stmt(*r, rg_child(node, RegionRole.Handler))
            _ = r.cleanups.pop()
            return rg_op(*r, node, RegionOp.GroupWait, RG_SYNC, group)
        }
        start := r.pending.len
        child := kc_first(node)
        for child != 0 {
            if rg_kind(child) == RegionKind.Expression {
                addr := (address && (kind == ExprKind.Field || kind == ExprKind.Index) && rg_role(child, RegionRole.Left)) ||
                (kind == ExprKind.Unary && token == LexKind.Amp) || rg_flag(child, RG_TRANSFER)
                value := rg_eval(*r, child, addr)
                r.pending.push(value)
            }
            child = kc_next(child)
        }
        effects := hg_nodes[node].effects
        place := kc_place(node)
        op := RegionOp.Source
        if kind == ExprKind.Ident {
            op = address ? RegionOp.Place : rg_flag(node, RG_MOVE) ? RegionOp.Move : place != 0 ? RegionOp.Load : RegionOp.Resolve
            if address {
                effects = 0
            }
        } else if kind == ExprKind.Index {
            // A right-hand side can relocate storage. Capture indices here
            // and check the base again immediately before the actual store.
            op = address ? RegionOp.PlaceIndex : RegionOp.IndexChecked
            if address {
                effects = 0
            }
        } else if kind == ExprKind.Field && address {
            op = RegionOp.PlaceField
            effects = 0
        } else if rg_flag(node, RG_FOREIGN) {
            op = RegionOp.Foreign
        } else if kind == ExprKind.Call && rg_call(node) == CallKind.Proc &&
        hg_nodes[node].target == 0 && !rg_flag(node, RG_SEND | RG_RECEIVE) {
            op = RegionOp.Intrinsic
        }
        id := rg_commit(*r, node, op, effects, start)
        r.values[id].place = place
        r.values[id].address = address
        return id
    }

    fun rg_scope(r: *RegionGraph, node: int) {
        base := r.cleanups.len
        rg_plan[node].scheduled = true
        if rg_flag(node, RG_LOCK) {
            mutex := rg_eval(*r, rg_child(node, RegionRole.Expression))
            _ = rg_op(*r, node, RegionOp.Source, RG_SYNC, mutex)
            r.cleanups.push(RegionCleanup{node: node, op: RegionOp.Unlock})
        }
        child := kc_first(node)
        for child != 0 {
            if rg_kind(child) == RegionKind.Statement && kc_statement(child) {
                rg_plan[node].statements.push(child)
                rg_stmt(*r, child)
            }
            child = kc_next(child)
        }
        rg_close(*r, base)
    }

    fun rg_if(r: *RegionGraph, node: int) {
        left := rg_child(node, RegionRole.Then)
        right := rg_child(node, RegionRole.Else)
        binding := rg_flag(node, RG_BINDING)
        condition := hg_nodes[node].condition
        // Conditional compilation can leave unchecked syntax on the other arm.
        if condition != 0 && !binding {
            rg_plan[node].condition = condition
            rg_stmt(*r, condition == 2 ? left : right)
            return
        }
        value := rg_eval(*r, rg_child(node, RegionRole.Expression))
        cond := binding ? rg_op(*r, node, RegionOp.Has, 0, value) : value
        yes := rg_block(*r)
        no := rg_block(*r)
        join := rg_block(*r)
        rg_end(*r, node, Terminator.Branch, cond, yes, no)
        r.block = yes
        base := r.cleanups.len
        if binding {
            _ = rg_op(*r, node, RegionOp.BindPayload, MEMORY_WRITE, value)
            rg_drops(*r, node, false)
        }
        rg_stmt(*r, left)
        rg_close(*r, base)
        first_open := r.block != 0
        rg_jump(*r, node, join)
        r.block = no
        rg_stmt(*r, right)
        second_open := r.block != 0
        rg_jump(*r, node, join)
        r.block = join
        if !first_open && !second_open {
            rg_end(*r, node, Terminator.Trap)
        }
    }

    fun rg_loop(r: *RegionGraph, node: int, range_loop: bool) {
        each := rg_flag(node, RG_ITERATOR)
        source := rg_child(node, RegionRole.Iterator)
        iter, launch, outer, floor := 0, 0, 0, r.floor
        if range_loop && !each {
            collection := rg_eval(*r, source)
            if rg_flag(node, RG_PARALLEL) {
                launch = rg_op(*r, node, RegionOp.Fork, RG_SYNC, collection)
                outer = r.block
                root := rg_block(*r, true)
                r.block = root
                r.floor = r.cleanups.len
                r.values[launch].action = root
                collection = rg_op(*r, node, RegionOp.Chunk, RG_READ)
            }
            iter = rg_op(*r, node, RegionOp.Iterate, RG_MEMORY, collection)
        }
        schedule := rg_flag(node, RG_SCHEDULE)
        if schedule {
            _ = rg_op(*r, node, RegionOp.Schedule, MEMORY_WRITE)
        }
        head := rg_block(*r)
        body := rg_block(*r)
        after := rg_block(*r)
        rg_jump(*r, node, head)
        r.block = head
        condition, item := 0, 0
        if range_loop {
            item = each ? rg_eval(*r, source) : rg_op(*r, node, RegionOp.Next, RG_MEMORY, iter)
            condition = rg_op(*r, node, RegionOp.Has, 0, item)
        } else {
            if schedule {
                _ = rg_op(*r, node, RegionOp.Poll, RG_SYNC)
            }
            base := r.cleanups.len
            rg_drops(*r, node, true)
            condition = rg_eval(*r, rg_child(node, RegionRole.Expression))
            rg_close(*r, base)
        }
        if condition != 0 {
            rg_end(*r, node, Terminator.Branch, condition, body, after)
        } else {
            rg_jump(*r, node, body)
        }
        r.block = body
        scope := r.cleanups.len
        r.loops.push(RegionLoop{next: head, after: after, scope: scope})
        if range_loop {
            _ = rg_op(*r, node, RegionOp.BindItem, MEMORY_WRITE, item)
            if each {
                rg_drops(*r, node, false)
            }
            if schedule {
                _ = rg_op(*r, node, RegionOp.Poll, RG_SYNC)
            }
        }
        rg_stmt(*r, rg_child(node, RegionRole.Body))
        rg_close(*r, scope)
        _ = r.loops.pop()
        rg_jump(*r, node, head)
        r.block = after
        if launch != 0 {
            rg_end(*r, node, Terminator.Finish)
            r.block = outer
            r.floor = floor
            _ = rg_op(*r, node, RegionOp.Join, RG_SYNC, launch)
        }
    }

    fun rg_case(r: *RegionGraph, node, subject, join: int, selecting: bool) {
        base := r.cleanups.len
        if selecting && hg_nodes[node].op != hg_word("default") {
            offer := rg_child(node, RegionRole.Select)
            op := rg_flag(offer, RG_SEND) ? RegionOp.Send : RegionOp.Receive
            _ = rg_op(*r, offer, op, RG_MEMORY | MEMORY_LIFETIME, subject)
        }
        if kc_bindings(node) != 0 {
            _ = rg_op(*r, node, RegionOp.BindCase, MEMORY_WRITE, subject)
            rg_drops(*r, node, false)
        }
        rg_scope(*r, node)
        rg_close(*r, base)
        rg_jump(*r, node, join)
    }

    // Prepare all offers before waiting. Only the successful send transfers
    // ownership. Every other successor retains the value.
    fun rg_select(r: *RegionGraph, node, join: int) {
        choices: list[int]
        start := r.pending.len
        arm := kc_first(node)
        for arm != 0 {
            if rg_kind(arm) == RegionKind.Case {
                offer := rg_child(arm, RegionRole.Select)
                if offer != 0 {
                    value := rg_eval(*r, offer)
                    r.pending.push(value)
                }
                entry := rg_block(*r)
                choices.push(entry)
            }
            arm = kc_next(arm)
        }
        selected := rg_commit(*r, node, RegionOp.Select, RG_SYNC, start)
        r.blocks[r.block].edge = r.edges.len
        r.blocks[r.block].successors = choices.len
        for choice in &choices {
            r.edges.push(choice)
        }
        rg_end(*r, node, Terminator.Select, selected)
        index := 0
        arm = kc_first(node)
        for arm != 0 {
            if rg_kind(arm) == RegionKind.Case {
                r.block = choices[index]
                index += 1
                rg_case(*r, arm, selected, join, true)
            }
            arm = kc_next(arm)
        }
    }

    fun rg_match(r: *RegionGraph, arm, subject, join: int) {
        entry := rg_block(*r)
        pattern := rg_child(arm, RegionRole.Pattern)
        for {
            next := rg_block(*r)
            check := 0
            if pattern != 0 && rg_expression(pattern, ExprKind.Range) {
                low := rg_eval(*r, rg_child(pattern, RegionRole.Left))
                check = rg_op(*r, pattern, RegionOp.Lower, 0, subject, low)
                upper := rg_block(*r)
                rg_end(*r, pattern, Terminator.Branch, check, upper, next)
                r.block = upper
                high := rg_eval(*r, rg_child(pattern, RegionRole.Right))
                op := rg_flag(pattern, RG_INCLUSIVE) ? RegionOp.UpperInclusive : RegionOp.UpperExclusive
                check = rg_op(*r, pattern, op, 0, subject, high)
            } else {
                value := rg_eval(*r, pattern)
                check = rg_op(*r, arm, RegionOp.Match, 0, subject, value)
            }
            rg_end(*r, arm, Terminator.Branch, check, entry, next)
            r.block = next
            if pattern != 0 {
                pattern = kc_next(pattern)
            }
            if pattern == 0 || !rg_role(pattern, RegionRole.Pattern) {
                break
            }
        }
        rest := r.block
        r.block = entry
        rg_case(*r, arm, subject, join, false)
        r.block = rest
    }

    fun rg_dispatch(r: *RegionGraph, node: int, selecting: bool) {
        join := rg_block(*r)
        if selecting {
            rg_select(*r, node, join)
        } else {
            subject := rg_eval(*r, rg_child(node, RegionRole.Expression))
            fallback := 0
            arm := kc_first(node)
            for arm != 0 {
                if rg_kind(arm) == RegionKind.Case {
                    if hg_nodes[arm].op == hg_word("default") {
                        fallback = arm
                    } else {
                        rg_match(*r, arm, subject, join)
                    }
                }
                arm = kc_next(arm)
            }
            if fallback != 0 {
                rg_case(*r, fallback, subject, join, false)
            } else if rg_flag(node, RG_NIL_PANICS) {
                rg_end(*r, node, Terminator.Trap)
            } else {
                rg_jump(*r, node, join)
            }
        }
        r.block = join
    }

    fun rg_defer(r: *RegionGraph, node, base: int) {
        outer, floor := r.block, r.floor
        action := rg_block(*r, true)
        r.block = action
        scope := r.cleanups.len
        r.floor = scope
        rg_stmt(*r, rg_child(node, RegionRole.Cleanup))
        rg_close(*r, scope)
        if r.block != 0 {
            rg_end(*r, node, Terminator.Finish)
        }
        r.block = outer
        r.floor = floor
        err := rg_flag(node, RG_ERROR_ONLY)
        reg := rg_op(*r, node, err ? RegionOp.OnErrorRegister : RegionOp.DeferRegister, MEMORY_LIFETIME)
        r.values[reg].action = action
        rg_close(*r, base)
        op := err ? RegionOp.OnErrorRun : RegionOp.DeferRun
        r.cleanups.push(RegionCleanup{node: node, action: action, on_error: err, op: op})
    }

    fun rg_stmt(r: *RegionGraph, node: int) {
        if node == 0 || r.block == 0 {
            return
        }
        base := r.cleanups.len
        kind := StmtKind(hg_nodes[node].code)
        if kind != StmtKind.While {
            rg_drops(*r, node, true)
        }
        switch kind {
        case StmtKind.Block:
            rg_scope(*r, node)
        case StmtKind.If:
            rg_if(*r, node)
        case StmtKind.Range, StmtKind.While:
            rg_loop(*r, node, kind == StmtKind.Range)
        case StmtKind.Switch, StmtKind.Select:
            rg_dispatch(*r, node, kind == StmtKind.Select)
        case StmtKind.Defer:
            rg_defer(*r, node, base)
            return
        case StmtKind.Continue, StmtKind.Break:
            depth := r.loops.len - 1 - hg_nodes[node].depth
            if depth < 0 {
                panic("unresolved loop exit in MIR")
            }
            loop := r.loops[depth]
            rg_release(*r, loop.scope, 0)
            rg_jump(*r, node, kind == StmtKind.Break ? loop.after : loop.next)
        case StmtKind.Variable, StmtKind.Assign, StmtKind.Assembly, StmtKind.Expression, StmtKind.Return:
            start := r.pending.len
            effects := hg_nodes[node].effects
            child := kc_first(node)
            for child != 0 {
                if rg_kind(child) == RegionKind.Expression {
                    destination := rg_role(child, RegionRole.Destination)
                    value := rg_eval(*r, child, destination)
                    r.pending.push(value)
                    if kind == StmtKind.Assign && destination && !rg_expression(child, ExprKind.Ident) {
                        effects |= RG_BARRIER
                    }
                }
                child = kc_next(child)
            }
            if kind == StmtKind.Return {
                value := rg_commit(*r, node, RegionOp.Return, 0, start)
                floor := r.floor
                rg_release(*r, floor, value)
                rg_end(*r, node, Terminator.Return, value)
            } else {
                _ = rg_commit(*r, node, RegionOp.Source, effects, start)
            }
        }
        rg_close(*r, base)
        if kind == StmtKind.Variable {
            rg_drops(*r, node, false)
        }
    }

    fun rg_lower(root, nodes, places: int) -> RegionGraph {
        r: RegionGraph
        r.values.reserve(nodes)
        r.operands.reserve(nodes)
        r.uses.reserve(places)
        r.blocks.push(RegionBlock{})
        r.values.push(RegionValue{})
        initial := rg_block(*r, true)
        r.block = initial
        r.uses.push(RegionUse{})
        for place in 1..places {
            r.uses.push(RegionUse{})
            if !hg_places[place].argument {
                continue
            }
            arg := rg_op(*r, root, RegionOp.Parameter, MEMORY_WRITE)
            r.values[arg].place = place
            if hg_places[place].own {
                r.cleanups.push(RegionCleanup{node: root, op: RegionOp.Drop, place: place})
            }
        }
        rg_stmt(*r, root)
        rg_close(*r, 0)
        if r.block != 0 {
            rg_end(*r, root, Terminator.Return)
        }
        return r
    }
