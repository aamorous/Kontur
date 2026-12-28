// Closed legality proofs for loop invariants and independent element tiling.
// Handles are bounded native table indices. Identity is a data comparison;
// traversal, escape checks and allowed operations are all decided here.
enum ProofType {
    Void,
    Boolean,
    Integer,
    Float,
    StringView,
    StringOwner,
    Structure,
    Enumeration,
    List,
    Array,
    Tuple,
    Result,
    Error,
    Option,
    Pointer,
    View,
    Box,
    Procedure,
    Union,
    Thread,
    Channel,
    Map,
    Pool,
    Handle,
    Set,
    Mutex,
    Atomic,
    Shared,
    Future,
    Arena
}

enum ProofSymbol {
    Variable,
    Parameter,
    Global,
    Constant,
    Procedure,
    Type,
    Module,
    Package
}

@safe extern fun kc_proof_expr(node, field: int) -> int

@safe extern fun kc_proof_stmt(node, field: int) -> int

@safe extern fun kc_proof_symbol(node, field: int) -> int

@safe extern fun kc_proof_type(node, field: int) -> int

@safe extern fun kc_proof_proc(node, field: int) -> int

@safe extern fun kc_proof_case(node, field: int) -> int

@safe extern fun kc_proof_child(node, field, index: int) -> int

@safe extern fun kc_proof_equal(first, second: int) -> bool

@safe extern fun kc_proof_builtin(kind: int) -> int

@safe extern fun kc_proof_text_size(node, field: int) -> int

@safe extern fun kc_proof_text_byte(node, field, offset: int) -> u8

@safe extern fun kc_proof_definitions() -> int

@safe extern fun kc_proof_set_definitions(value: int)

fun proof_word(node, field: int, text: &string) -> bool {
    if kc_proof_text_size(node, field) != text.len {
        return false
    }
    for index in 0..text.len {
        if u8(kc_proof_text_byte(node, field, index)) != text[index] {
            return false
        }
    }
    return true
}

struct ProofExpr {
    kind: ExprKind
    type, left, right, condition, block, symbol, callee: int
    call: CallKind
    op: LexKind
    flags, field, args, full_args: int
}

fun proof_expr(node: int) -> ProofExpr {
    return ProofExpr{kind: ExprKind(kc_proof_expr(node, 0)), type: kc_proof_expr(node, 1),
        left: kc_proof_expr(node, 2), right: kc_proof_expr(node, 3), condition: kc_proof_expr(node, 4),
        block: kc_proof_expr(node, 5), symbol: kc_proof_expr(node, 6), call: CallKind(kc_proof_expr(node, 7)),
        op: LexKind(kc_proof_expr(node, 8)), flags: kc_proof_expr(node, 9), field: kc_proof_expr(node, 10),
        args: kc_proof_expr(node, 11), full_args: kc_proof_expr(node, 12), callee: kc_proof_expr(node, 13)}
}

struct ProofStmt {
    kind: StmtKind
    expr, iter, arena, then_, else_, body, binding, element, key, target: int
    op: LexKind
    flags, symbols, values, targets, results, children, cases: int
}

fun proof_stmt(node: int) -> ProofStmt {
    return ProofStmt{kind: StmtKind(kc_proof_stmt(node, 0)), expr: kc_proof_stmt(node, 1),
        iter: kc_proof_stmt(node, 2), arena: kc_proof_stmt(node, 3), then_: kc_proof_stmt(node, 4),
        else_: kc_proof_stmt(node, 5), body: kc_proof_stmt(node, 6), binding: kc_proof_stmt(node, 7),
        element: kc_proof_stmt(node, 8), key: kc_proof_stmt(node, 9), target: kc_proof_stmt(node, 10),
        op: LexKind(kc_proof_stmt(node, 11)), flags: kc_proof_stmt(node, 12), symbols: kc_proof_stmt(node, 13),
        values: kc_proof_stmt(node, 14), targets: kc_proof_stmt(node, 15), results: kc_proof_stmt(node, 16),
        children: kc_proof_stmt(node, 17), cases: kc_proof_stmt(node, 18)}
}

fun kc_proof_plain_scalar(kind: int, boolean: bool) -> bool {
    return ProofType(kind) == ProofType.Integer || ProofType(kind) == ProofType.Float || boolean
}

