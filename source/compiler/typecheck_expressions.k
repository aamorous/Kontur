enum TcTypeKind {
    Void
    Bool
    Int
    Float
    Str
    String
    Struct
    Enum
    List
    Array
    Tuple
    Result
    Error
    Option
    Pointer
    View
    Box
    Procedure
    Union
    Thread
    Channel
    Map
    Pool
    Handle
    Set
    Mutex
    Atomic
    Shared
    Future
    Arena
}

export fun kc_type_limit() -> int = int(TcTypeKind.Arena)

enum TcSymbolKind {
    Variable
    Parameter
    Global
    Constant
    Procedure
    Type
    Module
    Package
}

@safe extern fun kc_tc_expr(handle, field: int) -> int

@safe extern fun kc_tc_expr_set(handle, field, value: int)

@safe extern fun kc_tc_type(handle, field: int) -> int

@safe extern fun kc_tc_type_set(handle, field, value: int)

@safe extern fun kc_tc_symbol(handle, field: int) -> int

@safe extern fun kc_tc_symbol_set(handle, field, value: int)

@safe extern fun kc_tc_proc(handle, field: int) -> int

@safe extern fun kc_tc_proc_set(handle, field, value: int)

@safe extern fun kc_tc_parameter(handle, index, field: int) -> int

@safe extern fun kc_tc_parameter_set(handle, index, field, value: int)

@safe extern fun kc_tc_item(kind, handle, index: int) -> int

@safe extern fun kc_tc_state(field, value: int, write: bool) -> int

@safe extern fun kc_tc_text(kind, handle, index: int) -> ptr[u8]

@safe extern fun kc_tc_diagnostic(kind, handle, message: int, suppress_followups: bool)

@safe extern fun kc_tc_global_use(procedure, symbol, expression: int)

@safe extern fun kc_tc_defer_read(symbol: int)

@safe extern fun kc_tc_binding_package(owner: int) -> bool

@safe extern fun kc_tc_proc_as_value(procedure, type_id: int)

@safe extern fun kc_tc_group_new() -> int

@safe extern fun kc_tc_group(group, field, value: int, write: bool) -> int

@safe extern fun kc_tc_scope(push: bool)

@safe extern fun kc_tc_choice(expression, index, field: int) -> int

@safe extern fun kc_tc_choice_type(expression, type_id: int)

@safe extern fun kc_tc_field(type_id, index, field: int) -> int

@safe extern fun kc_store_text(bytes: ptr[u8], length: int) -> int

@safe extern fun kc_tc_expr_text(expression, text: int)

@safe extern fun kc_tc_name(kind, text, scope, file: int) -> int

@safe extern fun kc_tc_engine_package(owner: int) -> bool

@safe extern fun kc_tc_literal_storage(operation, expression, a, b: int) -> int

@safe extern fun kc_tc_script_binding(expression, type_id, field, signature: int)

fun tc_call_kind(expression: int) -> CallKind = CallKind(kc_tc_expr(expression, 19))

fun tc_set_call_kind(expression: int, call: CallKind) {
    kc_tc_expr_set(expression, 19, int(call))
}

fun tc_procedure_call(call: CallKind) -> bool = call == CallKind.Proc || call == CallKind.ProcValue

fun tc_argument_only(call: CallKind) -> bool = call == CallKind.SizeOf || call == CallKind.Convert || call == CallKind.TypeIs

fun tc_get_call(kind: CallKind) -> bool {
    return kind == CallKind.MapGet || kind == CallKind.ListGet || kind == CallKind.PoolGet || kind == CallKind.UnionGet
}

fun tc_is_constructor(expression: int) -> bool {
    if tc_expr_kind(expression) != ExprKind.Call {
        return false
    }
    call := tc_call_kind(expression)
    return call == CallKind.ResultOk || call == CallKind.ResultFail
}

@safe extern fun kc_tc_scope_info(handle, field: int) -> int

@safe extern fun kc_tc_package_scope(owner: int) -> int

@safe extern fun kc_tc_scope_symbol(handle, index: int) -> int

// Key interning and conversion of opaque native scope identities only. The
// walk itself is the existing Kontur kc_name_lookup algorithm.
@safe extern fun kc_tc_lookup_stored(name, private_symbol: int) -> int

@safe extern fun kc_tc_copy_const(expression, literal: int)

@safe extern fun kc_tc_copy_unary_operand(expression: int)

@safe extern fun kc_tc_capture_append(procedure, symbol, outer, mode: int)

@safe extern fun kc_tc_proc_append(procedure: int)

@safe extern fun kc_sc_push_result(statement, value: int)

fun tc_proc_return_ok(procedure: int) {
    body := kc_tc_proc(procedure, 17)
    end := kc_sc_statement(body, 51)
    ret := kc_sc_new_statement(int(StmtKind.Return), end)
    kc_sc_push_result(ret, ast_named(ExprKind.Ident, end, "ok"))
    kc_sc_append_statement(body, ret)
}

@safe extern fun kc_tc_format_storage(operation, expression, a: int) -> int

@safe extern fun kc_tc_parse_embedded(text, origin, columns: int) -> int

@safe extern fun kc_tc_source_package(expression: int) -> int

@safe extern fun kc_tc_loop_statement(index: int) -> int

@safe extern fun kc_tc_statement_temp(statement: int)

@safe extern fun kc_tc_temp_log(expression, text: int)

// A package may only print fields visible to it. Debug output has no owner.
struct ValuePrinter {
    type_id, owner: int
}

tc_printers: list[ValuePrinter]
tc_printer_seen: map[string, bool]

@safe extern fun kc_tc_registry(index, field: int) -> int

// A native string is either static or owned by the compilation arena.
// Consume it immediately. No pointer to a Kontur string outlives the call.
fun copy_native_text(bytes: ptr[u8]) -> string {
    unsafe {
        return string(bytes).clone()
    }
}

fun tc_native_text(text: &string) -> int {
    unsafe {
        return kc_store_text(ptr[u8](text), text.len)
    }
}

fun tc_text(kind, handle: int, index: int = 0) -> string = copy_native_text(kc_tc_text(kind, handle, index))

fun tc_name(type_id: int) -> string {
    return tc_text(3, type_id)
}

fun tc_kind(type_id: int) -> TcTypeKind {
    return TcTypeKind(kc_tc_type(type_id, 0))
}

fun tc_expr_kind(expression: int) -> ExprKind {
    return ExprKind(kc_tc_expr(expression, 0))
}

fun tc_context(field: int) -> int {
    return kc_tc_state(field, 0, false)
}

fun tc_set_context(field, value: int) {
    _ = kc_tc_state(field, value, true)
}

fun tc_error(expression: int, message: &string, suppress_followups: bool = false) {
    kc_tc_diagnostic(0, expression, tc_native_text(message), suppress_followups)
}

fun tc_error_at(kind, handle: int, message: &string) {
    kc_tc_diagnostic(kind, handle, tc_native_text(message), false)
}

fun tc_numeric(type_id: int) -> bool {
    return type_id != 0 && (tc_kind(type_id) == TcTypeKind.Int || tc_kind(type_id) == TcTypeKind.Float)
}

fun tc_integer(type_id: int) -> bool {
    return type_id != 0 && tc_kind(type_id) == TcTypeKind.Int
}

fun tc_string(type_id: int) -> bool {
    return type_id != 0 && (tc_kind(type_id) == TcTypeKind.Str || tc_kind(type_id) == TcTypeKind.String)
}

fun tc_half(type_id: int) -> bool {
    return type_id != 0 && tc_kind(type_id) == TcTypeKind.Float && kc_tc_type(type_id, 14) == 16
}

fun tc_single(type_id: int) -> bool {
    return type_id != 0 && tc_kind(type_id) == TcTypeKind.Float && kc_tc_type(type_id, 14) == 32
}

fun tc_boxed(type_id: int) -> bool {
    return type_id != 0 && (tc_kind(type_id) == TcTypeKind.Box || tc_kind(type_id) == TcTypeKind.Shared || tc_kind(type_id) == TcTypeKind.View)
}

fun tc_algebra(type_id: int) -> bool {
    return kc_tc_type(type_id, 3) != 0 || kc_tc_type(type_id, 4) != 0 || kc_tc_type(type_id, 6) != 0
}

fun tc_temporary_string(expression: int) -> bool = tc_expr_kind(expression) == ExprKind.Call && tc_call_kind(expression) == CallKind.TempFormat

fun tc_used(expression: int) {
    kc_use_value(expression, false)
}

// A rewrite keeps the original node address. Copy the old payload before
// replacing it so earlier references to this expression stay valid.
fun ast_named(kind: ExprKind, position: int, name: &string, receiver: int = 0) -> int {
    node := ast_expression(kind, position)
    kc_tc_expr_set(node, 60, tc_native_text(name))
    kc_tc_expr_set(node, 3, receiver)
    return node
}

fun ast_call(position, callee: int, type_id: int = 0) -> int {
    call := ast_expression(ExprKind.Call, position, type_id)
    kc_tc_expr_set(call, 3, callee)
    return call
}

fun tc_unbox(expression: int) -> int {
    type_id := kc_tc_expr(expression, 2)
    if !tc_boxed(type_id) {
        return type_id
    }
    inner := kc_tc_type(type_id, 1)
    node := ast_expression(ExprKind.Unbox, ast_expression_at(expression), inner)
    kc_tc_expr_set(node, 58, kc_tc_expr(expression, 58))
    kc_tc_expr_set(node, 66, kc_tc_expr(expression, 66))
    kc_cv_expression_end(node, expression)
    kc_tc_expr_set(node, 3, kc_vm_clone_expr(expression))
    kc_vm_expr_copy(expression, node)
    return inner
}

fun tc_wrap_cast(expression, target: int) {
    position := ast_expression_at(expression)
    name := ast_named(ExprKind.Ident, position, tc_text(3, target))
    cast := ast_call(position, name, target)
    kc_cv_expression_end(cast, expression)
    kc_ga_push(cast, kc_vm_clone_expr(expression))
    kc_vm_expr_copy(expression, cast)
}

fun tc_wrap_call(expression: int) {
    call := ast_call(ast_expression_at(expression), kc_vm_clone_expr(expression))
    kc_vm_expr_copy(expression, call)
}

fun tc_literal(expression: int) -> bool {
    kind := tc_expr_kind(expression)
    if kind == ExprKind.Ident && tc_inline_c_constant(expression) {
        return tc_literal(expression)
    }
    if kind == ExprKind.Integer || kind == ExprKind.Float {
        return true
    }
    op := LexKind(kc_tc_expr(expression, 1))
    if kind == ExprKind.Unary && (op == LexKind.Minus || op == LexKind.Plus) {
        return tc_literal(kc_tc_expr(expression, 3))
    }
    return kind == ExprKind.Binary && op != LexKind.AndAnd && op != LexKind.OrOr &&
    tc_literal(kc_tc_expr(expression, 3)) && tc_literal(kc_tc_expr(expression, 4))
}

fun tc_numeric_widen(source, target: int) -> bool {
    if source == 0 || target == 0 || kc_tc_type(source, 13) != 0 || kc_tc_type(target, 13) != 0 || source == builtins.rune_id {
        return false
    }
    integer := builtins.int_id
    if target == integer && tc_kind(source) == TcTypeKind.Int && kc_tc_type(source, 14) <= 32 {
        return true
    }
    if tc_kind(source) == TcTypeKind.Int && tc_kind(target) == TcTypeKind.Int &&
    kc_tc_type(source, 14) == 64 && kc_tc_type(target, 14) == 64 &&
    kc_tc_type(source, 7) != 0 && kc_tc_type(target, 7) != 0 && (source == integer || target == integer) {
        return true
    }
    return (source == builtins.f16_id && (target == builtins.f32_id || target == builtins.f64_id)) ||
    (source == builtins.f32_id && target == builtins.f64_id)
}

fun tc_widen(expression, target: int) {
    if kc_tc_expr(expression, 2) != target {
        tc_wrap_cast(expression, target)
        tc_set_call_kind(expression, CallKind.Convert)
    }
}

fun tc_widen_pair(left, right: int) -> int {
    a := kc_tc_expr(left, 2)
    b := kc_tc_expr(right, 2)
    if a == b {
        return a
    }
    common := 0
    if tc_numeric_widen(a, b) {
        common = b
    } else if tc_numeric_widen(b, a) {
        common = a
    } else if tc_numeric_widen(a, builtins.int_id) && tc_numeric_widen(b, builtins.int_id) {
        common = builtins.int_id
    }
    if common != 0 {
        tc_widen(left, common)
        tc_widen(right, common)
    }
    return common
}

fun tc_proc_compatible(a, b: int) -> bool {
    if a == 0 || b == 0 || tc_kind(a) != TcTypeKind.Procedure || tc_kind(b) != TcTypeKind.Procedure {
        return false
    }
    left := kc_tc_type(a, 15)
    right := kc_tc_type(b, 15)
    if kc_tc_proc(left, 1) != kc_tc_proc(right, 1) || kc_tc_proc(left, 6) != kc_tc_proc(right, 6) {
        return false
    }
    for index in 0..kc_tc_proc(left, 6) {
        if kc_tc_parameter(left, index, 0) != kc_tc_parameter(right, index, 0) ||
        kc_tc_parameter(left, index, 1) != kc_tc_parameter(right, index, 1) {
            return false
        }
    }
    return true
}

fun tc_place(expression: int) -> bool {
    kind := tc_expr_kind(expression)
    left := kc_tc_expr(expression, 3)
    left_type := kc_tc_expr(left, 2)
    part switch kind {
    case ExprKind.Ident:
        symbol := kc_tc_expr(expression, 8)
        sk := TcSymbolKind(kc_tc_symbol(symbol, 0))
        return symbol != 0 && (sk == TcSymbolKind.Variable || sk == TcSymbolKind.Parameter || sk == TcSymbolKind.Global)
    case ExprKind.Field:
        if left_type != 0 && tc_kind(left_type) == TcTypeKind.Pointer {
            return kc_tc_expr(expression, 26) >= 0
        }
        return kc_tc_expr(expression, 26) >= 0 && kc_tc_expr(expression, 15) < 0 && tc_place(left)
    case ExprKind.Unbox:
        return left_type != 0 && tc_kind(left_type) == TcTypeKind.View ? true : tc_place(left)
    case ExprKind.Index:
        right := kc_tc_expr(expression, 4)
        if right != 0 && tc_expr_kind(right) == ExprKind.Range {
            return false
        }
        lk := tc_kind(left_type)
        return left_type != 0 && (lk == TcTypeKind.List || lk == TcTypeKind.Array || lk == TcTypeKind.Pointer ||
            lk == TcTypeKind.Map || lk == TcTypeKind.Pool || kc_tc_type(left_type, 3) != 0 || kc_tc_type(left_type, 4) != 0) && tc_place(left)
    }
    return false
}

fun tc_soa_whole(expression: int) -> bool {
    kind := tc_expr_kind(expression)
    left_type := kc_tc_expr(kc_tc_expr(expression, 3), 2)
    if kind == ExprKind.Index && left_type != 0 && tc_kind(left_type) == TcTypeKind.List && kc_tc_type(left_type, 18) != 0 {
        return true
    }
    symbol := kc_tc_expr(expression, 8)
    return kind == ExprKind.Ident && symbol != 0 && kc_tc_symbol(symbol, 13) != 0
}

fun tc_unaligned(expression: int) -> bool {
    if expression == 0 {
        return false
    }
    kind := tc_expr_kind(expression)
    left := kc_tc_expr(expression, 3)
    left_type := kc_tc_expr(left, 2)
    if kind == ExprKind.Field && left_type != 0 && tc_kind(left_type) == TcTypeKind.Struct {
        own_type := kc_tc_expr(expression, 2)
        if kc_tc_type(left_type, 20) != 0 && own_type != 0 && kc_tc_type(own_type, 21) > 1 {
            return true
        }
        return tc_unaligned(left)
    }
    return kind == ExprKind.Index && left_type != 0 && tc_kind(left_type) == TcTypeKind.Array ? tc_unaligned(left) : false
}

fun tc_union_case(union_type, value_type: int) -> int {
    for index in 0..kc_tc_type(union_type, 19) {
        if kc_tc_item(6, union_type, index) == value_type {
            return index
        }
    }
    if value_type == builtins.text_view {
        for index in 0..kc_tc_type(union_type, 19) {
            if kc_tc_item(6, union_type, index) == builtins.string_id {
                return index
            }
        }
    }
    return -1
}

fun tc_assignable_plain(expression, target: int) -> bool {
    source := kc_tc_expr(expression, 2)
    if source == target {
        return true
    }
    if tc_kind(target) == TcTypeKind.View && source == kc_tc_type(target, 1) {
        return tc_place(expression) && !tc_unaligned(expression) && !tc_soa_whole(expression)
    }
    if tc_numeric_widen(source, target) {
        return true
    }
    if tc_kind(target) == TcTypeKind.Procedure && tc_kind(source) == TcTypeKind.Procedure &&
    (kc_tc_type(target, 10) != 0 || kc_tc_type(source, 10) != 0) && tc_proc_compatible(source, target) {
        return true
    }
    if target == builtins.cstr_id && (source == builtins.text_view || source == builtins.string_id ||
        (tc_kind(source) == TcTypeKind.Pointer && kc_tc_type(source, 1) == builtins.u8_id)) {
        return true
    }
    if target == builtins.text_view && source == builtins.string_id {
        return true
    }
    if target == builtins.string_id && source == builtins.text_view {
        return tc_expr_kind(expression) == ExprKind.String || tc_temporary_string(expression)
    }
    if tc_kind(target) == TcTypeKind.Handle && kc_tc_type(source, 13) == target {
        return true
    }
    if tc_kind(target) == TcTypeKind.Pointer && tc_kind(source) == TcTypeKind.Pointer && kc_tc_type(target, 1) == builtins.void_id {
        return true
    }
    if tc_kind(target) == TcTypeKind.Union {
        index := tc_union_case(target, source)
        if index >= 0 {
            return tc_assignable_plain(expression, kc_tc_item(6, target, index))
        }
    }
    return false
}

fun tc_assignable(expression, target: int) -> bool {
    if kc_tc_expr(expression, 2) == target {
        return true
    }
    if target == 0 {
        return false
    }
    if tc_expr_kind(expression) == ExprKind.Nil {
        return target == builtins.error_id || tc_kind(target) == TcTypeKind.Union
    }
    if tc_kind(target) == TcTypeKind.Option {
        return tc_expr_kind(expression) == ExprKind.None || tc_assignable_plain(expression, kc_tc_type(target, 1))
    }
    return tc_assignable_plain(expression, target)
}

