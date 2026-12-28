fun cp_keep_debug() -> bool = cp_flag(CpFlag.Hot) || kc_bnd_debug() || cp_flag(CpFlag.Tests) || cp_flag(CpFlag.CopyLog)

fun cp_omit(p: int) -> bool {
    if kc_cp_proc(p, 4) != 0 {
        if cp_flag(CpFlag.Tasks) {
            return false
        }
        if !cp_flag(CpFlag.Threads) && !cp_flag(CpFlag.SingleMaps) {
            return true
        }
        name := tc_text(6, p)
        return !sh_starts(&name, "kr_mutex_") && !sh_starts(&name, "kr_m_")
    }
    owner := kc_tc_proc(p, 4)
    if owner == 0 || kc_sp_package(owner, 0) == 0 || kc_tc_proc(p, 5) != 0 || kc_tc_proc(p, 24) != 0 ||
    kc_tc_proc(p, 9) != 0 || kc_ts_proc(p, 5, 0) != 0 || kc_tc_proc(p, 7) != 0 || kc_tc_proc(p, 21) != 0 ||
    p == kc_sp_context(4, 0, false) || cp_keep_debug() {
        return false
    }
    // Only libraries without implicit entry points can be pruned here.
    package_name := tc_text(10, owner)
    return package_name == "math" || package_name == "binary" || package_name == "crypto"
}

// Mark on enqueue, including instantiated procedures and callbacks.
fun cp_reachability() {
    if cp_keep_debug() {
        return
    }
    pending: list[int]
    for i in 0..cp_count(CpTable.Procedures) {
        p := cp_item(CpTable.Procedures, i)
        owner := kc_tc_proc(p, 4)
        if owner != 0 && kc_sp_package(owner, 0) != 0 && kc_sf_procedure(p, 0, 0) != 0 && !cp_omit(p) {
            pending.push(p)
        }
    }
    for pending.len > 0 {
        p := pending.pop() or break
        for i in 0..kc_sf_procedure(p, 0, 0) {
            callee := kc_sf_procedure(p, 1, i)
            if kc_tc_proc(callee, 24) == 0 && cp_omit(callee) {
                kc_tc_proc_set(callee, 24, 1)
                if kc_sf_procedure(callee, 0, 0) != 0 {
                    pending.push(callee)
                }
            }
        }
    }
}
