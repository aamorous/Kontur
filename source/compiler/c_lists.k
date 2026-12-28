// SoA owns one allocation per field. AoSoA keeps an array of fixed-width
// blocks and rounds the capacity up to the next complete block.
fun cp_columns(output, type_id, element: int, name, item, option: &string) {
    count := kc_tc_type(element, 23)
    block := kc_ce_type(type_id, 1)
    check := "\tif ((u64)i >= (u64)l->len) k_index_panic(where, i, l->len);\n"
    cp_put(output, "static void {name}_grow({name} *l, k_int need) {{\n\tk_int c = k_list_room(l->cap, sizeof({item}), need);\n")
    if block > 0 {
        cp_put(output, "\tif ((u64)c > (u64)INT64_MAX - {block - 1}) k_panic(\"aosoa\", \"capacity overflow\");\n\tc = (c + {block - 1}) / {block} * {block};\n")
        cp_put(output, "\tif ((u64)(c / {block}) > SIZE_MAX / sizeof *l->blocks) k_panic(\"aosoa\", \"capacity overflow\");\n\tl->blocks = ({name}_Block *)k_realloc(l->blocks, (size_t)(c / {block}) * sizeof *l->blocks);\n\tl->cap = c;\n}}\n")
    } else {
        for index in 0..count {
            field := cp_name(CpName.Field, element, index)
            column := cp_type(kc_tc_field(element, index, 0))
            cp_put(output, "\tl->{field} = ({column} *)k_realloc(l->{field}, (size_t)c * sizeof({column}));\n")
        }
        cp_put(output, "\tl->cap = c;\n}}\n")
    }
    cp_put(output, "static {item} {name}_load_(const {name} *l, k_int i) {{\n\t{item} v;\n")
    for index in 0..count {
        field := cp_name(CpName.Field, element, index)
        if block > 0 {
            cp_put(output, "\tv.{field} = l->blocks[(u64)i / {block}].{field}[(u64)i % {block}];\n")
        } else {
            cp_put(output, "\tv.{field} = l->{field}[i];\n")
        }
    }
    cp_put(output, "\treturn v;\n}}\n")
    cp_put(output, "static void {name}_put_({name} *l, k_int i, {item} v) {{\n")
    for index in 0..count {
        field := cp_name(CpName.Field, element, index)
        if block > 0 {
            cp_put(output, "\tl->blocks[(u64)i / {block}].{field}[(u64)i % {block}] = v.{field};\n")
        } else {
            cp_put(output, "\tl->{field}[i] = v.{field};\n")
        }
    }
    cp_put(output, "}}\n")
    cp_put(output, "static {item} {name}_load(const {name} *l, k_int i, const char *where) {{\n{check}\treturn {name}_load_(l, i);\n}}\n")
    cp_put(output, "static void {name}_put({name} *l, k_int i, {item} v, const char *where) {{\n{check}\t{name}_put_(l, i, v);\n}}\n")
    for index in 0..count {
        field := cp_name(CpName.Field, element, index)
        column := cp_type(kc_tc_field(element, index, 0))
        if block > 0 {
            cp_put(output, "static {column} *{name}_f_{field}_({name} *l, k_int i) {{ return &l->blocks[(u64)i / {block}].{field}[(u64)i % {block}]; }}\n")
            cp_put(output, "static {column} *{name}_f_{field}({name} *l, k_int i, const char *where) {{\n{check}\treturn &l->blocks[(u64)i / {block}].{field}[(u64)i % {block}];\n}}\n")
        } else {
            cp_put(output, "static {column} *{name}_f_{field}({name} *l, k_int i, const char *where) {{\n{check}\treturn &l->{field}[i];\n}}\n")
        }
    }
    cp_put(output, "static void {name}_push({name} *l, {item} v) {{\n\tif (l->len == l->cap) {name}_grow(l, l->len + 1);\n\t{name}_put_(l, l->len++, v);\n}}\n")
    if block > 0 {
        cp_put(output, "static void {name}_insert({name} *l, k_int i, {item} v, const char *where) {{\n\tif ((u64)i > (u64)l->len) k_index_panic(where, i, l->len);\n\tif (l->len == l->cap) {name}_grow(l, l->len + 1);\n\tfor (k_int j = l->len; j > i; j--) {name}_put_(l, j, {name}_load_(l, j - 1));\n\t{name}_put_(l, i, v);\n\tl->len++;\n}}\n")
    } else {
        cp_put(output, "static void {name}_insert({name} *l, k_int i, {item} v, const char *where) {{\n\tif ((u64)i > (u64)l->len) k_index_panic(where, i, l->len);\n\tif (l->len == l->cap) {name}_grow(l, l->len + 1);\n")
        for index in 0..count {
            field := cp_name(CpName.Field, element, index)
            cp_put(output, "\tmemmove(&l->{field}[i + 1], &l->{field}[i], sizeof *l->{field} * (size_t)(l->len - i));\n")
        }
        cp_put(output, "\t{name}_put_(l, i, v);\n\tl->len++;\n}}\n")
    }
    cp_put(output, "static void {name}_swap({name} *l, k_int i, k_int j, const char *where) {{\n{check}\tif ((u64)j >= (u64)l->len) k_index_panic(where, j, l->len);\n\t{item} v = {name}_load_(l, i);\n\t{name}_put_(l, i, {name}_load_(l, j));\n\t{name}_put_(l, j, v);\n}}\n")
    cp_put(output, "static {name} {name}_of(const {item} *v, k_int n) {{\n\t{name} l = {{0}};\n\tif (n > 0) {name}_grow(&l, n);\n\tfor (k_int i = 0; i < n; i++) {name}_put_(&l, i, v[i]);\n\tl.len = n;\n\treturn l;\n}}\n")
    cp_put(output, "static {option} {name}_pop({name} *l) {{\n\t{option} r = {{0}};\n\tif (l->len > 0) {{\n\t\tr.value = {name}_load_(l, --l->len);\n\t\tr.ok = true;\n\t}}\n\treturn r;\n}}\n")
    cp_put(output, "static {option} {name}_get({name} *l, k_int i) {{\n\t{option} r = {{0}};\n\tif ((u64)i < (u64)l->len) {{\n\t\tr.value = {name}_load_(l, i);\n\t\tr.ok = true;\n\t}}\n\treturn r;\n}}\n")
    if block > 0 {
        cp_put(output, "static {item} {name}_remove({name} *l, k_int i, const char *where) {{\n{check}\t{item} v = {name}_load_(l, i);\n\tfor (k_int j = i; j + 1 < l->len; j++) {name}_put_(l, j, {name}_load_(l, j + 1));\n\tl->len--;\n\treturn v;\n}}\n")
        cp_put(output, "static {item} {name}_swap_remove({name} *l, k_int i, const char *where) {{\n{check}\t{item} v = {name}_load_(l, i);\n\tl->len--;\n\tif (i != l->len) {name}_put_(l, i, {name}_load_(l, l->len));\n\treturn v;\n}}\n")
        cp_put(output, "static void {name}_clear({name} *l) {{ l->len = 0; }}\n")
        cp_put(output, "static void {name}_drop({name} *x) {{ free(x->blocks); *x = ({name}){{0}}; }}\n")
        // The spare lanes of the final block are uninitialized.
        cp_put(output, "static {name} {name}_clone({name} x) {{\n\t{name} r = {{0}};\n\tif (x.len == 0) return r;\n\t{name}_grow(&r, x.len);\n\tfor (k_int i = 0; i < x.len; i++) {name}_put_(&r, i, {name}_load_(&x, i));\n\tr.len = x.len;\n\treturn r;\n}}\n")
        return
    }
    cp_put(output, "static {item} {name}_remove({name} *l, k_int i, const char *where) {{\n{check}\t{item} v = {name}_load_(l, i);\n")
    for index in 0..count {
        field := cp_name(CpName.Field, element, index)
        cp_put(output, "\tmemmove(&l->{field}[i], &l->{field}[i + 1], sizeof *l->{field} * (size_t)(l->len - i - 1));\n")
    }
    cp_put(output, "\tl->len--;\n\treturn v;\n}}\n")
    cp_put(output, "static {item} {name}_swap_remove({name} *l, k_int i, const char *where) {{\n{check}\t{item} v = {name}_load_(l, i);\n\tl->len--;\n\t{name}_put_(l, i, {name}_load_(l, l->len));\n\treturn v;\n}}\n")
    cp_put(output, "static void {name}_clear({name} *l) {{ l->len = 0; }}\n")
    cp_put(output, "static void {name}_drop({name} *x) {{\n")
    for index in 0..count {
        field := cp_name(CpName.Field, element, index)
        cp_put(output, "\tfree(x->{field});\n")
    }
    cp_put(output, "\t*x = ({name}){{0}};\n}}\n")
    cp_put(output, "static {name} {name}_clone({name} x) {{\n\t{name} r = {{0}};\n\tif (x.len == 0) return r;\n\t{name}_grow(&r, x.len);\n")
    for index in 0..count {
        field := cp_name(CpName.Field, element, index)
        cp_put(output, "\tmemcpy(r.{field}, x.{field}, sizeof *x.{field} * (size_t)x.len);\n")
    }
    cp_put(output, "\tr.len = x.len;\n\treturn r;\n}}\n")
}

