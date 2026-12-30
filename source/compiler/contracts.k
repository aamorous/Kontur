// The contract language has no storage, effects or local scopes. Resolve a
// parameter against its entry value, even after an assignment in the body.
// Type checking is shared with the proof visitor but never invokes a solver.
struct ContractTerm {
    type, value: int
}

fun contract_error(expr: int, message: &string) -> ContractTerm {
    tc_error(expr, "#verify: {message}")
    return ContractTerm{}
}

fun contract_term(procedure, expr: int, input, emit: bool, depth: int = 0) -> ContractTerm {
    if depth > 128 {
        return contract_error(expr, (kc_english() ? "condition nested too deeply" : "слишком глубокое условие"))
    }
    kind := tc_expr_kind(expr)
    number, flag := builtins.int_id, builtins.bool_id
    if kind == ExprKind.Integer || kind == ExprKind.Boolean {
        value := kc_tc_expr(expr, kind == ExprKind.Boolean ? 31 : 17)
        return ContractTerm{type: kind == ExprKind.Boolean ? flag : number, value: emit ? val_lit(value) : 0}
    }
    if kind == ExprKind.Ident && kc_tc_expr(expr, 6) == 0 {
        name := tc_text(0, expr)
        if name == "result" {
            if input {
                return contract_error(expr, (kc_english() ? "result is only available in out:" : "result доступен только в out:"))
            }
            return ContractTerm{type: kc_tc_proc(procedure, 1), value: emit ? proof_src : 0}
        }
        for i in 0..kc_tc_proc(procedure, 6) {
            if tr_text(kc_call_proc(procedure, 2, i)) == name {
                return ContractTerm{type: kc_tc_parameter(procedure, i, 0), value: emit ? proof_args[i] : 0}
            }
        }
        return contract_error(expr, (kc_english() ? "unknown name {name}. Only function parameters and result are available" : "неизвестное имя {name}, доступны параметры функции и result"))
    }
    if kind != ExprKind.Unary && kind != ExprKind.Binary && kind != ExprKind.Conditional {
        return contract_error(expr, (kc_english() ? "expected pure int or bool expressions without calls" : "допустимы чистые выражения int и bool без вызовов"))
    }
    op := LexKind(kc_tc_expr(expr, 1))
    left := contract_term(procedure, kc_tc_expr(expr, 3), input, emit, depth + 1)
    if left.type == 0 {
        return left
    }
    if kind == ExprKind.Unary {
        if op == LexKind.Bang && left.type == flag {
            return ContractTerm{type: flag, value: emit ? val_not(left.value) : 0}
        }
        if left.type == number {
            if op == LexKind.Plus {
                return left
            }
            if op == LexKind.Minus || op == LexKind.Tilde {
                unary := op == LexKind.Minus ? "bvneg" : "bvnot"
                return ContractTerm{type: number, value: emit ? val_def("({unary} v{left.value})") : 0}
            }
        }
        return contract_error(expr, (kc_english() ? "invalid unary operation" : "недопустимая унарная операция"))
    }
    rhs := kc_tc_expr(expr, 4)
    right := contract_term(procedure, rhs, input, emit, depth + 1)
    if right.type == 0 {
        return right
    }
    if left.type != right.type {
        return contract_error(expr, (kc_english() ? "operand types must match" : "типы операндов должны совпадать"))
    }
    if kind == ExprKind.Conditional {
        test := contract_term(procedure, kc_tc_expr(expr, 5), input, emit, depth + 1)
        if test.type != flag {
            return contract_error(expr, (kc_english() ? "the condition before ? must be bool" : "условие перед ? должно быть bool"))
        }
        return ContractTerm{type: left.type, value: emit ? val_select(test.value, left.value, right.value) : 0}
    }
    result_type := 0
    part switch op {
    case LexKind.Eq, LexKind.Ne:
        result_type = flag
    case LexKind.AndAnd, LexKind.OrOr:
        if left.type == flag {
            result_type = flag
        }
    case LexKind.Lt, LexKind.Gt, LexKind.Le, LexKind.Ge:
        if left.type == number {
            result_type = flag
        }
    case LexKind.Plus, LexKind.Minus, LexKind.Star, LexKind.PlusWrap, LexKind.MinusWrap,
        LexKind.StarWrap, LexKind.Amp, LexKind.Pipe, LexKind.Caret, LexKind.Shl, LexKind.Shr:
        if left.type == number {
            result_type = number
        }
    case LexKind.Slash, LexKind.Percent:
        if left.type != number || tc_expr_kind(rhs) != ExprKind.Integer || kc_tc_expr(rhs, 17) == 0 {
            return contract_error(expr, (kc_english() ? "the divisor must be a nonzero integer literal" : "делитель должен быть ненулевым целочисленным литералом"))
        }
        division := op == LexKind.Slash ? "bvsdiv" : "bvsrem"
        return ContractTerm{type: number, value: emit ? val_binary(division, left.value, right.value) : 0}
    }
    if result_type == 0 {
        return contract_error(expr, (kc_english() ? "unsupported operation for these types" : "операция не поддерживается для этих типов"))
    }
    return ContractTerm{type: result_type, value: emit ? val_source_op(op, left.value, right.value) : 0}
}

fun contract_check(procedure: int) {
    count, result := kc_tc_proc(procedure, 6), kc_tc_proc(procedure, 1)
    if count > 6 || (result != builtins.bool_id && result != builtins.int_id) {
        tc_error_at(2, procedure, (kc_english() ? "#verify: the function must return int or bool and take at most six parameters" : "#verify: функция должна возвращать int или bool и принимать не более шести параметров"))
        return
    }
    for i in 0..count {
        t := kc_tc_parameter(procedure, i, 0)
        if tr_text(kc_call_proc(procedure, 2, i)) == "result" {
            sp_error(ast_parameter_at(procedure, i), (kc_english() ? "#verify: result is reserved for the return value" : "#verify: имя result занято результатом функции"))
            return
        }
        if (t != builtins.bool_id && t != builtins.int_id) || kc_tc_parameter(procedure, i, 1) != int(ParameterMode.Own) {
            sp_error(ast_parameter_at(procedure, i), (kc_english() ? "#verify: parameters must be int or bool passed by value" : "#verify: параметры должны быть int или bool по значению"))
            return
        }
    }
    for pass in 0..2 {
        input := pass == 0
        for i in 0..kc_contract_get(procedure, input, -1) {
            expr := kc_contract_get(procedure, input, i)
            term := contract_term(procedure, expr, input, false)
            if term.type != 0 && term.type != builtins.bool_id {
                tc_error(expr, (kc_english() ? "#verify: condition must have type bool" : "#verify: условие должно иметь тип bool"))
            }
        }
    }
}