fun tc_expect_assignable(expression, target: int) {
    source := kc_tc_expr(expression, 2)
    if source == 0 || target == 0 || tc_assignable(expression, target) {
        return
    }
    value_target := tc_kind(target) == TcTypeKind.Option ? kc_tc_type(target, 1) : target
    if tc_kind(value_target) == TcTypeKind.View && kc_tc_type(value_target, 1) == source {
        tc_error(expression, (kc_english() ? "&{tc_name(source)} requires an existing aligned value. Store the temporary in the owner first" : "&{tc_name(source)} требует выровненное существующее значение; временное сохраните у владельца"))
        return
    }
    if tc_kind(value_target) == TcTypeKind.Union {
        index := tc_union_case(value_target, source)
        if index >= 0 {
            value_target = kc_tc_item(6, value_target, index)
        }
    }
    if value_target == builtins.string_id && source == builtins.text_view {
        tc_error(expression, (kc_english() ? "expected an owned string, found a borrow. Use name := &... for reading or .clone() for a copy" : "нужна своя строка, а это вид на чужую; для чтения — name := &..., независимая копия — .clone()"))
    } else if tc_kind(target) == TcTypeKind.List && kc_tc_type(target, 17) == 0 && tc_kind(source) == TcTypeKind.List &&
    kc_tc_type(source, 17) != 0 && ti_unview(source) == target {
        tc_error(expression, (kc_english() ? "expected an owned {tc_name(target)}, found a borrowed slice. Use name := &... for reading or .clone() for a copy" : "нужен свой {tc_name(target)}, а это вид на часть чужого; для чтения — name := &..., независимая копия — .clone()"))
    } else if tc_expr_kind(expression) == ExprKind.Nil {
        tc_error(expression, (kc_english() ? "expected {tc_name(target)}, found nil" : "нужен {tc_name(target)}, а здесь nil (nil — у err и union: ошибки нет)"))
    } else {
        tc_error(expression, (kc_english() ? "expected {tc_name(target)}, found {tc_name(source)}" : "нужен {tc_name(target)}, а здесь {tc_name(source)}"))
    }
}

// Round to the destination format just as constant evaluation does. A
// decimal slightly above the largest finite value may still round to it.
fun tc_float_overflow(expression, type_id: int) -> bool {
    value := tc_expr_kind(expression) == ExprKind.Integer ? f64(kc_tc_expr(expression, 17) as u64) : kc_cv_expression_real(expression)
    rounded := ce_round(type_id, value)
    return rounded > 1.7976931348623157e308 || rounded < -1.7976931348623157e308
}

fun tc_fits(expression, type_id: int) {
    negative := tc_context(5) == expression
    value := kc_tc_expr(expression, 17) as u64
    bits := u64(kc_tc_type(type_id, 14))
    fits: bool
    if kc_tc_type(type_id, 7) != 0 {
        limit := u64(1) << (bits - 1)
        fits = value < limit || (negative && value == limit)
    } else {
        fits = (bits == 64 || value < (u64(1) << bits)) && (!negative || value == 0)
    }
    if fits {
        return
    }
    spelling := tc_text(2, expression)
    if spelling.len != 0 {
        tc_error(expression, (kc_english() ? "{spelling} (code point {kc_tc_expr(expression, 17)}) does not fit in {tc_name(type_id)}. It takes several UTF-8 bytes. Compare with a decoded int or with the string \"{spelling[1..spelling.len - 1]}\"" : "{spelling} (код {kc_tc_expr(expression, 17)}) не помещается в {tc_name(type_id)}: в UTF-8 это несколько байт; сравнивайте с int (decode) или со строкой \"{spelling[1..spelling.len - 1]}\""))
    } else {
        sign := negative ? "-" : ""
        tc_error(expression, (kc_english() ? "{sign}{value} does not fit in {tc_name(type_id)}" : "{sign}{value} не помещается в {tc_name(type_id)}"))
    }
}

fun tc_hoist(expression: int, what: &string) -> bool {
    if tc_context(10) != 0 {
        tc_error(expression, (kc_english() ? "{what} is not allowed in defer" : "{what} в defer нельзя"))
        return false
    }
    if tc_context(4) > 0 && what == "group" {
        tc_error(expression, (kc_english() ? "{what} may not run here (after && or ||, in a ternary branch or in a loop condition). Move it to a separate statement" : "{what} здесь нельзя: это вычисляется не всегда (после && или ||, в ветке ?:, в условии цикла); вынесите в отдельную строку"))
        return false
    }
    return true
}

fun tc_need_unsafe(expression: int, what: &string) {
    if tc_context(11) == 0 {
        tc_error(expression, (kc_english() ? "{what} requires unsafe {{ ... }} because the compiler cannot verify memory safety here" : "{what} — только внутри unsafe {{ ... }}: компилятор тут не может проверить память"))
    }
}

fun kc_typecheck_expr(expression, wanted: int) -> int {
    kc_tc_expr_set(expression, 15, -1)
    context := wanted
    if wanted != 0 && tc_kind(wanted) == TcTypeKind.Option {
        kind := tc_expr_kind(expression)
        if kind == ExprKind.Literal {
            if kc_tc_expr(expression, 6) != 0 || kc_tc_expr(expression, 12) != 0 {
                context = kc_tc_type(wanted, 1)
            }
        } else if kind == ExprKind.Integer || kind == ExprKind.Float || kind == ExprKind.String ||
        kind == ExprKind.Ident || kind == ExprKind.Unary || kind == ExprKind.Binary {
            context = kc_tc_type(wanted, 1)
        }
    }
    type_id := kc_typecheck_expr_inner(expression, context)
    if type_id == 0 {
        type_id = builtins.int_id
    }
    kc_tc_expr_set(expression, 2, type_id)
    if tc_kind(type_id) == TcTypeKind.Float && (tc_expr_kind(expression) == ExprKind.Float ||
        (tc_expr_kind(expression) == ExprKind.Integer && tc_half(type_id))) && tc_float_overflow(expression, type_id) {
        tc_error(expression, kc_english() ? "numeric literal is out of range for {tc_name(type_id)}" : "числовой литерал не помещается в {tc_name(type_id)}")
    }
    if context != 0 && kc_tc_type(context, 5) != 0 && kc_tc_type(type_id, 5) == 0 &&
    (type_id == kc_tc_type(context, 1) || (tc_literal(expression) && tc_numeric(type_id))) {
        if tc_literal(expression) {
            type_id = kc_typecheck_expr_inner(expression, kc_tc_type(context, 1))
            kc_tc_expr_set(expression, 2, type_id)
        }
        if type_id == kc_tc_type(context, 1) {
            kc_tc_expr_set(expression, 13, type_id)
            type_id = context
            kc_tc_expr_set(expression, 2, type_id)
        }
    }
    callee := kc_tc_expr(expression, 7)
    if tc_expr_kind(expression) == ExprKind.Call && tc_procedure_call(tc_call_kind(expression)) && callee != 0 &&
    kc_tc_proc(callee, 5) != 0 && tc_integer(type_id) {
        tc_widen(expression, kc_tc_type(type_id, 7) != 0 ? builtins.i64_id : builtins.u64_id)
        kc_tc_expr_set(expression, 25, 1)
        type_id = kc_tc_expr(expression, 2)
    }
    payload := wanted != 0 && tc_kind(wanted) == TcTypeKind.Option && kc_tc_type(wanted, 1) != 0 ? kc_tc_type(wanted, 1) : wanted
    if tc_boxed(type_id) && wanted != 0 && tc_kind(payload) != tc_kind(type_id) && tc_expr_kind(expression) != ExprKind.Unbox {
        type_id = tc_unbox(expression)
    }
    return type_id
}

fun tc_lifted_callback(symbol: int) -> bool {
    return tc_lifted_callback_index(symbol) >= 0
}

fun tc_lifted_callback_index(symbol: int) -> int {
    procedure := tc_context(3)
    if symbol == 0 || TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Parameter || procedure == 0 {
        return -1
    }
    for index in 0..kc_tc_proc(procedure, 6) {
        if kc_tc_item(4, procedure, index) == symbol && kc_tc_item(5, procedure, index) != 0 {
            return index
        }
    }
    return -1
}

fun tc_builtin_module(name: &string) -> bool {
    for builtin in & {
        "fmt", "temp", "thread", "build", "task", "json", "embed", "reflect"
    } {
        if name == builtin {
            return true
        }
    }
    return false
}

fun tc_check_public_procedure(expression, procedure: int) {
    owner := kc_tc_proc(procedure, 4)
    current := tc_context(12)
    if kc_tc_proc(procedure, 3) != 0 || owner == 0 || current == 0 || owner == current || kc_tc_binding_package(owner) {
        return
    }
    package_name := tc_text(10, owner)
    name := tc_text(6, procedure)
    tc_error(expression, (kc_english() ? "{package_name}.{name} is private to package {package_name}. Export it with pub fun {name}(...)" : "{package_name}.{name} — внутреннее имя пакета {package_name}: снаружи видно только то, что с pub (pub fun {name}(...))"))
}

fun tc_procedure_value(expression, procedure: int) -> int {
    if kc_tc_proc(procedure, 5) != 0 {
        tc_error(expression, (kc_english() ? "cannot pass C function {tc_text(6, procedure)} as a value. Wrap it in fun(...) {{ ... }}" : "C-функцию {tc_text(6, procedure)} значением не передать: оберните в fun(...) {{ ... }}"))
        return builtins.int_id
    }
    type_id := kc_ti_signature(procedure, -1)
    if kc_tc_proc(procedure, 9) == 0 {
        kc_tc_proc_as_value(procedure, type_id)
    }
    return type_id
}

fun tc_check_identifier(expression, wanted: int) -> int {
    name := tc_text(0, expression)
    qualifier := tc_text(1, expression)
    node := kc_tc_expr(expression, 6)
    if name == "*" && node != 0 {
        tc_error(expression, (kc_english() ? "expected a value, found type {tc_text(9, node)}" : "здесь нужно значение, а не тип {tc_text(9, node)}"))
        kc_tc_expr_set(expression, 11, 1)
        return builtins.int_id
    }
    if tc_inline_c_constant(expression) {
        return kc_typecheck_expr(expression, wanted)
    }
    symbol := tc_lookup_ident(expression)
    if kc_tc_expr(expression, 10) == 0 && tc_lifted_callback(symbol) {
        tc_error(expression, (kc_english() ? "call this capturing lambda directly without storing it or passing it on" : "лямбду с захватом можно только вызвать здесь, без сохранения или передачи дальше"))
    }
    if symbol == 0 && qualifier.len == 0 && (name == "ok" || name == "fail") {
        tc_wrap_call(expression)
        return tc_check_result_constructor(expression, wanted, name == "ok")
    }
    if (symbol == 0 || TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Type) &&
    wanted != 0 && tc_kind(wanted) == TcTypeKind.Enum {
        for index in 0..kc_tc_type(wanted, 11) {
            if tc_text(7, wanted, index) == name {
                kc_tc_expr_set(expression, 15, index)
                return wanted
            }
        }
    }
    if symbol == 0 {
        procedure := tc_context(3)
        if name == "_" {
            tc_error(expression, (kc_english() ? "'_' is only valid on the left of '=' or ':='" : "«_» — только слева от «=» или «:=»"))
        } else if qualifier.len == 0 && tc_builtin_module(&name) {
            tc_error(expression, (kc_english() ? "{name} is not imported. Add import \"std:{name}\"" : "{name} не подключён: import \"std:{name}\""))
        } else if qualifier.len != 0 {
            tc_error(expression, (kc_english() ? "no member {name} in package {qualifier}" : "в пакете {qualifier} нет {name}"), true)
        } else if procedure != 0 && kc_tc_proc(procedure, 7) != 0 {
            tc_error(expression, (kc_english() ? "unknown name: {name}. This lambda can access its parameters and globals. Pass {name} as a parameter" : "нет такого имени: {name} — fun(...) {{ }} видит свои параметры и глобальные, а не переменные вокруг: передайте {name} параметром"), true)
        } else {
            suggestion := tc_near_name(&name, false)
            if suggestion.len != 0 {
                tc_error(expression, (kc_english() ? "unknown name: {name}. Did you mean {suggestion}?" : "нет такого имени: {name} — может, {suggestion}?"), true)
            } else {
                tc_error(expression, (kc_english() ? "unknown name: {name}" : "нет такого имени: {name}"), true)
            }
        }
        kc_tc_expr_set(expression, 11, 1)
        return builtins.int_id
    }
    kc_tc_expr_set(expression, 8, symbol)
    sk := TcSymbolKind(kc_tc_symbol(symbol, 0))
    declaration := kc_tc_symbol(symbol, 2)
    if (sk == TcSymbolKind.Constant || sk == TcSymbolKind.Global) && declaration != 0 {
        gv_check(declaration)
    }
    if tc_context(2) != 0 {
        kc_typecheck_parallel_use(symbol, expression)
    }
    procedure := tc_context(3)
    if sk == TcSymbolKind.Global && kc_tc_symbol(symbol, 6) != 0 && procedure != 0 && kc_tc_proc(procedure, 8) == 0 {
        kc_tc_global_use(procedure, symbol, expression)
    }
    part switch sk {
    case TcSymbolKind.Variable, TcSymbolKind.Parameter, TcSymbolKind.Global, TcSymbolKind.Constant:
        if tc_context(0) == 0 || kc_tc_symbol(symbol, 3) != 0 {
            kc_view_used(symbol, kc_sc_position(0, expression))
            kc_tc_symbol_set(symbol, 5, 1)
            if tc_context(1) != 0 && kc_tc_symbol(symbol, 4) != 0 {
                kc_tc_defer_read(symbol)
            }
        }
        if kc_tc_symbol(symbol, 4) != 0 && mv_symbol_moved(symbol) && tc_context(0) == 0 {
            moved := tc_text(5, symbol)
            moved_at := mv_symbol_line(symbol)
            if moved.len != 0 && moved_at == kc_tc_symbol(symbol, 9) {
                separator := 0
                for separator < moved.len && moved[separator] != '|' {
                    separator += 1
                }
                assert(separator < moved.len)
                tc_error(expression, (kc_english() ? "{name} was already moved {moved[separator + 1..]}. To keep using {name}, {moved[..separator]}" : "{name} уже забран {moved[separator + 1..]}; если {name} ещё нужен — {moved[..separator]}"))
            } else {
                tc_error(expression, (kc_english() ? "{name} was moved on line {moved_at}. Copy it with {name}.clone() before the move" : "{name} уже забран (строка {moved_at}) — после этого им пользоваться нельзя; копия до этого — {name}.clone()"))
            }
        }
        return kc_tc_symbol(symbol, 1)
    case TcSymbolKind.Procedure:
        selected := 0
        count := kc_tc_symbol(symbol, 7)
        for index in 0..count {
            candidate := kc_tc_item(2, symbol, index)
            if kc_tc_proc(candidate, 0) > 0 {
                candidate = kc_typecheck_context_instance(candidate, wanted, expression)
                if candidate == 0 {
                    continue
                }
            }
            fits := wanted == 0 || tc_kind(wanted) != TcTypeKind.Procedure
            if !fits {
                type_id := kc_ti_signature(candidate, -1)
                fits = type_id == wanted || (kc_tc_type(wanted, 10) != 0 && tc_proc_compatible(type_id, wanted))
            }
            if fits {
                if selected == 0 {
                    selected = candidate
                }
            }
        }
        first := count != 0 ? kc_tc_item(2, symbol, 0) : 0
        if count == 1 && kc_tc_proc(first, 0) > 0 && (wanted == 0 || tc_kind(wanted) != TcTypeKind.Procedure) {
            tc_error(expression, (kc_english() ? "{name} is generic. Specify a concrete function type, as in f: fun(int) -> int = {name}" : "{name} — обобщённая: укажите конкретный тип функции, например f: fun(int) -> int = {name}"))
            return builtins.int_id
        }
        if selected == 0 && count == 1 && kc_tc_proc(first, 0) == 0 {
            selected = first
        }
        if selected == 0 {
            if wanted == 0 {
                tc_error(expression, (kc_english() ? "{name} has multiple overloads. Specify a concrete function type" : "процедур {name} несколько — укажите конкретный тип функции"))
            } else {
                tc_error(expression, (kc_english() ? "no matching overload for {name}. Expected {tc_name(wanted)}" : "нет {name} такого вида: нужна {tc_name(wanted)}"))
            }
            return builtins.int_id
        }
        if count > 1 && (wanted == 0 || tc_kind(wanted) != TcTypeKind.Procedure) {
            signature := kc_ti_signature(selected, -1)
            tc_error(expression, (kc_english() ? "{name} has multiple overloads. Specify the type, as in f: {tc_name(signature)} = {name}" : "процедур {name} несколько — какая? Тип скажет: f: {tc_name(signature)} = {name}"))
            return builtins.int_id
        }
        tc_check_public_procedure(expression, selected)
        selected = tc_script_registry_context(expression, selected)
        kc_tc_expr_set(expression, 7, selected)
        return tc_procedure_value(expression, selected)
    case TcSymbolKind.Type:
        tc_error(expression, (kc_english() ? "{name} is a type, expected a value" : "{name} — тип, а не значение"))
    case TcSymbolKind.Module, TcSymbolKind.Package:
        what := sk == TcSymbolKind.Module ? (kc_english() ? "module" : "модуль") : (kc_english() ? "package" : "пакет")
        tc_error(expression, (kc_english() ? "{name} is a {what}. Access a member with {name}.name" : "{name} — {what}: {name}.что-то"))
    }
    return builtins.int_id
}

