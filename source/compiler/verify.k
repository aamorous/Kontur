// Translation validation for a single, total, side-effect-free function.
// All three interpretations share input variables and the bit-vector
// primitives only. The source visitor does not use the optimizer or HIR ops.
@safe extern fun kc_prove_fail(message: int)

proof_smt: string
proof_next: int
proof_zero: int
proof_one: int
proof_args: list[int]
proof_bools: list[bool]
proof_result_bool: bool
proof_src: int
proof_mir: int
proof_steps: int
proof_subject: string

when build.os != "web" {
    // A release build can discard the whole syntax arena before invoking Clang.
    // Save owned symbolic expressions and diagnostic text, never syntax handles.
    struct ProofJob {
        text: string
        args: list[int]
        bools: list[bool]
        returns_bool: bool
        next, zero, one, source, optimized: int
        name, symbol, location, precondition: string
        inputs: int
        parameters, outputs: list[string]
    }

    proof_jobs: list[ProofJob]

    @safe extern fun kc_proof_location(procedure, clause: int) -> ptr[u8]

    fun proof_location(procedure, clause: int) -> string = copy_native_text(kc_proof_location(procedure, clause))

    fun val_save(procedure: int) -> int {
        proof_terms(procedure)
        job := ProofJob{
            text: proof_smt.take(), args: proof_args.take(), bools: proof_bools.take(),
            returns_bool: proof_result_bool, next: proof_next, zero: proof_zero, one: proof_one,
            source: proof_src, optimized: proof_mir, name: tc_text(6, procedure),
            symbol: cp_name(CpName.Procedure, procedure), location: proof_location(procedure, -1),
            inputs: kc_contract_get(procedure, true, -1)
        }
        for i in 0..job.args.len {
            job.parameters.push(tr_text(kc_call_proc(procedure, 2, i)))
        }
        if job.inputs > 0 {
            job.precondition = proof_location(procedure, -2)
        }
        for i in 0..kc_contract_get(procedure, false, -1) {
            job.outputs.push(proof_location(procedure, i))
        }
        proof_jobs.push(job)
        proof_subject = ""
        return proof_jobs.len
    }

    export fun kc_proof_count() -> int = proof_jobs.len

    fun proof_details(index: int) -> string {
        job := &proof_jobs[index]
        detail: string
        if job.outputs.len > 0 {
            detail = ", #verify: {job.inputs} in, {job.outputs.len} out"
        }
        return "({job.parameters.len} parameters, release){detail}"
    }

    fun val_resume(index: int) {
        if index < 1 || index > proof_jobs.len {
            _ = val_reject("missing proof job")
            return
        }
        job := &proof_jobs[index - 1]
        proof_subject = "{job.location}: {job.name}: "
        proof_smt = job.text.clone()
        proof_args = job.args.clone()
        proof_bools = job.bools.clone()
        proof_result_bool = job.returns_bool
        proof_next, proof_zero, proof_one = job.next, job.zero, job.one
        proof_src, proof_mir = job.source, job.optimized
    }
}

fun val_reject(message: &string) -> int {
    kc_prove_fail(tc_native_text("{proof_subject}{message}"))
    return 0
}

fun val_def(expression: &string) -> int {
    proof_next += 1
    if proof_next > 32000 {
        return val_reject("symbolic expression budget exceeded")
    }
    proof_smt.push("(define-fun v{proof_next} () (_ BitVec 64) {expression})\n")
    return proof_next
}

fun val_lit(value: int) -> int {
    if value == 0 && proof_zero != 0 {
        return proof_zero
    }
    if value == 1 && proof_one != 0 {
        return proof_one
    }
    bits := value as u64
    return val_def("(_ bv{bits} 64)")
}

fun val_binary(op: &string, a, b: int) -> int {
    if a == 0 || b == 0 {
        return val_reject("missing symbolic operand")
    }
    return val_def("({op} v{a} v{b})")
}

fun val_test(op: &string, a, b: int) -> int {
    if a == 0 || b == 0 {
        return val_reject("missing comparison operand")
    }
    return val_def("(ite ({op} v{a} v{b}) v{proof_one} v{proof_zero})")
}

