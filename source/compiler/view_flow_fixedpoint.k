fun kc_infer_view_results() {
    bodies: list[VrBody]
    for index in 0..kc_sp_count(11, 0) {
        procedure := kc_sp_item(9, 0, index)
        any := false
        results := kc_ob_read(2, procedure, 8)
        for slot in 0..results {
            if kc_view_result_slot(procedure, slot) {
                any = true
            }
        }
        body := kc_tc_proc(procedure, 17)
        if !any || kc_tc_proc(procedure, 5) != 0 || body == 0 {
            continue
        }
        kc_vf_proc_set(procedure, 0, 1)
        for kc_vc_read(7, procedure, 0) < results {
            kc_vf_result_add(procedure)
        }
        context := VrBody{procedure: procedure}
        vf_walk(*context, body)
        if context.returns.len != 0 {
            bodies.push(context)
        }
    }
    changed := true
    for changed {
        changed = false
        for context in *bodies {
            procedure := context.procedure
            results := kc_ob_read(2, procedure, 8)
            all: VrOrigin
            proved := true
            any := false
            for index in 0..results {
                if !kc_view_result_slot(procedure, index) {
                    continue
                }
                // Earlier slots may have just published a new recursive result.
                context.round += 1
                slot: VrOrigin
                for ret_index in 0..context.returns.len {
                    statement := context.returns[ret_index]
                    count := kc_sc_statement(statement, 9)
                    if count == results {
                        vf_join(*slot, vf_expression(*context, kc_sc_item(0, statement, index)))
                    } else if count == 1 && tc_expr_kind(kc_sc_item(0, statement, 0)) == ExprKind.Call {
                        vf_join(*slot, vf_expression_part(*context, kc_sc_item(0, statement, 0), index))
                    } else if count > 0 {
                        vf_join(*slot, vf_own((kc_english() ? "results from another function" : "результаты другой процедуры"), kc_sc_position(1, statement)))
                    }
                }
                if (slot.kind & 4) != 0 {
                    if proved {
                        kc_vf_proc_set(procedure, 2, slot.reason)
                        kc_vf_proc_set(procedure, 3, slot.position)
                    }
                    proved = false
                    continue
                }
                if slot.kind == 0 {
                    proved = false
                    continue
                }
                any = true
                result := kc_vc_item(7, procedure, index)
                previous_bits := kc_vc_view_from(result, true)
                previous_paths := vf_read_paths(kc_vc_read(8, result, 0))
                previous := VrOrigin{kind: previous_bits != u64(0) ? 2 : 1, bits: previous_bits, paths: previous_paths.clone()}
                vf_join(*slot, &previous)
                vf_limit_paths(*slot)
                if !kc_vf_result_checked(result) || previous_bits != slot.bits || !vf_same_paths(&previous_paths, slot.paths) {
                    changed = true
                }
                kc_vf_result_store(procedure, index, slot.bits, vf_publish_paths(slot.paths), true)
                vf_join(*all, &slot)
            }
            if !proved || !any {
                kc_vf_proc_set(procedure, 1, 0)
                continue
            }
            previous_paths := vf_read_paths(kc_vc_read(7, procedure, 1))
            updated := kc_ob_read(2, procedure, 2) == 0 || kc_vc_view_from(procedure, false) != all.bits || !vf_same_paths(&previous_paths, all.paths)
            kc_vf_proc_set(procedure, 0, 1)
            kc_vf_proc_set(procedure, 1, 1)
            kc_vf_proc_mask(procedure, all.bits)
            kc_vf_proc_set(procedure, 4, vf_publish_paths(all.paths))
            kc_vf_proc_set(procedure, 2, 0)
            for index in 0..results {
                node := kc_ob_item(4, procedure, index)
                if !kc_view_declared(node) && kc_view_result_slot(procedure, index) {
                    string_slot := kc_view_string_slot(node)
                    if string_slot != 0 {
                        kc_vf_node_view(string_slot, true)
                    }
                }
            }
            if updated {
                changed = true
            }
        }
    }
}