fun tc_check_index(expression, wanted: int) -> int {
    left := kc_tc_expr(expression, 3)
    right := kc_tc_expr(expression, 4)
    if kc_tc_expr(expression, 12) > 0 {
        tc_error(kc_tc_item(0, expression, 0), (kc_english() ? "x[a, b] supplies multiple type arguments, as in Pair[int, string]{{...}}. Use a single index for xs[i]" : "x[a, b] — так пишут только тип из нескольких: Pair[int, string]{{...}}; номер — один: xs[i]"))
    }
    if tc_expr_kind(right) == ExprKind.Range {
        part_type := tc_check_slice(expression)
        if wanted != 0 && kc_tc_type(wanted, 5) != 0 && tc_kind(part_type) == TcTypeKind.List &&
        kc_tc_type(part_type, 1) == kc_tc_type(wanted, 1) && kc_tc_type(kc_tc_expr(left, 2), 18) == 0 {
            kc_tc_expr_set(expression, 13, part_type)
            return wanted
        }
        return part_type
    }
    base := kc_typecheck_expr(left, 0)
    if tc_boxed(base) {
        base = tc_unbox(left)
    }
    loan := 0
    if kc_expression_has_effect(right) {
        loan = tc_string(base) ? kc_borrow_call_argument(left) : kc_borrow_address_argument(left)
    }
    kind := tc_kind(base)
    if kind == TcTypeKind.Map {
        key := kc_tc_type(base, 2)
        context := key == builtins.string_id ? builtins.text_view : key
        actual := kc_typecheck_expr(right, context)
        tc_used(right)
        if !(actual == key || tc_numeric_widen(actual, context) || (context == builtins.text_view && tc_string(actual))) {
            tc_error(right, (kc_english() ? "{tc_name(base)} requires a key of type {tc_name(key)}, got {tc_name(actual)}" : "ключ {tc_name(base)} — {tc_name(key)}, а здесь {tc_name(actual)}"))
        }
    } else if kind == TcTypeKind.Pool {
        required := ti_type(TcTypeKind.Handle, kc_tc_type(base, 1))
        actual := kc_typecheck_expr(right, required)
        tc_used(right)
        if actual != required && kc_tc_type(actual, 13) != required {
            tc_error(right, (kc_english() ? "expected a {tc_name(required)} handle, got {tc_name(actual)}" : "нужна ручка {tc_name(required)}, а здесь {tc_name(actual)}"))
        }
    } else if kind == TcTypeKind.Array && kc_tc_type(base, 9) != 0 {
        required := kc_tc_type(base, 9)
        actual := kc_typecheck_expr(right, required)
        tc_used(right)
        if actual != required {
            tc_error(right, (kc_english() ? "{tc_name(base)} requires an index of type {tc_name(required)}, got {tc_name(actual)}" : "индекс {tc_name(base)} — {tc_name(required)}, а здесь {tc_name(actual)}"))
        }
    } else {
        index_type := kc_typecheck_expr(right, builtins.int_id)
        tc_used(right)
        if !tc_integer(index_type) {
            tc_error(right, (kc_english() ? "expected an integer index, got {tc_name(index_type)}" : "индекс — целое число, а здесь {tc_name(index_type)}"))
        } else if kind == TcTypeKind.Array {
            if index := ce_integer(right) {
                if index < 0 || index >= kc_tc_type(base, 8) {
                    tc_error(right, (kc_english() ? "index {index} is outside array {tc_name(base)} (length {kc_tc_type(base, 8)})" : "индекс {index} за пределами массива {tc_name(base)} (длина {kc_tc_type(base, 8)})"))
                }
            }
        }
    }
    if loan != 0 {
        kc_view_used(loan, kc_sc_position(4, expression))
    }
    if kc_tc_type(base, 3) != 0 || kc_tc_type(base, 4) != 0 {
        if !tc_place(left) {
            tc_used(left)
        }
        if kc_tc_type(base, 3) != 0 {
            axis := kc_tc_type(base, 22)
            return axis != 0 ? axis : builtins.f32_id
        }
        return ti_vector(kc_tc_type(base, 4), false)
    }
    if kind == TcTypeKind.List || kind == TcTypeKind.Array || kind == TcTypeKind.Map || kind == TcTypeKind.Pool {
        if !tc_place(left) {
            tc_used(left)
        }
        return kc_tc_type(base, 1)
    }
    if kind == TcTypeKind.Str || kind == TcTypeKind.String {
        tc_used(left)
        return builtins.u8_id
    }
    if kind == TcTypeKind.Pointer {
        tc_need_unsafe(expression, (kc_english() ? "p[i] accesses memory through a pointer" : "p[i] — память по указателю"))
        if kc_tc_type(base, 1) == builtins.void_id {
            tc_error(expression, (kc_english() ? "cannot index ptr[void]. Convert it first with ptr[T](p)" : "ptr[void] не индексируется: сначала ptr[T](p)"))
        }
        return kc_tc_type(base, 1)
    }
    tc_error(expression, (kc_english() ? "cannot index {tc_name(base)}" : "{tc_name(base)} не индексируется"))
    return builtins.int_id
}

fun tc_check_conditional(expression, wanted: int) -> int {
    condition := kc_tc_expr(expression, 5)
    left := kc_tc_expr(expression, 3)
    right := kc_tc_expr(expression, 4)
    condition_type := kc_typecheck_expr(condition, builtins.bool_id)
    tc_used(condition)
    if condition_type != builtins.bool_id {
        tc_error(condition, (kc_english() ? "condition must be bool" : "условие должно быть bool"))
    }
    tc_set_context(4, tc_context(4) + 1)
    a := kc_typecheck_expr(left, wanted)
    b := kc_typecheck_expr(right, wanted != 0 ? wanted : a)
    if tc_literal(left) && !tc_literal(right) {
        a = kc_typecheck_expr(left, b)
    }
    tc_set_context(4, tc_context(4) - 1)
    if wanted != 0 && tc_kind(wanted) == TcTypeKind.Option && (a == wanted || b == wanted) &&
    tc_assignable(left, wanted) && tc_assignable(right, wanted) {
        return wanted
    }
    common := tc_widen_pair(left, right)
    if common != 0 {
        a = common
        b = common
    }
    if a != b {
        if (a == builtins.text_view && b == builtins.string_id) || (a == builtins.string_id && b == builtins.text_view) {
            if a == builtins.string_id {
                tc_used(left)
            }
            if b == builtins.string_id {
                tc_used(right)
            }
            return builtins.text_view
        }
        tc_error(expression, (kc_english() ? "branches return different types: {tc_name(a)} and {tc_name(b)}" : "ветки разного типа: {tc_name(a)} и {tc_name(b)}"))
    }
    return a
}

fun tc_switch_arm(expression, index: int) -> int {
    if kc_tc_expr(expression, 29) == 0 || kc_tc_choice(expression, index, 0) == 0 {
        return 0
    }
    kind := StmtKind(kc_tc_choice(expression, index, 1))
    if kind == StmtKind.Expression {
        return kc_tc_choice(expression, index, 2)
    }
    return kind == StmtKind.Assign && kc_tc_choice(expression, index, 3) == 1 ? kc_tc_choice(expression, index, 4) : 0
}

fun tc_literal_choice(expression: int) -> bool {
    kind := tc_expr_kind(expression)
    if kind == ExprKind.Switch {
        count := kc_tc_expr(expression, 28)
        for index in 0..count {
            if !tc_literal_choice(tc_switch_arm(expression, index)) {
                return false
            }
        }
        return count != 0
    }
    return kind == ExprKind.Conditional ? tc_literal_choice(kc_tc_expr(expression, 3)) && tc_literal_choice(kc_tc_expr(expression, 4)) : tc_literal(expression)
}

fun tc_specialize_choice(expression, wanted: int) {
    kind := tc_expr_kind(expression)
    if kind == ExprKind.Switch {
        for index in 0..kc_tc_expr(expression, 28) {
            tc_specialize_choice(tc_switch_arm(expression, index), wanted)
            kc_tc_expr_set(kc_tc_choice(expression, index, 5), 2, wanted)
        }
        kc_tc_choice_type(expression, wanted)
    } else if kind == ExprKind.Conditional {
        tc_specialize_choice(kc_tc_expr(expression, 3), wanted)
        tc_specialize_choice(kc_tc_expr(expression, 4), wanted)
        kc_tc_expr_set(expression, 2, wanted)
    } else {
        _ = kc_typecheck_expr(expression, wanted)
    }
}

fun tc_nilish(expression: int) -> bool {
    return tc_expr_kind(expression) == ExprKind.Nil || tc_expr_kind(expression) == ExprKind.None
}

fun tc_expr_name(expression: int) -> string {
    kind := tc_expr_kind(expression)
    part switch kind {
    case ExprKind.Ident:
        return tc_text(0, expression)
    case ExprKind.Field:
        return "{tc_expr_name(kc_tc_expr(expression, 3))}.{tc_text(0, expression)}"
    case ExprKind.OptionalField:
        return "{tc_expr_name(kc_tc_expr(expression, 3))}?.{tc_text(0, expression)}"
    case ExprKind.Index:
        return "{tc_expr_name(kc_tc_expr(expression, 3))}[...]"
    case ExprKind.Unbox:
        return tc_expr_name(kc_tc_expr(expression, 3))
    case ExprKind.Call:
        return "{tc_expr_name(kc_tc_expr(expression, 3))}(...)"
    }
    return (kc_english() ? "this is" : "это").clone()
}

fun tc_shift_count(type_id, expression: int) {
    if tc_context(13) == 0 || !tc_integer(type_id) {
        return
    }
    if count := ce_integer(expression) {
        width := kc_tc_type(type_id, 14)
        if count < 0 || count >= width {
            tc_error(expression, (kc_english() ? "shift count out of range 0..{width - 1}" : "сдвиг: число разрядов вне диапазона 0..{width - 1}"))
        }
    }
}

fun tc_check_binary(expression, wanted: int) -> int {
    op := LexKind(kc_tc_expr(expression, 1))
    left := kc_tc_expr(expression, 3)
    right := kc_tc_expr(expression, 4)
    boolean := builtins.bool_id
    if op == LexKind.AndAnd || op == LexKind.OrOr {
        a := kc_typecheck_expr(left, boolean)
        tc_set_context(4, tc_context(4) + 1)
        b := kc_typecheck_expr(right, boolean)
        tc_set_context(4, tc_context(4) - 1)
        tc_used(left)
        tc_used(right)
        if a != boolean || b != boolean {
            spelling := op == LexKind.AndAnd ? "&&" : "||"
            tc_error(expression, (kc_english() ? "'{spelling}' requires bool operands" : "«{spelling}» — для bool"))
        }
        return boolean
    }
    compare := op == LexKind.Eq || op == LexKind.Ne || op == LexKind.Lt || op == LexKind.Le || op == LexKind.Gt || op == LexKind.Ge
    equal := op == LexKind.Eq || op == LexKind.Ne
    if compare && (tc_nilish(left) || tc_nilish(right)) {
        literal := tc_nilish(left) ? left : right
        other := literal == left ? right : left
        type_id := kc_typecheck_expr(other, 0)
        tc_used(other)
        if !equal {
            name := tc_expr_kind(literal) == ExprKind.Nil ? "nil" : "none"
            tc_error(expression, (kc_english() ? "only == and != can compare {name}" : "с {name} сравнивают только на == и !="))
        }
        kc_tc_expr_set(literal, 2, type_id)
        if tc_expr_kind(literal) == ExprKind.Nil {
            if type_id != builtins.error_id {
                tc_error(expression, (kc_english() ? "nil can only be compared with err or union, got {tc_name(type_id)}" : "с nil сравнивают err или union, а здесь {tc_name(type_id)}"))
            }
        } else if tc_kind(type_id) != TcTypeKind.Option {
            tc_error(expression, (kc_english() ? "none can only be compared with T?, got {tc_name(type_id)}" : "с none сравнивают T?, а здесь {tc_name(type_id)}"))
        }
        kc_tc_expr_set(literal, 15, -1)
        return boolean
    }
    context := compare ? 0 : wanted
    a, b: int
    if op == LexKind.Shl || op == LexKind.Shr {
        a = kc_typecheck_expr(left, context)
        if tc_boxed(a) {
            a = tc_unbox(left)
        }
        b = kc_typecheck_expr(right, 0)
        if tc_boxed(b) {
            b = tc_unbox(right)
        }
        tc_used(left)
        tc_used(right)
        if !tc_integer(a) || !tc_integer(b) {
            tc_error(expression, (kc_english() ? "bit shifts require integers" : "сдвиг — для целых чисел"))
        }
        tc_shift_count(a, right)
        return a
    }
    if tc_literal(left) && !tc_literal(right) {
        b = kc_typecheck_expr(right, context)
        if tc_boxed(b) {
            b = tc_unbox(right)
        }
        a = kc_typecheck_expr(left, b)
    } else {
        a = kc_typecheck_expr(left, context)
        if tc_boxed(a) {
            a = tc_unbox(left)
        }
        loan := 0
        if kc_expression_has_effect(right) && kc_shares_memory(a) {
            if tc_auto_copy(a) && !kc_contains_view(a) {
                kc_snapshot_argument(left)
            } else {
                loan = kc_borrow_call_argument(left)
            }
        }
        b = kc_typecheck_expr(right, a)
        if loan != 0 {
            kc_view_used(loan, kc_sc_position(4, expression))
        }
        if tc_boxed(b) {
            b = tc_unbox(right)
        }
    }
    if a != b && tc_numeric(a) && tc_numeric(b) {
        lk := tc_expr_kind(left)
        rk := tc_expr_kind(right)
        if (lk == ExprKind.Conditional || lk == ExprKind.Switch) && tc_literal_choice(left) {
            tc_specialize_choice(left, b)
            a = b
        } else if (rk == ExprKind.Conditional || rk == ExprKind.Switch) && tc_literal_choice(right) {
            tc_specialize_choice(right, a)
            b = a
        }
    }
    tc_used(left)
    tc_used(right)
    if kc_tc_expr(left, 11) != 0 || kc_tc_expr(right, 11) != 0 {
        kc_tc_expr_set(expression, 11, 1)
        return compare ? boolean : a
    }
    ak := tc_kind(a)
    bk := tc_kind(b)
    if ak == TcTypeKind.Pointer && tc_integer(b) && (op == LexKind.Plus || op == LexKind.Minus) {
        tc_need_unsafe(expression, (kc_english() ? "p + n advances the address by n elements" : "p + n — адрес дальше на n элементов"))
        if kc_tc_type(a, 1) == builtins.void_id {
            tc_error(expression, (kc_english() ? "ptr[void] has no element size. For byte offsets use ptr[u8](p) + n" : "ptr[void] + n — на сколько байт? ptr[u8](p) + n"))
        }
        kc_tc_expr_set(expression, 30, 1)
        return a
    }
    if op == LexKind.KwIn {
        tc_error(expression, (kc_english() ? "'in' is only valid in for. Test membership with {tc_expr_name(right)}.has({tc_expr_name(left)})" : "«in» — только в for; есть ли в наборе — {tc_expr_name(right)}.has({tc_expr_name(left)})"))
        return boolean
    }
    if ak == TcTypeKind.Set || bk == TcTypeKind.Set {
        set := ak == TcTypeKind.Set ? a : b
        element := kc_tc_type(set, 1)
        one := b == element
        if a != set || !(b == set || one) {
            tc_error(expression, (kc_english() ? "{tc_name(set)} expects {tc_name(element)} or a set of the same type, got {tc_name(b)}" : "с {tc_name(set)} — {tc_name(element)} или такой же set, а здесь {tc_name(b)}"))
            return compare ? boolean : set
        }
        if compare {
            if !equal || one {
                tc_error(expression, (kc_english() ? "sets support == and != comparisons" : "set сравнивают на == и !="))
            }
            return boolean
        }
        if !(op == LexKind.Plus || op == LexKind.Minus || ((op == LexKind.Pipe || op == LexKind.Amp) && !one)) {
            tc_error(expression, (kc_english() ? "sets support + and - with a value or set, | for union and & for intersection" : "у set: + и - (значение или set), | (объединение), & (общее)"))
        }
        return set
    }
    if kc_tc_type(a, 5) != 0 || kc_tc_type(b, 5) != 0 {
        packet := kc_tc_type(a, 5) != 0 ? a : b
        element := kc_tc_type(packet, 1)
        if tc_literal(left) && kc_tc_type(a, 5) == 0 {
            a = kc_typecheck_expr(left, element)
        }
        if tc_literal(right) && kc_tc_type(b, 5) == 0 {
            b = kc_typecheck_expr(right, element)
        }
        scalar := (a == element && b == packet) || (b == element && a == packet)
        if a != b && !scalar {
            tc_error(expression, (kc_english() ? "{tc_name(packet)} expects the same vector type or {tc_name(element)}, got {tc_name(a)} and {tc_name(b)}" : "с {tc_name(packet)} — такой же пакет или {tc_name(element)}, а здесь {tc_name(a)} и {tc_name(b)}"))
            return compare ? ti_mask(packet) : packet
        }
        arithmetic := op == LexKind.Plus || op == LexKind.Minus || op == LexKind.Star || op == LexKind.Slash
        bitwise := tc_kind(element) == TcTypeKind.Int && (op == LexKind.Amp || op == LexKind.Pipe || op == LexKind.Caret || op == LexKind.Percent)
        if !compare && !arithmetic && !bitwise {
            tc_error(expression, (kc_english() ? "SIMD supports + - * / and comparisons, plus & | ^ % for integers" : "simd: + - * /, сравнения; у целых ещё & | ^ %"))
        }
        return compare ? ti_mask(packet) : packet
    }
    if kc_tc_type(a, 4) != 0 || kc_tc_type(b, 4) != 0 || kc_tc_type(a, 6) != 0 || kc_tc_type(b, 6) != 0 {
        if tc_kind(a) == TcTypeKind.Float && tc_literal(left) {
            a = kc_typecheck_expr(left, builtins.f32_id)
        }
        if tc_kind(b) == TcTypeKind.Float && tc_literal(right) {
            b = kc_typecheck_expr(right, builtins.f32_id)
        }
        if tc_integer(a) && tc_literal(left) {
            a = kc_typecheck_expr(left, builtins.f32_id)
        }
        if tc_integer(b) && tc_literal(right) {
            b = kc_typecheck_expr(right, builtins.f32_id)
        }
        matrix := kc_tc_type(a, 4) != 0 || kc_tc_type(a, 6) != 0 ? a : b
        quaternion := kc_tc_type(matrix, 6) != 0
        by := quaternion ? "quat, vec3" : tc_name(ti_vector(kc_tc_type(matrix, 4), false))
        if compare {
            if !equal || a != b {
                tc_error(expression, (kc_english() ? "compare {tc_name(matrix)} with {tc_name(matrix)} using == or !=" : "{tc_name(matrix)} сравнивают на == и != с {tc_name(matrix)}"))
            }
            return boolean
        }
        if op == LexKind.Star {
            if a == matrix && b == matrix {
                return matrix
            }
            if a == matrix && kc_tc_type(b, 3) != 0 && (quaternion ? kc_tc_type(b, 3) == 3 : kc_tc_type(b, 3) == kc_tc_type(matrix, 4)) {
                return b
            }
            if (a == matrix && b == builtins.f32_id) || (a == builtins.f32_id && b == matrix) {
                return matrix
            }
            tc_error(expression, (kc_english() ? "multiply {tc_name(matrix)} by {tc_name(matrix)}, {by} or f32, got {tc_name(a)} * {tc_name(b)}" : "{tc_name(matrix)} умножают на {tc_name(matrix)}, {by} или f32, а здесь {tc_name(a)} * {tc_name(b)}"))
            return matrix
        }
        if op == LexKind.Slash {
            if a != matrix || b != builtins.f32_id {
                tc_error(expression, (kc_english() ? "{tc_name(matrix)} can only be divided by a scalar, as in m / 2" : "{tc_name(matrix)} делят только на число: m / 2"))
            }
            return matrix
        }
        if op == LexKind.Plus || op == LexKind.Minus {
            if a != b {
                tc_error(expression, (kc_english() ? "adding to or subtracting from {tc_name(matrix)} requires {tc_name(matrix)}, got {tc_name(a)} and {tc_name(b)}" : "к {tc_name(matrix)} прибавляют (и отнимают) {tc_name(matrix)}, а здесь {tc_name(a)} и {tc_name(b)}"))
            }
            return matrix
        }
        tc_error(expression, (kc_english() ? "{tc_name(matrix)} supports multiplication by {tc_name(matrix)}, {by} or f32, addition, subtraction and division by f32" : "у {tc_name(matrix)}: * (на {tc_name(matrix)}, {by}, f32), + -, / f32"))
        return matrix
    }
    if kc_tc_type(a, 3) != 0 || kc_tc_type(b, 3) != 0 {
        vector := kc_tc_type(a, 3) != 0 ? a : b
        axis := kc_tc_type(vector, 22)
        if axis == 0 {
            axis = builtins.f32_id
        }
        if (tc_kind(a) == TcTypeKind.Float || tc_integer(a)) && tc_literal(left) {
            a = kc_typecheck_expr(left, axis)
        }
        if (tc_kind(b) == TcTypeKind.Float || tc_integer(b)) && tc_literal(right) {
            b = kc_typecheck_expr(right, axis)
        }
        scalar := (a == axis && kc_tc_type(b, 3) != 0) || (b == axis && kc_tc_type(a, 3) != 0)
        if !(a == b || scalar) {
            tc_error(expression, (kc_english() ? "{tc_name(vector)} expects {tc_name(vector)} or {tc_name(axis)}, got {tc_name(a)} and {tc_name(b)}" : "с {tc_name(vector)} — {tc_name(vector)} или {tc_name(axis)}, а здесь {tc_name(a)} и {tc_name(b)}"))
            return compare ? boolean : vector
        }
        if compare {
            if !equal || scalar {
                tc_error(expression, (kc_english() ? "vectors support == and !=. Compare lengths with length(a) < length(b)" : "векторы сравнивают на == и != (длины — length(a) < length(b))"))
            }
            return boolean
        }
        if !(op == LexKind.Plus || op == LexKind.Minus || op == LexKind.Star || op == LexKind.Slash) {
            tc_error(expression, (kc_english() ? "vectors support + - * /" : "у векторов: + - * /"))
        } else if scalar && (op == LexKind.Plus || op == LexKind.Minus) {
            tc_error(expression, (kc_english() ? "add another vector, as in v + {tc_name(vector)}{{...}}" : "к вектору прибавляют вектор: v + {tc_name(vector)}{{...}}"))
        } else if scalar && op == LexKind.Slash && a == axis {
            tc_error(expression, (kc_english() ? "divide a vector by a scalar, as in v / 2" : "делят вектор на число: v / 2, а не 2 / v"))
        }
        return vector
    }
    if a == b && tc_half(a) {
        tc_widen(left, builtins.f32_id)
        tc_widen(right, builtins.f32_id)
    }
    common := tc_widen_pair(left, right)
    if common != 0 {
        a = common
        b = common
    }
    if compare {
        if tc_string(a) && tc_string(b) {
            return boolean
        }
        ak = tc_kind(a)
        if equal && ti_unview(a) == ti_unview(b) &&
        (ak == TcTypeKind.List || ak == TcTypeKind.Array || ak == TcTypeKind.Option || ak == TcTypeKind.Result || ak == TcTypeKind.Struct || ak == TcTypeKind.Union) && tc_value_equality(a) {
            tc_require_equality(a)
            return boolean
        }
        if a != b {
            tc_error(expression, (kc_english() ? "cannot compare values of different types: {tc_name(a)} and {tc_name(b)}" : "сравниваются разные типы: {tc_name(a)} и {tc_name(b)}"))
            return boolean
        }
        valid := tc_numeric(a) || ak == TcTypeKind.Enum || (equal && (a == boolean || ak == TcTypeKind.Pointer || ak == TcTypeKind.Handle ||
            ((ak == TcTypeKind.Struct || ak == TcTypeKind.Union) && tc_plain_value(a))))
        if !valid && ak == TcTypeKind.Struct && equal {
            tc_error(expression, (kc_english() ? "{tc_name(a)} does not support this comparison. Compare the relevant fields individually" : "{tc_name(a)} так не сравнивается: == — у структур из чисел, векторов, перечислений (здесь есть строка, список или другое своё — сравните нужные поля)"))
        } else if !valid && ak == TcTypeKind.Struct {
            tc_error(expression, (kc_english() ? "{tc_name(a)} only supports == and !=" : "{tc_name(a)} сравнивают только на == и !="))
        } else if !valid {
            tc_error(expression, (kc_english() ? "{tc_name(a)} does not support this comparison" : "{tc_name(a)} так не сравнивается"))
        }
        return boolean
    }
    if tc_string(a) || tc_string(b) {
        tc_error(expression, (kc_english() ? "concatenating strings with '+' would allocate implicitly. Use \"{{a}}{{b}}\" or s.push(x)" : "строки не складываются через «+»: это скрытое выделение памяти; \"{{a}}{{b}}\" или s.push(x)"))
        return a
    }
    if a != b {
        tc_error(expression, (kc_english() ? "types differ: {tc_name(a)} and {tc_name(b)}. Convert explicitly with int(x), f32(x), etc." : "разные типы: {tc_name(a)} и {tc_name(b)} (приведение — int(x), f32(x) ...)"))
        return a
    }
    part switch op {
    case LexKind.Plus, LexKind.Minus, LexKind.Star, LexKind.Slash:
        if !tc_numeric(a) {
            tc_error(expression, (kc_english() ? "arithmetic requires numbers, got {tc_name(a)}" : "арифметика — для чисел, а здесь {tc_name(a)}"))
        }
    case LexKind.Percent, LexKind.Amp, LexKind.Pipe, LexKind.Caret, LexKind.Shl, LexKind.Shr:
        if !tc_integer(a) {
            tc_error(expression, (kc_english() ? "this operation requires integers, got {tc_name(a)}" : "эта операция — для целых, а здесь {tc_name(a)}"))
        }
    case LexKind.PlusWrap, LexKind.MinusWrap, LexKind.StarWrap:
        if !tc_integer(a) {
            spelling := op == LexKind.PlusWrap ? "+%" : op == LexKind.MinusWrap ? "-%" : "*%"
            suffix := tc_numeric(a) ? (kc_english() ? " (use +, - or * for floating point)" : " (у дробных переполнения нет: просто +, -, *)") : ""
            tc_error(expression, (kc_english() ? "{spelling} wraps integers, got {tc_name(a)}{suffix}" : "{spelling} — по кругу, для целых, а здесь {tc_name(a)}{suffix}"))
        }
    }
    if (op == LexKind.Slash || op == LexKind.Percent) && tc_integer(a) {
        if divisor := ce_integer(right) {
            if divisor == 0 {
                tc_error(expression, (kc_english() ? "division by zero" : "деление на ноль"))
            } else if divisor == -1 && tc_context(13) != 0 && op == LexKind.Slash && kc_tc_type(a, 7) != 0 {
                if dividend := ce_integer(left) {
                    if dividend == -ce_signed_high(kc_tc_type(a, 14)) - 1 {
                        tc_error(expression, (kc_english() ? "overflow in MIN / -1" : "переполнение при делении MIN / -1"))
                    }
                }
            }
        }
    }
    return a
}

