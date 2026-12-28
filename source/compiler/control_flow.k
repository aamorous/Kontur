when build.os != "web" {
    // MIR verification. Index zero is the virtual common root of a procedure,
    // deferred actions and parallel regions. Each real root starts a new tree.
    enum Terminator {
        Open,
        Jump,
        Branch,
        Select,
        Return,
        Finish,
        Trap
    }

    struct Block {
        root: bool
        first, limit: int
        first_incoming: int
        parent, post: int
        visited: bool
    }

    struct Edge {
        source, previous: int
    }

    struct Graph {
        blocks: list[Block]
        successors: list[int]
        incoming: list[Edge]
    }

    fun read_graph(r: &RegionGraph, nodes: int) -> Graph? {
        count := r.blocks.len
        g: Graph
        g.blocks.reserve(count)
        g.blocks.push(Block{post: count})
        g.incoming.push(Edge{})
        for id in 1..count {
            entry := r.blocks[id].root
            g.blocks.push(Block{root: entry, parent: entry ? 0 : -1})
        }
        for id in 1..count {
            block := r.blocks[id]
            node := block.node
            term := int(block.term)
            result := block.result
            n := block.successors
            if block.edge < 0 || n < 0 || block.edge > r.edges.len || n > r.edges.len - block.edge {
                return none
            }
            if node < 1 || node >= nodes || term <= int(Terminator.Open) || term > int(Terminator.Trap) {
                return none
            }
            if term == int(Terminator.Branch) || term == int(Terminator.Select) {
                if result == 0 || (term == int(Terminator.Branch) && n != 2) {
                    return none
                }
            } else if n != (term == int(Terminator.Jump) ? 1 : 0) {
                return none
            }
            g.blocks[id].first = g.successors.len
            for slot in 0..n {
                dst := r.edges[block.edge + slot]
                if dst < 1 || dst >= count || g.blocks[dst].root {
                    return none
                }
                if (r.blocks[dst].argument != 0) != (term == int(Terminator.Jump) && result != 0) {
                    return none
                }
                g.successors.push(dst)
                previous := g.blocks[dst].first_incoming
                g.incoming.push(Edge{source: id, previous: previous})
                g.blocks[dst].first_incoming = g.incoming.len - 1
            }
            g.blocks[id].limit = g.successors.len
        }
        return g
    }

    struct Visit {
        block, cursor: int
    }

    // Iterative DFS is bounded by the block count even for generated functions.
    fun postorder(g: *Graph) -> list[int] {
        order: list[int]
        stack: list[Visit]
        for root in 1..g.blocks.len {
            if !g.blocks[root].root {
                continue
            }
            g.blocks[root].visited = true
            stack.push(Visit{block: root, cursor: g.blocks[root].first})
            for stack.len > 0 {
                last := stack.len - 1
                step := stack[last]
                id := step.block
                if step.cursor == g.blocks[id].limit {
                    order.push(id)
                    g.blocks[id].post = order.len
                    _ = stack.pop()
                    continue
                }
                dst := g.successors[step.cursor]
                stack[last].cursor += 1
                if !g.blocks[dst].visited {
                    g.blocks[dst].visited = true
                    stack.push(Visit{block: dst, cursor: g.blocks[dst].first})
                }
            }
        }
        return order
    }

    fun dominators(g: *Graph) {
        order := postorder(*g)
        changed := true
        for changed {
            changed = false
            cursor := order.len
            for cursor > 0 {
                cursor -= 1
                id := order[cursor]
                if g.blocks[id].root {
                    continue
                }
                parent := -1
                edge := g.blocks[id].first_incoming
                for edge > 0 {
                    p := g.incoming[edge].source
                    edge = g.incoming[edge].previous
                    if g.blocks[p].parent < 0 {
                        continue
                    }
                    if parent < 0 {
                        parent = p
                    }
                    for p != parent {
                        if g.blocks[p].post < g.blocks[parent].post {
                            p = g.blocks[p].parent
                        } else {
                            parent = g.blocks[parent].parent
                        }
                    }
                }
                if parent != g.blocks[id].parent {
                    changed = true
                    g.blocks[id].parent = parent
                }
            }
        }
    }

    fun available(g: &Graph, r: &RegionGraph, value, target, before: int) -> bool {
        if value < 1 || value >= r.values.len || r.values[value].removed {
            return false
        }
        source := r.values[value].block
        if source < 1 || source >= g.blocks.len {
            return false
        }
        if target == source {
            return before > value
        }
        if !g.blocks[target].visited {
            return true
        }
        block := target
        for block > 0 && g.blocks[block].post < g.blocks[source].post {
            block = g.blocks[block].parent
        }
        return block == source
    }

    fun rg_verify(r: *RegionGraph, nodes, places: int) -> bool {
        count := r.blocks.len
        values := r.values.len
        if count < 2 || !r.blocks[1].root || r.blocks[0].first != 0 || r.pending.len != 0 {
            return false
        }
        g := read_graph(r, nodes) or return false
        dominators(*g)
        seen := 1
        for id in 1..count {
            if g.blocks[id].visited && g.blocks[id].parent < 0 {
                return false
            }
            r.blocks[id].reachable = g.blocks[id].visited
            block := r.blocks[id]
            if block.argument != 0 && block.argument != block.first {
                return false
            }
            token := -id
            last := 0
            index := block.first
            for index != 0 {
                if index <= last || index >= values {
                    return false
                }
                v := r.values[index]
                if v.block != id || v.node < 1 || v.node >= nodes || v.place >= places {
                    return false
                }
                if v.action != 0 && (v.action < 1 || v.action >= count || !g.blocks[v.action].root) {
                    return false
                }
                if v.base < 0 || v.count < 0 || v.base > r.operands.len || v.count > r.operands.len - v.base {
                    return false
                }
                last = index
                seen += 1
                index = v.next
                if v.removed {
                    if v.effects != 0 || v.memory != 0 {
                        return false
                    }
                    continue
                }
                if v.memory != (v.effects != 0 ? token : 0) {
                    return false
                }
                if v.effects != 0 {
                    token = last
                }
                for k in 0..v.count {
                    if !available(&g, r, r.operands[v.base + k], id, last) {
                        return false
                    }
                }
            }
            if last != block.last || block.memory != token {
                return false
            }
            if block.result != 0 && !available(&g, r, block.result, id, values) {
                return false
            }
        }
        return seen == values
    }

    // HIR is numbered in preorder. Validate its data and lexical schedule before
    // publishing either to the backend. Sibling indices always advance.
    fun kc_verify_hir(root, nodes, places: int) -> bool {
        if root < 1 || root >= nodes {
            return false
        }
        for id in 1..nodes {
            parent := kc_parent(id)
            if parent < 0 || parent >= id || !kc_has_role(id) {
                return false
            }
            place := kc_place(id)
            if place < 0 || place >= places {
                return false
            }
            for k in 0..kc_bindings(id) {
                binding := kc_binding(id, k)
                if binding < 1 || binding >= places {
                    return false
                }
            }
            sibling := kc_next(id)
            if sibling != 0 && (sibling <= id || sibling >= nodes || kc_parent(sibling) != parent) {
                return false
            }
            cursor := 0
            size := kc_schedule_size(id)
            child := kc_first(id)
            previous := id
            for child != 0 {
                if child <= previous || child >= nodes || kc_parent(child) != id {
                    return false
                }
                if kc_scheduled(id) && kc_statement(child) {
                    if cursor >= size || kc_schedule_item(id, cursor) != child {
                        return false
                    }
                    cursor += 1
                }
                previous = child
                child = kc_next(child)
            }
            if cursor != size {
                return false
            }
        }
        return true
    }
}

