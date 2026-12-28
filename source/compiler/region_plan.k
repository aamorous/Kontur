    // Lowering records a lexical schedule independently of the syntax tree.
    // Check it against that tree before publishing any changes to the backend.
    struct RegionPlan {
        statements: list[int]
        scheduled, unchecked, omit, constant: bool
        literal, condition: int
    }

    rg_plan: list[RegionPlan]

    fun rg_plan_begin(nodes: int) {
        rg_plan.clear()
        rg_plan.reserve(nodes)
        for _ in 0..nodes {
            rg_plan.push(RegionPlan{})
        }
    }

    fun kc_region_clear() {
        rg_plan.clear()
        rg_verified = {}
        hg_nodes.clear()
        hg_places.clear()
        hg_symbols.clear()
        hg_root = 0
    }

    fun kc_scheduled(node: int) -> bool = rg_plan[node].scheduled

    fun kc_schedule_size(node: int) -> int = rg_plan[node].statements.len

    fun kc_schedule_item(node, slot: int) -> int = rg_plan[node].statements[slot]

    fun kc_region_write(out: int) {
        cp_put(out, "KRP1 {rg_plan.len}\n")
        for i in 1..rg_plan.len {
            p := &rg_plan[i]
            if p.scheduled {
                cp_put(out, "B{i}")
                for child in &p.statements {
                    cp_put(out, " {child}")
                }
                cp_put(out, "\n")
            }
            if p.constant {
                cp_put(out, "C{i} {p.literal}\n")
            }
            if p.unchecked {
                cp_put(out, "U{i}\n")
            }
            if p.condition != 0 {
                letter := p.condition == 2 ? "T" : "F"
                cp_put(out, "{letter}{i}\n")
            }
            if p.omit {
                cp_put(out, "X{i}\n")
            }
        }
        cp_put(out, ".\n")
    }

    // Accept exactly the decimal spelling written above. Accumulating negative
    // values keeps INT64_MIN representable and rejects overflow before multiplying.
    fun rg_decimal(s: &string, cursor: *int, signed: bool = false) -> int? {
        i := cursor
        negative := signed && i < s.len && s[i] == '-'
        if negative {
            i += 1
        }
        if i >= s.len || !digit(s[i]) {
            return none
        }
        if s[i] == '0' && (!signed || negative || (i + 1 < s.len && digit(s[i + 1]))) {
            return none
        }
        value := 0
        for i < s.len && digit(s[i]) {
            n := int(s[i]) - 48
            if value < -922337203685477580 || (value == -922337203685477580 && n > (negative ? 8 : 7)) {
                return none
            }
            value = value * 10 - n
            i += 1
        }
        cursor = i
        if negative {
            return value
        }
        return -value
    }

    fun rg_verify_numbers() -> int {
        pos := 0
        assert((rg_decimal("-9223372036854775808\n", *pos, true) or 0) == -9223372036854775808 && pos == 20)
        pos = 0
        assert((rg_decimal("9223372036854775807\n", *pos, true) or 0) == 9223372036854775807 && pos == 19)
        pos = 0
        assert((rg_decimal("0\n", *pos, true) or -1) == 0 && pos == 1)
        pos = 0
        assert(rg_decimal("0\n", *pos) == none && pos == 0)
        count := 4
        for text in & {"", "01", "-", "-0", "+1", " 1", "9223372036854775808", "-9223372036854775809", "18446744073709551616"} {
            pos = 0
            assert(rg_decimal(text, *pos, true) == none && pos == 0)
            count += 1
        }
        return count
    }

    fun rg_take(s: &string, cursor: *int, byte: u8) -> bool {
        if cursor >= s.len || s[cursor] != byte {
            return false
        }
        cursor += 1
        return true
    }

    fun rg_restore_plan(s: &string, root, nodes, places: int) -> bool {
        if !kf_prefix(s, 0, "KRP1 ") {
            return false
        }
        pos := 5
        count := rg_decimal(s, *pos) or return false
        if count != nodes || !rg_take(s, *pos, '\n') {
            return false
        }
        rg_plan_begin(nodes)
        if !kc_verify_hir(root, nodes, places) {
            return false
        }
        previous := 0
        for pos < s.len && s[pos] != '.' {
            op := s[pos]
            pos += 1
            id := rg_decimal(s, *pos) or return false
            if id <= previous || id >= nodes {
                return false
            }
            previous = id
            switch op {
            case 'B':
                if rg_kind(id) != RegionKind.Case && !rg_statement(id, StmtKind.Block) {
                    return false
                }
                rg_plan[id].scheduled = true
                child := kc_first(id)
                for child != 0 {
                    if kc_statement(child) {
                        if !rg_take(s, *pos, ' ') {
                            return false
                        }
                        saved := rg_decimal(s, *pos) or return false
                        if saved != child {
                            return false
                        }
                        rg_plan[id].statements.push(saved)
                    }
                    child = kc_next(child)
                }
            case 'C':
                scalar := SsaType(hg_nodes[id].scalar)
                if rg_kind(id) != RegionKind.Expression || (scalar != Ssa_Int && scalar != Ssa_Bool) ||
                hg_nodes[id].operation == 0 || !rg_take(s, *pos, ' ') {return false}
                value := rg_decimal(s, *pos, true) or return false
                if scalar == Ssa_Bool && value != 0 && value != 1 {
                    return false
                }
                rg_plan[id].constant = true
                rg_plan[id].literal = value
            case 'U':
                if !rg_expression(id, ExprKind.Index) {
                    return false
                }
                rg_plan[id].unchecked = true
            case 'T', 'F':
                if !rg_statement(id, StmtKind.If) || rg_flag(id, RG_BINDING) {
                    return false
                }
                rg_plan[id].condition = op == 'T' ? 2 : 1
            case 'X':
                parent := kc_parent(id)
                if !rg_statement(id, StmtKind.Variable) || !kc_statement(id) || parent == 0 ||
                hg_nodes[id].drops.len != 0 || kc_bindings(id) != 1 || !kc_scheduled(parent) {return false}
                rg_plan[id].omit = true
            default:
                return false
            }
            if !rg_take(s, *pos, '\n') {
                return false
            }
        }
        return pos + 2 == s.len && s[pos] == '.' && s[pos + 1] == '\n' && kc_scheduled(root)
    }

    fun kc_region_read(code: int) -> bool =
    rg_restore_plan(tr_text(code), hg_root, hg_nodes.len, hg_places.len)

    // Keep native writes limited to existing AST slots. Kontur chooses the
    // statement order and maps evaluated arguments back to formal parameters.
    @safe extern fun kc_rg_children(stmt, clause, index, child: int)

    @safe extern fun kc_rg_condition(id, choice: int)

    @safe extern fun kc_rg_facts(expression: int, unchecked, constant: bool, literal: int)

    @safe extern fun kc_rg_order(call, slot, parameter: int)

    fun rg_apply_arguments(id, expression: int) {
        if !rg_expression(id, ExprKind.Call) || hg_nodes[id].target == 0 {
            return
        }
        kind := tc_call_kind(expression)
        async_call := kind == CallKind.TaskRun || kind == CallKind.ThreadRun
        if !async_call && kind != CallKind.Proc && kind != CallKind.ProcValue {
            return
        }
        call := async_call ? kc_tc_expr(expression, 4) : expression
        callee := kc_tc_expr(expression, 7)
        if call == 0 || callee == 0 {
            return
        }
        count := kc_tc_expr(call, 37)
        if count == 0 || count != kc_tc_proc(callee, 6) {
            return
        }
        child := kc_first(id)
        order: list[int]
        for child != 0 {
            arg := hg_nodes[child].argument
            if arg < 0 || arg > count {
                return
            }
            if arg != 0 {
                order.push(arg - 1)
            }
            child = kc_next(child)
        }
        if order.len == count {
            for i, arg in &order {
                kc_rg_order(call, i, arg)
            }
        }
    }

    fun kc_region_apply() {
        for id in 1..rg_plan.len {
            p := &rg_plan[id]
            if p.scheduled {
                count := 0
                for child in &p.statements {
                    if !rg_plan[child].omit {
                        kc_rg_children(hg_nodes[id].statement, hg_nodes[id].clause, count, hg_nodes[child].statement)
                        count += 1
                    }
                }
                kc_rg_children(hg_nodes[id].statement, hg_nodes[id].clause, count, 0)
            }
            if p.condition != 0 {
                kc_rg_condition(hg_nodes[id].statement, p.condition)
            }
            if rg_kind(id) != RegionKind.Expression {
                continue
            }
            expression := hg_nodes[id].expression
            if expression == 0 {
                continue
            }
            if p.unchecked || p.constant {
                kc_rg_facts(expression, p.unchecked, p.constant, p.literal)
            }
            rg_apply_arguments(id, expression)
        }
    }