fun tc_check_group(expression: int) -> int {
    _ = tc_hoist(expression, "group")
    saved := tc_context(6)
    group := kc_tc_group_new()
    id := tc_context(7) + 1
    tc_set_context(7, id)
    _ = kc_tc_group(group, 0, id, true)
    _ = kc_tc_group(group, 1, tc_context(8), true)
    kc_tc_expr_set(expression, 27, id)
    tc_set_context(9, 1)
    timeout := kc_tc_expr(expression, 3)
    if timeout != 0 {
        type_id := kc_typecheck_expr(timeout, builtins.f64_id)
        tc_used(timeout)
        if kc_tc_expr(timeout, 11) == 0 && !tc_numeric(type_id) {
            tc_error(timeout, (kc_english() ? "group(timeout: seconds) expects a number, got {tc_name(type_id)}" : "group(timeout: секунды) — числом, а здесь {tc_name(type_id)}"))
        }
    }
    tc_set_context(6, group)
    kc_tc_scope(true)
    kc_check_block(kc_tc_expr(expression, 16))
    kc_tc_scope(false)
    tc_set_context(6, saved)
    if kc_tc_group(group, 2, 0, false) != 0 {
        tc_method_wait(expression, "group")
    }
    return kc_tc_group(group, 3, 0, false) != 0 ? ti_type(TcTypeKind.Result, builtins.void_id, builtins.string_id) : builtins.void_id
}

// Names are compared by Unicode scalar values. A transposition is one edit,
// and long names deliberately fall outside the suggestion distance.
fun tc_is_arrow(expression: int) -> bool {
    return expression != 0 && tc_expr_kind(expression) == ExprKind.Procedure && kc_tc_expr(expression, 7) != 0 && kc_tc_proc(kc_tc_expr(expression, 7), 12) != 0
}

fun tc_arrow_type(procedure: int) -> int = kc_ti_signature(procedure, kc_tc_proc(procedure, 6) - kc_tc_proc(procedure, 2))

fun tc_check_arrow(expression, wanted: int, infer_result: bool) -> int {
    if wanted == 0 || tc_kind(wanted) != TcTypeKind.Procedure || kc_tc_type(wanted, 10) != 0 {
        tc_error(expression, (kc_english() ? "specify a function type for the lambda's variable or parameter, as in fun(...)" : "для лямбды нужен тип функции: укажите тип переменной или параметра fun(...)"))
        return builtins.int_id
    }
    signature := kc_tc_type(wanted, 15)
    original := kc_tc_expr(expression, 7)
    if kc_tc_proc(original, 6) - kc_tc_proc(original, 2) != kc_tc_proc(signature, 6) {
        tc_error(expression, (kc_english() ? "lambda expects {kc_tc_proc(signature, 6)} parameters, got {kc_tc_proc(original, 6)}" : "лямбда: нужно параметров {kc_tc_proc(signature, 6)}, а здесь {kc_tc_proc(original, 6)}"))
        return wanted
    }
    if kc_tc_proc(original, 10) != 0 {
        return tc_arrow_type(original)
    }
    procedure := syntax_procedure(original)
    kc_tc_expr_set(expression, 7, procedure)
    kc_tc_proc_set(procedure, 4, tc_context(12))
    kc_tc_proc_set(procedure, 7, tc_context(23) + 1)
    ci_lambda(procedure)
    result := kc_tc_proc(signature, 1)
    kc_tc_proc_set(procedure, 1, result)
    kc_tc_proc_set(procedure, 16, infer_result ? 1 : 0)
    kc_tc_proc_set(procedure, 13, tc_context(19))
    current := tc_context(3)
    kc_tc_proc_set(procedure, 18, current != 0 ? kc_tc_proc(current, 18) : 0)
    kc_tc_proc_set(procedure, 15, current != 0 && kc_tc_proc(current, 12) != 0 ? current : 0)
    if !infer_result && kc_contains_view(result) {
        tc_error(expression, (kc_english() ? "a lambda cannot return a borrow. Return a copy" : "лямбда не может вернуть заимствованный вид: верните копию"))
    }
    for index in 0..kc_tc_proc(procedure, 6) {
        kc_tc_parameter_set(procedure, index, 0, kc_tc_parameter(signature, index, 0))
        kc_tc_parameter_set(procedure, index, 1, kc_tc_parameter(signature, index, 1))
    }
    if tc_kind(result) == TcTypeKind.Result && kc_tc_type(result, 1) == builtins.void_id &&
    (kc_tc_proc(procedure, 19) == 0 || kc_tc_proc(procedure, 20) != int(StmtKind.Return)) {
        tc_proc_return_ok(procedure)
    }
    kc_tc_proc_append(procedure)
    ce_check_body(procedure)
    if infer_result && (kc_tc_proc(procedure, 16) != 0 || kc_tc_proc(procedure, 1) == builtins.void_id) {
        tc_error(expression, (kc_english() ? "a lambda needs a return value to infer its result type" : "лямбда должна вернуть значение для вывода типа результата"))
        kc_tc_proc_set(procedure, 16, 0)
        kc_tc_proc_set(procedure, 1, builtins.int_id)
    }
    kc_tc_proc_set(procedure, 13, 0)
    kc_tc_proc_set(procedure, 14, 0)
    kc_tc_proc_set(procedure, 15, 0)
    if kc_tc_proc(procedure, 2) != 0 && kc_tc_expr(expression, 10) == 0 {
        tc_error(expression, (kc_english() ? "a lambda capturing {tc_text(4, kc_tc_item(3, procedure, 0))} is only valid as a direct function argument" : "лямбда с захватом {tc_text(4, kc_tc_item(3, procedure, 0))} допустима только как непосредственный аргумент функции"))
    }
    return tc_arrow_type(procedure)
}

// A checked constant already holds decoded bytes. Its use sites must
// never interpret those bytes as a second interpolation expression.
fun tc_interpolated(expression: int) -> bool {
    if kc_tc_expr(expression, 9) != 0 || kc_tc_expr(expression, 43) != 0 {
        return false
    }
    value := tc_text(2, expression)
    at := 0
    escaped := false
    for at < value.len {
        byte := value[at]
        if (byte == '{' || byte == '}') && at + 1 < value.len && value[at + 1] == byte {
            escaped = true
            at += 2
            continue
        }
        if byte == '{' {
            return true
        }
        at += 1
    }
    kc_tc_expr_set(expression, 43, 1)
    if !escaped {
        return false
    }
    result: string
    result.reserve(value.len)
    at = 0
    for at < value.len {
        byte := value[at]
        result.push(byte)
        if (byte == '{' || byte == '}') && at + 1 < value.len && value[at + 1] == byte {
            at += 1
        }
        at += 1
    }
    kc_tc_expr_text(expression, tc_native_text(&result))
    return false
}

fun tc_has_float(expression: int) -> bool {
    return expression != 0 && (tc_expr_kind(expression) == ExprKind.Float || tc_has_float(kc_tc_expr(expression, 3)) || tc_has_float(kc_tc_expr(expression, 4)))
}

fun tc_enum_checked(type_id: int) -> bool {
    owner := kc_tc_type(type_id, 24)
    return tc_kind(type_id) == TcTypeKind.Enum && owner != 0 && !kc_tc_binding_package(owner) && kc_tc_type(type_id, 11) > 0
}

// The 64-bit payload stores bits. Compare the original number, including its
// sign, before converting it to the storage width of the enumeration.
fun tc_enum_member(target, source, value: int) -> bool {
    if value < 0 && kc_tc_type(target, 7) != kc_tc_type(source, 7) {
        return false
    }
    if kc_tc_type(target, 33) == 0 {
        return value >= 0 && value < kc_tc_type(target, 11)
    }
    for index in 0..kc_tc_type(target, 34) {
        if kc_tc_item(7, target, index) == value {
            return true
        }
    }
    return false
}

fun tc_check_convert(expression, target: int) -> int {
    tc_set_call_kind(expression, CallKind.Convert)
    if kc_tc_expr(expression, 12) != 1 {
        name := tc_name(target)
        tc_error(expression, tc_kind(target) == TcTypeKind.Pointer ? (kc_english() ? "({name})(x) takes one argument" : "({name})(x): один аргумент") : (kc_english() ? "{name}(x) takes one argument" : "{name}(x): один аргумент"))
        return target
    }
    argument := kc_tc_item(0, expression, 0)
    fractional := tc_literal(argument) && tc_has_float(argument)
    wanted := tc_numeric(target) && !(tc_integer(target) && fractional) ? target : 0
    // An explicit narrowing conversion may intentionally produce infinity.
    // Type its operand at full precision if it does not fit directly.
    if tc_kind(target) == TcTypeKind.Float && kc_tc_type(target, 14) < 64 && tc_literal(argument) {
        number := argument
        for tc_expr_kind(number) == ExprKind.Unary {
            number = kc_tc_expr(number, 3)
        }
        if (tc_expr_kind(number) == ExprKind.Integer || tc_expr_kind(number) == ExprKind.Float) && tc_float_overflow(number, target) {
            wanted = builtins.f64_id
        }
    }
    source := kc_typecheck_expr(argument, wanted)
    kc_use_value(argument, target == source && target != builtins.string_id)
    from := tc_kind(source)
    to := tc_kind(target)
    valid := false
    if tc_numeric(target) && (tc_numeric(source) || from == TcTypeKind.Enum || source == builtins.bool_id) {
        valid = true
    }
    else if to == TcTypeKind.Enum && tc_integer(source) {
        valid = true
        if tc_enum_checked(target) {
            if value := ce_integer(argument) {
                if !tc_enum_member(target, source, value) {
                    number := kc_tc_type(source, 7) == 0 ? "{value as u64}" : "{value}"
                    if kc_tc_type(target, 33) != 0 {
                        tc_error(argument, (kc_english() ? "{tc_name(target)} has no variant with numeric value {number}" : "в {tc_name(target)} нет значения с числом {number}"))
                    } else {
                        tc_error(argument, (kc_english() ? "{tc_name(target)} has no variant {number}. There are {kc_tc_type(target, 11)} variants numbered 0 through {kc_tc_type(target, 11) - 1}" : "в {tc_name(target)} нет значения {number}: их {kc_tc_type(target, 11)}, от 0 до {kc_tc_type(target, 11) - 1}"))
                    }
                }
            }
        }
    } else if target == builtins.text_view && tc_string(source) {
        valid = true
    }
    else if target == builtins.text_view && source == ti_type(TcTypeKind.Pointer, builtins.u8_id) {
        tc_need_unsafe(expression, (kc_english() ? "string(p) reads a null-terminated C string" : "string(p) — строка C (до нулевого байта)"))
        valid = true
    } else if target == builtins.string_id && tc_string(source) {
        valid = true
    }
    else if target == source {
        valid = true
    }
    else if (to == TcTypeKind.Pointer && tc_integer(source)) || (tc_integer(target) && from == TcTypeKind.Pointer) {
        tc_need_unsafe(expression, (kc_english() ? "pointer/integer conversion interprets the address as a number (alignment and offsets)" : "указатель и число друг в друга — адрес как число (выравнивание, смещения)"))
        valid = true
    } else if (kc_tc_type(target, 13) != 0 && kc_tc_type(target, 13) == source) || (kc_tc_type(source, 13) != 0 && kc_tc_type(source, 13) == target) {
        valid = true
    }
    else if to == TcTypeKind.Pointer && from == TcTypeKind.Pointer {
        tc_need_unsafe(expression, (kc_english() ? "ptr[T](p) reinterprets the same address as a different type" : "ptr[T](p) — другой тип по тому же адресу"))
        valid = true
    } else if target == builtins.text_view && from == TcTypeKind.Array && tc_kind(kc_tc_type(source, 1)) == TcTypeKind.Int && kc_tc_type(kc_tc_type(source, 1), 14) == 8 {
        valid = true
    }
    else if (to == TcTypeKind.Procedure && from == TcTypeKind.Pointer) || (to == TcTypeKind.Pointer && from == TcTypeKind.Procedure) {
        tc_need_unsafe(expression, (kc_english() ? "fun(...)(p) calls a C function by address. Check its signature" : "fun(...)(p) — функция C по адресу (её параметры — на совести того, кто приводит)"))
        valid = true
    } else if to == TcTypeKind.Pointer && (tc_string(source) || (from == TcTypeKind.List && kc_tc_type(source, 18) == 0)) {
        tc_need_unsafe(expression, (kc_english() ? "ptr[T](s) passes the address of the string or list data to C without a length" : "ptr[T](s) — где лежат байты строки (списка): C получит адрес без длины"))
        valid = true
    }
    if !valid {
        tc_error(expression, (kc_english() ? "cannot convert {tc_name(source)} to {tc_name(target)}" : "{tc_name(source)} нельзя привести к {tc_name(target)}"))
    }
    return target
}

