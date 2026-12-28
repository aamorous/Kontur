fun kc_slice_range(expression: int) -> int {
    current := expression
    if current != 0 && ast_address_of(current) {
        current = kc_tc_expr(current, 3)
    }
    if current == 0 || tc_expr_kind(current) != ExprKind.Index {
        return 0
    }
    range := kc_tc_expr(current, 4)
    return range != 0 && tc_expr_kind(range) == ExprKind.Range ? range : 0
}

fun kc_same_bound(first, second: int) -> bool {
    if a := ce_integer(first) {
        if b := ce_integer(second) {
            return a == b
        }
    }
    symbol := kc_tc_expr(first, 8)
    return first != 0 && second != 0 && tc_expr_kind(first) == ExprKind.Ident && tc_expr_kind(second) == ExprKind.Ident && symbol != 0 && symbol == kc_tc_expr(second, 8) && tc_text(1, first).len == 0 && tc_text(1, second).len == 0
}

fun kc_slice_bounds_stable(call, first, second: int) -> bool {
    from, last := -1, -1
    for index in 0..kc_tc_expr(call, 12) {
        argument := kc_tc_item(0, call, index)
        if ast_address_of(argument) {
            argument = kc_tc_expr(argument, 3)
        }
        if argument == first || argument == second {
            if from < 0 {
                from = index
            } else {
                last = index
            }
        }
    }
    if from < 0 || last < 0 {
        return false
    }
    for index in from + 1..last + 1 {
        if kc_expression_has_effect(kc_tc_item(0, call, index)) {
            return false
        }
    }
    return true
}

fun kc_slices_apart(call, first, second: int) -> bool {
    first_range, second_range := kc_slice_range(first), kc_slice_range(second)
    if first_range == 0 || second_range == 0 {
        return false
    }
    a := tc_expr_kind(first) == ExprKind.Unary ? kc_tc_expr(first, 3) : first
    b := tc_expr_kind(second) == ExprKind.Unary ? kc_tc_expr(second, 3) : second
    left, right := kc_tc_expr(a, 3), kc_tc_expr(b, 3)
    for tc_expr_kind(left) == ExprKind.Field && tc_expr_kind(right) == ExprKind.Field && kc_tc_expr(left, 26) == kc_tc_expr(right, 26) && tc_text(0, left) == tc_text(0, right) {
        left, right = kc_tc_expr(left, 3), kc_tc_expr(right, 3)
    }
    symbol := kc_tc_expr(left, 8)
    if tc_expr_kind(left) != ExprKind.Ident || tc_expr_kind(right) != ExprKind.Ident || symbol == 0 || symbol != kc_tc_expr(right, 8) {
        return false
    }
    for direction in 0..2 {
        low, high := direction != 0 ? second_range : first_range, direction != 0 ? first_range : second_range
        end, start := kc_tc_expr(low, 4), kc_tc_expr(high, 3)
        if end == 0 || start == 0 {
            continue
        }
        inclusive := kc_tc_expr(low, 40) != 0
        numeric := false
        if x := ce_integer(end) {
            if y := ce_integer(start) {
                numeric = true
                if x >= 0 && y >= 0 && (inclusive ? x < y : x <= y) {
                    return true
                }
            }
        }
        if !numeric && !inclusive && kc_same_bound(end, start) && kc_slice_bounds_stable(call, a, b) {
            return true
        }
    }
    return false
}

