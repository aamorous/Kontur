fun cp_drop(type_id: int) -> string = cp_name(CpName.Drop, type_id)

fun cp_clone(type_id: int, expression: &string) -> string {
    if kc_tc_type(type_id, 12) == 0 {
        return expression.clone()
    }
    return "{cp_type(type_id)}_clone({expression})"
}

fun cp_option(element: int) -> string = cp_type(ti_type(TcTypeKind.Option, element))

fun cp_support_prototypes(output, type_id: int) {
    name := cp_type(type_id)
    kind := tc_kind(type_id)
    element := kc_tc_type(type_id, 1)
    item := element == 0 ? "" : cp_type(element)
    if kc_tc_type(type_id, 12) != 0 {
        cp_put(output, "static void {name}_drop({name} *x);\n")
        cp_put(output, "static {name} {name}_take({name} *x);\n")
    }
    switch kind {
    case TcTypeKind.Thread:
        cp_put(output, "static {item} {name}_wait({name} *j, const char *where);\n")
    case TcTypeKind.Future:
        cp_put(output, "static {item} {name}_wait({name} *h, const char *where);\n")
        cp_put(output, "static bool {name}_ready({name} h);\n")
    case TcTypeKind.Shared:
        cp_put(output, "static {name} {name}_new({item} v);\n")
        cp_put(output, "static {item} *{name}_at({name} s, const char *where);\n")
    case TcTypeKind.Mutex:
        shared := kc_tc_type(type_id, 36) != 0
        reader := shared ? ", k_RWGuard *guard, bool read" : ""
        guard := shared ? ", k_RWGuard *guard" : ""
        cp_put(output, "static {name} {name}_new({item} v);\n")
        cp_put(output, "static {item} *{name}_enter({name} m, const char *where{reader});\n")
        cp_put(output, "static bool {name}_held({name} m);\n")
        cp_put(output, "static void {name}_leave({name} *m{guard});\n")
    case TcTypeKind.Atomic:
        cp_put(output, "static {name} {name}_new({item} v);\n")
        cp_put(output, "static {item} {name}_load({name} a, const char *where);\n")
        cp_put(output, "static void {name}_store({name} a, {item} v, const char *where);\n")
        cp_put(output, "static {item} {name}_swap({name} a, {item} v, const char *where);\n")
        cp_put(output, "static bool {name}_compare_swap({name} a, {item} old, {item} v, const char *where);\n")
        if element != builtins.bool_id {
            cp_put(output, "static {item} {name}_add({name} a, {item} d, const char *where);\n")
        }
    case TcTypeKind.Map:
        key := cp_type(kc_typecheck_map_key_argument(type_id))
        option := cp_option(element)
        cp_put(output, "static void {name}_install({name} *dst, {name} next);\n")
        cp_put(output, "static void {name}_place({name} *m, k_int n);\n")
        cp_put(output, "static {name} {name}_clone_in({name} x, k_ArenaS *in);\n")
        cp_put(output, "static k_int {name}_find({name} *m, {key} k, u64 h);\n")
        cp_put(output, "static void {name}_put({name} *m, {key} k, {item} v);\n")
        cp_put(output, "static {item} *{name}_at({name} *m, {key} k, const char *where);\n")
        cp_put(output, "static {item} *{name}_at_or_zero({name} *m, {key} k);\n")
        cp_put(output, "static {item} *{name}_ref({name} *m, {key} k);\n")
        cp_put(output, "static {option} {name}_get({name} *m, {key} k);\n")
        cp_put(output, "static {option} {name}_remove({name} *m, {key} k);\n")
        cp_put(output, "static void {name}_clear({name} *m);\n")
        cp_put(output, "static void {name}_reserve({name} *m, k_int n, const char *where);\n")
    case TcTypeKind.Pool:
        option := cp_option(element)
        cp_put(output, "static k_Handle {name}_add({name} *p, {item} v);\n")
        cp_put(output, "static {item} *{name}_ref({name} *p, k_Handle h);\n")
        cp_put(output, "static {item} *{name}_at({name} *p, k_Handle h, const char *where);\n")
        cp_put(output, "static bool {name}_has({name} *p, k_Handle h);\n")
        cp_put(output, "static {option} {name}_remove({name} *p, k_Handle h);\n")
        cp_put(output, "static {option} {name}_get({name} *p, k_Handle h);\n")
        cp_put(output, "static void {name}_clear({name} *p);\n")
    case TcTypeKind.Channel:
        option := cp_option(element)
        cp_put(output, "static {name} {name}_new(k_int cap, const char *where);\n")
        cp_put(output, "static void {name}_send({name} ch, {item} v, const char *where);\n")
        cp_put(output, "static {option} {name}_recv({name} ch, const char *where);\n")
        cp_put(output, "static void {name}_close({name} ch, const char *where);\n")
        cp_put(output, "static {option} {name}_try_recv({name} ch, const char *where);\n")
    default:
    }
    cp_put(output, "static {name} {name}_clone({name} x);\n")
    if kind == TcTypeKind.Box {
        cp_put(output, "static {name} {name}_new({item} v);\n")
        cp_put(output, "static {item} *{name}_at({name} b, const char *where);\n")
    } else if kind == TcTypeKind.List {
        option := cp_option(element)
        cp_put(output, "static void {name}_insert({name} *l, k_int i, {item} v, const char *where);\n")
        cp_put(output, "static void {name}_swap({name} *l, k_int i, k_int j, const char *where);\n")
        cp_put(output, "static void {name}_reserve({name} *l, k_int n, const char *where);\n")
        cp_put(output, "static void {name}_push({name} *l, {item} v);\n")
        if kc_tc_type(type_id, 18) != 0 {
            cp_put(output, "static {name} {name}_of(const {item} *v, k_int n);\n")
            cp_put(output, "static {item} {name}_load_(const {name} *l, k_int i);\n")
            cp_put(output, "static {item} {name}_load(const {name} *l, k_int i, const char *where);\n")
            cp_put(output, "static void {name}_put_({name} *l, k_int i, {item} v);\n")
            cp_put(output, "static void {name}_put({name} *l, k_int i, {item} v, const char *where);\n")
            for index in 0..kc_tc_type(element, 23) {
                column := cp_type(kc_tc_field(element, index, 0))
                field := cp_name(CpName.Field, element, index)
                cp_put(output, "static {column} *{name}_f_{field}({name} *l, k_int i, const char *where);\n")
            }
        } else {
            cp_put(output, "static {name} {name}_part({item} *data, k_int len, k_int a, k_int b, bool to_end, const char *where);\n")
            cp_put(output, "static {name} {name}_of({item} const *v, k_int n);\n")
            cp_put(output, "static {item} *{name}_at({name} *l, k_int i, const char *where);\n")
        }
        cp_put(output, "static {option} {name}_pop({name} *l);\n")
        cp_put(output, "static {item} {name}_remove({name} *l, k_int i, const char *where);\n")
        cp_put(output, "static {item} {name}_swap_remove({name} *l, k_int i, const char *where);\n")
        if kc_tc_type(type_id, 18) == 0 {
            cp_put(output, "static {item} *{name}_ref({name} *l, k_int i);\n")
        }
        cp_put(output, "static {option} {name}_get({name} *l, k_int i);\n")
        cp_put(output, "static void {name}_clear({name} *l);\n")
    }
}