fun tc_script_registry_context(expression, procedure: int) -> int {
    result := kc_tc_proc(procedure, 1)
    owner := kc_tc_proc(procedure, 4)
    if owner == 0 || !kc_tc_engine_package(owner) || tc_text(6, procedure) != "scripts" || kc_tc_proc(procedure, 3) == 0 || kc_tc_proc(procedure, 5) != 0 ||
    kc_tc_proc(procedure, 0) != 0 || kc_tc_proc(procedure, 6) != 0 || result == 0 || tc_kind(result) != TcTypeKind.List {return procedure}
    element := kc_tc_type(result, 1)
    if tc_kind(element) != TcTypeKind.Struct || kc_tc_type(element, 24) != owner || kc_tc_type(element, 25) == 0 || tc_text(16, element) != "Script" {
        return procedure
    }
    for index in 0..tc_context(26) {
        if kc_tc_registry(index, 0) == tc_context(12) {
            return kc_tc_registry(index, 1)
        }
    }
    return sr_factory(expression, result)
}

struct TcFormatSpec {
    width: int
    left, zero: bool
    precision: int
    base: u8
    valid: bool
}

fun tc_parse_spec(text: &string) -> TcFormatSpec {
    result: TcFormatSpec
    result.precision = -1
    if text.len == 0 {
        return result
    }
    at := 0
    if text[at] == '-' {
        result.left = true
        at += 1
    }
    if at < text.len && text[at] == '0' {
        result.zero = true
        at += 1
    }
    overflow := false
    for at < text.len && text[at] >= '0' && text[at] <= '9' {
        if result.width < 1000 {
            result.width = result.width * 10 + int(text[at] - '0')
        }
        else {
            overflow = true
        }
        at += 1
    }
    if at < text.len && text[at] == '.' {
        at += 1
        if at == text.len || text[at] < '0' || text[at] > '9' {
            return result
        }
        result.precision = 0
        for at < text.len && text[at] >= '0' && text[at] <= '9' {
            if result.precision < 100 {
                result.precision = result.precision * 10 + int(text[at] - '0')
            }
            else {
                overflow = true
            }
            at += 1
        }
    }
    if at < text.len && (text[at] == 'x' || text[at] == 'X' || text[at] == 'b' || text[at] == 'o') {
        result.base = text[at]
        at += 1
    }
    result.valid = !overflow && at == text.len && result.width < 1000 && result.precision < 100
    return result
}

fun tc_format_space(byte: u8) -> bool = byte == ' ' || byte == '\t' || byte == '\n' || byte == '\r' || byte == 11 || byte == 12

fun tc_spec_colon(text: &string) -> int {
    depth := 0
    questions := 0
    colons := 0
    found := -1
    at := 0
    for at < text.len {
        byte := text[at]
        if byte == '"' || byte == '\'' {
            at += 1
            for at < text.len && text[at] != byte {
                if text[at] == '\\' && at + 1 < text.len {
                    at += 1
                }
                at += 1
            }
            if at == text.len {
                break
            }
        } else if byte == '(' || byte == '[' || byte == '{' {
            depth += 1
        }
        else if byte == ')' || byte == ']' || byte == '}' {
            depth -= 1
        }
        else if depth == 0 && byte == '?' && at > 0 && tc_format_space(text[at - 1]) && (at + 1 == text.len || text[at + 1] != '.') {
            questions += 1
        }
        else if depth == 0 && byte == ':' {
            if questions > colons {
                colons += 1
                at += 1
                continue
            }
            if tc_parse_spec(text[at + 1..]).valid {
                found = at
            }
        }
        at += 1
    }
    return found
}

fun tc_aggregate_format(type_id: int) -> bool {
    switch tc_kind(type_id) {
    case TcTypeKind.Struct:
        return !tc_algebra(type_id)
    case TcTypeKind.List, TcTypeKind.Array, TcTypeKind.Map, TcTypeKind.Option, TcTypeKind.Result, TcTypeKind.Tuple, TcTypeKind.Union, TcTypeKind.Pool, TcTypeKind.Atomic:
        return true
    default:
        return false
    }
}

fun tc_note_print_type(type_id, owner: int) {
    key := cp_printer(type_id, owner)
    if tc_printer_seen.has(&key) {
        return
    }
    tc_printer_seen[key] = true
    switch tc_kind(type_id) {
    case TcTypeKind.Result:
        if kc_tc_type(type_id, 1) != builtins.void_id {
            tc_note_print_type(kc_tc_type(type_id, 1), owner)
        }
        tc_note_print_type(kc_tc_type(type_id, 2), owner)
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        if !tc_algebra(type_id) {
            for index in 0..kc_tc_type(type_id, 23) {
                if kc_typecheck_seen(kc_tc_type(type_id, 24), kc_tc_field(type_id, index, 1) != 0, owner) {
                    tc_note_print_type(kc_tc_field(type_id, index, 0), owner)
                }
            }
        }
    case TcTypeKind.List, TcTypeKind.Array, TcTypeKind.Option, TcTypeKind.View, TcTypeKind.Box, TcTypeKind.Atomic, TcTypeKind.Shared:
        tc_note_print_type(kc_tc_type(type_id, 1), owner)
    case TcTypeKind.Map:
        tc_note_print_type(kc_tc_type(type_id, 2), owner)
        tc_note_print_type(kc_tc_type(type_id, 1), owner)
    case TcTypeKind.Union:
        for index in 0..kc_tc_type(type_id, 19) {
            tc_note_print_type(kc_tc_item(6, type_id, index), owner)
        }
    default:
    }
    tc_printers.push(ValuePrinter{type_id: type_id, owner: owner})
}

fun tc_check_print_value(expression: int) -> int {
    callee := kc_tc_expr(expression, 3)
    if tc_expr_kind(expression) == ExprKind.Call && callee != 0 && tc_expr_kind(callee) == ExprKind.Field && tc_text(0, callee) == "get" {
        kc_tc_expr_set(expression, 38, 1)
    }
    type_id := kc_typecheck_expr(expression, 0)
    if tc_boxed(type_id) {
        type_id = tc_unbox(expression)
    }
    tc_used(expression)
    return type_id
}

fun tc_check_format_args(expression: int) {
    count := kc_tc_expr(expression, 12)
    if count == 1 && tc_expr_kind(kc_tc_item(0, expression, 0)) != ExprKind.String {
        argument := kc_tc_item(0, expression, 0)
        literal := ast_like(ExprKind.String, argument)
        kc_tc_expr_text(literal, tc_native_text("{{}}"))
        _ = kc_tc_format_storage(3, expression, literal)
        _ = kc_tc_format_storage(1, expression, argument)
        count += 1
    }
    if count == 0 || tc_expr_kind(kc_tc_item(0, expression, 0)) != ExprKind.String {
        tc_error(expression, (kc_english() ? "start with a quoted format string \"x = {{x}}\" or pass one value to fmt.println(x)" : "первым — строка формата в кавычках: \"x = {{x}}\" (или одно значение: fmt.println(x))"))
        for index in 0..count {
            _ = kc_typecheck_expr(kc_tc_item(0, expression, index), 0)
        }
        return
    }
    literal := kc_tc_item(0, expression, 0)
    kc_tc_expr_set(literal, 9, 1)
    _ = kc_typecheck_expr(literal, builtins.text_view)
    source := tc_text(2, literal)
    text: string
    arguments: list[int] = {literal}
    specs: list[string] = {""}
    given := 1
    at := 0
    for at < source.len {
        byte := source[at]
        if (byte == '{' || byte == '}') && at + 1 < source.len && source[at + 1] == byte {
            text.push(byte)
            text.push(byte)
            at += 2
            continue
        }
        if byte != '{' {
            text.push(byte)
            at += 1
            continue
        }
        end := -1
        depth := 0
        for index in at + 1..source.len {
            if source[index] == '{' {
                depth += 1
            }
            if source[index] == '}' {
                if depth == 0 {
                    end = index - at - 1
                    break
                }
                depth -= 1
            }
        }
        if end < 0 {
            tc_error(literal, (kc_english() ? "unmatched '{{' in format string. Escape it with '{{{{'" : "в строке формата «{{» без «}}» (сама скобка — «{{{{»)"))
            break
        }
        inner := source[at + 1..at + 1 + end].clone()
        spec: string
        colon := tc_spec_colon(&inner)
        if colon >= 0 {
            spec = inner[colon + 1..].clone()
            inner = inner[..colon].clone()
        }
        specs.push(spec.clone())
        empty := true
        for index in 0..inner.len {
            if !tc_format_space(inner[index]) {
                empty = false
                break
            }
        }
        if empty {
            if given < count {
                arguments.push(kc_tc_item(0, expression, given))
            }
            given += 1
        } else {
            columns := 2
            for _ in &source[..at] {
                columns += 1
            }
            argument := kc_tc_parse_embedded(tc_native_text(&inner), literal, columns)
            number := tc_expr_kind(argument) == ExprKind.Unary && LexKind(kc_tc_expr(argument, 1)) == LexKind.Minus ? kc_tc_expr(argument, 3) : argument
            spelling := number != 0 ? tc_text(2, number) : ""
            if number != 0 && (tc_expr_kind(number) == ExprKind.Integer || tc_expr_kind(number) == ExprKind.Float) && !(spelling.len != 0 && spelling[0] == '\'') && spec.len == 0 {
                tc_error(argument, (kc_english() ? "{{{inner}}} contains only a number. Use {{{{{inner}}}}} for literal braces or a raw regex r\"…\" to preserve \\d{{4}}" : "{{{inner}}} — одно число, подставлять нечего: скобки как текст — {{{{{inner}}}}}, регулярное выражение — r\"…\" (\\d{{4}} в нём — как написано)"))
            }
            arguments.push(argument)
        }
        text.push("{{}}")
        at += end + 2
    }
    if given != count {
        tc_error(expression, (kc_english() ? "format string has {given - 1} placeholders but got {count - 1} values" : "в строке формата {{}} {given - 1}, а значений {count - 1}"))
    }
    kc_tc_expr_text(literal, tc_native_text(&text))
    _ = kc_tc_format_storage(0, expression, 0)
    for index in 0..arguments.len {
        _ = kc_tc_format_storage(1, expression, arguments[index])
        _ = kc_tc_format_storage(2, expression, tc_native_text(index < specs.len ? specs[index] : ""))
    }
    for index in 1..arguments.len {
        argument := arguments[index]
        type_id := tc_check_print_value(argument)
        kind := tc_kind(type_id)
        printable := tc_numeric(type_id) || type_id == builtins.bool_id || tc_string(type_id) || kind == TcTypeKind.Enum || type_id == builtins.error_id || kind == TcTypeKind.Handle || kind == TcTypeKind.Set || tc_algebra(type_id)
        if tc_aggregate_format(type_id) {
            tc_note_print_type(type_id, kc_tc_source_package(argument))
        }
        else if type_id == builtins.void_id {
            callee := kc_tc_expr(argument, 7)
            if tc_expr_kind(argument) == ExprKind.Call && callee != 0 && tc_context(25) != 0 && kc_tc_proc(callee, 4) == tc_context(25) {
                method := tc_text(6, callee)
                tc_error(argument, (kc_english() ? "{method} returns no value. Call {method} separately, then print the list with fmt.println" : "{method} ничего не возвращает. Вызови {method} отдельно, затем выведи сам список через fmt.println"))
            } else {
                tc_error(argument, (kc_english() ? "cannot print the result of a call that returns no value" : "для печати нужно значение, а этот вызов ничего не возвращает"))
            }
        } else if !printable {
            tc_error(argument, (kc_english() ? "cannot print {tc_name(type_id)} directly. Use debug(x) for inspection" : "{tc_name(type_id)} так не печатается. Для отладки используйте debug(x)"))
        }
        spec := index < specs.len ? tc_parse_spec(specs[index]) : TcFormatSpec{}
        if spec.valid {
            if spec.precision >= 0 && kind != TcTypeKind.Float {
                tc_error(argument, (kc_english() ? "{{x:.{spec.precision}}} specifies decimal places for a float, got {tc_name(type_id)}" : "{{x:.{spec.precision}}} — знаков после точки — у дробных, а здесь {tc_name(type_id)}"))
            }
            if spec.base != 0 && !tc_integer(type_id) {
                tc_error(argument, (kc_english() ? "{{x:{rune(spec.base)}}} requires an integer, got {tc_name(type_id)}" : "{{x:{rune(spec.base)}}} — у целых, а здесь {tc_name(type_id)}"))
            }
            if spec.zero && !tc_numeric(type_id) {
                tc_error(argument, (kc_english() ? "{{x:0{spec.width}}} pads numbers with zeros, got {tc_name(type_id)}" : "{{x:0{spec.width}}} — нули у чисел, а здесь {tc_name(type_id)}"))
            }
        }
    }
}

fun tc_check_text_in_temp(expression: int) -> int {
    literal := kc_vm_clone_expr(expression)
    kc_tc_expr_set(literal, 9, 1)
    position := ast_expression_at(expression)
    module_name := ast_named(ExprKind.Ident, position, "temp")
    method := ast_named(ExprKind.Field, position, "format", module_name)
    kc_tc_expr_set(expression, 0, int(ExprKind.Call))
    kc_tc_expr_set(expression, 3, method)
    kc_ga_detach_arguments(expression)
    kc_ga_push(expression, literal)
    tc_set_call_kind(expression, CallKind.TempFormat)
    kc_tc_expr_set(expression, 46, 1)
    tc_check_format_args(expression)
    arena_symbol := kc_tc_expr(expression, 44)
    memory := kc_tc_expr(expression, 45)
    if arena_symbol == 0 && memory == 0 {
        for index in 0..tc_context(8) {
            statement := kc_tc_loop_statement(index)
            if statement != 0 {
                kc_tc_statement_temp(statement)
            }
        }
    }
    if tc_context(24) != 0 && kc_tc_expr(expression, 47) != 0 {
        name := memory != 0 ? tc_expr_name(memory) : (arena_symbol != 0 ? tc_text(4, arena_symbol) : "")
        message := name.len != 0 ? (kc_english() ? "string in arena {name}, valid until {name}.reset(). Use .clone() for an independent copy" : "строка в арене {name}: до {name}.reset(); самостоятельная копия — .clone()") : (kc_english() ? "temporary string valid until temp.reset() (end of frame in a game). Use .clone() to keep it longer" : "временная строка: собрана в temp, живёт до temp.reset() (в игре — до конца кадра); своя, которая переживёт его, — .clone()")
        kc_tc_temp_log(expression, tc_native_text(message))
    }
    return builtins.text_view
}

fun tc_capture_local(procedure, native_name: int) -> int {
    if procedure == 0 || kc_tc_proc(procedure, 13) == 0 || kc_tc_proc(procedure, 14) == 0 {
        return 0
    }
    outer := 0
    scope := kc_tc_proc(procedure, 13)
    package_scope := kc_tc_package_scope(kc_tc_proc(procedure, 4))
    for scope != 0 && scope != package_scope {
        outer = kc_tc_name(0, native_name, scope, 0)
        if outer != 0 {
            break
        }
        scope = kc_tc_scope_info(scope, 0)
    }
    if outer == 0 && kc_tc_proc(procedure, 15) != 0 {
        outer = tc_capture_local(kc_tc_proc(procedure, 15), native_name)
    }
    if outer == 0 || (TcSymbolKind(kc_tc_symbol(outer, 0)) != TcSymbolKind.Variable && TcSymbolKind(kc_tc_symbol(outer, 0)) != TcSymbolKind.Parameter) || kc_tc_symbol(outer, 1) == 0 {
        return 0
    }
    existing := kc_tc_name(0, native_name, kc_tc_proc(procedure, 14), 0)
    if existing != 0 {
        return existing
    }
    source_type := kc_tc_symbol(outer, 1)
    symbol := ast_symbol(TcSymbolKind.Parameter, native_name, kc_sp_position(2, procedure), source_type == builtins.string_id ? builtins.text_view : source_type)
    kc_tc_symbol_set(symbol, 33, tc_native_text(ci_local(tr_text(native_name))))
    kc_tc_capture_append(procedure, symbol, outer, int(ParameterMode.Read))
    return symbol
}

fun tc_lookup_name(native_name, file: int, value: bool) -> int {
    scope := tc_context(19)
    global := tc_context(20)
    procedure := tc_context(3)
    owner := tc_context(12)
    if !value || procedure == 0 || kc_tc_proc(procedure, 12) == 0 || owner != kc_tc_proc(procedure, 4) {
        private_symbol := kc_tc_name(6, native_name, 0, file)
        if private_symbol != 0 && kc_tc_symbol(private_symbol, 14) != owner {
            private_symbol = 0
        }
        return kc_tc_lookup_stored(native_name, private_symbol)
    }
    for scope != 0 {
        if value && scope == global && procedure != 0 && kc_tc_proc(procedure, 12) != 0 && owner == kc_tc_proc(procedure, 4) {
            capture := tc_capture_local(procedure, native_name)
            if capture != 0 {
                return capture
            }
        }
        if scope == global && file >= 0 {
            private_symbol := kc_tc_name(6, native_name, 0, file)
            if private_symbol != 0 && kc_tc_symbol(private_symbol, 14) == owner {
                return private_symbol
            }
        }
        symbol := kc_tc_name(0, native_name, scope, 0)
        if symbol != 0 {
            return symbol
        }
        scope = kc_tc_scope_info(scope, 0)
    }
    return 0
}

