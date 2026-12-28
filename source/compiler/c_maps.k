// Slots refer to a dense entry array. For integer keys a failed probe
// carries the vacant slot back to insert. Rehashing invalidates that hint.
fun cp_map_support(output, type_id: int) {
    name := cp_type(type_id)
    element := kc_tc_type(type_id, 1)
    key_type := kc_tc_type(type_id, 2)
    kind := tc_kind(key_type)
    key, item := cp_type(kc_typecheck_map_key_argument(type_id)), cp_type(element)
    option := cp_option(element)
    strings := key_type == builtins.string_id
    integers := kind == TcTypeKind.Int
    grouped := strings || kind == TcTypeKind.Struct || kind == TcTypeKind.Array || kind == TcTypeKind.Union
    hash := integers ? "k_map_int_hash((u64)k, m->nslot)" : strings ? "k_hash_str(k)" : cp_key_hash(key_type, "k")
    entry_hash := integers ? "k_map_int_hash((u64)m->e[i].key, m->nslot)" : "m->e[i].hash"
    last_hash := integers ? "k_map_int_hash((u64)m->e[last].key, m->nslot)" : "m->e[last].hash"
    same := strings ? "k_str_eq(k_String_view(m->e[s].key), k)" : cp_value_equal(key_type, "m->e[s].key", "k")
    keep_key := strings ? "k_String_from(k)" : cp_clone(key_type, "k")
    if grouped {
        cp_put(output, "static k_int {name}_find({name} *m, {key} k, u64 h) {{\n\tif (!m->nslot) return -1;\n")
        cp_put(output, "\tfor (k_int g = k_map_group(h, m->nslot);; g = (g + 8) & (m->nslot - 1)) {{\n\t\tk_MapGroup *bucket = k_map_bucket(m->slot, g);\n\t\tu64 group = k_map_load(bucket->tags);\n\t\tu64 hits = k_map_matches(group, (u8)(h >> 57));\n\t\twhile (hits) {{\n\t\t\tint32_t s = bucket->entries[k_map_lane(hits)];\n")
        cp_put(output, "\t\t\tif (m->e[s].hash == h && {same}) return s;\n\t\t\thits &= hits - 1;\n\t\t}}\n\t\tif (k_map_matches(group, K_MAP_EMPTY)) return -1;\n\t}}\n}}\n")
        cp_put(output, "static void {name}_place({name} *m, k_int n) {{\n\tk_map_insert_slot(m->slot, m->nslot, &m->ndel, m->e[n].hash, (int32_t)n);\n}}\n")
    } else {
        miss := integers ? "-1 - i" : "-1"
        cp_put(output, "static k_int {name}_find({name} *m, {key} k, u64 h) {{\n\tif (!m->nslot) return -1;\n")
        cp_put(output, "\tfor (k_int i = (k_int)(h & (u64)(m->nslot - 1));; i = (i + 1) & (m->nslot - 1)) {{\n\t\tint32_t s = m->slot[i];\n\t\tif (s == -1) return {miss};\n")
        cp_put(output, "\t\tif (s >= 0 && {same}) return s;\n\t}}\n}}\n")
        cp_put(output, "static void {name}_place({name} *m, k_int i) {{\n\tk_map_linear_place(m->slot, m->nslot, &m->ndel, {entry_hash}, (int32_t)i);\n}}\n")
    }
    group_flag := grouped ? "true" : "false"
    entry_slot := grouped ? "k_map_entry_slot" : "k_map_linear_slot"
    moved_slot := grouped ? "k_map_bucket(m->slot, moved)->entries[moved & 7]" : "m->slot[moved]"
    cp_put(output, "static void {name}_rehash_to({name} *m, k_int need) {{\n\tk_int n = m->nslot ? m->nslot : 8;\n\tif (need > INT32_MAX) k_panic(\"memory\", \"map: too many entries\");\n\twhile (n * 3 <= need * 4) n *= 2;\n")
    cp_put(output, "\tint32_t *slots = k_map_slots(n, m->in, {group_flag});\n\tif (!m->in) free(m->slot);\n\tm->slot = slots;\n\tm->nslot = n;\n\tm->ndel = 0;\n\tfor (k_int i = 0; i < m->len; i++) {name}_place(m, i);\n}}\n")
    cp_put(output, "static void {name}_rehash({name} *m) {{ {name}_rehash_to(m, m->len + 1); }}\n")
    cp_put(output, "static void {name}_reserve({name} *m, k_int n, const char *where) {{\n\tif (n < 0 || n > INT32_MAX || (u64)n > SIZE_MAX / sizeof({name}E)) k_panic(where, \"reserve(n): map capacity does not fit\");\n\tif (n == 0) return;\n")
    cp_put(output, "\tif (n > m->cap) m->e = k_map_grow(m->e, m->len, &m->cap, sizeof({name}E), n, m->in);\n\tif (n * 4 >= m->nslot * 3 || m->ndel) {name}_rehash_to(m, n > m->len ? n : m->len + 1);\n}}\n")
    cp_put(output, "static void {name}_unlink({name} *m, k_int i) {{\n")
    if grouped {
        cp_put(output, "\tk_int at = k_map_entry_slot(m->slot, m->nslot, m->e[i].hash, (int32_t)i);\n\tk_map_bucket(m->slot, at)->tags[at & 7] = K_MAP_DELETED;\n")
    } else {
        cp_put(output, "\tm->slot[k_map_linear_slot(m->slot, m->nslot, {entry_hash}, (int32_t)i)] = -2;\n")
    }
    cp_put(output, "\tm->ndel++;\n\tk_int last = --m->len;\n\tif (i != last) {{\n\t\tk_int moved = {entry_slot}(m->slot, m->nslot, {last_hash}, (int32_t)last);\n\t\tm->e[i] = m->e[last];\n\t\t{moved_slot} = (int32_t)i;\n\t}}\n}}\n")
    insert_arg := integers ? "i" : "h"
    miss_type := integers ? "k_int miss" : "u64 h"
    rehash := integers ? "{{ {name}_rehash(m); miss = 0; }}" : "{name}_rehash(m);"
    save_hash := integers ? "" : ", .hash = h"
    fallback := integers ? "else " : ""
    cp_put(output, "static void {name}_insert({name} *m, {key} k, {item} v, {miss_type}) {{\n")
    cp_put(output, "\tif ((m->len + m->ndel + 1) * 4 >= m->nslot * 3) {rehash}\n")
    cp_put(output, "\tif (m->len == m->cap) m->e = k_map_grow(m->e, m->len, &m->cap, sizeof({name}E), m->len + 1, m->in);\n")
    cp_put(output, "\tm->e[m->len] = ({name}E){{.key = {keep_key}, .value = v{save_hash}}};\n")
    if integers {
        cp_put(output, "\tif (miss < 0 && !m->ndel) m->slot[-1 - miss] = (int32_t)m->len;\n")
    }
    cp_put(output, "\t{fallback}{name}_place(m, m->len);\n\tm->len++;\n}}\n")
    cp_put(output, "static void {name}_put({name} *m, {key} k, {item} v) {{\n\tu64 h = {hash};\n\tk_int i = {name}_find(m, k, h);\n")
    cp_put(output, "\tif (i >= 0) {{\n")
    if kc_tc_type(element, 12) != 0 {
        cp_put(output, "\t\t{cp_drop(element)}(&m->e[i].value);\n")
    }
    cp_put(output, "\t\tm->e[i].value = v;\n\t\treturn;\n\t}}\n")
    cp_put(output, "\t{name}_insert(m, k, v, {insert_arg});\n}}\n")
    cp_put(output, "static {item} *{name}_at({name} *m, {key} k, const char *where) {{\n\tk_int i = {name}_find(m, k, {hash});\n")
    if strings {
        cp_put(output, "\tif (i < 0) {{\n\t\tchar b[160];\n\t\tsnprintf(b, sizeof b, \"нет ключа «%.*s» (m.has(k), m.get(k) — проверить)\", (int)(k.len < 100 ? k.len : 100), (const char *)k.ptr);\n\t\tk_panic(where, b);\n\t}}\n")
    } else if integers || kind == TcTypeKind.Enum || key_type == builtins.bool_id {
        cp_put(output, "\tif (i < 0) {{\n\t\tchar b[96];\n\t\tsnprintf(b, sizeof b, \"нет ключа %lld (m.has(k), m.get(k) — проверить)\", (long long)k);\n\t\tk_panic(where, b);\n\t}}\n")
    } else {
        cp_put(output, "\tif (i < 0) k_panic(where, \"нет такого ключа (m.has(k), m.get(k) — проверить)\");\n")
    }
    cp_put(output, "\treturn &m->e[i].value;\n}}\n")
    cp_put(output, "static {item} *{name}_at_or_zero({name} *m, {key} k) {{\n\tu64 h = {hash};\n\tk_int i = {name}_find(m, k, h);\n\tif (i < 0) {{\n\t\t{name}_insert(m, k, {cp_default(element, false)}, {insert_arg});\n\t\ti = m->len - 1;\n\t}}\n\treturn &m->e[i].value;\n}}\n")
    cp_put(output, "static {item} *{name}_ref({name} *m, {key} k) {{\n\tk_int i = {name}_find(m, k, {hash});\n\treturn i >= 0 ? &m->e[i].value : 0;\n}}\n")
    cp_put(output, "static {option} {name}_get({name} *m, {key} k) {{\n\t{option} r = {{0}};\n\tk_int i = {name}_find(m, k, {hash});\n\tif (i >= 0) {{\n\t\tr.value = m->e[i].value;\n\t\tr.ok = true;\n\t}}\n\treturn r;\n}}\n")
    cp_put(output, "static {option} {name}_remove({name} *m, {key} k) {{\n\t{option} r = {{0}};\n\tk_int i = {name}_find(m, k, {hash});\n\tif (i < 0) return r;\n\tr.value = m->e[i].value;\n\tr.ok = true;\n")
    if kc_tc_type(key_type, 12) != 0 {
        cp_put(output, "\t{cp_drop(key_type)}(&m->e[i].key);\n")
    }
    cp_put(output, "\t{name}_unlink(m, i);\n\treturn r;\n}}\n")
    cp_put(output, "static void {name}_clear({name} *m) {{\n\tfor (k_int i = 0; i < m->len; i++) {{\n")
    if kc_tc_type(key_type, 12) != 0 {
        cp_put(output, "\t\t{cp_drop(key_type)}(&m->e[i].key);\n")
    }
    if kc_tc_type(element, 12) != 0 {
        cp_put(output, "\t\t{cp_drop(element)}(&m->e[i].value);\n")
    }
    clear := grouped ? "k_map_clear_groups(m->slot, m->nslot)" : "memset(m->slot, 0xff, (size_t)m->nslot * sizeof(*m->slot))"
    cp_put(output, "\t}}\n\tm->len = 0;\n\tif (m->nslot) {clear};\n\tm->ndel = 0;\n}}\n")
    cp_put(output, "static void {name}_drop({name} *m) {{\n\t{name}_clear(m);\n\tif (!m->in) {{ free(m->e); free(m->slot); }}\n\t*m = ({name}){{0}};\n}}\n")
    // put borrows and clones owning keys exactly once.
    cloned_key := strings ? "k_String_view(x.e[i].key)" : "x.e[i].key"
    clone := cp_clone(element, "x.e[i].value")
    cp_put(output, "static {name} {name}_clone_in({name} x, k_ArenaS *in) {{\n\t{name} r = {{.in = in}};\n\t{name}_reserve(&r, x.len, \"clone\");\n\tfor (k_int i = 0; i < x.len; i++) {{\n\t\t{item} value = {clone};\n\t\t{name}_put(&r, {cloned_key}, value);\n\t}}\n\treturn r;\n}}\n")
    cp_put(output, "static {name} {name}_clone({name} x) {{ return {name}_clone_in(x, NULL); }}\n")
    // Replacement retains the destination arena without calling Clone.
    cp_put(output, "static void {name}_install({name} *dst, {name} next) {{\n")
    cp_put(output, "\tif (!dst->in) {{ {name}_drop(dst); *dst = next; return; }}\n")
    cp_put(output, "\t{name}_clear(dst);\n\t{name}_reserve(dst, next.len, \"map replacement\");\n")
    cp_put(output, "\tif (next.len) memcpy(dst->e, next.e, (size_t)next.len * sizeof(*dst->e));\n\tdst->len = next.len;\n")
    cp_put(output, "\tfor (k_int i = 0; i < dst->len; i++) {name}_place(dst, i);\n\tnext.len = 0;\n\t{name}_drop(&next);\n}}\n")
}

