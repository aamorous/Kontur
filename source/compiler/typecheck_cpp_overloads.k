fun tc_cpp_conversion_rank(argument, target: int) -> int {
    source := kc_tc_expr(argument, 2)
    if source == 0 || target == 0 {
        return -1
    }
    if tc_integer(source) {
        literal := argument
        negative := false
        if tc_expr_kind(literal) == ExprKind.Unary && LexKind(kc_tc_expr(literal, 1)) == LexKind.Minus {
            negative = true
            literal = kc_tc_expr(literal, 3)
        }
        if tc_expr_kind(literal) == ExprKind.Integer {
            value := kc_tc_expr(literal, 17) as u64
            if value <= (negative ? u64(2147483648) : u64(2147483647)) {
                source = builtins.i32_id
            }
        }
    }
    if source == target {
        return 0
    }
    if tc_integer(source) && tc_integer(target) {
        if kc_tc_type(source, 14) < 32 && kc_tc_type(target, 14) == 32 && kc_tc_type(target, 7) != 0 {
            return 1
        }
        return 2
    }
    if source == builtins.f32_id && target == builtins.f64_id {
        return 1
    }
    if tc_numeric(source) && tc_numeric(target) {
        return 2
    }
    if target == builtins.cstr_id && (tc_string(source) || (tc_kind(source) == TcTypeKind.Pointer && kc_tc_type(source, 1) == builtins.u8_id)) {
        return 1
    }
    if tc_kind(source) == TcTypeKind.Pointer && tc_kind(target) == TcTypeKind.Pointer && (kc_tc_type(source, 1) == kc_tc_type(target, 1) || kc_tc_type(target, 1) == builtins.void_id) {
        return 1
    }
    return -1
}

struct TcCppChoice {
    procedure: int
    ranks: list[int]
}

fun kc_typecheck_cpp_overload(expression, symbol: int) -> int {
    choices: list[TcCppChoice]
    count := kc_tc_expr(expression, 12)
    for index in 0..count {
        _ = kc_typecheck_expr(kc_tc_item(0, expression, index), 0)
    }
    for candidate in 0..kc_tc_symbol(symbol, 7) {
        procedure := kc_tc_item(2, symbol, candidate)
        if kc_tc_proc(procedure, 6) != count {
            continue
        }
        ranks, used: list[int]
        valid := true
        for argument in 0..count {
            index := argument
            name := tc_text(18, expression, argument)
            if name.len != 0 {
                index = -1
                for parameter in 0..kc_tc_proc(procedure, 6) {
                    if tr_text(kc_call_proc(procedure, 2, parameter)) == name {
                        index = parameter
                    }
                }
            }
            rank := index >= 0 ? tc_cpp_conversion_rank(kc_tc_item(0, expression, argument), kc_tc_parameter(procedure, index, 0)) : -1
            for previous in &used {
                if previous == index {
                    rank = -1
                }
            }
            if rank < 0 {
                valid = false
                break
            }
            used.push(index)
            ranks.push(rank)
        }
        if valid {
            choices.push(TcCppChoice{procedure: procedure, ranks: ranks.take()})
        }
    }
    selected := 0
    survivors := 0
    for index in 0..choices.len {
        dominated := false
        for other in 0..choices.len {
            if dominated {
                break
            }
            if other == index {
                continue
            }
            better := false
            no_worse := true
            for argument in 0..count {
                better = better || choices[other].ranks[argument] < choices[index].ranks[argument]
                no_worse = no_worse && choices[other].ranks[argument] <= choices[index].ranks[argument]
            }
            dominated = better && no_worse
        }
        if !dominated {
            selected = choices[index].procedure
            survivors += 1
        }
    }
    if survivors != 1 {
        if survivors != 0 {
            tc_error(expression, (kc_english() ? "C++: ambiguous overload for {tc_text(4, symbol)}. Specify the argument types" : "C++: неоднозначная перегрузка {tc_text(4, symbol)}; укажите типы аргументов явно"))
        } else {
            tc_error(expression, (kc_english() ? "C++: no matching overload of {tc_text(4, symbol)} for these arguments" : "C++: нет подходящей перегрузки {tc_text(4, symbol)} для этих аргументов"))
        }
        return builtins.int_id
    }
    return kc_typecheck_arguments(expression, selected, 0, false, true)
}