fun tc_resolve_alias(symbol: int) {
    if symbol == 0 || kc_tc_symbol(symbol, 17) == 0 || kc_tc_symbol(symbol, 18) == 2 {
        return
    }
    if kc_tc_symbol(symbol, 18) == 1 {
        tc_error_at(3, symbol, (kc_english() ? "cyclic type alias {tc_text(4, symbol)}" : "циклический псевдоним типа {tc_text(4, symbol)}"))
        return
    }
    kc_tc_symbol_set(symbol, 18, 1)
    owner := tc_context(12)
    global := tc_context(20)
    scope := tc_context(19)
    file := tc_context(18)
    package_owner := kc_tc_symbol(symbol, 14)
    tc_set_context(12, package_owner)
    tc_set_context(18, -1)
    tc_set_context(20, kc_tc_package_scope(package_owner))
    tc_set_context(19, kc_tc_package_scope(package_owner))
    type_id := kc_typecheck_resolve_type(kc_tc_symbol(symbol, 17))
    kc_tc_symbol_set(symbol, 1, type_id)
    tc_set_context(12, owner)
    tc_set_context(20, global)
    tc_set_context(19, scope)
    tc_set_context(18, file)
    kc_tc_symbol_set(symbol, 18, 2)
}

fun tc_pub_how(symbol: int) -> string {
    kind := TcSymbolKind(kc_tc_symbol(symbol, 0))
    name := tc_text(4, symbol)
    if kind == TcSymbolKind.Type {
        return "pub struct {name}, enum, union"
    }
    if kind == TcSymbolKind.Constant {
        return "pub const {name} = ..."
    }
    if kind == TcSymbolKind.Global {
        return (kc_english() ? "pub {name}: type" : "pub {name}: тип").clone()
    }
    return "pub fun {name}(...)"
}

fun tc_lookup_ident(expression: int) -> int {
    qualifier := tc_text(1, expression)
    name := tc_native_text(tc_text(0, expression))
    file := tc_context(18) >= 0 ? tc_context(18) : kc_tc_expr(expression, 42)
    if qualifier.len == 0 {
        symbol := tc_lookup_name(name, file, true)
        tc_resolve_alias(symbol)
        return symbol
    }
    imported := tc_lookup_name(tc_native_text(&qualifier), file, false)
    if imported == 0 || TcSymbolKind(kc_tc_symbol(imported, 0)) != TcSymbolKind.Package {
        return 0
    }
    symbol := kc_tc_name(0, name, kc_tc_package_scope(kc_tc_symbol(imported, 16)), 0)
    if symbol != 0 && kg_internal_call(expression, kc_tc_symbol(imported, 16)) {
        tc_error(expression, (kc_english() ? "use shader.attach to bind a shader to a mesh" : "Для привязки шейдера к мешу используйте shader.attach"))
        return 0
    }
    if symbol != 0 && (TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Package || TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Module) {
        return 0
    }
    if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Procedure {
        tc_public(expression, kc_tc_symbol(symbol, 14), kc_tc_symbol(symbol, 15) != 0, tc_text(0, expression), tc_pub_how(symbol))
    }
    tc_resolve_alias(symbol)
    return symbol
}

fun tc_inline_c_constant(expression: int) -> bool {
    if tc_expr_kind(expression) != ExprKind.Ident || tc_text(1, expression).len == 0 {
        return false
    }
    symbol := tc_lookup_ident(expression)
    if symbol == 0 || TcSymbolKind(kc_tc_symbol(symbol, 0)) != TcSymbolKind.Constant || kc_tc_symbol(symbol, 2) == 0 {
        return false
    }
    owner := kc_tc_symbol(symbol, 19)
    if owner == 0 || !kc_tc_binding_package(owner) {
        return false
    }
    literal := kc_tc_symbol(symbol, 20)
    unary := tc_expr_kind(literal) == ExprKind.Unary
    kc_tc_copy_const(expression, literal)
    if unary {
        kc_tc_copy_unary_operand(expression)
    }
    return true
}

fun tc_near_name(name: &string, types: bool) -> string {
    length := 0
    for _ in &name {
        length += 1
    }
    distance := (length <= 3 ? 1 : (length <= 6 ? 2 : 3)) + 1
    best: string
    scope := tc_context(19)
    for scope != 0 {
        for index in 0..kc_tc_scope_info(scope, 2) {
            symbol := kc_tc_scope_symbol(scope, index)
            if kc_tc_symbol(symbol, 22) != 0 && kc_tc_symbol(symbol, 21) != tc_context(18) {
                continue
            }
            kind := TcSymbolKind(kc_tc_symbol(symbol, 0))
            if (kind == TcSymbolKind.Type) != types || kind == TcSymbolKind.Module || kind == TcSymbolKind.Package {
                continue
            }
            candidate := tc_text(4, symbol)
            next := tc_edit_distance(name, &candidate)
            if next < distance {
                distance = next
                best = candidate
            }
        }
        scope = kc_tc_scope_info(scope, 0)
    }
    if types {
        for candidate_type in &ti_named_types {
            candidate := tc_name(candidate_type)
            next := tc_edit_distance(name, &candidate)
            if next < distance {
                distance = next
                best = candidate
            }
        }
    }
    if best.len != 0 && best != name {
        return best
    }
    return ""
}

// The private owner of a standard handle is retained on assignment. This
// keeps socket and child handles copyable without making user shared[T]
// or its payload implicitly copyable.
fun tc_handle_lease(type_id: int) -> bool {
    if tc_kind(type_id) != TcTypeKind.Shared {
        return false
    }
    inner := kc_tc_type(type_id, 1)
    owner := kc_tc_type(inner, 24)
    if owner == 0 || kc_call_package(owner, 0, 0) == 0 || kc_tc_type(inner, 25) == 0 || tc_text(16, inner) != "HandleLease" {
        return false
    }
    name := tc_text(10, owner)
    return name == "net" || name == "process"
}

fun tc_auto_copy(type_id: int) -> bool {
    if type_id == 0 || kc_tc_type(type_id, 27) != 0 || kc_tc_type(type_id, 26) != 0 {
        return false
    }
    kind := tc_kind(type_id)
    switch kind {
    case TcTypeKind.String:
        return false
    case TcTypeKind.Shared:
        return tc_handle_lease(type_id)
    case TcTypeKind.Array, TcTypeKind.Option:
        return tc_auto_copy(kc_tc_type(type_id, 1))
    case TcTypeKind.Result:
        payload := kc_tc_type(type_id, 1)
        return (payload == builtins.void_id || tc_auto_copy(payload)) && tc_auto_copy(kc_tc_type(type_id, 2))
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        for index in 0..kc_tc_type(type_id, 23) {
            if kc_tc_field(type_id, index, 2) != 0 || !tc_auto_copy(kc_tc_field(type_id, index, 0)) {
                return false
            }
        }
        return true
    case TcTypeKind.Union:
        for index in 0..kc_tc_type(type_id, 19) {
            if !tc_auto_copy(kc_tc_item(6, type_id, index)) {
                return false
            }
        }
        return true
    case TcTypeKind.Bool, TcTypeKind.Int, TcTypeKind.Float, TcTypeKind.Enum, TcTypeKind.Pointer, TcTypeKind.Procedure, TcTypeKind.Handle, TcTypeKind.Set, TcTypeKind.View:
        return true
    default:
        return false
    }
}

fun tc_plain_value(type_id: int) -> bool {
    if type_id == 0 {
        return false
    }
    kind := tc_kind(type_id)
    if tc_numeric(type_id) || type_id == builtins.bool_id || kind == TcTypeKind.Enum || kind == TcTypeKind.Handle {
        return true
    }
    if kind == TcTypeKind.Union && kc_tc_type(type_id, 12) == 0 {
        for index in 0..kc_tc_type(type_id, 19) {
            if !tc_plain_value(kc_tc_item(6, type_id, index)) {
                return false
            }
        }
        return true
    }
    if kind != TcTypeKind.Struct || kc_tc_type(type_id, 12) != 0 || kc_tc_type(type_id, 30) != 0 || kc_tc_type(type_id, 31) != 0 {
        return false
    }
    for index in 0..kc_tc_type(type_id, 23) {
        if !tc_plain_value(kc_tc_field(type_id, index, 0)) {
            return false
        }
    }
    return true
}

fun tc_value_equality_inner(type_id: int, seen: &list[int]) -> bool {
    if type_id == 0 || kc_tc_type(type_id, 31) != 0 || kc_tc_type(type_id, 30) != 0 || kc_tc_type(type_id, 27) != 0 || kc_tc_type(type_id, 26) != 0 {
        return false
    }
    if tc_plain_value(type_id) || tc_string(type_id) || tc_kind(type_id) == TcTypeKind.Pointer || tc_handle_lease(type_id) {
        return true
    }
    for previous in &seen {
        if previous == type_id {
            return true
        }
    }
    path := seen.clone()
    path.push(type_id)
    kind := tc_kind(type_id)
    if kind == TcTypeKind.List || kind == TcTypeKind.Array || kind == TcTypeKind.Option {
        return tc_value_equality_inner(kc_tc_type(type_id, 1), &path)
    }
    if kind == TcTypeKind.Result {
        payload := kc_tc_type(type_id, 1)
        return (payload == builtins.void_id || tc_value_equality_inner(payload, &path)) && tc_value_equality_inner(kc_tc_type(type_id, 2), &path)
    }
    if kind == TcTypeKind.Struct || kind == TcTypeKind.Tuple {
        for index in 0..kc_tc_type(type_id, 23) {
            if !tc_value_equality_inner(kc_tc_field(type_id, index, 0), &path) {
                return false
            }
        }
        return true
    }
    if kind == TcTypeKind.Union {
        for index in 0..kc_tc_type(type_id, 19) {
            if !tc_value_equality_inner(kc_tc_item(6, type_id, index), &path) {
                return false
            }
        }
        return true
    }
    return false
}

fun tc_value_equality(type_id: int) -> bool {
    seen: list[int]
    return tc_value_equality_inner(type_id, &seen)
}

fun tc_require_equality(type_id: int) {
    current := ti_unview(type_id)
    kind := tc_kind(current)
    if kc_tc_type(current, 32) != 0 || tc_plain_value(current) || tc_string(current) || kind == TcTypeKind.Pointer {
        return
    }
    kc_tc_type_set(current, 32, 1)
    if kind == TcTypeKind.List || kind == TcTypeKind.Array || kind == TcTypeKind.Option {
        tc_require_equality(kc_tc_type(current, 1))
    }
    if kind == TcTypeKind.Result {
        if kc_tc_type(current, 1) != builtins.void_id {
            tc_require_equality(kc_tc_type(current, 1))
        }
        tc_require_equality(kc_tc_type(current, 2))
    }
    for index in 0..kc_tc_type(current, 23) {
        tc_require_equality(kc_tc_field(current, index, 0))
    }
    for index in 0..kc_tc_type(current, 19) {
        tc_require_equality(kc_tc_item(6, current, index))
    }
}

fun tc_empty_blocked(type_id: int) -> int {
    if type_id == 0 {
        return 0
    }
    kind := tc_kind(type_id)
    if kind == TcTypeKind.Result || kind == TcTypeKind.Union {
        return type_id
    }
    if kind == TcTypeKind.Array {
        return tc_empty_blocked(kc_tc_type(type_id, 1))
    }
    if kind == TcTypeKind.Struct || kind == TcTypeKind.Tuple {
        for index in 0..kc_tc_type(type_id, 23) {
            blocked := tc_empty_blocked(kc_tc_field(type_id, index, 0))
            if blocked != 0 {
                return blocked
            }
        }
    }
    return 0
}

fun tc_require_empty(expression, type_id: int, why: &string) {
    if type_id != 0 && tc_kind(type_id) == TcTypeKind.Result {
        tc_error(expression, (kc_english() ? "{why}: construct {tc_name(type_id)} explicitly with ok value or fail error" : "{why}: {tc_name(type_id)} создают явно через ok значение или fail ошибка"))
        return
    }
    blocked := tc_empty_blocked(type_id)
    if blocked != 0 && tc_kind(blocked) == TcTypeKind.Result {
        tc_error(expression, (kc_english() ? "{why}: {tc_name(blocked)} requires an explicit ok value or fail error" : "{why}: {tc_name(blocked)} требует явного ok значение или fail ошибка"))
    } else if blocked != 0 && tc_kind(blocked) == TcTypeKind.Union {
        tc_error(expression, (kc_english() ? "{why}: union {tc_name(blocked)} always holds a variant. Supply one explicitly or use {tc_name(blocked)}? and none to represent absence" : "{why}: union {tc_name(blocked)} всегда содержит вариант; задайте его явно, отсутствие — {tc_name(blocked)}? и none"))
    }
}

fun tc_record_script_binding(type_id, field, expression: int) {
    if type_id == 0 || tc_kind(type_id) != TcTypeKind.Struct {
        return
    }
    owner := kc_tc_type(type_id, 24)
    if owner == 0 || !kc_tc_engine_package(owner) || kc_tc_type(type_id, 25) == 0 || tc_text(16, type_id) != "Script" || field < 0 || field >= kc_tc_type(type_id, 23) {
        return
    }
    signature := kc_tc_field(type_id, field, 0)
    if tc_kind(signature) == TcTypeKind.Option {
        signature = kc_tc_type(signature, 1)
    }
    if tc_kind(signature) == TcTypeKind.Procedure {
        kc_tc_script_binding(expression, type_id, field, signature)
    }
}

fun tc_check_result_constructor(expression, wanted: int, success: bool) -> int {
    tc_set_call_kind(expression, success ? CallKind.ResultOk : CallKind.ResultFail)
    target := wanted
    if target != 0 && tc_kind(target) == TcTypeKind.Option && tc_kind(kc_tc_type(target, 1)) == TcTypeKind.Result {
        target = kc_tc_type(target, 1)
    }
    tag := success ? "ok" : "fail"
    if target == 0 || tc_kind(target) != TcTypeKind.Result {
        tc_error(expression, (kc_english() ? "{tag} requires an expected T or E type. Specify the variable or return type" : "{tag} требует ожидаемый тип T or E: укажите тип переменной или результата процедуры"))
        for index in 0..kc_tc_expr(expression, 12) {
            _ = kc_typecheck_expr(kc_tc_item(0, expression, index), 0)
        }
        return ti_type(TcTypeKind.Result, builtins.void_id, builtins.string_id)
    }
    kc_tc_expr_set(expression, 24, target)
    payload := kc_tc_type(target, success ? 1 : 2)
    tuple := tc_kind(payload) == TcTypeKind.Tuple
    if success && tuple && kc_tc_expr(expression, 12) == 1 {
        literal := kc_tc_item(0, expression, 0)
        positional := tc_expr_kind(literal) == ExprKind.Literal && kc_tc_expr(literal, 6) == 0
        for index in 0..kc_tc_expr(literal, 35) {
            if !positional {
                break
            }
            positional = tc_text(18, literal, index).len == 0
        }
        if positional {
            _ = kc_tc_literal_storage(6, expression, literal, 0)
        }
    }
    count := payload == builtins.void_id ? 0 : (success && tuple ? kc_tc_type(payload, 23) : 1)
    tuple_value := false
    if success && tuple && kc_tc_expr(expression, 12) == 1 {
        argument := kc_tc_item(0, expression, 0)
        actual := kc_typecheck_expr(argument, payload)
        tuple_value = actual == payload
        if tuple_value {
            tc_expect_assignable(argument, payload)
            kc_use_value_into(argument, payload)
        }
    }
    if !tuple_value && kc_tc_expr(expression, 12) != count {
        tc_error(expression, (kc_english() ? "{tag} for {tc_name(target)} takes {count} values, got {kc_tc_expr(expression, 12)}" : "{tag} у {tc_name(target)} принимает {count} значений, а здесь {kc_tc_expr(expression, 12)}"))
    }
    if !tuple_value {
        for index in 0..kc_tc_expr(expression, 12) {
            argument := kc_tc_item(0, expression, index)
            field_type := count > 1 && index < kc_tc_type(payload, 23) ? kc_tc_field(payload, index, 0) : payload
            if index < kc_tc_expr(expression, 35) && tc_text(18, expression, index).len != 0 {
                tc_error(argument, (kc_english() ? "{tag}(...) does not accept named arguments" : "у {tag}(...) нет имён параметров"))
            }
            _ = kc_typecheck_expr(argument, field_type)
            tc_expect_assignable(argument, field_type)
            kc_use_value_into(argument, field_type)
        }
    }
    _ = kc_tc_literal_storage(7, expression, 0, 0)
    return target
}

fun tc_read_literal(expression: int) {
    kind := tc_expr_kind(expression)
    if kind == ExprKind.Literal && kc_tc_expr(expression, 2) == 0 {
        kc_tc_expr_set(expression, 32, 1)
    } else if kind == ExprKind.Switch {
        for index in 0..kc_tc_expr(expression, 28) {
            tc_read_literal(tc_switch_arm(expression, index))
        }
    } else if kind == ExprKind.Conditional {
        tc_read_literal(kc_tc_expr(expression, 3))
        tc_read_literal(kc_tc_expr(expression, 4))
    }
}

fun tc_use_literal_field(expression, type_id: int, borrowed: bool) {
    source := kc_tc_expr(expression, 2)
    if borrowed && tc_kind(source) == TcTypeKind.View && kc_tc_type(source, 1) == type_id {
        _ = tc_unbox(expression)
        source = kc_tc_expr(expression, 2)
    }
    representation := borrowed && ((type_id == builtins.string_id && source == builtins.text_view) ||
        (tc_kind(source) == TcTypeKind.List && kc_tc_type(source, 17) != 0 && ti_unview(source) == type_id))
    if !representation {
        tc_expect_assignable(expression, type_id)
    }
    if borrowed {
        tc_used(expression)
    } else {
        kc_use_value_into(expression, type_id)
    }
}

fun tc_check_literal_field(expression, type_id: int, borrowed: bool) {
    if borrowed {
        tc_read_literal(expression)
        kc_tc_expr_set(expression, 33, 1)
    }
    _ = kc_typecheck_expr(expression, type_id)
    tc_use_literal_field(expression, type_id, borrowed)
}

fun tc_literal_default(type_id, origin: int) -> int {
    expression := ast_like(ExprKind.Literal, origin, type_id)
    tc_used(expression)
    return expression
}

fun tc_live_default(type_id: int) -> bool {
    if kc_tc_type(type_id, 26) != 0 {
        return true
    }
    kind := tc_kind(type_id)
    if kind == TcTypeKind.Array {
        return tc_live_default(kc_tc_type(type_id, 1))
    }
    if kind == TcTypeKind.Struct || kind == TcTypeKind.Tuple {
        for index in 0..kc_tc_type(type_id, 23) {
            if tc_live_default(kc_tc_field(type_id, index, 0)) {
                return true
            }
        }
    }
    return false
}