fun kc_proof_plain_local(kind, flags: int) -> bool {
    return ProofSymbol(kind) == ProofSymbol.Variable && flags & 255 == 0
}

fun proof_scalar(type: int) -> bool {
    return type != 0 && kc_proof_plain_scalar(kc_proof_type(type, 0), kc_proof_equal(type, kc_proof_builtin(0)))
}

fun proof_local(symbol: int) -> bool {
    return symbol != 0 && kc_proof_plain_local(kc_proof_symbol(symbol, 0), kc_proof_symbol(symbol, 2))
}

fun proof_literal(node, depth: int) -> bool {
    if node == 0 || depth > 16 {
        return false
    }
    e := proof_expr(node)
    if e.flags & 1 != 0 {
        return false
    }
    if e.kind == ExprKind.String {
        return true
    }
    return e.kind == ExprKind.Ident && e.symbol != 0 &&
    ProofSymbol(kc_proof_symbol(e.symbol, 0)) == ProofSymbol.Constant &&
    proof_literal(kc_proof_symbol(e.symbol, 3), depth + 1)
}

fun proof_parameter_comparison(node: int) -> bool {
    if node == 0 {
        return false
    }
    e := proof_expr(node)
    if e.kind != ExprKind.Binary || (e.op != LexKind.Eq && e.op != LexKind.Ne) ||
    !kc_proof_equal(e.type, kc_proof_builtin(0)) || e.flags & 7 != 0 {return false}
    a, b := e.left, e.right
    if proof_expr(a).kind == ExprKind.String {
        a, b = b, a
    }
    left, right := proof_expr(a), proof_expr(b)
    symbol := left.kind == ExprKind.Ident ? left.symbol : 0
    return symbol != 0 && ProofSymbol(kc_proof_symbol(symbol, 0)) == ProofSymbol.Parameter &&
    ParameterMode(kc_proof_symbol(symbol, 5)) == ParameterMode.Read &&
    kc_proof_equal(kc_proof_symbol(symbol, 1), kc_proof_builtin(1)) &&
    kc_proof_symbol(symbol, 2) & 385 == 0 && left.flags & 7 == 0 &&
    right.kind == ExprKind.String && right.flags & 7 == 0
}

fun proof_add_owner(owners: *list[int], symbol: int) {
    for item in &owners {
        if kc_proof_equal(item, symbol) {
            return
        }
    }
    owners.push(symbol)
}

fun proof_read(node: int, owners: *list[int]) -> bool {
    if node == 0 {
        return false
    }
    e := proof_expr(node)
    if e.type == 0 || e.flags & 14 != 0 {
        return false
    }
    if proof_parameter_comparison(node) {
        return true
    }
    if !proof_scalar(e.type) {
        return false
    }
    part switch e.kind {
    case ExprKind.Integer, ExprKind.Float, ExprKind.Boolean:
        return true
    case ExprKind.Ident:
        if e.symbol == 0 || kc_proof_symbol(e.symbol, 2) & 79 != 0 {
            return false
        }
        kind := ProofSymbol(kc_proof_symbol(e.symbol, 0))
        return kind == ProofSymbol.Constant || kind == ProofSymbol.Parameter || proof_local(e.symbol)
    case ExprKind.Field:
        if e.field != -1 || !proof_word(node, 0, "len") {
            return false
        }
        if proof_literal(e.left, 0) {
            return true
        }
        left := proof_expr(e.left)
        if left.kind != ExprKind.Ident || !kc_proof_equal(left.type, kc_proof_builtin(2)) ||
        !proof_local(left.symbol) || kc_proof_symbol(left.symbol, 2) & 512 == 0 {return false}
        proof_add_owner(*owners, left.symbol)
        return true
    case ExprKind.Unary:
        return (e.op == LexKind.Plus || e.op == LexKind.Minus || e.op == LexKind.Bang || e.op == LexKind.Tilde) && proof_read(e.left, *owners)
    case ExprKind.Binary:
        return proof_read(e.left, *owners) && proof_read(e.right, *owners)
    case ExprKind.Conditional:
        return proof_read(e.condition, *owners) && proof_read(e.left, *owners) && proof_read(e.right, *owners)
    case ExprKind.Call:
        return e.call == CallKind.Convert && e.args == 1 && proof_read(kc_proof_child(node, 0, 0), *owners)
    default:
        return false
    }
}