fun val_not(flag: int) -> int = val_test("=", flag, proof_zero)

fun val_select(flag, yes, no: int) -> int {
    if flag == 0 || yes == 0 || no == 0 {
        return val_reject("incomplete symbolic branch")
    }
    if flag == proof_one || yes == no {
        return yes
    }
    if flag == proof_zero {
        return no
    }
    return val_def("(ite (= v{flag} v{proof_one}) v{yes} v{no})")
}

fun val_shift(op: &string, value, count: int) -> int {
    return val_binary(op, value, val_binary("bvand", count, val_lit(63)))
}

struct ValBinding {
    symbol, value: int
}

struct ValFlow {
    locals: list[ValBinding]
    returned, result: int
}

fun val_slot(f: &ValFlow, symbol: int) -> int {
    for i, binding in &f.locals {
        if binding.symbol == symbol {
            return i
        }
    }
    return val_reject("only parameters and local variables are supported")
}

fun val_source_op(token: LexKind, left, right: int) -> int {
    part switch token {
    case LexKind.Plus, LexKind.PlusWrap, LexKind.PlusAssign, LexKind.PlusWrapAssign:
        return val_binary("bvadd", left, right)
    case LexKind.Minus, LexKind.MinusWrap, LexKind.MinusAssign, LexKind.MinusWrapAssign:
        return val_binary("bvsub", left, right)
    case LexKind.Star, LexKind.StarWrap, LexKind.StarAssign, LexKind.StarWrapAssign:
        return val_binary("bvmul", left, right)
    case LexKind.Amp, LexKind.AndAnd, LexKind.AmpAssign:
        return val_binary("bvand", left, right)
    case LexKind.Pipe, LexKind.OrOr, LexKind.PipeAssign:
        return val_binary("bvor", left, right)
    case LexKind.Caret, LexKind.CaretAssign:
        return val_binary("bvxor", left, right)
    case LexKind.Shl, LexKind.ShlAssign:
        return val_shift("bvshl", left, right)
    case LexKind.Shr, LexKind.ShrAssign:
        return val_shift("bvashr", left, right)
    case LexKind.Eq:
        return val_test("=", left, right)
    case LexKind.Ne:
        return val_test("distinct", left, right)
    case LexKind.Lt:
        return val_test("bvslt", left, right)
    case LexKind.Le:
        return val_test("bvsle", left, right)
    case LexKind.Gt:
        return val_test("bvsgt", left, right)
    case LexKind.Ge:
        return val_test("bvsge", left, right)
    }
    return val_reject("unsupported or possibly trapping source operation")
}

