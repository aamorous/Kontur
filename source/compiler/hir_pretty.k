    // Walk the typed tree before SSA placement or scheduling. Only native strings,
    // positions and type spellings are read from the snapshot used by --hir.

    fun hp_text(field, index: int) -> string {
        switch field {
        case 0:
            s := ssa_pending.places[index].symbol
            return s != 0 ? tc_text(4, s) : "$index"
        case 1:
            return ir_spelling(ssa_pending.nodes[index].value.type)
        case 2:
            n := ssa_pending.nodes[index].value
            return scalar_numeric_op(n.op, n.type)
        case 3:
            return listing_position(scalar_origin(index))
        case 4:
            return listing_name(scalar_meta.targets[index].procedure)
        case 5:
            return cp_escape(tr_text(scalar_meta.texts[index]))
        case 6:
            return ir_spelling(ssa_pending.places[index].value.type)
        case 7:
            n := ssa_pending.nodes[index].value
            return scalar_real(n.type, n.literal, false)
        case 14:
            return index == 0 ? "" : tc_text(4, kc_task_item(14, pretty_owner, index - 1))
        default:
            return rg_hir_field(field, index)
        }
    }

    fun hp_place(index: int) -> string {
        if index > 0 && index <= ssa_pending.params {
            return mir_pretty_text(2, index - 1)
        }
        name := hp_text(0, index)
        if name.len == 0 {
            return "local.{index}"
        }
        return name
    }

    fun hp_end(out: *string, index, field: int, positions: bool) {
        if positions {
            label := hp_text(field, index)
            if label.len != 0 {
                out.push("  // {label}")
            }
        }
        out.push("\n")
    }

    fun hp_list(out: *string, first, depth: int) {
        id := first
        index := 0
        for id != 0 {
            n := ssa_pending.nodes[id].value
            if index != 0 {
                out.push(", ")
            }
            if n.op == SsaOp.Argument {
                if n.literal != index {
                    out.push("arg.{n.literal} = ")
                }
                hp_expr(*out, n.a, depth)
            } else {
                hp_expr(*out, id, depth)
            }
            index += 1
            id = n.next
        }
    }

    fun hp_expr(out: *string, id, depth: int) {
        if id == 0 {
            return
        }
        n := ssa_pending.nodes[id].value
        op := n.op
        part switch op {
        case SsaOp.Integer:
            out.push("{n.literal}")
            return
        case SsaOp.Boolean:
            out.push(n.literal == 0 ? "false" : "true")
            return
        case SsaOp.Float_Bits:
            out.push(hp_text(7, id))
            return
        case SsaOp.Text_Literal:
            out.push("\"{hp_text(5, n.literal)}\"")
            return
        case SsaOp.Read:
            out.push(hp_place(n.a))
            return
        case SsaOp.Procedure_Address:
            out.push("&{hp_text(4, n.literal)}")
            return
        case SsaOp.Copy:
            hp_expr(*out, n.a, depth)
            return
        case SsaOp.Call, SsaOp.Call_Indirect, SsaOp.Task_Start, SsaOp.List_Make:
            if op == SsaOp.Call_Indirect {
                hp_expr(*out, n.b, depth)
            } else if op == SsaOp.List_Make {
                out.push(pretty_type_name(hp_text(1, id)))
            } else {
                if op == SsaOp.Task_Start {
                    out.push("task.start ")
                }
                out.push(hp_text(4, n.literal))
            }
            out.push("(")
            hp_list(*out, n.a, depth)
            out.push(")")
            return
        case SsaOp.Add, SsaOp.Sub, SsaOp.Mul, SsaOp.Bit_And, SsaOp.Bit_Or, SsaOp.Bit_Xor,
            SsaOp.Eq, SsaOp.Ne, SsaOp.Lt, SsaOp.Le, SsaOp.Gt, SsaOp.Ge, SsaOp.And, SsaOp.Or,
            SsaOp.Div, SsaOp.Float_Div, SsaOp.Rem, SsaOp.Shl, SsaOp.Shr, SsaOp.Choose:
            out.push("(")
            hp_expr(*out, n.a, depth)
            out.push(" {pretty_operator(op)} ")
            hp_expr(*out, n.b, depth)
            if op == SsaOp.Choose {
                out.push(" : ")
                hp_expr(*out, n.c, depth)
            }
            out.push(")")
            return
        case SsaOp.Block:
            out.push("block {{\n")
            hp_body(*out, n.a, depth + 1, false)
            text_indent(*out, depth + 1)
            out.push("yield ")
            hp_expr(*out, n.b, depth + 1)
            out.push("\n")
            text_indent(*out, depth)
            out.push("}}")
            return
        case SsaOp.Propagate:
            hp_expr(*out, n.a, depth)
            out.push("?")
            if n.b != 0 {
                out.push(" catch {{\n")
                hp_body(*out, n.b, depth + 1, false)
                text_indent(*out, depth)
                out.push("}}")
            }
            return
        }
        // The opcode is significant for checked arithmetic, move/borrow,
        // conversions, tagged values and indexed reads and writes.
        out.push(hp_text(2, id))
        part switch op {
        case SsaOp.Convert, SsaOp.Convert_Checked, SsaOp.Broadcast, SsaOp.List_Empty, SsaOp.Record_Zero:
            out.push("[{pretty_type_name(hp_text(1, id))}]")
        case SsaOp.Field_Get, SsaOp.Field_Put, SsaOp.Field_Address, SsaOp.Lane_Get, SsaOp.Lane_Put,
            SsaOp.Packet_Shuffle, SsaOp.Tagged_Make:
            out.push("[{n.literal}]")
        }
        out.push("(")
        hp_expr(*out, n.a, depth)
        if n.b != 0 {
            out.push(", ")
            hp_expr(*out, n.b, depth)
        }
        if n.c != 0 {
            out.push(", ")
            hp_expr(*out, n.c, depth)
        }
        out.push(")")
    }

    fun hp_patterns(out: *string, branch: SsaNode, depth: int) {
        if branch.literal != 0 {
            out.push(branch.literal == 1 ? "ok" : "fail")
        } else if branch.a == 0 {
            out.push("default")
        }
        id := branch.a
        for id != 0 {
            pattern := ssa_pending.nodes[id].value
            if id != branch.a {
                out.push(", ")
            }
            hp_expr(*out, pattern.a, depth)
            if pattern.b != 0 {
                out.push(pattern.literal != 0 ? "..=" : "..")
                hp_expr(*out, pattern.b, depth)
            }
            id = pattern.next
        }
        if branch.place != 0 {
            out.push(" as {hp_place(branch.place)}")
        }
    }

    fun hp_body(out: *string, root, depth: int, positions: bool) {
        if root == 0 {
            return
        }
        top := ssa_pending.nodes[root].value
        id := top.op == SsaOp.Block ? top.a : root
        for id != 0 {
            n := ssa_pending.nodes[id].value
            text_indent(*out, depth)
            body := 0
            switch n.op {
            case SsaOp.Block:
                body = id
            case SsaOp.Declare, SsaOp.Write:
                if n.op == SsaOp.Declare {
                    out.push("{pretty_type_name(hp_text(6, n.a))} ")
                }
                out.push(hp_place(n.a))
                if n.b != 0 {
                    out.push(" = ")
                    hp_expr(*out, n.b, depth)
                }
                body = n.c
            case SsaOp.If, SsaOp.If_Present:
                out.push("if ")
                if n.op == SsaOp.If_Present {
                    out.push("present {hp_place(n.place)} = ")
                }
                hp_expr(*out, n.a, depth)
                body = n.b
            case SsaOp.Return:
                out.push("return")
                if n.a != 0 {
                    out.push(" ")
                    hp_expr(*out, n.a, depth)
                }
            case SsaOp.For_Range:
                out.push("for {hp_place(n.place)} in ")
                hp_expr(*out, n.a, depth)
                out.push(n.literal != 0 ? "..=" : "..")
                hp_expr(*out, n.b, depth)
                body = n.c
            case SsaOp.While:
                out.push("while ")
                if n.a == 0 {
                    out.push("true")
                } else {
                    hp_expr(*out, n.a, depth)
                }
                body = n.c
            case SsaOp.Defer, SsaOp.Errdefer:
                out.push(hp_text(2, id))
                body = n.a
            case SsaOp.Switch, SsaOp.Result_Switch:
                out.push("switch ")
                hp_expr(*out, n.a, depth)
                body = n.b
            case SsaOp.Case:
                out.push("case ")
                hp_patterns(*out, n, depth)
                body = n.b
            case SsaOp.Break, SsaOp.Continue:
                out.push("{hp_text(2, id)} loop.{n.loop}")
            case SsaOp.Discard:
                hp_expr(*out, n.a, depth)
            default:
                hp_expr(*out, id, depth)
            }
            if n.schedule {
                out.push(" schedule")
            }
            if body != 0 {
                if n.op != SsaOp.Block {
                    out.push(" ")
                }
                out.push("{{")
                hp_end(*out, id, 3, positions)
                hp_body(*out, body, depth + 1, positions)
                text_indent(*out, depth)
                if (n.op == SsaOp.If || n.op == SsaOp.If_Present) && n.c != 0 {
                    out.push("}} else {{\n")
                    hp_body(*out, n.c, depth + 1, positions)
                    text_indent(*out, depth)
                }
                out.push("}}\n")
            } else {
                hp_end(*out, id, 3, positions)
            }
            id = n.next
        }
    }

    // Region nodes retain their roles, bindings and ownership effects. The
    // sibling links preserve evaluation order for named arguments and cleanups.
    fun hp_region(out: *string, root: int, positions: bool) {
        depth := 1
        id := kc_first(root)
        for id != 0 {
            text_indent(*out, depth)
            role := hp_text(8, id)
            if role != "statement" {
                out.push("{role} ")
            }
            if rg_flag(id, RG_MOVE) {
                out.push("move ")
            } else if rg_flag(id, RG_BORROW) {
                out.push("borrow ")
            }
            type_name := pretty_type_name(hp_text(10, id))
            if type_name != "" && type_name != "void" {
                out.push("{type_name} ")
            }
            name := hp_text(12, id)
            if rg_expression(id, ExprKind.Integer) {
                out.push("{hg_nodes[id].literal}")
            } else if rg_expression(id, ExprKind.Boolean) {
                out.push(hg_nodes[id].literal != 0 ? "true" : "false")
            } else if rg_expression(id, ExprKind.String) {
                out.push("\"{hp_text(13, id)}\"")
            } else if rg_expression(id, ExprKind.Float) {
                out.push(hp_text(13, id))
            } else if rg_expression(id, ExprKind.Ident) && name != "" {
                out.push(name)
            } else {
                out.push(hp_text(9, id))
                if name != "" {
                    out.push(" {name}")
                }
            }
            for i in 0..kc_bindings(id) {
                binding := kc_binding(id, i)
                if binding > 0 {
                    out.push(" {hp_text(14, binding)}")
                }
            }
            child := kc_first(id)
            if child != 0 {
                out.push(" {{")
            }
            hp_end(*out, id, 11, positions)
            if child != 0 {
                id = child
                depth += 1
                continue
            }
            for id != root && kc_next(id) == 0 {
                id = kc_parent(id)
                if id != root {
                    depth -= 1
                    text_indent(*out, depth)
                    out.push("}}\n")
                }
            }
            if id == root {
                break
            }
            id = kc_next(id)
        }
    }

    fun kc_pretty_hir(procedure: int, region, positions: bool) -> int {
        pretty_owner = procedure
        parameters := kc_tc_proc(procedure, 6)
        out: string
        pretty_header(*out, parameters, true, positions)
        if region {
            hp_region(*out, hg_root, positions)
        } else {
            hp_body(*out, scalar_meta.root, 1, positions)
        }
        out.push("}}\n")
        return tc_native_text(&out)
    }