fun proof_string_mutation(node: int, owners: *list[int]) -> bool {
    if node == 0 {
        return false
    }
    e := proof_expr(node)
    if e.kind != ExprKind.Call || (e.call != CallKind.StringPush && e.call != CallKind.StringReserve && e.call != CallKind.StringClear) || e.left == 0 {
        return false
    }
    field := proof_expr(e.left)
    if field.kind != ExprKind.Field || field.left == 0 {
        return false
    }
    receiver := proof_expr(field.left)
    if receiver.kind != ExprKind.Ident || !proof_local(receiver.symbol) ||
    !kc_proof_equal(kc_proof_symbol(receiver.symbol, 1), kc_proof_builtin(2)) ||
    kc_proof_symbol(receiver.symbol, 2) & 512 == 0 {return false}
    proof_add_owner(*owners, receiver.symbol)
    if e.call == CallKind.StringClear {
        return e.args == 0
    }
    if e.args != 1 {
        return false
    }
    argument := kc_proof_child(node, 0, 0)
    return (e.call == CallKind.StringPush && proof_literal(argument, 0)) || proof_read(argument, *owners)
}

fun proof_loop_body(node: int, owners: *list[int]) -> bool {
    if node == 0 {
        return false
    }
    s := proof_stmt(node)
    if s.flags & 3 != 0 || s.arena != 0 {
        return false
    }
    part switch s.kind {
    case StmtKind.Block:
        for index in 0..s.children {
            if !proof_loop_body(kc_proof_child(node, 4, index), *owners) {
                return false
            }
        }
        return true
    case StmtKind.Expression:
        return proof_string_mutation(s.expr, *owners) || proof_read(s.expr, *owners)
    case StmtKind.If:
        return s.binding == 0 && s.expr != 0 && proof_read(s.expr, *owners) &&
        proof_loop_body(s.then_, *owners) && (s.else_ == 0 || proof_loop_body(s.else_, *owners))
    case StmtKind.Assign:
        if s.targets != 1 || s.values != 1 {
            return false
        }
        left := proof_expr(kc_proof_child(node, 2, 0))
        return left.kind == ExprKind.Ident && proof_scalar(left.type) && proof_local(left.symbol) &&
        proof_read(kc_proof_child(node, 1, 0), *owners)
    case StmtKind.Variable:
        if s.symbols != 1 || s.values > 1 {
            return false
        }
        symbol := kc_proof_child(node, 0, 0)
        if !proof_local(symbol) {
            return false
        }
        type := kc_proof_symbol(symbol, 1)
        if kc_proof_equal(type, kc_proof_builtin(2)) {
            proof_add_owner(*owners, symbol)
            return s.values == 0 || proof_literal(kc_proof_child(node, 1, 0), 0)
        }
        return proof_scalar(type) && (s.values == 0 || proof_read(kc_proof_child(node, 1, 0), *owners))
    case StmtKind.Break, StmtKind.Continue:
        return s.target == 0 && s.flags & 64 == 0
    case StmtKind.Return:
        for index in 0..s.results {
            if !proof_read(kc_proof_child(node, 3, index), *owners) {
                return false
            }
        }
        return true
    default:
        return false
    }
}

fun proof_mentions(node, owner: int) -> bool {
    if node == 0 || owner == 0 {
        return false
    }
    e := proof_expr(node)
    if e.kind == ExprKind.Ident && e.symbol != 0 && (kc_proof_equal(e.symbol, owner) ||
        (kc_proof_type(kc_proof_symbol(owner, 1), 5) != 0 && kc_proof_symbol(e.symbol, 2) & 4 != 0 &&
            kc_proof_equal(kc_proof_symbol(e.symbol, 4), owner))) {return true}
    if proof_mentions(e.left, owner) || proof_mentions(e.right, owner) || proof_mentions(e.condition, owner) {
        return true
    }
    for index in 0..e.args {
        if proof_mentions(kc_proof_child(node, 0, index), owner) {
            return true
        }
    }
    for index in 0..e.full_args {
        if proof_mentions(kc_proof_child(node, 1, index), owner) {
            return true
        }
    }
    return false
}

