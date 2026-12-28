    // Procedures in the same direct-call component share a translation unit.
    // Keep the plan in the compiler. Only the final symbol and body go into the
    // common declaration table, which is also read by generated entry points.
    struct UnitMember {
        procedure, parent, shard, references: int
        identity, alias: string
        callers: list[int]
        hidden: bool
    }

    struct UnitPlan {
        members: list[UnitMember]
        indexes: map[int, int]
        shards: int
    }

    struct UnitOutput {
        buffer: int
        layouts: map[int, bool]
    }

    @safe extern fun kc_unit_native_flags() -> bool

    @safe extern fun kc_unit_links(owner: int) -> int

    @safe extern fun kc_unit_set(procedure, symbol, body: int)

    @safe extern fun kc_unit_common() -> int

    @safe extern fun kc_unit_save(output: int)

    fun unit_standalone(p: int) -> bool {
        // Proofs require the retained common-unit symbol and its exact ABI.
        if cp_prove(p) {
            return false
        }
        if kc_cp_proc(p, 9) != 0 {
            return true
        }
        result := kc_tc_proc(p, 1)
        if kc_cp_proc(p, 1) == 0 || ir_proc(p, IrProcField.Runtime) != 0 ||
        (hg_scalar(result) == Ssa_No_Type && result != builtins.void_id) {
            return false
        }
        for i in 0..kc_tc_proc(p, 6) {
            if hg_scalar(kc_tc_parameter(p, i, 0)) == Ssa_No_Type {
                return false
            }
        }
        return true
    }

    // A static dependency on the common unit also disqualifies every caller.
    fun unit_exclude_callers(plan: *UnitPlan) {
        blocked: list[int]
        for i in 0..plan.members.len {
            if plan.members[i].parent < 0 {
                continue
            }
            p := plan.members[i].procedure
            for j in 0..ir_proc(p, IrProcField.Callees) {
                callee := ir_proc(p, IrProcField.Callee, j)
                target := plan.indexes.get(callee) or -1
                if target < 0 {
                    plan.members[i].parent = -1
                    blocked.push(i)
                    break
                }
                plan.members[target].callers.push(i)
            }
        }
        for blocked.len != 0 {
            target := blocked.pop() or break
            for j in 0..plan.members[target].callers.len {
                i := plan.members[target].callers[j]
                if plan.members[i].parent >= 0 {
                    plan.members[i].parent = -1
                    blocked.push(i)
                }
            }
        }
    }

    // A by-value scalar and a read-only scalar may share the ABI. Only use its
    // shorter identity when there is no overload or other alias with that name.
    fun unit_aliases(plan: *UnitPlan) {
        candidates: map[string, int]
        for i in 0..plan.members.len {
            if plan.members[i].parent < 0 {
                continue
            }
            p := plan.members[i].procedure
            for j in 0..kc_tc_proc(p, 6) {
                if !ir_scalar_read_abi(p, j) {
                    continue
                }
                h := kc_ir_digest()
                kc_ir_declaration_key(h, p, true)
                name := tr_text(kc_ir_finish(h))
                unique := !candidates.has(name)
                plan.members[i].alias = name.clone()
                candidates[name] = unique ? i : -1
                break
            }
        }
        if candidates.len == 0 {
            return
        }
        for member in &plan.members {
            if member.parent >= 0 && candidates.has(member.identity) {
                candidates[member.identity.clone()] = -1
            }
        }
        for i in 0..plan.members.len {
            if plan.members[i].alias.len != 0 {
                owner := candidates.get(plan.members[i].alias) or -1
                if owner == i {
                    plan.members[i].identity = plan.members[i].alias.clone()
                }
            }
        }
    }

    fun unit_group(plan: *UnitPlan, index: int) -> int {
        i := index
        for plan.members[i].parent != i {
            parent := plan.members[i].parent
            above := plan.members[parent].parent
            plan.members[i].parent = above
            i = above
        }
        return i
    }

    // Use the least declaration ID as the stable representative. This keeps
    // native inlining available and makes partitioning independent of file order.
    fun unit_connect(plan: *UnitPlan) -> int {
        eligible := 0
        for i in 0..plan.members.len {
            if plan.members[i].parent < 0 {
                continue
            }
            eligible += 1
            p := plan.members[i].procedure
            for j in 0..ir_proc(p, IrProcField.Callees) {
                target := plan.indexes.get(ir_proc(p, IrProcField.Callee, j)) or -1
                assert(target >= 0)
                a := unit_group(*plan, i)
                b := unit_group(*plan, target)
                if plan.members[a].identity < plan.members[b].identity {
                    plan.members[b].parent = a
                } else {
                    plan.members[a].parent = b
                }
            }
        }
        return eligible
    }

    fun unit_slot(name: &string, count: int) -> int {
        // Only the low bits of the native hash matter for a power of two.
        mask := count - 1
        h := 1469598103934665603 & mask
        for ch in &name {
            h = ((h ^ int(ch)) * 1099511628211) & mask
        }
        return h
    }

    fun unit_visible(plan: *UnitPlan, p: int) {
        if i := plan.indexes.get(p) {
            plan.members[i].hidden = false
        }
    }

    fun unit_partition(plan: *UnitPlan) {
        n := cp_count(CpTable.Procedures)
        if n < 24 {
            return
        }
        plan.members.reserve(n)
        for i in 0..n {
            p := cp_item(CpTable.Procedures, i)
            if unit_standalone(p) {
                plan.members.push(UnitMember{procedure: p, parent: i, identity: tr_text(kc_hg_identity(p))})
                plan.indexes[p] = i
            } else {
                plan.members.push(UnitMember{procedure: p, parent: -1})
            }
        }
        if plan.indexes.len < 24 {
            return
        }
        unit_exclude_callers(*plan)
        unit_aliases(*plan)
        eligible := unit_connect(*plan)
        if eligible < 24 {
            return
        }
        shards := 1
        for shards < 32 && eligible >= 256 * shards {
            shards *= 2
        }
        plan.shards = shards
        entry := kc_sp_context(4, 0, false)
        for i in 0..n {
            if plan.members[i].parent < 0 {
                continue
            }
            p := plan.members[i].procedure
            group := unit_group(*plan, i)
            slot := unit_slot(&plan.members[group].identity, shards)
            plan.members[i].shard = slot
            plan.members[i].hidden = p != entry && kc_tc_proc(p, 3) == 0 && kc_tc_proc(p, 9) == 0
            symbol := tc_native_text("k_ir_{plan.members[i].identity}")
            kc_unit_set(p, symbol, ir_proc(p, IrProcField.ValueCode))
        }
        for i in 0..n {
            if plan.members[i].parent < 0 {
                p := plan.members[i].procedure
                for j in 0..kc_task_procedure(p, 4) {
                    unit_visible(*plan, kc_task_item(10, p, j))
                }
            }
        }
        for i in 0..kc_sp_count(14, 0) {
            unit_visible(*plan, kc_sf_thread(kc_sp_item(12, 0, i), 0))
        }
    }

    fun unit_plan(plan: *UnitPlan) {
        if !ir_settings.isolated {
            return
        }
        // User headers or compiler flags can change the native ABI.
        if kc_unit_native_flags() {
            plan.shards = -1
            return
        }
        for i in 0..cp_count(CpTable.Packages) {
            owner := cp_item(CpTable.Packages, i)
            if kc_sp_package(owner, 0) == 0 &&
            (kc_cp_header(owner, -1) != 0 || kc_unit_links(owner) != 0 || kc_sp_package(owner, 1) != 0) {
                plan.shards = -1
                return
            }
        }
        if ir_settings.split {
            unit_partition(*plan)
        }
    }

    // A generated helper may also use a symbol. Keep it visible unless its
    // prototype is the only occurrence in the common translation unit.
    fun unit_ident(c: u8) -> bool =
    (c >= 97 && c <= 122) || (c >= 65 && c <= 90) || c == 95 || c == 36

    fun unit_common_uses(plan: *UnitPlan, code: &string) {
        names: map[string, int]
        for i in 0..plan.members.len {
            if plan.members[i].hidden {
                name := tr_text(kc_gi_c_name(plan.members[i].procedure))
                if name.len < 256 {
                    names[name] = i
                }
            }
        }
        if names.len == 0 {
            return
        }
        at := 0
        for at < code.len {
            if !unit_ident(code[at]) {
                at += 1
                continue
            }
            first := at
            at += 1
            for at < code.len && (unit_ident(code[at]) || digit(code[at])) {
                at += 1
            }
            if at - first < 256 {
                if i := names.get(code[first..at]) {
                    plan.members[i].references += 1
                }
            }
        }
    }

    // A line insertion in another procedure must not change a release unit.
    // Strip only whole directives and keep the exact bytes of all other lines.
    fun unit_save(code: &string) {
        out := kc_cp_buffer()
        first := 0
        keep := 0
        for first < code.len {
            at := first
            for at < code.len && code[at] != 10 {
                at += 1
            }
            if at < code.len {
                at += 1
            }
            if at - first >= 6 && code[first..first + 6] == "#line " {
                cp_put(out, code[keep..first])
                keep = at
            }
            first = at
        }
        cp_put(out, code[keep..])
        kc_unit_save(out)
        kc_cp_release(out)
    }

    fun unit_prototype(out: *UnitOutput, p: int, hidden: bool) {
        if kc_cp_length(out.buffer) == 0 {
            cp_put(out.buffer, "typedef signed long int64_t;\ntypedef unsigned long uint64_t;\ntypedef _Bool bool;\n")
        }
        count := ir_proc(p, IrProcField.Layouts)
        if count != 0 && out.layouts.len == 0 {
            cp_put(out.buffer, "typedef int64_t k_int;\ntypedef float f32;\ntypedef double f64;\n")
        }
        for i in 0..count {
            t := ir_proc(p, IrProcField.Layout, i)
            if !out.layouts.has(t) {
                kc_unit_layout(out.buffer, t)
                out.layouts[t] = true
            }
        }
        cp_shard(out.buffer, p, false, hidden)
    }

    fun unit_emit(plan: *UnitPlan) {
        if plan.shards <= 0 {
            return
        }
        // The native output buffers remain alive and immutable during each scan.
        unsafe {
            unit_common_uses(*plan, string(ptr[u8](kc_unit_common())))
        }
        outputs: list[UnitOutput]
        for i in 0..plan.shards {
            outputs.push(UnitOutput{buffer: kc_cp_buffer()})
        }
        for member in *plan.members {
            if member.parent >= 0 {
                if member.references != 1 {
                    member.hidden = false
                }
                unit_prototype(*outputs[member.shard], member.procedure, member.hidden)
            }
        }
        for member in &plan.members {
            if member.parent >= 0 {
                cp_shard(outputs[member.shard].buffer, member.procedure, true, member.hidden)
            }
        }
        for out in &outputs {
            if kc_cp_length(out.buffer) != 0 {
                build_metrics.units += 1
                unsafe {
                    unit_save(string(ptr[u8](kc_ir_buffer_text(out.buffer))))
                }
            }
            kc_cp_release(out.buffer)
        }
    }
