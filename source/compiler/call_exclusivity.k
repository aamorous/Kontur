fun kc_check_call_read_path(call: int, name: &string, mutation_path, reads, write: int, mapped_parameter: bool) {
    for index in 0..kc_vm_read(6, reads, 0) {
        argument := kc_vm_item(6, reads, index)
        if write != 0 && kc_slices_apart(call, write, argument) {
            continue
        }
        if mapped_parameter && kc_slice_range(argument) != 0 {
            found, apart := false, true
            callee := kc_tc_expr(call, 7)
            for parameter in 0..kc_tc_proc(callee, 6) {
                if parameter >= kc_tc_expr(call, 37) {
                    break
                }
                value := kc_tc_item(1, call, parameter)
                if kc_tc_parameter(callee, parameter, 1) != 1 || value == 0 {
                    continue
                }
                origin := vc_place(value)
                if origin == 0 || !borrow_paths_overlap(mutation_path, origin) {
                    continue
                }
                found = true
                if !kc_slices_apart(call, value, argument) {
                    apart = false
                }
            }
            if found && apart {
                continue
            }
        }
        type_id := kc_tc_expr(argument, 2)
        tag := tc_call_kind(call)
        if argument == 0 || (!kc_shares_memory(type_id) && !tc_procedure_call(tag)) {
            continue
        }
        if !tc_place(argument) && tc_auto_copy(type_id) && !kc_contains_view(type_id) {
            continue
        }
        origin := vc_origin(argument)
        for path_index in 0..kc_vc_read(2, origin, 0) {
            source := kc_vc_item(2, origin, path_index)
            if !borrow_paths_overlap(mutation_path, source) {
                continue
            }
            if tc_auto_copy(type_id) && !kc_contains_view(type_id) {
                kc_snapshot_argument(argument)
                break
            }
            if type_id == builtins.arena_id {
                tc_error(argument, (kc_english() ? "{name}: arena {vm_path(source)} is passed for allocation and modified through {vm_path(mutation_path)} at the same time. Use one access path" : "{name}: арена {vm_path(source)} передана для выделения памяти и одновременно меняется через {vm_path(mutation_path)}; передайте один путь к ней"))
                return
            }
            if ast_address_of(argument) {
                tc_error(argument, (kc_english() ? "{name} modifies {vm_path(mutation_path)} through a global name while the same value is borrowed via &. Use one access path" : "{name} меняет {vm_path(mutation_path)} через глобальное имя, а это значение одновременно передано по &; используйте один путь доступа к значению"))
                return
            }
            tc_error(argument, (kc_english() ? "{name} modifies {vm_path(mutation_path)} while this argument borrows the same value via {vm_path(source)}. Pass a copy with .clone()" : "{name} меняет {vm_path(mutation_path)}, а этот аргумент смотрит на {vm_path(source)} — то же значение (его могут освободить, пока его читают); передайте копию: .clone()"))
            return
        }
    }
}

fun kc_check_call_exclusive(call: int, name: &string, mutations, reads: int) {
    for index in 0..kc_vm_read(6, mutations, 0) {
        argument := kc_vm_item(6, mutations, index)
        mutation_path := vc_place(argument)
        if mutation_path == 0 {
            continue
        }
        for other in 0..kc_vm_read(6, mutations, 0) {
            if other == index {
                continue
            }
            value := kc_vm_item(6, mutations, other)
            if kc_slices_apart(call, argument, value) {
                continue
            }
            source := vc_place(value)
            if source == 0 || !borrow_paths_overlap(mutation_path, source) {
                continue
            }
            if kc_slice_range(argument) != 0 && kc_slice_range(value) != 0 {
                a := tc_expr_kind(argument) == ExprKind.Unary ? kc_tc_expr(argument, 3) : argument
                b := tc_expr_kind(value) == ExprKind.Unary ? kc_tc_expr(value, 3) : value
                tc_error(call, (kc_english() ? "{name}: mutable slices {expression_source_text(a)} and {expression_source_text(b)} may overlap. Use disjoint bounds such as xs[0..2], xs[2..4] or a shared boundary xs[..i], xs[i..]" : "{name}: {expression_source_text(a)} и {expression_source_text(b)} могут задеть один элемент, а меняются обе; две части одного списка в одном вызове — только те, что не пересекаются: границы-числа (xs[0..2], xs[2..4]) или конец одной — начало другой (xs[..i], xs[i..])"))
                return
            }
            tc_error(call, (kc_english() ? "{name}: {vm_path(mutation_path)} and {vm_path(source)} both modify the same value. Pass it only once" : "{name}: {vm_path(mutation_path)} и {vm_path(source)} — одно и то же значение, а меняется оно через оба; передайте одно"))
            return
        }
        kc_check_call_read_path(call, name, mutation_path, reads, argument, false)
    }
}

fun kc_check_view_return(expression, destination, procedure: int) {
    if !kc_contains_view(destination) {
        return
    }
    origin := vc_origin(expression)
    if kc_vc_read(2, origin, 1) != 0 {
        tc_error(expression, (kc_english() ? "cannot return a borrow of a value released here. Return an owned string" : "возвращается вид на значение, которое освободится здесь; верните string (своя строка)"))
        return
    }
    for index in 0..kc_vc_read(2, origin, 0) {
        path := kc_vc_item(2, origin, index)
        root := kc_ep_read(0, path, 0)
        local := TcSymbolKind(kc_tc_symbol(root, 0)) == TcSymbolKind.Variable
        if !local && kc_tc_symbol(root, 4) == 0 {
            continue
        }
        reason := local ? (kc_english() ? "a local variable" : "её локальную переменную") : (kc_english() ? "a parameter passed by value" : "параметр, который она забрала (own)")
        name := tc_text(6, procedure)
        if tc_kind(destination) == TcTypeKind.Struct {
            tc_error(expression, (kc_english() ? "{name} would return {tc_name(destination)} borrowing {vm_path(path)} ({reason}), which is released on return. Have the caller pass the string as a parameter" : "{name} вернула бы {tc_name(destination)}, который смотрит в {vm_path(path)} — {reason}, она освободится при выходе; пусть строку даёт тот, кто зовёт (параметр)"))
        } else {
            tc_error(expression, (kc_english() ? "{name} would return a string borrowing {vm_path(path)} ({reason}), which is released on return. Return an owned string" : "{name} вернула бы string, который смотрит на {vm_path(path)} — {reason}, она освободится при выходе; верните string"))
        }
        return
    }
}

