    fun rg_c_value(out: *string, r: &RegionGraph, locals: &list[int], id: int) -> bool {
        v := r.values[id]
        node := v.node
        a := v.count > 0 ? r.operands[v.base] : 0
        b := v.count > 1 ? r.operands[v.base + 1] : 0
        op := SsaOp(hg_nodes[node].operation)
        if v.constant {
            op = SsaType(hg_nodes[node].scalar) == Ssa_Int ? SsaOp.Integer : SsaOp.Boolean
        }
        if op != SsaOp.Bad {
            return c_plain(*out, MirValue{op: op, a: a, b: b, literal: v.literal})
        }
        kind := ExprKind(hg_nodes[node].code)
        if kind == ExprKind.Ident && locals[kc_place(node)] != 0 {
            out.push("v{locals[kc_place(node)]}")
        } else if kind == ExprKind.Field && a != 0 {
            out.push("v{a}.{rg_c_name(node, -2)}")
        } else if kind == ExprKind.Literal {
            out.push("({rg_c_name(node)}){{")
            if v.count == 0 {
                out.push("0")
            }
            child := kc_first(node)
            for k in 0..v.count {
                if child == 0 {
                    return false
                }
                argument := hg_nodes[child].argument
                if argument <= 0 {
                    return false
                }
                field := rg_c_name(node, argument - 1)
                if field.len == 0 {
                    return false
                }
                if k > 0 {
                    out.push(", ")
                }
                out.push(".{field} = v{r.operands[v.base + k]}")
                child = kc_next(child)
            }
            out.push("}}")
        } else {
            return false
        }
        return true
    }

    // This subset has one initializer per local and no write aliases. The
    // dominating initializer's register is the local's value at every use.
    fun rg_c_body(r: &RegionGraph) -> int {
        locals: list[int]
        locals.reserve(r.uses.len)
        for _ in 0..r.uses.len {
            locals.push(0)
        }
        out: string
        for i in 1..r.values.len {
            v := r.values[i]
            if v.removed || !r.blocks[v.block].reachable {
                continue
            }
            if v.op == RegionOp.Parameter {
                if v.place == 0 || i != v.place {
                    return 0
                }
                locals[v.place] = i
            } else if v.op == RegionOp.Source && rg_statement(v.node, StmtKind.Variable) {
                if kc_bindings(v.node) != 1 || v.count != 1 {
                    return 0
                }
                locals[kc_binding(v.node, 0)] = r.operands[v.base]
            } else if rg_kind(v.node) == RegionKind.Expression {
                out.push("\t{rg_c_name(v.node)} v{i};\n")
            } else if v.op != RegionOp.Return {
                return 0
            }
        }
        out.push("\tgoto b1;\n")
        for i in 1..r.blocks.len {
            block := r.blocks[i]
            if !block.reachable {
                continue
            }
            out.push("b{i}:\n")
            id := block.first
            for id != 0 {
                v := r.values[id]
                if !v.removed && rg_kind(v.node) == RegionKind.Expression && id != block.argument {
                    out.push("\tv{id} = ")
                    if !rg_c_value(*out, r, &locals, id) {
                        return 0
                    }
                    out.push(";\n")
                }
                id = v.next
            }
            result := block.result
            if block.term == Terminator.Return {
                if result == 0 || r.values[result].count != 1 {
                    return 0
                }
                out.push("\treturn v{rg_operand(r, result, 0)};\n")
            } else if block.term == Terminator.Branch {
                out.push("\tif (v{result}) goto b{r.edges[block.edge]}; else goto b{r.edges[block.edge + 1]};\n")
            } else if block.term == Terminator.Jump {
                target := r.edges[block.edge]
                if result != 0 {
                    out.push("\tv{r.blocks[target].argument} = v{result};\n")
                }
                out.push("\tgoto b{target};\n")
            } else {
                return 0
            }
        }
        out.push("}}\n")
        return tc_native_text(&out)
    }
