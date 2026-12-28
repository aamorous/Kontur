    @safe extern fun kc_ir_hash_number(digest, value: int)

    // The portable key describes checked nodes and their effect ordering.
    fun kc_region_key(digest, context, procedure, text: int) {
        ir_key_text(digest, "kontur-region-v1")
        kc_ir_hash_text(digest, context)
        kc_ir_hash_text(digest, kc_hg_identity(procedure))
        kc_ir_hash_text(digest, text)
        kc_ir_hash_number(digest, hg_root)
        for i in 1..hg_places.len {
            kc_ir_hash_number(digest, hg_places[i].origin)
            flags := (hg_places[i].own ? 1 : 0) | (hg_places[i].argument ? 2 : 0) |
            (hg_places[i].borrowed ? 4 : 0) | (hg_places[i].scalar ? 8 : 0)
            kc_ir_hash_number(digest, flags)
        }
        for i in 1..hg_nodes.len {
            kc_ir_hash_number(digest, int(hg_nodes[i].kind))
            kc_ir_hash_number(digest, hg_nodes[i].code)
            kc_ir_hash_number(digest, hg_nodes[i].flags)
            kc_ir_hash_number(digest, hg_nodes[i].effects)
            kc_ir_hash_number(digest, hg_nodes[i].intrinsic)
            kc_ir_hash_number(digest, hg_nodes[i].token)
            kc_ir_hash_number(digest, hg_nodes[i].scalar)
            kc_ir_hash_number(digest, hg_nodes[i].operation)
            kc_ir_hash_number(digest, hg_nodes[i].field)
            kc_ir_hash_number(digest, hg_nodes[i].condition)
            kc_ir_hash_number(digest, hg_nodes[i].depth)
            kc_ir_hash_number(digest, hg_nodes[i].size)
            kc_ir_hash_number(digest, hg_nodes[i].ordinary ? 1 : 0)
            kc_ir_hash_number(digest, kc_place(i))
            kc_ir_hash_number(digest, hg_nodes[i].argument)
            drops := hg_nodes[i].drops.len
            kc_ir_hash_number(digest, drops)
            for j in 0..drops {
                kc_ir_hash_number(digest, hg_nodes[i].drops[j])
            }
        }
    }

    fun unit_type_c(t: int) -> int = t == 0 ? 0 : kc_bnd_type_c(t)

    fun unit_symbol_c(symbol: int) -> int = symbol == 0 ? 0 : kc_ob_read(3, symbol, 6)

    // Record the C names and storage decisions separately. Some direct call
    // edges disappear during folding but their selected bindings still matter.
    fun kc_region_binding_key(digest, procedure, region: int) {
        kc_ir_hash_text(digest, region)
        kc_ir_hash_text(digest, kc_gi_c_name(procedure))
        ir_key_position(digest, kc_sp_position(2, procedure), true)
        for i in 0..kc_task_procedure(procedure, 7) {
            symbol := kc_task_item(14, procedure, i)
            kc_ir_hash_text(digest, unit_symbol_c(symbol))
            kc_ir_hash_text(digest, unit_type_c(cg_symbol_type(symbol)))
        }
        for i in 1..hg_nodes.len {
            s := hg_nodes[i].statement
            if s != 0 {
                body := kc_lane_statement(s, 4)
                if body != 0 {
                    kc_ir_hash_text(digest, body)
                }
                kc_ir_hash_number(digest, kc_sc_statement(s, 15))
                kc_ir_hash_number(digest, kc_da_read(0, s, 0))
                kc_ir_hash_number(digest, kc_lane_statement(s, 6))
                kc_ir_hash_number(digest, kc_lane_statement(s, 5))
                kc_ir_hash_number(digest, kc_lane_statement(s, 7))
            }
            e := hg_nodes[i].expression
            if e == 0 {
                continue
            }
            callee := kc_tc_expr(e, 7)
            kc_ir_hash_text(digest, unit_type_c(cg_type(e)))
            kc_ir_hash_text(digest, unit_symbol_c(cg_symbol(e)))
            kc_ir_hash_text(digest, callee != 0 ? kc_gi_c_name(callee) : 0)
            kc_ir_hash_text(digest, unit_type_c(kc_tc_expr(e, 24)))
            kc_ir_hash_number(digest, kc_tc_expr(e, 15))
            kc_ir_hash_number(digest, kc_tc_expr(e, 36))
            flags := kc_tc_expr(e, 57) | kc_mh_expression(e, 0, 0, false) << 1 | kc_tc_expr(e, 38) << 2 |
            kc_mh_expression(e, 3, 0, false) << 3 | kc_tc_expr(e, 32) << 4 | kc_tc_expr(e, 33) << 5 |
            kc_tc_expr(e, 56) << 6 | kc_tc_expr(e, 64) << 7 | kc_tc_expr(e, 53) << 8 | kc_da_read(1, e, 1) << 9
            kc_ir_hash_number(digest, flags)
            for slot in 0..3 {
                kc_ir_hash_number(digest, kc_cg_embedded(e, slot))
            }
            if callee != 0 && kc_tc_proc(callee, 4) != 0 && kc_tc_proc(callee, 17) != 0 {
                kc_ir_call_append(procedure, callee)
            }
        }
    }