fun tc_check_struct_literal(expression, wanted: int) -> int {
    if kc_tc_expr(expression, 34) != 0 && kc_tc_expr(expression, 2) != 0 {
        return kc_tc_expr(expression, 2)
    }
    type_id := wanted
    if kc_tc_expr(expression, 6) != 0 {
        type_id = kc_typecheck_resolve_type(kc_tc_expr(expression, 6))
    }
    if type_id != 0 && type_id == builtins.shader_program && kc_tc_expr(expression, 12) != 0 {
        tc_error(expression, (kc_english() ? "only embed.program can create embed.Program from checked Kontur shaders" : "embed.Program создаёт только embed.program из проверенных шейдеров Контура"))
        return type_id
    }
    if type_id != 0 && ti_is_field(type_id) {
        tc_error(expression, (kc_english() ? "only reflect.fields[T]() can construct reflect.Field metadata" : "reflect.Field создаёт только reflect.fields[T](): метаданные нельзя подделывать"))
        return type_id
    }
    inferred := 0
    if type_id == 0 && kc_tc_expr(expression, 12) > 0 {
        positional := true
        for index in 0..kc_tc_expr(expression, 35) {
            if tc_text(18, expression, index).len != 0 {
                positional = false
            }
        }
        if positional {
            inferred = kc_tc_item(0, expression, 0)
            element := kc_typecheck_expr(inferred, tc_expr_kind(inferred) == ExprKind.String ? builtins.string_id : 0)
            if element != builtins.void_id && tc_expr_kind(inferred) != ExprKind.None && tc_expr_kind(inferred) != ExprKind.Nil {
                type_id = ti_type(TcTypeKind.List, element == builtins.text_view ? builtins.string_id : element)
            }
        }
    }
    if type_id == 0 {
        tc_error(expression, (kc_english() ? "cannot infer the type of {{...}}. Use list[int]{{...}}, Point{{...}} or xs: list[int] = {{...}}" : "у {{...}} неизвестен тип: напишите его — list[int]{{...}}, Point{{...}} (или объявите: xs: list[int] = {{...}})"))
        for index in (inferred != 0 ? 1 : 0)..kc_tc_expr(expression, 12) {
            _ = kc_typecheck_expr(kc_tc_item(0, expression, index), 0)
        }
        return builtins.int_id
    }
    kind := tc_kind(type_id)
    if kc_tc_expr(expression, 32) != 0 {
        data := (kind == TcTypeKind.Struct && kc_tc_type(type_id, 26) == 0 && kc_tc_type(type_id, 27) == 0) || kind == TcTypeKind.Array || (kind == TcTypeKind.List && kc_tc_type(type_id, 18) == 0)
        for index in 0..kc_tc_type(type_id, 23) {
            if kc_tc_field(type_id, index, 2) != 0 {
                data = false
            }
        }
        kc_tc_expr_set(expression, 32, data ? 1 : 0)
    }
    borrowed := kc_tc_expr(expression, 32) != 0
    element := kc_tc_type(type_id, 1)
    if (kind == TcTypeKind.Array || kind == TcTypeKind.List) && kc_contains_view(element) {
        tc_error(expression, (kc_english() ? "{tc_name(type_id)} owns its elements, but {tc_name(element)} is borrowed. Use .clone()" : "{tc_name(type_id)} хранит свои элементы, а {tc_name(element)} — заимствованный вид; используйте .clone()"))
    }
    count := kc_tc_expr(expression, 12)
    if count == 0 && type_id != builtins.void_id {
        tc_require_empty(expression, type_id, (kc_english() ? "empty initializer" : "пустой инициализатор"))
        if !borrowed || kind == TcTypeKind.List {
            return type_id
        }
    }
    if kind == TcTypeKind.Array {
        length := kc_tc_type(type_id, 8)
        if count > length {
            tc_error(expression, (kc_english() ? "{tc_name(type_id)} holds only {length} elements" : "в {tc_name(type_id)} только {length} элементов"))
        }
        if count < length {
            tc_require_empty(expression, element, (kc_english() ? "missing array elements" : "незаполненные элементы массива"))
        }
        for index in 0..count {
            argument := kc_tc_item(0, expression, index)
            if tc_text(18, expression, index).len != 0 {
                tc_error(argument, (kc_english() ? "array elements have no field names" : "у массива нет имён полей"))
            }
            tc_check_literal_field(argument, element, borrowed)
        }
        if borrowed && tc_live_default(element) {
            for kc_tc_expr(expression, 12) < length {
                value := tc_literal_default(element, expression)
                _ = kc_tc_literal_storage(3, expression, value, tc_native_text(""))
            }
        }
        return type_id
    }
    if kind == TcTypeKind.Set {
        for index in 0..count {
            argument := kc_tc_item(0, expression, index)
            argument_type := kc_typecheck_expr(argument, element)
            tc_used(argument)
            if argument_type != element || tc_text(18, expression, index).len != 0 {
                tc_error(argument, (kc_english() ? "{tc_name(type_id)} holds values of type {tc_name(element)}" : "в {tc_name(type_id)} — значения {tc_name(element)}"))
            }
        }
        return type_id
    }
    if kind == TcTypeKind.List {
        if borrowed && count != 0 && tc_context(4) != 0 && tc_context(16) != 0 && kc_tc_expr(expression, 36) == 0 {
            next := tc_context(17) + 1
            tc_set_context(17, next)
            kc_tc_expr_set(expression, 36, next)
            _ = kc_tc_literal_storage(5, expression, element, 0)
        }
        for index in 0..count {
            argument := kc_tc_item(0, expression, index)
            if tc_text(18, expression, index).len != 0 {
                tc_error(argument, (kc_english() ? "list items have no field names" : "у списка нет имён полей"))
            }
            if index == 0 && inferred != 0 {
                tc_use_literal_field(argument, element, borrowed)
            }
            else {
                tc_check_literal_field(argument, element, borrowed)
            }
        }
        return type_id
    }
    if kind == TcTypeKind.Struct && kc_tc_type(type_id, 27) != 0 {
        tc_need_unsafe(expression, (kc_english() ? "{tc_name(type_id)}{{ptr: p}} creates a resource from a C pointer, released by {tc_text(17, type_id)}" : "{tc_name(type_id)}{{ptr: p}} — ресурс из указателя C (отпустит его {tc_text(17, type_id)})"))
    }
    if kind != TcTypeKind.Struct {
        tc_error(expression, (kc_english() ? "{{...}} expects a struct or array, got {tc_name(type_id)}. Use {{}} for the zero value" : "{{...}} — для структуры или массива, а здесь {tc_name(type_id)} ({{}} — его нулевое значение)"))
        for index in 0..count {
            _ = kc_typecheck_expr(kc_tc_item(0, expression, index), 0)
        }
        return type_id
    }
    fields := kc_tc_type(type_id, 23)
    named := count > 0 && tc_text(18, expression, 0).len != 0
    if !named && count > fields {
        tc_error(expression, (kc_english() ? "{tc_name(type_id)} has {fields} fields, got {count} values" : "у {tc_name(type_id)} {fields} полей, а значений {count}"))
    }
    seen: list[bool]
    _ = kc_tc_literal_storage(0, expression, 0, 0)
    for index in 0..fields {
        seen.push(false)
        _ = kc_tc_literal_storage(1, expression, 0, 0)
    }
    for index in 0..count {
        argument := kc_tc_item(0, expression, index)
        argument_name := tc_text(18, expression, index)
        field := index
        if named {
            if argument_name.len == 0 {
                tc_error(argument, (kc_english() ? "use all named fields or all positional fields" : "или все поля по именам, или все по порядку"))
                continue
            }
            field = -1
            for candidate in 0..fields {
                if tc_text(15, type_id, candidate) == argument_name {
                    field = candidate
                }
            }
            if field < 0 {
                tc_error(argument, (kc_english() ? "{tc_name(type_id)} has no field {argument_name}{tc_near_field(type_id, &argument_name)}" : "у {tc_name(type_id)} нет поля {argument_name}{tc_near_field(type_id, &argument_name)}"))
                _ = kc_typecheck_expr(argument, 0)
                continue
            }
        } else if argument_name.len != 0 {
            tc_error(argument, (kc_english() ? "use all named fields or all positional fields" : "или все поля по именам, или все по порядку"))
        }
        if field >= fields {
            _ = kc_typecheck_expr(argument, 0)
            continue
        }
        field_name := tc_text(15, type_id, field)
        tc_public(argument, kc_tc_type(type_id, 24), kc_tc_field(type_id, field, 1) != 0, "{tc_text(16, type_id)}.{field_name}", (kc_english() ? "field pub {field_name}: type" : "поле pub {field_name}: тип"))
        if seen[field] {
            tc_error(argument, (kc_english() ? "field {field_name} is already set" : "поле {field_name} уже задано"))
        }
        seen[field] = true
        field_type := kc_tc_field(type_id, field, 0)
        storage_field := kc_tc_field(type_id, field, 2)
        if storage_field != 0 && tc_kind(field_type) == TcTypeKind.Map {
            tc_error(argument, (kc_english() ? "{field_name} is an arena-backed table. Populate it after creating the struct" : "{field_name} — таблица в арене, заполните её после создания структуры"))
        }
        if storage_field != 0 && tc_kind(field_type) == TcTypeKind.List {
            tc_error(argument, (kc_english() ? "{field_name} is a list in arena {tc_text(15, type_id, storage_field - 1)}. It starts empty. Add elements with .push" : "{field_name} — список в арене {tc_text(15, type_id, storage_field - 1)}: он начинается пустым (потом .push)"))
        }
        if kc_tc_type(field_type, 29) != 0 {
            tc_error(argument, (kc_english() ? "a struct arena starts empty. Populate it through the fields" : "арена структуры начинается пустой; заполняйте её через поля структуры"))
        }
        tc_check_literal_field(argument, field_type, borrowed)
        tc_record_script_binding(type_id, field, argument)
        _ = kc_tc_literal_storage(2, expression, field, argument)
    }
    for index in 0..fields {
        if !seen[index] {
            field_type := kc_tc_field(type_id, index, 0)
            field_name := tc_text(15, type_id, index)
            tc_require_empty(expression, field_type, (kc_english() ? "missing field {tc_name(type_id)}.{field_name}" : "незаполненное поле {tc_name(type_id)}.{field_name}"))
            if borrowed && tc_live_default(field_type) {
                value := tc_literal_default(field_type, expression)
                _ = kc_tc_literal_storage(2, expression, index, value)
                _ = kc_tc_literal_storage(3, expression, value, tc_native_text(&field_name))
            }
        }
    }
    return type_id
}

fun tc_check_slice(expression: int) -> int {
    left := kc_tc_expr(expression, 3)
    range := kc_tc_expr(expression, 4)
    type_id := kc_typecheck_expr(left, 0)
    kind := tc_kind(type_id)
    if kind == TcTypeKind.Array && kc_tc_type(type_id, 9) != 0 {
        tc_error(expression, (kc_english() ? "array {tc_name(type_id)} is indexed by {tc_name(kc_tc_type(type_id, 9))}. A numeric slice would lose its index type" : "массив {tc_name(type_id)} индексируется {tc_name(kc_tc_type(type_id, 9))}: числовой срез потерял бы тип индекса"))
    }
    loan := 0
    if kc_expression_has_effect(range) {
        loan = tc_string(type_id) ? kc_borrow_call_argument(left) : kc_borrow_address_argument(left)
    }
    if kc_tc_type(type_id, 18) != 0 {
        tc_error(expression, (kc_english() ? "a soa list stores fields in separate arrays. Use for i in a..b {{ {tc_expr_name(left)}[i] }} to access a subrange" : "у soa list нет вида на часть (xs[a..b]): поля лежат в разных массивах — for i in a..b {{ {tc_expr_name(left)}[i] }}"))
    }
    kc_tc_expr_set(range, 2, builtins.int_id)
    for index in 3..5 {
        bound := kc_tc_expr(range, index)
        if bound != 0 {
            bound_type := kc_typecheck_expr(bound, builtins.int_id)
            tc_used(bound)
            if !tc_integer(bound_type) {
                tc_error(bound, (kc_english() ? "expected an integer bound, got {tc_name(bound_type)}" : "граница — целое число, а здесь {tc_name(bound_type)}"))
            }
        }
    }
    if loan != 0 {
        kc_view_used(loan, kc_sc_position(4, expression))
    }
    upper := kc_tc_expr(range, 4)
    if kc_tc_expr(range, 40) != 0 && upper == 0 {
        tc_error(range, (kc_english() ? "a..= requires an upper bound" : "a..= — нужна правая граница"))
    }
    result := builtins.text_view
    if kind == TcTypeKind.Pointer {
        tc_need_unsafe(expression, (kc_english() ? "p[a..b] views memory through a pointer. You must check the bounds" : "p[a..b] — список из памяти по указателю (сколько там, знаете вы)"))
        if upper == 0 {
            tc_error(range, (kc_english() ? "pointers have no length. Specify the upper bound in p[a..b]" : "у указателя нет длины: p[a..b] — с правой границей"))
        }
        if kc_tc_type(type_id, 1) == builtins.void_id {
            tc_error(expression, (kc_english() ? "give ptr[void] an element type before slicing, as in ptr[T](p)[a..b]" : "для среза указателя ptr[void] укажите тип элемента: ptr[T](p)[a..b]"))
        }
        tc_used(left)
        result = ti_type(TcTypeKind.List, kc_tc_type(type_id, 1), 0, TiShape.Slice)
    } else if kind == TcTypeKind.List || kind == TcTypeKind.Array {
        tc_used(left)
        result = ti_type(TcTypeKind.List, kc_tc_type(type_id, 1), 0, TiShape.Slice)
    } else if !tc_string(type_id) {
        tc_error(expression, (kc_english() ? "slicing [a..b] requires a string, list or array, got {tc_name(type_id)}" : "часть [a..b] — у строк, списков и массивов, а здесь {tc_name(type_id)}"))
    } else {
        tc_used(left)
    }
    if tc_string(result) && tc_context(11) == 0 && tc_context(15) == 0 {
        kc_tc_expr_set(expression, 41, 1)
    }
    return result
}

fun tc_check_unwrapped(expression, wanted: int) -> int {
    _ = tc_hoist(expression, "or")
    left := kc_tc_expr(expression, 3)
    if tc_expr_kind(left) == ExprKind.Call {
        kc_tc_expr_set(left, 23, wanted)
    }
    type_id := kc_typecheck_expr(left, 0)
    kc_use_value(left, true)
    return type_id
}

fun tc_check_fallback(expression, wanted: int) -> int {
    type_id := tc_check_unwrapped(expression, wanted)
    kind := tc_kind(type_id)
    value := kind == TcTypeKind.Option ? kc_tc_type(type_id, 1) : 0
    if kind == TcTypeKind.Result {
        kc_tc_expr_set(expression, 39, 1)
        value = kc_tc_type(type_id, 1)
    }
    if kind == TcTypeKind.Tuple && kc_tc_type(type_id, 23) == 2 && kc_tc_field(type_id, 1, 0) == builtins.error_id {
        kc_tc_expr_set(expression, 39, 1)
        value = kc_tc_field(type_id, 0, 0)
    }
    right := kc_tc_expr(expression, 4)
    if value == 0 {
        tc_error(expression, (kc_english() ? "or expects an optional or a result, got {tc_name(type_id)}" : "or — после T? (значение или ничего) или (T, err), а здесь {tc_name(type_id)}"))
        _ = kc_typecheck_expr(right, 0)
        return type_id
    }
    saved := tc_context(4)
    tc_set_context(4, saved + 1)
    _ = kc_typecheck_expr(right, value)
    tc_expect_assignable(right, value)
    kc_use_value_into(right, value)
    tc_set_context(4, saved)
    return value
}

fun tc_check_optional_field(expression: int) -> int {
    chained := kc_tc_expr(expression, 20) != 0
    if !chained {
        _ = tc_hoist(expression, "?.")
    }
    left := kc_tc_expr(expression, 3)
    if tc_expr_kind(left) == ExprKind.OptionalField {
        kc_tc_expr_set(left, 20, 1)
    }
    callee := kc_tc_expr(left, 3)
    if tc_expr_kind(left) == ExprKind.Call && callee != 0 && tc_expr_kind(callee) == ExprKind.Field && tc_text(0, callee) == "get" {
        kc_tc_expr_set(left, 38, 1)
    }
    type_id := kc_typecheck_expr(left, 0)
    tc_used(left)
    name := tc_text(0, expression)
    source := tc_expr_name(left)
    if tc_kind(type_id) != TcTypeKind.Option {
        if tc_kind(type_id) == TcTypeKind.Result {
            procedure := tc_context(3)
            result := procedure != 0 ? kc_tc_proc(procedure, 1) : 0
            value := kc_tc_type(type_id, 1)
            if tc_kind(value) == TcTypeKind.View {
                value = kc_tc_type(value, 1)
            }
            if result != 0 && tc_kind(result) == TcTypeKind.Result && kc_tc_type(result, 2) == kc_tc_type(type_id, 2) && tc_kind(value) == TcTypeKind.Struct {
                tc_error(expression, (kc_english() ? "'?.' expects T?, got {tc_name(type_id)}. Use ({source}?).{name} to propagate the error" : "«?.» ожидает T?, здесь {tc_name(type_id)}. Чтобы передать ошибку, пишите «({source}?).{name}»"))
            } else {
                tc_error(expression, (kc_english() ? "'?.' expects T?, got {tc_name(type_id)}. Use switch value in {source} with case ok and case fail" : "«?.» ожидает T?, здесь {tc_name(type_id)}. Разберите результат через «switch value in {source}» с case ok и case fail"))
            }
            return builtins.int_id
        }
        tc_error(expression, (kc_english() ? "'?.' expects T?, got {tc_name(type_id)}. Use {source}.{name} directly" : "?. — после T? (значение или ничего), а здесь {tc_name(type_id)}: просто {source}.{name}"))
        return builtins.int_id
    }
    record := kc_tc_type(type_id, 1)
    if tc_kind(record) == TcTypeKind.View {
        record = kc_tc_type(record, 1)
    }
    if tc_kind(record) != TcTypeKind.Struct {
        tc_error(expression, (kc_english() ? "?.{name} expects a struct field, got {tc_name(record)}" : "?.{name} — поле структуры, а здесь {tc_name(record)}"))
        return builtins.int_id
    }
    kc_typecheck_resolve_struct(record)
    field := -1
    for index in 0..kc_tc_type(record, 23) {
        if tc_text(15, record, index) == name {
            field = index
        }
    }
    if field < 0 {
        tc_error(expression, (kc_english() ? "{tc_name(record)} has no field {name}" : "у {tc_name(record)} нет поля {name}"))
        return builtins.int_id
    }
    if kc_tc_type(record, 24) != 0 && kc_tc_type(record, 24) != tc_context(12) && kc_tc_field(record, field, 1) == 0 {
        tc_error(expression, (kc_english() ? "field {name} of {tc_name(record)} is private to its package. Mark it pub to export it" : "поле {name} у {tc_name(record)} не pub: снаружи пакета его не видно"))
    }
    kc_tc_expr_set(expression, 26, field)
    field_type := kc_tc_field(record, field, 0)
    if tc_string(field_type) || (tc_kind(field_type) == TcTypeKind.Option && tc_string(kc_tc_type(field_type, 1))) {
        return ti_type(TcTypeKind.Option, builtins.text_view)
    }
    inner := tc_kind(field_type) == TcTypeKind.Option ? kc_tc_type(field_type, 1) : field_type
    if !chained && kc_tc_type(inner, 12) != 0 && !tc_auto_copy(inner) {
        tc_error(expression, (kc_english() ? "?.{name} would copy {tc_name(inner)}, but {tc_name(inner)} owns memory. Borrow it with if v := &{source} {{ ... v.{name} ... }}" : "?.{name} дал бы копию {tc_name(inner)}, а {tc_name(inner)} владеет памятью: if v := &{source} {{ ... v.{name} ... }} (смотрит, не копируя)"))
    }
    return tc_kind(field_type) == TcTypeKind.Option ? field_type : ti_type(TcTypeKind.Option, field_type)
}

