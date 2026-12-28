    rg_verified: RegionGraph

    fun kc_verify_mir() -> bool {
        root := hg_root
        nodes := hg_nodes.len
        places := hg_places.len
        rg_verified = {}
        rg_plan_begin(nodes)
        if !kc_verify_hir(root, nodes, places) {
            return false
        }
        r := rg_lower(root, nodes, places)
        if !kc_verify_hir(root, nodes, places) || !rg_verify(*r, nodes, places) {
            return false
        }
        rg_verified = r.take()
        return true
    }

    fun kc_optimize_region(keep: bool) -> bool {
        nodes := hg_nodes.len
        places := hg_places.len
        r := rg_verified.take()
        rg_optimize(*r, nodes)
        if !rg_verify(*r, nodes, places) {
            return false
        }
        if keep {
            rg_verified = r.take()
        }
        return true
    }

    fun kc_emit_region() -> int {
        r := rg_verified.take()
        return rg_c_body(&r)
    }