fun proof_owner_expr(node, owner: int, definitions: *int) -> bool {
    if node == 0 {
        return true
    }
    e := proof_expr(node)
    if (e.kind == ExprKind.Unary || (e.type != 0 && ProofType(kc_proof_type(e.type, 0)) == ProofType.Pointer)) && proof_mentions(node, owner) {
        return false
    }
    if e.kind == ExprKind.Procedure || e.kind == ExprKind.Catch || e.kind == ExprKind.Group || e.kind == ExprKind.Switch {
        return false
    }
    owner_list := owner != 0 && ProofType(kc_proof_type(kc_proof_symbol(owner, 1), 0)) == ProofType.List
    if owner != 0 && e.kind == ExprKind.Field && e.field == -1 && proof_word(node, 0, "len") {
        left := proof_expr(e.left)
        if left.kind == ExprKind.Ident && kc_proof_equal(left.symbol, owner) {
            return true
        }
    }
    if owner != 0 && e.kind == ExprKind.Index && (kc_proof_equal(e.type, kc_proof_builtin(3)) || owner_list) {
        left := proof_expr(e.left)
        if left.kind == ExprKind.Ident && kc_proof_equal(left.symbol, owner) && proof_expr(e.right).kind != ExprKind.Range {
            return proof_owner_expr(e.right, owner, *definitions)
        }
    }
    if owner != 0 && e.kind == ExprKind.Call && e.left != 0 {
        field := proof_expr(e.left)
        if field.kind == ExprKind.Field && field.left != 0 {
            receiver := proof_expr(field.left)
            if receiver.kind == ExprKind.Ident && kc_proof_equal(receiver.symbol, owner) &&
            (e.call == CallKind.StringPush || e.call == CallKind.StringReserve || e.call == CallKind.StringClear ||
                (owner_list && (e.call == CallKind.ListPush || e.call == CallKind.ListReserve))) {
                for index in 0..e.args {
                    if !proof_owner_expr(kc_proof_child(node, 0, index), owner, *definitions) {
                        return false
                    }
                }
                for index in 0..e.full_args {
                    argument := kc_proof_child(node, 1, index)
                    if !kc_proof_equal(argument, field.left) && !proof_owner_expr(argument, owner, *definitions) {
                        return false
                    }
                }
                return true
            }
        }
    }
    if owner != 0 && e.kind == ExprKind.Ident && kc_proof_equal(e.symbol, owner) {
        return false
    }
    if !proof_owner_expr(e.left, owner, *definitions) || !proof_owner_expr(e.right, owner, *definitions) ||
    !proof_owner_expr(e.condition, owner, *definitions) {return false}
    for index in 0..e.args {
        if !proof_owner_expr(kc_proof_child(node, 0, index), owner, *definitions) {
            return false
        }
    }
    for index in 0..e.full_args {
        if !proof_owner_expr(kc_proof_child(node, 1, index), owner, *definitions) {
            return false
        }
    }
    return e.block == 0 || proof_owner_stmt(e.block, owner, *definitions)
}

