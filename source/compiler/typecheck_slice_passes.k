@safe extern fun kc_sp_procedure(index: int) -> int

@safe extern fun kc_sp_given(procedure, index, field: int) -> int

@safe extern fun kc_sp_given_at(procedure, index: int) -> int

@safe extern fun kc_sp_append_given(procedure, from, to, parameter, origin: int)

@safe extern fun kc_sp_reason(procedure, index: int) -> int

@safe extern fun kc_sp_reason_write(procedure, index, text, origin: int)

@safe extern fun kc_sp_resize_source(procedure, index: int) -> int

@safe extern fun kc_sp_resize_line(procedure, index: int) -> int

@safe extern fun kc_sp_slice(index, field: int) -> int

@safe extern fun kc_sp_slice_at(index: int) -> int

@safe extern fun kc_sp_host_windows() -> bool

fun tc_parameter_index(expression: int) -> int {
    procedure := tc_context(3)
    if procedure == 0 || expression == 0 {
        return -1
    }
    path := kc_bf_root_path(0)
    if !kc_place_path(expression, path) || kc_ep_read(0, path, 1) != 0 {
        return -1
    }
    root := kc_ep_read(0, path, 0)
    if TcSymbolKind(kc_tc_symbol(root, 0)) != TcSymbolKind.Parameter {
        return -1
    }
    for index in 0..kc_tc_proc(procedure, 6) {
        if kc_tc_item(4, procedure, index) == root {
            return index
        }
    }
    return -1
}

fun kc_typecheck_note_resize(expression: int, how: &string) {
    index := tc_parameter_index(expression)
    type_id := kc_tc_expr(expression, 2)
    if index < 0 || type_id == 0 || tc_kind(type_id) != TcTypeKind.List {
        return
    }
    procedure := tc_context(3)
    if kc_sp_reason(procedure, index) != 0 {
        return
    }
    kc_sp_reason_write(procedure, index, tc_native_text(how), ast_expression_at(expression))
}

fun kc_typecheck_note_given(expression, target, parameter: int) {
    index := tc_parameter_index(expression)
    type_id := kc_tc_expr(expression, 2)
    if index < 0 || type_id == 0 || tc_kind(type_id) != TcTypeKind.List {
        return
    }
    kc_sp_append_given(tc_context(3), index, target, parameter, expression)
}

fun path_leaf(path: &string) -> &string {
    last := path.len
    for last > 0 && path[last - 1] == '/' {
        last -= 1
    }
    first := 0
    windows := kc_sp_host_windows()
    for index in 0..last {
        if path[index] == '/' || (windows && path[index] == '\\') {
            first = index + 1
        }
    }
    return path[first..last]
}

fun kc_typecheck_slice_passes() {
    count := kc_sp_slice(-1, 0)
    if count == 0 {
        return
    }
    more := true
    for more {
        more = false
        for index in 0..tc_context(23) {
            procedure := kc_sp_procedure(index)
            for given in 0..kc_sp_given(procedure, -1, 0) {
                from := kc_sp_given(procedure, given, 0)
                target := kc_sp_given(procedure, given, 1)
                parameter := kc_sp_given(procedure, given, 2)
                reason := kc_sp_reason(target, parameter)
                unseen := kc_tc_proc(target, 5) != 0 || kc_tc_proc(target, 17) == 0
                if kc_sp_reason(procedure, from) != 0 || (reason == 0 && !unseen) {
                    continue
                }
                text: string
                if reason != 0 {
                    text = "{tc_text(6, target)} ({tr_text(reason)})"
                } else {
                    name := kc_call_proc(target, 3, 0)
                    text = (kc_english() ? "{name != 0 ? tr_text(name) : \"fun\"} has no visible implementation" : "{name != 0 ? tr_text(name) : \"fun\"} — внутрь не видно").clone()
                }
                kc_sp_reason_write(procedure, from, tc_native_text(&text), kc_sp_given_at(procedure, given))
                more = true
            }
        }
    }
    for index in 0..count {
        target := kc_sp_slice(index, 0)
        parameter := kc_sp_slice(index, 1)
        origin := kc_sp_slice_at(index)
        if kc_tc_proc(target, 5) != 0 {
            sp_error(origin, (kc_english() ? "cannot pass a slice to C function {tc_text(6, target)} because it cannot see the length. Pass the whole list" : "часть списка — в C-функцию {tc_text(6, target)} нельзя: длину там не видно; дайте весь список"))
        } else if kc_tc_proc(target, 17) == 0 {
            sp_error(origin, (kc_english() ? "a function value could change a slice's length. Pass the whole list or call the function by name" : "часть списка — в процедуру-значение нельзя: что она сделает с длиной, не видно; дайте весь список или позовите процедуру по имени"))
        } else if kc_sp_reason(target, parameter) != 0 {
            source := tr_text(kc_sp_resize_source(target, parameter))
            filename := path_leaf(&source)
            sp_error(origin, (kc_english() ? "{tc_text(6, target)} changes the length of {tr_text(kc_call_proc(target, 2, parameter))} ({tr_text(kc_sp_reason(target, parameter))}, {filename}:{kc_sp_resize_line(target, parameter)}), which is a borrowed slice. Pass the whole list or a copy made with .clone()" : "{tc_text(6, target)} меняет длину {tr_text(kc_call_proc(target, 2, parameter))} ({tr_text(kc_sp_reason(target, parameter))}, {filename}:{kc_sp_resize_line(target, parameter)}), а это часть чужого списка: её длина — не своя; дайте весь список или копию — .clone()"))
        }
    }
}

fun kc_typecheck_mutable_receiver(expression: int) {
    if tc_unaligned(expression) {
        tc_error(expression, (kc_english() ? "a mutating method requires an aligned reference. Copy the @packed field to a variable first" : "изменяющий метод требует выровненную ссылку: поле @packed сначала вынесите в отдельную переменную"))
    }
    kc_note_mutation(expression, kc_tc_expr(expression, 54))
    if !tc_place(expression) {
        tc_error(expression, (kc_english() ? "expected a variable, field or element to modify, found a temporary" : "менять можно переменную, поле или элемент, а это временное значение"))
    } else if !kc_place_mutable(expression) {
        tc_error(expression, (kc_english() ? "cannot modify {tc_expr_name(expression)}: {move_why_immutable(expression)}" : "{tc_expr_name(expression)} нельзя менять: {move_why_immutable(expression)}"))
    }
}