fun cp_list_support(output, type_id: int) {
    name := cp_type(type_id)
    element := kc_tc_type(type_id, 1)
    item, option := cp_type(element), cp_option(element)
    if kc_tc_type(type_id, 18) != 0 {
        cp_columns(output, type_id, element, &name, &item, &option)
        cp_put(output, "static void {name}_reserve({name} *l, k_int n, const char *where) {{ if (n < 0) k_panic(where, \"reserve: negative capacity\"); if (n > l->cap) {name}_grow(l, n); }}\n")
        return
    }
    cp_put(output, "static void {name}_reserve({name} *l, k_int n, const char *where) {{ if (n < 0) k_panic(where, \"reserve: negative capacity\"); if (n > l->cap) l->data = k_list_grow_storage(l->data, l->len, &l->cap, sizeof({item}), n, &l->in); }}\n")
    cp_put(output, "static void {name}_push({name} *l, {item} v) {{\n\tif (l->len == l->cap) l->data = k_list_grow_storage(l->data, l->len, &l->cap, sizeof({item}), l->len + 1, &l->in);\n\tl->data[l->len++] = v;\n}}\n")
    cp_put(output, "static void {name}_insert({name} *l, k_int i, {item} v, const char *where) {{\n\tif ((u64)i > (u64)l->len) k_index_panic(where, i, l->len);\n\t{name}_reserve(l, l->len + 1, where);\n\tmemmove(&l->data[i + 1], &l->data[i], sizeof *l->data * (size_t)(l->len - i));\n\tl->data[i] = v;\n\tl->len++;\n}}\n")
    cp_put(output, "static void {name}_swap({name} *l, k_int i, k_int j, const char *where) {{\n\tif ((u64)i >= (u64)l->len) k_index_panic(where, i, l->len);\n\tif ((u64)j >= (u64)l->len) k_index_panic(where, j, l->len);\n\t{item} v = l->data[i];\n\tl->data[i] = l->data[j];\n\tl->data[j] = v;\n}}\n")
    cp_put(output, "static {item} *{name}_at({name} *l, k_int i, const char *where) {{\n\tif ((u64)i >= (u64)l->len) k_index_panic(where, i, l->len);\n\treturn &l->data[i];\n}}\n")
    // Slices point into their owner and have no spare capacity of their own.
    cp_put(output, "static {name} {name}_part({item} *data, k_int len, k_int a, k_int b, bool to_end, const char *where) {{\n\tif (to_end) b = len;\n\tk_part_check(a, b, len, where);\n\t{name} r = {{data + a, b - a, 0}};\n\treturn r;\n}}\n")
    cp_put(output, "static {option} {name}_pop({name} *l) {{\n\t{option} r = {{0}};\n\tif (l->len > 0) {{\n\t\tr.value = l->data[--l->len];\n\t\tr.ok = true;\n\t}}\n\treturn r;\n}}\n")
    cp_put(output, "static {item} *{name}_ref({name} *l, k_int i) {{ return (u64)i < (u64)l->len ? &l->data[i] : 0; }}\n")
    cp_put(output, "static {item} {name}_remove({name} *l, k_int i, const char *where) {{\n\tif ((u64)i >= (u64)l->len) k_index_panic(where, i, l->len);\n\t{item} v = l->data[i];\n\tmemmove(&l->data[i], &l->data[i + 1], sizeof({item}) * (size_t)(l->len - i - 1));\n\tl->len--;\n\treturn v;\n}}\n")
    cp_put(output, "static {item} {name}_swap_remove({name} *l, k_int i, const char *where) {{\n\tif ((u64)i >= (u64)l->len) k_index_panic(where, i, l->len);\n\t{item} v = l->data[i];\n\tl->data[i] = l->data[--l->len];\n\treturn v;\n}}\n")
    cp_put(output, "static {option} {name}_get({name} *l, k_int i) {{\n\t{option} r = {{0}};\n\tif ((u64)i < (u64)l->len) {{\n\t\tr.value = l->data[i];\n\t\tr.ok = true;\n\t}}\n\treturn r;\n}}\n")
    cp_put(output, "static {name} {name}_of({item} const *v, k_int n) {{\n\t{name} l = {{0}};\n\tl.data = ({item} *)k_alloc(sizeof({item}) * (size_t)n);\n\tmemcpy(l.data, v, sizeof({item}) * (size_t)n);\n\tl.len = l.cap = n;\n\treturn l;\n}}\n")
    cp_put(output, "static void {name}_clear({name} *l) {{\n")
    if kc_tc_type(element, 12) != 0 {
        cp_put(output, "\tfor (k_int i = 0; i < l->len; i++) {cp_drop(element)}(&l->data[i]);\n")
    }
    cp_put(output, "\tl->len = 0;\n}}\n")
    // Arena storage survives clear, but still owns each of the elements.
    cp_put(output, "static void {name}_drop({name} *x) {{\n\t{name}_clear(x);\n\tif (!x->in) k_small_put(x->data, sizeof(*x->data) * (size_t)x->cap);\n\t*x = ({name}){{0}};\n}}\n")
    cp_put(output, "static {name} {name}_clone({name} x) {{\n\t{name} r = {{0}};\n\tif (x.len == 0) return r;\n\tr.data = ({item} *)k_alloc(sizeof({item}) * (size_t)x.len);\n\tr.cap = x.len;\n")
    clone := cp_clone(element, "x.data[i]")
    cp_put(output, "\tfor (k_int i = 0; i < x.len; i++) r.data[i] = {clone};\n\tr.len = x.len;\n\treturn r;\n}}\n")
}