fun proof_owner_stmt(node, owner: int, definitions: *int) -> bool {
    if node == 0 {
        return true
    }
    s := proof_stmt(node)
    if s.flags & 3 != 0 || s.kind == StmtKind.Assembly || s.kind == StmtKind.Defer || s.kind == StmtKind.Select {
        return false
    }
    if owner != 0 && s.kind == StmtKind.Variable {
        for index in 0..s.symbols {
            if kc_proof_equal(kc_proof_child(node, 0, index), owner) {
                if s.arena != 0 || s.symbols != 1 || s.values > 1 ||
                (s.values != 0 && !proof_literal(kc_proof_child(node, 1, 0), 0)) {return false}
                definitions += 1
            }
        }
    }
    own_iteration := false
    if owner != 0 && ProofType(kc_proof_type(kc_proof_symbol(owner, 1), 0)) == ProofType.List && s.kind == StmtKind.Range && s.flags & 4 == 0 {
        iteration := proof_expr(s.iter)
        own_iteration = iteration.kind == ExprKind.Ident && kc_proof_equal(iteration.symbol, owner)
    }
    if !proof_owner_expr(s.expr, owner, *definitions) || (!own_iteration && !proof_owner_expr(s.iter, owner, *definitions)) ||
    !proof_owner_expr(s.arena, owner, *definitions) {return false}
    for index in 0..s.values {
        if !proof_owner_expr(kc_proof_child(node, 1, index), owner, *definitions) {
            return false
        }
    }
    for index in 0..s.targets {
        if !proof_owner_expr(kc_proof_child(node, 2, index), owner, *definitions) {
            return false
        }
    }
    for index in 0..s.results {
        if !proof_owner_expr(kc_proof_child(node, 3, index), owner, *definitions) {
            return false
        }
    }
    for index in 0..s.children {
        if !proof_owner_stmt(kc_proof_child(node, 4, index), owner, *definitions) {
            return false
        }
    }
    if !proof_owner_stmt(s.then_, owner, *definitions) || !proof_owner_stmt(s.else_, owner, *definitions) ||
    !proof_owner_stmt(s.body, owner, *definitions) {return false}
    for index in 0..s.cases {
        clause := kc_proof_child(node, 5, index)
        if !proof_owner_expr(kc_proof_case(clause, 0), owner, *definitions) {
            return false
        }
        for item in 0..kc_proof_case(clause, 1) {
            if !proof_owner_expr(kc_proof_child(clause, 0, item), owner, *definitions) {
                return false
            }
        }
        for item in 0..kc_proof_case(clause, 2) {
            if !proof_owner_stmt(kc_proof_child(clause, 1, item), owner, *definitions) {
                return false
            }
        }
    }
    return true
}

fun proof_tile_input(node: int) -> bool {
    e := proof_expr(node)
    if e.kind != ExprKind.Ident || e.symbol == 0 || kc_proof_symbol(e.symbol, 2) & 7 != 0 {
        return false
    }
    kind := ProofSymbol(kc_proof_symbol(e.symbol, 0))
    return kind == ProofSymbol.Constant || kind == ProofSymbol.Parameter || proof_local(e.symbol)
}

fun proof_tile_scalar(node, element: int) -> bool {
    if node == 0 {
        return false
    }
    e := proof_expr(node)
    if e.type == 0 {
        return false
    }
    scalar := kc_proof_type(e.type, 1) != 0 ? kc_proof_type(e.type, 2) : e.type
    if !kc_proof_equal(scalar, kc_proof_builtin(4)) && !kc_proof_equal(scalar, kc_proof_builtin(5)) {
        return false
    }
    part switch e.kind {
    case ExprKind.Integer, ExprKind.Float:
        return true
    case ExprKind.Ident:
        return kc_proof_equal(e.symbol, element) || proof_tile_input(node)
    case ExprKind.Call:
        return e.call == CallKind.Proc && e.flags & 16 == 0 && e.callee != 0 &&
        kc_proof_proc(e.callee, 0) != 0 && kc_proof_proc(e.callee, 1) != 0 && proof_word(e.callee, 2, "math") &&
        proof_word(e.callee, 1, "sqrt") && e.full_args == 1 && proof_tile_scalar(kc_proof_child(node, 1, 0), element)
    case ExprKind.Field:
        return e.field >= 0 && proof_expr(e.left).kind == ExprKind.Ident && kc_proof_equal(proof_expr(e.left).symbol, element)
    case ExprKind.Unary:
        return (e.op == LexKind.Minus || e.op == LexKind.Plus) && proof_tile_scalar(e.left, element)
    case ExprKind.Binary:
        return (e.op == LexKind.Plus || e.op == LexKind.Minus || e.op == LexKind.Star) && proof_tile_scalar(e.left, element) && proof_tile_scalar(e.right, element)
    default:
        return false
    }
}

fun proof_tile_matrix(node, element: int) -> int {
    s := proof_stmt(node)
    if s.kind != StmtKind.Assign || s.targets != 1 || s.values != 1 || s.op != LexKind.Assign {
        return 0
    }
    left := proof_expr(kc_proof_child(node, 2, 0))
    right := proof_expr(kc_proof_child(node, 1, 0))
    if left.kind != ExprKind.Ident || !kc_proof_equal(left.symbol, element) ||
    right.kind != ExprKind.Binary || right.op != LexKind.Star {return 0}
    input := proof_expr(right.right)
    matrix := proof_expr(right.left)
    width := kc_proof_type(matrix.type, 3)
    if input.kind != ExprKind.Ident || !kc_proof_equal(input.symbol, element) || width == 0 ||
    !proof_tile_input(right.left) || !kc_proof_equal(left.type, kc_proof_builtin(width + 6)) {return 0}
    return right.left
}

