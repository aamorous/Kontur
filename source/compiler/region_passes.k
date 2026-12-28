    // A lexical place can alias another place even if no direct access survives.
    // A raw call, channel send or parallel capture can outlive the current block.
    fun rg_lifetimes(r: *RegionGraph, nodes: int) {
        for place in 1..r.uses.len {
            origin := hg_places[place].origin
            if origin != 0 || hg_places[place].borrowed {
                r.uses[place].aliases = true
            }
            if origin != 0 {
                r.uses[origin].aliases = true
            }
        }
        for node in 1..nodes {
            place := kc_place(node)
            if place != 0 && rg_kind(node) == RegionKind.Expression {
                r.uses[place].uses += 1
                loan := rg_flag(node, RG_BORROW)
                child := node
                parent := kc_parent(node)
                for parent != 0 {
                    if rg_role(child, RegionRole.Destination) {
                        r.uses[place].written = true
                    }
                    loan = loan || rg_flag(parent, RG_BORROW)
                    if rg_expression(parent, ExprKind.Call) {
                        call := rg_call(parent)
                        if loan || rg_flag(parent, RG_FOREIGN | RG_INDIRECT | RG_SEND) ||
                        call == CallKind.ThreadRun || call == CallKind.TaskRun || call == CallKind.ChanSend || call == CallKind.Addr {
                            r.uses[place].escapes = true
                        }
                    }
                    if rg_kind(parent) == RegionKind.Statement {
                        kind := StmtKind(hg_nodes[parent].code)
                        if kind == StmtKind.Assembly || (kind == StmtKind.Return && (loan || !hg_places[place].scalar)) {
                            r.uses[place].escapes = true
                        }
                        break
                    }
                    child = parent
                    parent = kc_parent(parent)
                }
                if loan {
                    r.uses[place].aliases = true
                }
            }
            for k in 0..hg_nodes[node].captures.len {
                r.uses[hg_nodes[node].captures[k]].escapes = true
            }
        }
        for i in 1..r.values.len {
            place := r.values[i].place
            if place <= 0 {
                continue
            }
            if r.uses[place].first == 0 {
                r.uses[place].first = i
            }
            r.uses[place].last = i
        }
        for place in 1..r.uses.len {
            if r.uses[place].aliases {
                r.aliases += 1
            }
            if r.uses[place].escapes {
                r.escapes += 1
            }
        }
    }

    // Use exactly the SSA arithmetic rules. Failed checks and floating-point
    // operations retain their original effects and source locations.
    fun rg_constants(r: *RegionGraph) {
        for i in 1..r.values.len {
            v := r.values[i]
            if v.op != RegionOp.Source || v.address || rg_kind(v.node) != RegionKind.Expression {
                continue
            }
            scalar := SsaType(hg_nodes[v.node].scalar)
            if scalar != Ssa_Int && scalar != Ssa_Bool {
                continue
            }
            kind := ExprKind(hg_nodes[v.node].code)
            if (kind == ExprKind.Integer || kind == ExprKind.Boolean) && v.effects == 0 {
                r.values[i].constant = true
                r.values[i].literal = hg_nodes[v.node].literal
                continue
            }
            op := SsaOp(hg_nodes[v.node].operation)
            if op == SsaOp.Bad || op == SsaOp.And || op == SsaOp.Or || (v.count != 1 && v.count != 2) {
                continue
            }
            a := r.values[r.operands[v.base]]
            b := v.count == 2 ? r.values[r.operands[v.base + 1]] : RegionValue{constant: true}
            if !a.constant || !b.constant {
                continue
            }
            literal := fold_scalar(op, a.literal, b.literal) or continue
            r.values[i].constant = true
            r.values[i].literal = literal
            r.values[i].op = scalar == Ssa_Int ? RegionOp.Integer : RegionOp.Boolean
            r.values[i].effects = 0
            r.values[i].count = 0
            rg_plan[v.node].constant = true
            rg_plan[v.node].literal = literal
            r.folded += 1
        }
    }

    fun rg_branches(r: *RegionGraph) {
        for id in 1..r.blocks.len {
            block := r.blocks[id]
            if block.term != Terminator.Branch {
                continue
            }
            value := r.values[block.result]
            if !value.constant || SsaType(hg_nodes[value.node].scalar) != Ssa_Bool {
                continue
            }
            if rg_statement(block.node, StmtKind.If) && !rg_flag(block.node, RG_BINDING) {
                rg_plan[block.node].condition = value.literal != 0 ? 2 : 1
            }
            r.blocks[id].term = Terminator.Jump
            if value.literal == 0 {
                r.blocks[id].edge += 1
            }
            r.blocks[id].successors = 1
            r.blocks[id].result = 0
            r.branches += 1
        }
    }

    // A successful push establishes at least one element until the next write,
    // lifetime change, unknown call or scheduling point. Never trust an alias.
    fun rg_proven(r: &RegionGraph, v: RegionValue, pushed: int) -> bool {
        if rg_flag(v.node, RG_PROVEN) {
            return true
        }
        index := r.values[r.operands[v.base + 1]]
        if !index.constant || index.literal < 0 || SsaType(hg_nodes[index.node].scalar) != Ssa_Int {
            return false
        }
        base := r.values[r.operands[v.base]].node
        if hg_nodes[base].size > index.literal {
            return true
        }
        return pushed != 0 && index.literal == 0 && rg_expression(base, ExprKind.Ident) && kc_place(base) == pushed
    }

    fun rg_bounds(r: *RegionGraph) {
        for block in 1..r.blocks.len {
            pushed := 0
            id := r.blocks[block].first
            for id != 0 {
                v := r.values[id]
                if v.op == RegionOp.IndexChecked && v.count == 2 && !v.address && rg_proven(r, v, pushed) {
                    r.values[id].op = RegionOp.Index
                    if (v.effects & MEMORY_LIFETIME) == 0 {
                        r.values[id].effects &= ~MEMORY_PANIC
                    }
                    rg_plan[v.node].unchecked = true
                    r.bounds += 1
                }
                if (v.effects & (MEMORY_CALL | MEMORY_WRITE | MEMORY_SCHEDULE | MEMORY_LIFETIME)) != 0 {
                    pushed = 0
                }
                if rg_expression(v.node, ExprKind.Call) && rg_call(v.node) == CallKind.ListPush {
                    base := rg_child(v.node, RegionRole.Receiver)
                    place := kc_place(base)
                    if place != 0 && hg_nodes[base].ordinary && rg_expression(base, ExprKind.Ident) &&
                    !r.uses[place].escapes && !r.uses[place].aliases {
                        pushed = place
                    }
                }
                id = v.next
            }
        }
    }

    fun rg_dead(r: *RegionGraph) {
        uses: list[int]
        uses.reserve(r.values.len)
        for _ in 0..r.values.len {
            uses.push(0)
        }
        for i in 1..r.blocks.len {
            uses[r.blocks[i].result] += 1
        }
        for i in 1..r.values.len {
            v := r.values[i]
            node := v.node
            if v.op == RegionOp.Source && v.count == 1 && rg_statement(node, StmtKind.Variable) && kc_bindings(node) == 1 &&
            hg_nodes[node].drops.len == 0 && r.values[r.operands[v.base]].constant &&
            kc_parent(node) != 0 && kc_scheduled(kc_parent(node)) && kc_statement(node) {
                place := kc_binding(node, 0)
                facts := r.uses[place]
                if facts.uses == 0 && !facts.escapes && !facts.aliases && hg_places[place].scalar {
                    rg_plan[node].omit = true
                    r.values[i].removed = true
                    r.values[i].effects = 0
                    r.dead += 1
                    continue
                }
            }
            for j in 0..v.count {
                uses[r.operands[v.base + j]] += 1
            }
        }
        i := r.values.len
        for i > 1 {
            i -= 1
            v := r.values[i]
            if !v.removed && uses[i] == 0 && v.effects == 0 && v.constant {
                r.values[i].removed = true
                r.dead += 1
            }
        }
    }

    fun rg_optimize(r: *RegionGraph, nodes: int) {
        rg_lifetimes(*r, nodes)
        rg_constants(*r)
        rg_branches(*r)
        rg_bounds(*r)
        rg_dead(*r)
        // An eliminated effect changes the token consumed by its successor.
        for block in 1..r.blocks.len {
            memory := -block
            id := r.blocks[block].first
            for id != 0 {
                effect := r.values[id].effects != 0
                r.values[id].memory = effect ? memory : 0
                if effect {
                    memory = id
                }
                id = r.values[id].next
            }
            r.blocks[block].memory = memory
        }
    }