fun tc_edit_distance(left, right: &string) -> int {
    x: list[int]
    y: list[int]
    for codepoint in &left {
        if x.len == 32 {
            return 8
        }
        value := int(codepoint)
        x.push(value >= 'A' && value <= 'Z' ? value + 32 : value)
    }
    for codepoint in &right {
        if y.len == 32 {
            return 8
        }
        value := int(codepoint)
        y.push(value >= 'A' && value <= 'Z' ? value + 32 : value)
    }
    distances: list[int]
    for index in 0..1089 {
        distances.push(0)
    }
    for index in 0..x.len + 1 {
        distances[index * 33] = index
    }
    for index in 0..y.len + 1 {
        distances[index] = index
    }
    for row in 1..x.len + 1 {
        for column in 1..y.len + 1 {
            best := distances[(row - 1) * 33 + column - 1] + (x[row - 1] != y[column - 1] ? 1 : 0)
            remove := distances[(row - 1) * 33 + column] + 1
            insert := distances[row * 33 + column - 1] + 1
            if remove < best {
                best = remove
            }
            if insert < best {
                best = insert
            }
            if row > 1 && column > 1 && x[row - 1] == y[column - 2] && x[row - 2] == y[column - 1] {
                swap := distances[(row - 2) * 33 + column - 2] + 1
                if swap < best {
                    best = swap
                }
            }
            distances[row * 33 + column] = best
        }
    }
    result := distances[x.len * 33 + y.len]
    return result > 8 ? 8 : result
}

fun tc_near_field(type_id: int, name: &string) -> string {
    best: string
    distance := name.len <= 3 ? 2 : 3
    for index in 0..kc_tc_type(type_id, 23) {
        field := tc_text(15, type_id, index)
        next := tc_edit_distance(name, &field)
        if next < distance {
            distance = next
            best = field
        }
    }
    if best.len != 0 {
        return (kc_english() ? ". Did you mean {best}?" : " — может, {best}?").clone()
    }
    return ""
}

fun tc_public(expression, owner: int, visible: bool, name, how: &string) {
    current := tc_context(12)
    if visible || owner == 0 || current == 0 || owner == current || kc_tc_binding_package(owner) {
        return
    }
    package_name := tc_text(10, owner)
    tc_error(expression, (kc_english() ? "{package_name}.{name} is private to package {package_name}. Only pub names are exported ({how})" : "{package_name}.{name} — внутреннее имя пакета {package_name}: снаружи видно только то, что с pub ({how})"))
}

fun tc_check_field(expression: int) -> int {
    kc_tc_expr_set(expression, 26, -1)
    left := kc_tc_expr(expression, 3)
    name := tc_text(0, expression)
    if tc_expr_kind(left) == ExprKind.Ident {
        symbol := tc_lookup_ident(left)
        if symbol != 0 && TcSymbolKind(kc_tc_symbol(symbol, 0)) == TcSymbolKind.Type {
            type_id := kc_tc_symbol(symbol, 1)
            kc_tc_expr_set(left, 8, symbol)
            kc_tc_expr_set(left, 2, type_id)
            if tc_kind(type_id) == TcTypeKind.Enum {
                for index in 0..kc_tc_type(type_id, 11) {
                    if tc_text(7, type_id, index) == name {
                        kc_tc_expr_set(expression, 15, index)
                        return type_id
                    }
                }
                tc_error(expression, (kc_english() ? "{tc_name(type_id)} has no member {name}" : "в {tc_name(type_id)} нет {name}"))
                return type_id
            }
            tc_error(expression, (kc_english() ? "{tc_text(4, symbol)} is a type. Access the field on a value" : "{tc_text(4, symbol)} — тип; поле берут у значения"))
            return builtins.int_id
        }
        module := tc_lookup_name(tc_native_text(tc_text(0, left)), tc_context(18), false)
        if module != 0 && TcSymbolKind(kc_tc_symbol(module, 0)) == TcSymbolKind.Module {
            module_name := tc_text(4, module)
            if module_name == "build" {
                if name == "os" || name == "arch" {
                    kc_tc_expr_set(expression, 0, int(ExprKind.String))
                    kc_tc_expr_text(expression, tc_native_text(tc_text(name == "os" ? 13 : 14, 0)))
                    return builtins.text_view
                }
                if name == "debug" || name == "hotreload" {
                    kc_tc_expr_set(expression, 0, int(ExprKind.Boolean))
                    kc_tc_expr_set(expression, 31, tc_context(name == "debug" ? 13 : 14))
                    return builtins.bool_id
                }
                flag := build_flag(&name)
                if flag != 0 {
                    value := tc_text(11, flag)
                    if value == "true" || value == "false" {
                        kc_tc_expr_set(expression, 0, int(ExprKind.Boolean))
                        kc_tc_expr_set(expression, 31, value == "true" ? 1 : 0)
                        return builtins.bool_id
                    }
                    kc_tc_expr_set(expression, 0, int(ExprKind.String))
                    kc_tc_expr_text(expression, flag)
                    return builtins.text_view
                }
                tc_error(expression, (kc_english() ? "build exposes os and arch" : "в build есть os и arch"))
                return builtins.text_view
            }
            tc_error(expression, (kc_english() ? "{module_name}.{name} is a function. Call it with {module_name}.{name}(...)" : "{module_name}.{name} — это вызывается: {module_name}.{name}(...)"))
            return builtins.int_id
        }
    }
    type_id := kc_typecheck_expr(left, 0)
    if kc_tc_expr(left, 11) != 0 {
        kc_tc_expr_set(expression, 11, 1)
        return builtins.int_id
    }
    if tc_boxed(type_id) {
        type_id = tc_unbox(left)
    }
    if type_id == builtins.error_id && name == "message" {
        source_name := tc_expr_name(left)
        tc_error(expression, (kc_english() ? "message was removed. The error itself is the text: \"{{{source_name}}}\". Print it with fmt.println({source_name})" : "message больше нет: текст ошибки — она сама: \"{{{source_name}}}\" (печатать — fmt.println({source_name}))"))
        kc_tc_expr_set(expression, 26, -2)
        if !tc_place(left) {
            tc_used(left)
        }
        return builtins.text_view
    }
    if tc_kind(type_id) == TcTypeKind.Pointer && tc_kind(kc_tc_type(type_id, 1)) == TcTypeKind.Struct {
        tc_need_unsafe(expression, (kc_english() ? "p.x accesses memory through a pointer" : "p.x — память по указателю"))
        payload := kc_tc_type(type_id, 1)
        for index in 0..kc_tc_type(payload, 23) {
            if tc_text(15, payload, index) == name {
                kc_tc_expr_set(expression, 26, index)
                return kc_tc_field(payload, index, 0)
            }
        }
        tc_error(expression, (kc_english() ? "{tc_name(payload)} has no field {name}{tc_near_field(payload, &name)}" : "у {tc_name(payload)} нет поля {name}{tc_near_field(payload, &name)}"))
        return builtins.int_id
    }
    dimension := kc_tc_type(type_id, 3)
    if dimension != 0 {
        rgba := true
        xyzw := true
        for index in 0..name.len {
            byte := name[index]
            if byte != 'r' && byte != 'g' && byte != 'b' && byte != 'a' {
                rgba = false
            }
            if byte != 'x' && byte != 'y' && byte != 'z' && byte != 'w' {
                xyzw = false
            }
        }
        if name.len >= 1 && name.len <= 4 && (rgba || xyzw) {
            axes := rgba ? "rgba" : "xyzw"
            fits := true
            first := 0
            for index in 0..name.len {
                at := 0
                for axes[at] != name[index] {
                    at += 1
                }
                if at >= dimension {
                    fits = false
                }
                if index == 0 {
                    first = at
                }
            }
            element := kc_tc_type(type_id, 22)
            if element == 0 {
                element = builtins.f32_id
            }
            if !fits {
                tc_error(expression, (kc_english() ? "{tc_name(type_id)} has no component {name}. Available axes: {axes[..dimension]}" : "у {tc_name(type_id)} нет {name}: оси — {axes[..dimension]}"))
                return element
            }
            if !tc_place(left) {
                tc_used(left)
            }
            kc_tc_expr_set(expression, 26, name.len == 1 ? first : -3)
            return name.len == 1 ? element : ti_vector(name.len, element != builtins.f32_id)
        }
    }
    kind := tc_kind(type_id)
    if kind == TcTypeKind.Set && name == "len" {
        kc_tc_expr_set(expression, 26, -4)
        return builtins.int_id
    }
    if kind == TcTypeKind.Struct || kind == TcTypeKind.Tuple {
        for index in 0..kc_tc_type(type_id, 23) {
            if tc_text(15, type_id, index) == name {
                kc_tc_expr_set(expression, 26, index)
                if kind == TcTypeKind.Struct && (tc_context(3) == 0 || kc_tc_proc(tc_context(3), 11) == 0) {
                    tc_public(expression, kc_tc_type(type_id, 24), kc_tc_field(type_id, index, 1) != 0, "{tc_text(16, type_id)}.{name}", (kc_english() ? "field pub {name}: type" : "поле pub {name}: тип"))
                }
                if !tc_place(left) {
                    tc_used(left)
                }
                return kc_tc_field(type_id, index, 0)
            }
        }
        near := kind == TcTypeKind.Struct ? tc_near_field(type_id, &name) : ""
        tc_error(expression, (kc_english() ? "{tc_name(type_id)} has no field {name}{near}" : "у {tc_name(type_id)} нет поля {name}{near}"))
        return builtins.int_id
    }
    if kind == TcTypeKind.List || kind == TcTypeKind.Array || kind == TcTypeKind.String || kind == TcTypeKind.Str || kind == TcTypeKind.Map || kind == TcTypeKind.Pool {
        if kind == TcTypeKind.List && name == "cap" {
            kc_tc_expr_set(expression, 26, -5)
            if !tc_place(left) {
                tc_used(left)
            }
            return builtins.int_id
        }
        if name == "len" {
            if !tc_place(left) {
                tc_used(left)
            }
            return builtins.int_id
        }
    }
    tc_error(expression, (kc_english() ? "{tc_name(type_id)} has no member {name}" : "у {tc_name(type_id)} нет {name}"))
    return builtins.int_id
}

fun kc_typecheck_expr_inner(expression, wanted: int) -> int {
    kind := tc_expr_kind(expression)
    left := kc_tc_expr(expression, 3)
    part switch kind {
    case ExprKind.Integer:
        type_id := wanted != 0 && tc_numeric(wanted) ? wanted : kc_tc_expr(expression, 18) != 0 ? builtins.rune_id : builtins.int_id
        if tc_integer(type_id) {
            tc_fits(expression, type_id)
        }
        return type_id
    case ExprKind.Float:
        if wanted != 0 && tc_kind(wanted) == TcTypeKind.Float {
            return wanted
        }
        if wanted != 0 && tc_kind(wanted) == TcTypeKind.Int {
            tc_error(expression, (kc_english() ? "expected an integer of type {tc_name(wanted)}, got a floating-point number" : "нужно целое {tc_name(wanted)}, а здесь дробное число"))
        }
        return builtins.f64_id
    case ExprKind.String:
        if tc_interpolated(expression) {
            return tc_check_text_in_temp(expression)
        }
        return wanted == builtins.string_id ? builtins.string_id : builtins.text_view
    case ExprKind.Boolean:
        return builtins.bool_id
    case ExprKind.Ident:
        return tc_check_identifier(expression, wanted)
    case ExprKind.Unary:
        op := LexKind(kc_tc_expr(expression, 1))
        if op == LexKind.Amp {
            tc_error(expression, (kc_english() ? "'*' passes write access to a * parameter only, as in f(*x)" : "«*» передаёт доступ для изменения только в *-параметр: f(*x)"))
            return kc_typecheck_expr(left, wanted)
        }
        if op == LexKind.Bang {
            type_id := kc_typecheck_expr(left, builtins.bool_id)
            if type_id != builtins.bool_id {
                tc_error(expression, (kc_english() ? "'!' requires bool, got {tc_name(type_id)}" : "«!» — для bool, а здесь {tc_name(type_id)}"))
            }
            return builtins.bool_id
        }
        if op == LexKind.Tilde {
            type_id := kc_typecheck_expr(left, wanted)
            if !tc_integer(type_id) && !(kc_tc_type(type_id, 5) != 0 && tc_integer(kc_tc_type(type_id, 1))) {
                tc_error(expression, (kc_english() ? "'~' requires an integer, got {tc_name(type_id)}" : "«~» — для целых, а здесь {tc_name(type_id)}"))
            }
            return type_id
        }
        if op == LexKind.Minus && tc_expr_kind(left) == ExprKind.Integer {
            tc_set_context(5, left)
        }
        type_id := kc_typecheck_expr(left, wanted)
        if tc_boxed(type_id) {
            type_id = tc_unbox(left)
        }
        if tc_half(type_id) {
            tc_widen(left, builtins.f32_id)
            type_id = builtins.f32_id
        }
        if !tc_numeric(type_id) && !tc_algebra(type_id) && kc_tc_type(type_id, 5) == 0 {
            spelling := op == LexKind.Minus ? "-" : "+"
            tc_error(expression, (kc_english() ? "'{spelling}' requires a number, got {tc_name(type_id)}" : "«{spelling}» — для чисел, а здесь {tc_name(type_id)}"))
        }
        return type_id
    case ExprKind.Binary:
        return tc_check_binary(expression, wanted)
    case ExprKind.Switch:
        return kc_check_switch_expression(expression, wanted)
    case ExprKind.Conditional:
        return tc_check_conditional(expression, wanted)
    case ExprKind.Call:
        return kc_typecheck_call(expression, wanted)
    case ExprKind.Field:
        return tc_check_field(expression)
    case ExprKind.Index:
        return tc_check_index(expression, wanted)
    case ExprKind.Literal:
        return tc_check_struct_literal(expression, wanted)
    case ExprKind.Variadic:
        element := wanted != 0 && tc_kind(wanted) == TcTypeKind.List ? kc_tc_type(wanted, 1) : builtins.int_id
        for index in 0..kc_tc_expr(expression, 12) {
            argument := kc_tc_item(0, expression, index)
            if kc_tc_expr(argument, 2) == 0 || tc_literal(argument) {
                _ = kc_typecheck_expr(argument, element)
            }
            if !(element == builtins.text_view && tc_string(kc_tc_expr(argument, 2))) {
                tc_expect_assignable(argument, element)
            }
            tc_used(argument)
        }
        return wanted != 0 ? wanted : ti_type(TcTypeKind.List, builtins.int_id, 0, TiShape.Slice)
    case ExprKind.Range:
        tc_error(expression, (kc_english() ? "range a..b is only valid in for" : "диапазон a..b — только в for"))
        return builtins.int_id
    case ExprKind.None:
        if wanted != 0 && tc_kind(wanted) == TcTypeKind.Option {
            return wanted
        }
        suffix := wanted != 0 ? (kc_english() ? ", expected {tc_name(wanted)}" : ", а здесь нужен {tc_name(wanted)}") : ""
        tc_error(expression, (kc_english() ? "none requires an optional type T?{suffix}" : "none — для T? (значение или ничего){suffix}"))
        return ti_type(TcTypeKind.Option, builtins.int_id)
    case ExprKind.Nil:
        return wanted != 0 && (wanted == builtins.error_id || tc_kind(wanted) == TcTypeKind.Union) ? wanted : builtins.error_id
    case ExprKind.Catch:
        return kc_check_catch(expression, wanted)
    case ExprKind.OptionalField:
        return tc_check_optional_field(expression)
    case ExprKind.Cast:
        target := kc_typecheck_resolve_type(kc_tc_expr(expression, 6))
        source := kc_typecheck_expr(left, 0)
        tc_used(left)
        if !tc_integer(source) || !tc_integer(target) || tc_kind(source) == TcTypeKind.Enum || tc_kind(target) == TcTypeKind.Enum {
            tc_error(expression, (kc_english() ? "as wraps integers by keeping the low bits. Use {tc_name(target)}(x) for float to integer or {tc_name(target)}(x) for number to enum" : "as — между целыми (по кругу: младшие биты); дробное в целое — {tc_name(target)}(x), из числа в перечисление — {tc_name(target)}(x)"))
        }
        return target
    case ExprKind.Procedure:
        if tc_is_arrow(expression) {
            type_id := tc_check_arrow(expression, wanted, false)
            callee := kc_tc_expr(expression, 7)
            if kc_tc_proc(callee, 1) == 0 || kc_tc_proc(callee, 2) != 0 {
                return type_id
            }
        }
        return tc_procedure_value(expression, kc_tc_expr(expression, 7))
    case ExprKind.Unbox:
        type_id := kc_typecheck_expr(left, 0)
        return tc_boxed(type_id) ? kc_tc_type(type_id, 1) : type_id
    case ExprKind.Group:
        return tc_check_group(expression)
    case ExprKind.Fallback:
        return tc_check_fallback(expression, wanted)
    }
    return builtins.int_id
}

// Existing native entry points route here so all callers use one hosted rule.
fun kc_typecheck_has_float(expression: int) -> bool = tc_has_float(expression)

fun kc_typecheck_lookup_ident(expression: int) -> int = tc_lookup_ident(expression)

fun kc_typecheck_resolve_alias(symbol: int) {
    tc_resolve_alias(symbol)
}

export fun kc_typecheck_require_empty(expression, type_id, why: int) {
    tc_require_empty(expression, type_id, tc_text(11, why))
}

fun kc_typecheck_unwrapped(expression, target: int) -> int = tc_check_unwrapped(expression, target)

fun kc_typecheck_seen(owner: int, visible: bool, from: int) -> bool {
    return visible || owner == 0 || from == 0 || owner == from || kc_tc_binding_package(owner)
}