fun proof_tile_body(node, element: int) -> bool {
    if node == 0 {
        return false
    }
    s := proof_stmt(node)
    if s.kind != StmtKind.Block || s.flags & 3 != 0 || s.arena != 0 || s.children == 0 {
        return false
    }
    for index in 0..s.children {
        child := kc_proof_child(node, 4, index)
        a := proof_stmt(child)
        if a.kind == StmtKind.If {
            if a.binding != 0 || a.expr == 0 {
                return false
            }
            test := proof_expr(a.expr)
            if test.kind != ExprKind.Binary || (test.op != LexKind.Lt && test.op != LexKind.Le &&
                test.op != LexKind.Gt && test.op != LexKind.Ge && test.op != LexKind.Eq && test.op != LexKind.Ne) ||
            !proof_tile_scalar(test.left, element) || !proof_tile_scalar(test.right, element) ||
            !proof_tile_body(a.then_, element) || (a.else_ != 0 && !proof_tile_body(a.else_, element)) {return false}
            continue
        }
        if a.kind != StmtKind.Assign || a.targets != 1 || a.values != 1 ||
        (a.op != LexKind.Assign && a.op != LexKind.PlusAssign && a.op != LexKind.MinusAssign && a.op != LexKind.StarAssign) {return false}
        if proof_tile_matrix(child, element) != 0 {
            continue
        }
        target := kc_proof_child(child, 2, 0)
        left := proof_expr(target)
        if (left.kind != ExprKind.Field && !(left.kind == ExprKind.Ident && kc_proof_equal(left.symbol, element))) ||
        !proof_tile_scalar(target, element) || !proof_tile_scalar(kc_proof_child(child, 1, 0), element) {return false}
    }
    return true
}

export fun kc_proof_owner(node, owner: int) -> bool {
    definitions: int = int(kc_proof_definitions())
    safe := proof_owner_stmt(node, owner, *definitions)
    kc_proof_set_definitions(definitions)
    return safe
}

export fun kc_proof_matrix(node, element: int) -> int = proof_tile_matrix(node, element)

export fun kc_proof_first_comparison(node, procedure, environment: int) -> int {
    s := proof_stmt(node)
    if environment != 0 || s.flags & 28 != 0 || procedure == 0 || s.iter == 0 {
        return 0
    }
    iteration := proof_expr(s.iter)
    if iteration.kind != ExprKind.Range || iteration.flags & 32 != 0 ||
    ProofType(kc_proof_type(iteration.type, 0)) != ProofType.Integer || s.body == 0 {return 0}
    body := proof_stmt(s.body)
    if body.kind != StmtKind.Block || body.children == 0 {
        return 0
    }
    first := proof_stmt(kc_proof_child(s.body, 4, 0))
    if first.kind != StmtKind.If || first.binding != 0 || !proof_parameter_comparison(first.expr) {
        return 0
    }
    owners: list[int]
    if !proof_loop_body(s.body, *owners) {
        return 0
    }
    definitions := 0
    if !proof_owner_stmt(procedure, 0, *definitions) {
        return 0
    }
    for owner in &owners {
        definitions = 0
        if !proof_owner_stmt(procedure, owner, *definitions) || definitions != 1 {
            return 0
        }
    }
    return first.expr
}

export fun kc_proof_independent_tile(node, procedure: int) -> bool {
    s := proof_stmt(node)
    if s.kind != StmtKind.Range || s.flags & 32 == 0 || s.flags & 412 != 0 || s.iter == 0 {
        return false
    }
    iteration := proof_expr(s.iter)
    if iteration.kind != ExprKind.Ident {
        return false
    }
    type, owner := iteration.type, iteration.symbol
    if ProofType(kc_proof_type(type, 0)) != ProofType.List || kc_proof_type(type, 4) != 0 ||
    kc_proof_type(kc_proof_type(type, 2), 6) != 0 || s.key != 0 || !proof_local(owner) ||
    kc_proof_symbol(owner, 2) & 512 == 0 || !proof_tile_body(s.body, s.element) {return false}
    definitions := 0
    return proof_owner_stmt(procedure, owner, *definitions) && definitions == 1
}

