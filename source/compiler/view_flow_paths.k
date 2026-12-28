@safe extern fun kc_vf_paths_new() -> int

@safe extern fun kc_vf_path_append(paths, path: int)

@safe extern fun kc_vf_node(node, field: int) -> int

@safe extern fun kc_vf_node_result(node, index: int) -> int

@safe extern fun kc_vf_node_view(node: int, is_view: bool)

@safe extern fun kc_vf_param(procedure, index, field: int) -> int

@safe extern fun kc_vf_expr(expression, field: int) -> int

@safe extern fun kc_vf_statement_type(statement: int) -> int

@safe extern fun kc_vf_symbol_module(symbol: int) -> int

@safe extern fun kc_vf_proc(procedure, field: int) -> int

@safe extern fun kc_vf_proc_set(procedure, field, value: int)

@safe extern fun kc_vf_proc_mask(procedure: int, bits: u64)

@safe extern fun kc_vf_result_add(procedure: int)

@safe extern fun kc_vf_result_checked(result: int) -> bool

@safe extern fun kc_vf_result_store(procedure, slot: int, bits: u64, paths: int, checked: bool)

struct VrOrigin {
    kind: int
    bits: u64
    reason, position: int
    paths: list[int]
}

// Keep a tuple slot with its source. A zero expression means an owned value.
struct VrValue {
    expression, part: int
}

struct VrFrame {
    local, next, identifier: int
}

struct VrLocal {
    values: list[VrValue]
    arena, visit, traced: int
    finding_targets, finding_origin: bool
    resolved: int
    origin: VrOrigin
}

struct VrBody {
    procedure, search, round, cycles: int
    names: map[string, int]
    locals: list[VrLocal]
    returns: list[int]
}

fun vf_static() -> VrOrigin = VrOrigin{kind: 1}

fun vf_own_handle(reason, position: int) -> VrOrigin = VrOrigin{kind: 4, reason: reason, position: position}

fun vf_own(reason: &string, position: int) -> VrOrigin = vf_own_handle(tc_native_text(reason), position)

fun vf_join(target: *VrOrigin, source: &VrOrigin) {
    if (source.kind & 4) != 0 && (target.kind & 4) == 0 {
        target.reason = source.reason
        target.position = source.position
    }
    target.kind |= source.kind
    target.bits |= source.bits
    for path in &source.paths {
        had := false
        for previous in &target.paths {
            if kc_bf_text_equal(path, previous) {
                had = true
            }
        }
        if !had {
            target.paths.push(path)
        }
    }
}

fun vf_step(origin: &VrOrigin, part: &string) -> VrOrigin {
    result := VrOrigin{kind: origin.kind, bits: origin.bits, reason: origin.reason, position: origin.position}
    for path in &origin.paths {
        text := tc_text(11, path)
        separator := text[text.len - 1] == u8(58) ? "" : "."
        result.paths.push(tc_native_text("{text}{separator}{part}"))
    }
    return result
}

fun vf_read_paths(paths: int) -> list[int] {
    result: list[int]
    for index in 0..kc_vc_read(9, paths, 0) {
        result.push(kc_vc_item(9, paths, index))
    }
    return result
}

fun vf_publish_paths(paths: &list[int]) -> int {
    result := kc_vf_paths_new()
    for path in &paths {
        kc_vf_path_append(result, path)
    }
    return result
}

fun vf_same_paths(first, second: &list[int]) -> bool {
    if first.len != second.len {
        return false
    }
    for path in &first {
        found := false
        for other in &second {
            if kc_bf_text_equal(path, other) {
                found = true
                break
            }
        }
        if !found {
            return false
        }
    }
    return true
}

// Compiler-generated paths use parameter:suffix; no user text enters this ABI.
fun vf_path_parameter(text: &string) -> int {
    value := 0
    for byte in &text {
        if byte < 48 || byte > 57 {
            break
        }
        value = value * 10 + int(byte) - 48
    }
    return value
}

fun vf_colon(text: &string) -> int {
    for index in 0..text.len {
        if text[index] == u8(58) {
            return index
        }
    }
    return -1
}

fun vf_limit_paths(origin: *VrOrigin) {
    for parameter in 0..64 {
        count := 0
        whole := false
        for path in &origin.paths {
            text := tc_text(11, path)
            if vf_path_parameter(&text) == parameter {
                count += 1
                colon := vf_colon(&text)
                if colon < 0 || colon + 1 == text.len || text.len - colon > 256 {
                    whole = true
                }
            }
        }
        if !whole && count <= 32 {
            continue
        }
        kept: list[int]
        for path in &origin.paths {
            if vf_path_parameter(tc_text(11, path)) != parameter {
                kept.push(path)
            }
        }
        kept.push(tc_native_text("{parameter}:"))
        origin.paths = kept
    }
}

fun vf_callees(context: *VrBody, expression: int) -> list[int] {
    result: list[int]
    pending: list[VrFrame]
    context.search += 1
    vn_targets(*context, kc_tc_expr(expression, 3), *result, *pending)
    for pending.len > 0 {
        top := pending.len - 1
        local := pending[top].local
        next := pending[top].next
        if next == context.locals[local].values.len {
            context.locals[local].finding_targets = false
            context.locals[local].visit = context.search
            _ = pending.pop()
            continue
        }
        pending[top].next += 1
        value := context.locals[local].values[next].expression
        vn_targets(*context, value, *result, *pending)
    }
    return result
}

fun vf_slot_node(procedure, part: int) -> int {
    return part >= 0 && part < kc_vc_read(7, procedure, 0) ? kc_vc_item(7, procedure, part) : 0
}

fun vf_slot_paths(procedure, part: int) -> list[int] {
    slot := vf_slot_node(procedure, part)
    paths := slot != 0 ? kc_vc_read(8, slot, 0) : kc_vc_read(7, procedure, 1)
    return vf_read_paths(paths)
}

fun vf_slot_bits(procedure, part: int) -> u64 {
    slot := vf_slot_node(procedure, part)
    return slot != 0 ? kc_vc_view_from(slot, true) : kc_vc_view_from(procedure, false)
}

fun vf_local(context: &VrBody, name: int) -> int = context.names.get(tc_text(11, name)) or -1

fun vf_local_add(context: *VrBody, name, value: int, part: int = -1, source_arena: int = 0) {
    local := vf_local(context, name)
    if local < 0 {
        local = context.locals.len
        context.names[tc_text(11, name).clone()] = local
        context.locals.push({})
    }
    if source_arena != 0 {
        context.locals[local].arena = source_arena
    }
    context.locals[local].values.push(VrValue{expression: value, part: part})
}