when build.os != "web" {
    fun val_source_expr(f: &ValFlow, id: int, depth: int = 0) -> int {
        if id == 0 || depth > 128 {
            return val_reject("missing or deeply nested expression")
        }
        e := typed_hir_expression(id)
        if !mir_plain(e.type) {
            return val_reject("only int and bool expressions are supported")
        }
        part switch e.kind {
        case ExprKind.Integer, ExprKind.Boolean:
            return val_lit(e.literal)
        case ExprKind.Ident:
            return f.locals[val_slot(f, e.symbol)].value
        case ExprKind.Unary:
            value := val_source_expr(f, e.left, depth + 1)
            part switch LexKind(e.token) {
            case LexKind.Bang:
                return val_not(value)
            case LexKind.Tilde:
                return val_def("(bvnot v{value})")
            case LexKind.Minus:
                return val_def("(bvneg v{value})")
            case LexKind.Plus:
                return value
            }
        case ExprKind.Binary:
            a := val_source_expr(f, e.left, depth + 1)
            b := val_source_expr(f, e.right, depth + 1)
            token := LexKind(e.token)
            if token == LexKind.Percent || token == LexKind.Slash {
                divisor := typed_hir_expression(e.right)
                if divisor.kind != ExprKind.Integer || divisor.literal == 0 {
                    return val_reject("division requires a nonzero literal denominator")
                }
                return val_binary(token == LexKind.Percent ? "bvsrem" : "bvsdiv", a, b)
            }
            return val_source_op(token, a, b)
        case ExprKind.Conditional:
            condition := val_source_expr(f, e.condition, depth + 1)
            yes := val_source_expr(f, e.left, depth + 1)
            no := val_source_expr(f, e.right, depth + 1)
            return val_select(condition, yes, no)
        }
        return val_reject("unsupported source expression, calls and memory are excluded")
    }

    fun val_source_block(f: *ValFlow, id: int, depth: int) {
        if id == 0 || f.returned == proof_one {
            return
        }
        if depth > 128 {
            _ = val_reject("source nesting limit exceeded")
        }
        s := typed_hir_statement(id)
        if s.restricted || s.bound || s.borrowed || s.reference || s.arena {
            _ = val_reject("unsupported source statement")
        }
        switch s.kind {
        case StmtKind.Block:
            for index in 0..cg_count(hir_s(id)) {
                val_source_block(*f, hir_at_stmt(cg_child(hir_s(id), index)), depth + 1)
            }
        case StmtKind.Variable:
            count := kb_s(hir_s(id), 2)
            if kb_s(hir_s(id), 3) != 1 || count > 1 {
                _ = val_reject("expected a single local")
            }
            symbol := cg_declaration(hir_s(id), 0)
            if symbol == 0 || !mir_plain(hir_value(cg_symbol_type(symbol))) {
                _ = val_reject("expected a local int or bool")
            }
            value := count == 1 ? val_source_expr(f, hir_at_expr(kc_bnd_item(3, hir_s(id), 0))) : proof_zero
            f.locals.push(ValBinding{symbol: symbol, value: value})
        case StmtKind.Assign:
            if kb_s(hir_s(id), 4) != 1 || kb_s(hir_s(id), 2) != 1 {
                _ = val_reject("expected a single assignment")
            }
            lhs := typed_hir_expression(hir_at_expr(kc_bnd_item(4, hir_s(id), 0)))
            if lhs.kind != ExprKind.Ident {
                _ = val_reject("only local assignments are supported")
            }
            slot := val_slot(f, lhs.symbol)
            value := val_source_expr(f, hir_at_expr(kc_bnd_item(3, hir_s(id), 0)))
            token := LexKind(s.token)
            f.locals[slot].value = token == LexKind.Assign ? value : val_source_op(token, f.locals[slot].value, value)
        case StmtKind.If:
            flag := val_source_expr(f, s.expression)
            yes := ValFlow{locals: f.locals.clone(), returned: f.returned, result: f.result}
            no := ValFlow{locals: f.locals.clone(), returned: f.returned, result: f.result}
            val_source_block(*yes, s.yes, depth + 1)
            val_source_block(*no, s.no, depth + 1)
            for index in 0..f.locals.len {
                f.locals[index].value = val_select(flag, yes.locals[index].value, no.locals[index].value)
            }
            f.returned = val_select(flag, yes.returned, no.returned)
            f.result = val_select(flag, yes.result, no.result)
        case StmtKind.Return:
            if kb_s(hir_s(id), 10) != 1 {
                _ = val_reject("expected one return value")
            }
            result := val_source_expr(f, hir_at_expr(kc_bnd_item(5, hir_s(id), 0)))
            f.result = val_select(f.returned, f.result, result)
            f.returned = proof_one
        default:
            _ = val_reject("unsupported control flow, validation expects an acyclic scalar function")
        }
    }

    fun prove_source(procedure: int) {
        proof_subject = "{proof_location(procedure, -1)}: {tc_text(6, procedure)}: "
        proof_next, proof_zero, proof_one = 0, 0, 0
        proof_src, proof_mir = 0, 0
        proof_args.clear()
        proof_bools.clear()
        result := hir_return(kc_tc_proc(procedure, 1))
        count := kc_tc_proc(procedure, 6)
        if !mir_plain(result) || count > 6 {
            _ = val_reject("expected a scalar return and at most six int or bool parameters")
        }
        proof_result_bool = result == Ssa_Bool
        proof_smt = "(set-option :timeout 15000)\n(set-logic QF_BV)\n"
        proof_zero = val_lit(0)
        proof_one = val_lit(1)
        f := ValFlow{returned: proof_zero, result: proof_zero}
        for i in 0..count {
            parameter := hir_formal(procedure, i)
            kind := parameter.type_id
            if !mir_plain(kind) {
                _ = val_reject("expected int or bool by value")
            }
            proof_smt.push("(declare-fun arg{i} () (_ BitVec 64))\n")
            if kind == Ssa_Bool {
                proof_smt.push("(assert (bvule arg{i} v{proof_one}))\n")
            }
            value := val_def("arg{i}")
            proof_args.push(value)
            proof_bools.push(kind == Ssa_Bool)
            f.locals.push(ValBinding{symbol: parameter.symbol, value: value})
        }
        val_source_block(*f, hir_at_stmt(kc_tc_proc(procedure, 17)), 0)
        if f.returned != proof_one {
            _ = val_reject("not all source paths return a value")
        }
        proof_src = f.result
    }

    fun val_mir_op(v: MirValue, a, b: int, g: &MirGraph) -> int {
        part switch v.op {
        case SsaOp.Param:
            return proof_args[v.literal]
        case SsaOp.Integer, SsaOp.Boolean:
            return val_lit(v.literal)
        case SsaOp.Copy:
            return a
        case SsaOp.Neg:
            return val_binary("bvsub", proof_zero, a)
        case SsaOp.Bit_Not:
            return val_binary("bvxor", a, val_lit(-1))
        case SsaOp.Not:
            return val_test("=", a, proof_zero)
        case SsaOp.Add:
            return val_binary("bvadd", a, b)
        case SsaOp.Sub:
            return val_binary("bvsub", a, b)
        case SsaOp.Mul:
            return val_binary("bvmul", a, b)
        case SsaOp.Bit_And:
            return val_binary("bvand", a, b)
        case SsaOp.Bit_Or:
            return val_binary("bvor", a, b)
        case SsaOp.Bit_Xor:
            return val_binary("bvxor", a, b)
        case SsaOp.Shl:
            return val_shift("bvshl", a, b)
        case SsaOp.Shr:
            return val_shift("bvashr", a, b)
        case SsaOp.Eq:
            return val_test("=", a, b)
        case SsaOp.Ne:
            return val_not(val_test("=", a, b))
        case SsaOp.Lt:
            return val_test("bvslt", a, b)
        case SsaOp.Le:
            return val_not(val_test("bvslt", b, a))
        case SsaOp.Gt:
            return val_test("bvslt", b, a)
        case SsaOp.Ge:
            return val_not(val_test("bvslt", a, b))
        case SsaOp.Div, SsaOp.Rem:
            if g.values[v.b].op == SsaOp.Integer && g.values[v.b].literal != 0 {
                return val_binary(v.op == SsaOp.Rem ? "bvsrem" : "bvsdiv", a, b)
            }
        }
        return val_reject("unsupported or possibly trapping optimized MIR operation")
    }

    // Process the reachable DAG in predecessor order. A value is shared by all
    // paths reaching its definition. Keep the predicates on *edges* so a phi
    // selects the right arm even if its predecessor has another successor.
    struct ProofEdges {
        yes, no: int
    }

    fun val_union(a, b: int) -> int {
        if a == 0 || a == proof_zero || a == b {
            return b
        }
        if b == proof_zero {
            return a
        }
        return val_binary("bvor", a, b)
    }

    fun val_edge(g: &MirGraph, edges: &list[ProofEdges], from, to: int) -> int {
        b := &g.blocks[from]
        if !b.reachable {
            return 0
        }
        if b.yes == to {
            return edges[from].yes
        }
        if b.no == to {
            return edges[from].no
        }
        return 0
    }

    fun val_mir_graph(g: &MirGraph) -> int {
        incoming := mir_incoming(g)
        pending, ready, values: list[int]
        edges: list[ProofEdges]
        total := 0
        for id, b in &g.blocks {
            edges.push({})
            pending.push(incoming[id].len)
            if id != 0 && b.reachable {
                total += 1
                if incoming[id].len == 0 {
                    ready.push(id)
                }
            }
        }
        if ready.len != 1 || ready[0] != 1 {
            return val_reject("expected an acyclic MIR with a single entry")
        }
        values.reserve(g.values.len)
        for _ in &g.values {
            values.push(0)
        }
        result := 0
        cursor := 0
        for cursor < ready.len {
            id := ready[cursor]
            cursor += 1
            b := &g.blocks[id]
            active := id == 1 ? proof_one : 0
            for pred in &incoming[id] {
                edge := val_edge(g, &edges, pred, id)
                if edge == 0 {
                    return val_reject("missing incoming MIR edge")
                }
                active = val_union(active, edge)
            }
            for index in &b.code {
                v := g.values[index]
                if !v.live {
                    continue
                }
                if !mir_plain(v.type) {
                    return val_reject("unsupported MIR type")
                }
                if v.op == SsaOp.Phi {
                    selected := 0
                    for input in &g.phis[v.inputs] {
                        edge := val_edge(g, &edges, input.predecessor, id)
                        if edge == 0 {
                            // Dead inputs may remain after a branch is folded.
                            continue
                        }
                        item := values[input.value]
                        if item == 0 {
                            return val_reject("missing phi operand")
                        }
                        selected = selected == 0 ? item : val_select(edge, item, selected)
                    }
                    if selected == 0 {
                        return val_reject("missing phi edge")
                    }
                    values[index] = selected
                } else {
                    values[index] = val_mir_op(v, values[v.a], values[v.b], g)
                }
            }
            switch b.term {
            case SsaOp.Return:
                item := values[b.value]
                if item == 0 {
                    return val_reject("missing return operand")
                }
                result = result == 0 ? item : val_select(active, item, result)
            case SsaOp.Jump:
                edges[id].yes = active
            case SsaOp.Branch:
                flag := values[b.value]
                if flag == 0 {
                    return val_reject("missing branch operand")
                }
                if b.yes == b.no {
                    edges[id].yes = active
                } else {
                    edges[id].yes = val_binary("bvand", active, flag)
                    edges[id].no = val_binary("bvand", active, val_not(flag))
                }
            default:
                return val_reject("unsupported MIR terminator")
            }
            for next in & {b.yes, b.no} {
                if next != 0 {
                    pending[next] -= 1
                    if pending[next] == 0 {
                        ready.push(next)
                    }
                }
            }
        }
        if cursor != total {
            return val_reject("cyclic MIR")
        }
        return result
    }

    fun kc_prove_mir(procedure: int) -> int {
        if proof_src == 0 || !mir_ready(procedure) {
            _ = val_reject("missing source or verified SSA")
        }
        proof_mir = val_mir_graph(&mir_verified)
        if proof_mir == 0 {
            _ = val_reject("no scalar MIR return")
        }
        return val_save(procedure)
    }

    // Only compiler-defined names enter SMT. User names are added to the
    // counterexample after the model has been evaluated.
    @safe extern fun kc_proof_eval(query: int) -> ptr[u8]

    @safe extern fun kc_proof_report(message: int)

    fun proof_eval(query: &string) -> string {
        return sh_trim(copy_native_text(kc_proof_eval(tc_native_text(query))))
    }

    fun proof_message(index, clause: int, message: &string) {
        job := &proof_jobs[index - 1]
        location := clause >= 0 ? job.outputs[clause].clone() : clause == -2 ? job.precondition.clone() : job.location.clone()
        kc_proof_report(tc_native_text("{location}: kontur verify: {job.name}: {message}"))
    }

    fun proof_check_sat(assertion: &string) -> string {
        return proof_eval("(push 1)\n(assert {assertion})\n(check-sat-using (then (using-params simplify :push_ite_bv true) solve-eqs simplify qfbv))\n")
    }

    fun proof_model_item(name: &string, boolean: bool) -> string {
        raw := proof_eval("(get-value ({name}))\n")
        for i in 0..raw.len {
            if raw[i] != '#' || i + 18 > raw.len || raw[i + 1] != 'x' {
                continue
            }
            bits: u64
            for j in i + 2..i + 18 {
                value := hex_digit(raw[j])
                if value < 0 {
                    return raw
                }
                bits = (bits << 4) | u64(value)
            }
            if boolean {
                return bits == 0 ? "false" : "true"
            }
            return "{bits as int}"
        }
        return raw
    }

    fun proof_model(index: int, mismatch: bool) -> string {
        model: string
        for i in 0..proof_args.len {
            if i != 0 {
                model.push(", ")
            }
            name := &proof_jobs[index - 1].parameters[i]
            arg := "arg{i}"
            model.push("{name} = {proof_model_item(&arg, proof_bools[i])}")
        }
        if proof_args.len > 0 {
            model.push(" -> ")
        }
        result := proof_model_item("source", proof_result_bool)
        model.push("result = {result}")
        if mismatch {
            opt := proof_model_item("optimized", proof_result_bool)
            native := proof_model_item("machine", proof_result_bool)
            model.push(", MIR = {opt}, ELF = {native}")
        }
        return model
    }

    fun proof_rollback() {
        if proof_eval("(pop 1)\n").len != 0 {
            _ = val_reject("solver scope error")
        }
    }

    // A second, bounded query affects presentation only. Preserve the original
    // model on UNSAT or timeout and always pop back to the real failing claim.
    fun proof_example(index: int, mismatch: bool) -> string {
        original := proof_model(index, mismatch)
        if proof_args.len == 0 {
            return original
        }
        for radius in & {1, 8} {
            limits: string = "(and"
            for i in 0..proof_args.len {
                limits.push(" (bvsge arg{i} (bvneg (_ bv{radius} 64))) (bvsle arg{i} (_ bv{radius} 64))")
            }
            limits.push(")")
            _ = proof_eval("(set-option :timeout 150)\n")
            answer := proof_check_sat(&limits)
            if answer == "sat" {
                original = proof_model(index, mismatch)
            }
            proof_rollback()
            _ = proof_eval("(set-option :timeout 15000)\n")
            if answer != "unsat" {
                break
            }
        }
        return original
    }

    // First check translation on the entire domain. Preconditions belong only
    // to the specification. They must be satisfiable before checking any result.
    fun proof_check_claims(index: int) -> int {
        answer := proof_check_sat("(or (distinct source optimized) (distinct optimized machine))")
        if answer == "sat" {
            proof_message(index, -1, "mismatch: {proof_example(index, true)}")
            return 1
        }
        if answer != "unsat" {
            return val_reject("translation: {answer}")
        }
        proof_rollback()
        if proof_jobs[index - 1].inputs > 0 {
            answer = proof_check_sat("admitted")
            if answer == "unsat" {
                proof_message(index, -2, "not proven: contradictory in: clauses, no admissible inputs")
                return 2
            }
            if answer != "sat" {
                return val_reject("input domain: {answer}")
            }
            proof_rollback()
        }
        status := 0
        for i in 0..proof_jobs[index - 1].outputs.len {
            answer = proof_check_sat("(and admitted (not post{i}))")
            if answer == "sat" {
                proof_message(index, i, "out: condition {i + 1} is false: {proof_example(index, false)}")
                status = 1
            } else if answer != "unsat" {
                return val_reject("out: condition {i + 1}: {answer}")
            }
            proof_rollback()
        }
        return status
    }

    fun proof_terms(procedure: int) {
        guard := proof_one
        for i in 0..kc_contract_get(procedure, true, -1) {
            term := contract_term(procedure, kc_contract_get(procedure, true, i), true, true)
            guard = val_binary("bvand", guard, term.value)
        }
        proof_smt.push("(define-fun admitted () Bool (= v{guard} v{proof_one}))\n")
        for i in 0..kc_contract_get(procedure, false, -1) {
            term := contract_term(procedure, kc_contract_get(procedure, false, i), false, true)
            if term.type != builtins.bool_id || term.value == 0 {
                _ = val_reject("invalid condition")
            }
            proof_smt.push("(define-fun post{i} () Bool (= v{term.value} v{proof_one}))\n")
        }
    }

    fun val_finish(native: int) -> int {
        if proof_src == 0 || proof_mir == 0 || native == 0 {
            return val_reject("incomplete proof")
        }
        proof_smt.push("(define-fun source () (_ BitVec 64) v{proof_src})\n")
        proof_smt.push("(define-fun optimized () (_ BitVec 64) v{proof_mir})\n")
        proof_smt.push("(define-fun machine () (_ BitVec 64) v{native})\n")
        return tc_native_text(proof_smt)
    }
