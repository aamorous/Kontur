    // Standalone value units can share a natural LP64 record layout. Exclude
    // packing, C-bound fields, implicit conversions and all ownership operations.
    struct UnitLayouts {
        records: list[int]
        seen: map[int, bool]
    }

    fun unit_layout(layouts: *UnitLayouts, t: int) -> bool {
        if t == builtins.int_id || t == builtins.bool_id || t == builtins.f32_id || t == builtins.f64_id {
            return true
        }
        if t == 0 || tc_kind(t) != TcTypeKind.Struct {
            return false
        }
        if done := layouts.seen.get(t) {
            return done
        }
        owner := kc_tc_type(t, 24)
        fields := kc_tc_type(t, 23)
        if owner == 0 || kc_sp_package(owner, 0) != 0 || kc_sp_package(owner, 1) != 0 || fields == 0 ||
        kc_tc_type(t, 30) != 0 || kc_tc_type(t, 10) != 0 || kc_tr_type(t, 0) != 0 || kc_tc_type(t, 12) != 0 ||
        kc_task_type(t, 1) != 0 || kc_tc_type(t, 20) != 0 || kc_tc_type(t, 13) != 0 || kc_tc_type(t, 26) != 0 ||
        kc_tc_type(t, 27) != 0 || kc_tc_type(t, 3) != 0 || kc_tc_type(t, 4) != 0 || kc_tc_type(t, 6) != 0 {
            return false
        }
        // A back edge while visiting fields is a cycle, never a usable by-value layout.
        layouts.seen[t] = false
        for i in 0..fields {
            if kc_ce_field(t, i, 1) != 0 || !unit_layout(*layouts, cg_field_type(t, i)) {
                return false
            }
        }
        layouts.seen[t] = true
        layouts.records.push(t)
        return true
    }

    fun unit_statement(procedure, id: int) -> bool {
        s := hg_nodes[id].statement
        part switch cg_statement_kind(s) {
        case StmtKind.Block:
            return true
        case StmtKind.If:
            return cg_type(kb_s(s, 1)) == builtins.bool_id && kb_s(s, 29) == 0 &&
            kb_s(s, 23) == 0 && kb_s(s, 22) == 0
        case StmtKind.Variable:
            if kb_s(s, 5) != 0 || kc_bindings(id) != 1 || kb_s(s, 2) != 1 {
                return false
            }
            slot := kc_binding(id, 0) - 1
            return slot >= 0 && slot < kc_task_procedure(procedure, 7) &&
            cg_type(kc_bnd_item(3, s, 0)) == cg_symbol_type(kc_task_item(14, procedure, slot))
        case StmtKind.Return:
            return kb_s(s, 10) == 1 && cg_type(kc_bnd_item(5, s, 0)) == kc_tc_proc(procedure, 1)
        }
        return false
    }

    fun unit_expression(layouts: *UnitLayouts, id: int) -> bool {
        e := hg_nodes[id].expression
        t := cg_type(e)
        if !unit_layout(*layouts, t) || kc_lane_expr_checked(e) || kc_tc_expr(e, 34) != 0 {
            return false
        }
        part switch tc_expr_kind(e) {
        case ExprKind.Ident:
            return kc_place(id) != 0
        case ExprKind.Integer:
            return t == builtins.int_id
        case ExprKind.Boolean:
            return t == builtins.bool_id
        case ExprKind.Field:
            field := kc_tc_expr(e, 26)
            base := cg_type(cg_left(e))
            return field >= 0 && tc_kind(base) == TcTypeKind.Struct &&
            field < kc_tc_type(base, 23) && cg_field_type(base, field) == t
        case ExprKind.Literal:
            fields := kc_tc_type(t, 23)
            if tc_kind(t) != TcTypeKind.Struct || cg_args(e) != 0 && cg_full_count(e) != fields {
                return false
            }
            for i in 0..cg_full_count(e) {
                arg := cg_full(e, i)
                if i >= fields || (arg != 0 && cg_type(arg) != cg_field_type(t, i)) {
                    return false
                }
            }
            return true
        case ExprKind.Binary, ExprKind.Unary:
            return hg_nodes[id].operation != 0 && hg_nodes[id].effects == 0
        case ExprKind.Conditional:
            return cg_type(kc_tc_expr(e, 5)) == builtins.bool_id && cg_type(cg_left(e)) == t && cg_type(cg_right(e)) == t
        }
        return false
    }

    fun kc_unit_signature(procedure, output: int, split: bool) -> bool {
        owner := kc_tc_proc(procedure, 4)
        params := kc_tc_proc(procedure, 6)
        locals := kc_task_procedure(procedure, 7)
        layouts: UnitLayouts
        if !split || kc_gg_checked_math() || owner == 0 || kc_tc_proc(procedure, 5) != 0 || kc_ts_proc(procedure, 5, 0) != 0 ||
        kc_tc_proc(procedure, 7) != 0 || kc_ts_proc(procedure, 0, 0) != 0 || kc_sp_package(owner, 0) != 0 ||
        kc_sp_package(owner, 1) != 0 || kc_tc_proc(procedure, 0) != 0 || locals < params ||
        !unit_layout(*layouts, kc_tc_proc(procedure, 1)) {
            return false
        }
        for i in 0..params {
            if kc_ts_proc(procedure, 8, i) != 0 || kc_tc_parameter(procedure, i, 2) != 0 || ir_by_pointer(procedure, i) ||
            kc_tc_item(4, procedure, i) != kc_task_item(14, procedure, i) {
                return false
            }
        }
        for i in 0..locals {
            symbol := kc_task_item(14, procedure, i)
            if (hir_symbol_flags(symbol) & 7) != 0 || !unit_layout(*layouts, cg_symbol_type(symbol)) {
                return false
            }
        }
        for id in 1..hg_nodes.len {
            if hg_nodes[id].flags != 0 || hg_nodes[id].temporary != 0 || hg_nodes[id].drops.len != 0 {
                return false
            }
            switch rg_kind(id) {
            case RegionKind.Statement:
                if !unit_statement(procedure, id) {
                    return false
                }
            case RegionKind.Expression:
                if !unit_expression(*layouts, id) {
                    return false
                }
            case RegionKind.Case:
                return false
            }
        }
        // Publish complete records only, in field dependency order.
        for t in &layouts.records {
            kc_tr_types_push(output, t)
        }
        return layouts.records.len != 0
    }

    fun kc_unit_layout(output, t: int) {
        name := cp_type(t)
        cp_put(output, "typedef struct {name} {{")
        for i in 0..kc_tc_type(t, 23) {
            cp_put(output, " {cp_type(cg_field_type(t, i))} {cg_field_name(t, i)};")
        }
        cp_put(output, " }} {name};\n")
    }
