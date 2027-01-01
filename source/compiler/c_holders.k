fun cp_pool_support(output, element: int, name, item: &string) {
    option := cp_option(element)
    owns := kc_tc_type(element, 12) != 0
    // Each pool salts new generations. A freed handle has an even generation.
    cp_put(output, "static k_Handle {name}_add({name} *p, {item} v) {{\n\tk_int i;\n")
    cp_put(output, "\tif (p->free_) {{\n\t\ti = p->free_ - 1;\n\t\tp->free_ = p->e[i].next;\n\t}} else {{\n")
    cp_put(output, "\t\tif (p->used == p->cap) p->e = k_list_grow(p->e, &p->cap, sizeof({name}E), p->used + 1);\n\t\tif (!p->salt) p->salt = k_pool_salt();\n\t\ti = p->used++;\n\t\tp->e[i].gen = p->salt;\n\t}}\n")
    cp_put(output, "\tp->e[i].gen++;\n\tp->e[i].value = v;\n\tp->e[i].next = 0;\n\tp->len++;\n\treturn (k_Handle){{(u32)i, p->e[i].gen}};\n}}\n")
    cp_put(output, "static {item} *{name}_ref({name} *p, k_Handle h) {{\n\treturn (h.gen & 1) && (k_int)h.index < p->used && p->e[h.index].gen == h.gen ? &p->e[h.index].value : 0;\n}}\n")
    cp_put(output, "static {item} *{name}_at({name} *p, k_Handle h, const char *where) {{\n\t{item} *x = {name}_ref(p, h);\n")
    cp_put(output, "\tif (!x) k_panic(where, h.gen ? \"по этой ручке элемента нет (удалён — или ручка другого pool): p.has(h) или if &e := p.get(h) — проверить\" : \"пустая ручка: её не давал add\");\n\treturn x;\n}}\n")
    cp_put(output, "static bool {name}_has({name} *p, k_Handle h) {{ return {name}_ref(p, h) != 0; }}\n")
    cp_put(output, "static void {name}_free_at({name} *p, k_int i) {{\n\tp->e[i].gen++;\n\tp->e[i].next = p->free_;\n\tp->free_ = (int32_t)(i + 1);\n\tp->len--;\n}}\n")
    cp_put(output, "static {option} {name}_remove({name} *p, k_Handle h) {{\n\t{option} r = {{0}};\n\t{item} *x = {name}_ref(p, h);\n\tif (!x) return r;\n\tr.value = *x;\n\tr.ok = true;\n\t{name}_free_at(p, h.index);\n\treturn r;\n}}\n")
    cp_put(output, "static {option} {name}_get({name} *p, k_Handle h) {{\n\t{option} r = {{0}};\n\t{item} *x = {name}_ref(p, h);\n\tif (x) {{\n\t\tr.value = *x;\n\t\tr.ok = true;\n\t}}\n\treturn r;\n}}\n")
    cp_put(output, "static void {name}_clear({name} *p) {{\n\tfor (k_int i = 0; i < p->used; i++) {{\n\t\tif (!(p->e[i].gen & 1)) continue;\n")
    if owns {
        cp_put(output, "\t\t{cp_drop(element)}(&p->e[i].value);\n")
    }
    cp_put(output, "\t\t{name}_free_at(p, i);\n\t}}\n}}\n")
    cp_put(output, "static void {name}_drop({name} *p) {{\n")
    if owns {
        cp_put(output, "\tfor (k_int i = 0; i < p->used; i++) if (p->e[i].gen & 1) {cp_drop(element)}(&p->e[i].value);\n")
    }
    cp_put(output, "\tfree(p->e);\n\t*p = ({name}){{0}};\n}}\n")
    cp_put(output, "static {name} {name}_clone({name} x) {{\n\t{name} r = x;\n\tif (!x.cap) return r;\n\tr.e = ({name}E *)k_alloc(sizeof({name}E) * (size_t)x.cap);\n\tmemcpy(r.e, x.e, sizeof({name}E) * (size_t)x.used);\n")
    if owns {
        clone := cp_clone(element, "x.e[i].value")
        cp_put(output, "\tfor (k_int i = 0; i < x.used; i++) if (x.e[i].gen & 1) r.e[i].value = {clone};\n")
    }
    cp_put(output, "\treturn r;\n}}\n")
}

fun cp_atomic_support(output, element: int, name, item: &string) {
    check := "\tif (!a.p) k_panic(where, \"atomic не создан: n := atomic[int](0)\");\n"
    acquire := "pthread_mutex_lock(&k_atom_mu);"
    release := "pthread_mutex_unlock(&k_atom_mu);"
    cp_put(output, "static {name} {name}_new({item} v) {{\n\t{name} a = {{({name}B *)k_alloc(sizeof({name}B))}};\n\ta.p->refs = 1;\n\ta.p->v = v;\n\treturn a;\n}}\n")
    cp_put(output, "static {item} {name}_load({name} a, const char *where) {{\n{check}#if defined(K_SINGLE)\n\treturn a.p->v;\n#elif defined(__TINYC__)\n\t{acquire}\n\t{item} r = a.p->v;\n\t{release}\n\treturn r;\n#else\n\treturn __atomic_load_n(&a.p->v, __ATOMIC_SEQ_CST);\n#endif\n}}\n")
    cp_put(output, "static void {name}_store({name} a, {item} v, const char *where) {{\n{check}#if defined(K_SINGLE)\n\ta.p->v = v;\n#elif defined(__TINYC__)\n\t{acquire}\n\ta.p->v = v;\n\t{release}\n#else\n\t__atomic_store_n(&a.p->v, v, __ATOMIC_SEQ_CST);\n#endif\n}}\n")
    cp_put(output, "static {item} {name}_swap({name} a, {item} v, const char *where) {{\n{check}#if defined(K_SINGLE)\n\t{item} r = a.p->v;\n\ta.p->v = v;\n\treturn r;\n#elif defined(__TINYC__)\n\t{acquire}\n\t{item} r = a.p->v;\n\ta.p->v = v;\n\t{release}\n\treturn r;\n#else\n\treturn __atomic_exchange_n(&a.p->v, v, __ATOMIC_SEQ_CST);\n#endif\n}}\n")
    cp_put(output, "static bool {name}_compare_swap({name} a, {item} old, {item} v, const char *where) {{\n{check}#if defined(K_SINGLE) || defined(__TINYC__)\n#if !defined(K_SINGLE)\n\t{acquire}\n#endif\n\tbool ok = a.p->v == old;\n\tif (ok) a.p->v = v;\n#if !defined(K_SINGLE)\n\t{release}\n#endif\n\treturn ok;\n#else\n\treturn __atomic_compare_exchange_n(&a.p->v, &old, v, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);\n#endif\n}}\n")
    if element != builtins.bool_id {
        unsigned_type := "u{kc_tc_type(element, 14)}"
        cp_put(output, "static {item} {name}_add({name} a, {item} d, const char *where) {{\n{check}#if defined(K_SINGLE)\n\treturn a.p->v = ({item})(({unsigned_type})a.p->v + ({unsigned_type})d);\n#elif defined(__TINYC__)\n\t{acquire}\n\t{item} r = a.p->v = ({item})(({unsigned_type})a.p->v + ({unsigned_type})d);\n\t{release}\n\treturn r;\n#else\n\treturn __atomic_add_fetch(&a.p->v, d, __ATOMIC_SEQ_CST);\n#endif\n}}\n")
    }
    cp_put(output, "static {name} {name}_clone({name} x) {{\n#if defined(K_SINGLE)\n\tif (x.p) x.p->refs++;\n#elif defined(__TINYC__)\n\tif (x.p) {{\n\t\t{acquire}\n\t\tx.p->refs++;\n\t\t{release}\n\t}}\n#else\n\tif (x.p) __atomic_add_fetch(&x.p->refs, 1, __ATOMIC_RELAXED);\n#endif\n\treturn x;\n}}\n")
    cp_put(output, "static void {name}_drop({name} *x) {{\n\tif (!x->p) return;\n#if defined(K_SINGLE)\n\tint r = --x->p->refs;\n#elif defined(__TINYC__)\n\t{acquire}\n\tint r = --x->p->refs;\n\t{release}\n#else\n\tint r = __atomic_sub_fetch(&x->p->refs, 1, __ATOMIC_ACQ_REL);\n#endif\n\tif (r == 0) free(x->p);\n\tx->p = 0;\n}}\n")
}

fun cp_mutex_support(output, type_id, element: int, name, item: &string) {
    readers := kc_tc_type(type_id, 36) != 0
    initialize := readers ? "\tk_rw_init(&m.p->rw);\n" : ""
    missing := "\"mutex не создан: m := mutex[T](значение)\""
    cp_put(output, "static {name} {name}_new({item} v) {{\n\t{name} m = {{({name}B *)k_alloc(sizeof({name}B))}};\n\tk_lock_init(&m.p->l);\n{initialize}\tm.p->value = v;\n\treturn m;\n}}\n")
    if readers {
        cp_put(output, "static {item} *{name}_enter({name} m, const char *where, k_RWGuard *guard, bool read) {{\n\tif (!m.p) k_panic(where, {missing});\n\tk_rw_enter(&m.p->rw, guard, read, where);\n\treturn &m.p->value;\n}}\n")
        cp_put(output, "static bool {name}_held({name} m) {{\n\treturn m.p && k_rw_held(&m.p->rw);\n}}\n")
        cp_put(output, "static void {name}_leave({name} *m, k_RWGuard *guard) {{\n\tk_rw_leave(&m->p->rw, guard);\n\t{name}_drop(m);\n}}\n")
    } else {
        cp_put(output, "static {item} *{name}_enter({name} m, const char *where) {{\n\tif (!m.p) k_panic(where, {missing});\n\tk_lock_enter(&m.p->l, where);\n\treturn &m.p->value;\n}}\n")
        cp_put(output, "static bool {name}_held({name} m) {{\n\treturn m.p && k_lock_held(&m.p->l);\n}}\n")
        cp_put(output, "static void {name}_leave({name} *m) {{\n\tk_lock_leave(&m->p->l);\n\t{name}_drop(m);\n}}\n")
    }
    cp_put(output, "static {name} {name}_clone({name} x) {{\n\tif (x.p) k_lock_ref(&x.p->l);\n\treturn x;\n}}\n")
    cp_put(output, "static void {name}_drop({name} *x) {{\n\tif (x->p && k_lock_unref(&x->p->l)) {{\n")
    if kc_tc_type(element, 12) != 0 {
        cp_put(output, "\t\t{cp_drop(element)}(&x->p->value);\n")
    }
    if readers {
        cp_put(output, "\t\tk_rw_free(&x->p->rw);\n")
    }
    cp_put(output, "\t\tk_lock_free(&x->p->l);\n\t\tfree(x->p);\n\t}}\n\tx->p = 0;\n}}\n")
}

fun cp_holder_support(output, type_id, element: int, name, item: &string) {
    owns := kc_tc_type(element, 12) != 0
    switch tc_kind(type_id) {
    case TcTypeKind.Thread:
        cp_put(output, "static {item} {name}_wait({name} *j, const char *where) {{\n")
        cp_put(output, "\tif (!j->live) k_panic(where, \"wait() у потока, который уже отдал результат\");\n\tk_thread_join(j->th);\n")
        if element != builtins.void_id {
            cp_put(output, "\t{item} r = *({item} *)j->frame;\n")
        }
        cp_put(output, "\tfree(j->frame);\n\tj->live = false;\n\tj->frame = 0;\n")
        if element != builtins.void_id {
            cp_put(output, "\treturn r;\n")
        }
        cp_put(output, "}}\n")
        cp_put(output, "static void {name}_drop({name} *j) {{\n\tif (j->live) {{\n\t\tk_thread_join(j->th);\n")
        if owns {
            cp_put(output, "\t\t{cp_drop(element)}(({item} *)j->frame);\n")
        }
        cp_put(output, "\t\tfree(j->frame);\n\t}}\n\t*j = ({name}){{0}};\n}}\n")
        cp_put(output, "static {name} {name}_clone({name} x) {{\n\t(void)x;\n\tk_panic(\"clone\", \"поток не скопировать\");\n}}\n")
    case TcTypeKind.Channel:
        option := cp_option(element)
        cp_put(output, "static {name} {name}_new(k_int cap, const char *where) {{ return ({name}){{k_chan_new(sizeof({item}), cap, where)}}; }}\n")
        cp_put(output, "static void {name}_send({name} ch, {item} v, const char *where) {{\n\tif (!ch.p) k_panic(where, \"канал не создан: chan[T](n)\");\n")
        if owns {
            cp_put(output, "\tif (!k_chan_send(ch.p, &v, where)) {cp_drop(element)}(&v);\n")
        } else {
            cp_put(output, "\t(void)k_chan_send(ch.p, &v, where);\n")
        }
        cp_put(output, "}}\n")
        cp_put(output, "static {option} {name}_recv({name} ch, const char *where) {{\n\t{option} r = {{0}};\n\tif (!ch.p) k_panic(where, \"канал не создан: chan[T](n)\");\n\tr.ok = k_chan_recv(ch.p, &r.value, where);\n\treturn r;\n}}\n")
        cp_put(output, "static void {name}_close({name} ch, const char *where) {{\n\tif (!ch.p) k_panic(where, \"канал не создан: chan[T](n)\");\n\tif (k_chan_closed(ch.p)) k_panic(where, \"close у закрытого канала: закрывает один — тот, кто шлёт\");\n\tk_chan_close(ch.p);\n}}\n")
        cp_put(output, "static {option} {name}_try_recv({name} ch, const char *where) {{\n\t{option} r = {{0}};\n\tif (!ch.p) k_panic(where, \"канал не создан: chan[T](n)\");\n\tr.ok = k_chan_try_recv(ch.p, &r.value);\n\treturn r;\n}}\n")
        cp_put(output, "static {name} {name}_clone({name} x) {{ return ({name}){{k_chan_ref(x.p)}}; }}\n")
        cp_put(output, "static void {name}_drop({name} *x) {{\n\tif (x->p && k_chan_unref(x->p)) {{\n")
        if owns {
            cp_put(output, "\t\t{item} v;\n\t\twhile (k_chan_take_left(x->p, &v)) {cp_drop(element)}(&v);\n")
        }
        cp_put(output, "\t\tk_chan_free(x->p);\n\t}}\n\tx->p = 0;\n}}\n")
    case TcTypeKind.Future:
        cp_put(output, "static {item} {name}_wait({name} *h, const char *where) {{\n\t{item} v;\n\tmemset(&v, 0, sizeof v);\n")
        cp_put(output, "\tif (!h->p) k_panic(where, \"задачи нет: её уже дождались (wait — один раз) или не запускали\");\n")
        cp_put(output, "\tbool got = k_chan_recv_firm(h->p, &v, where);\n\tif (k_chan_unref(h->p)) k_chan_free(h->p);\n\th->p = 0;\n")
        cp_put(output, "\tif (!got) k_panic(where, \"задача завершилась без результата\");\n\treturn v;\n}}\n")
        cp_put(output, "static bool {name}_ready({name} h) {{ return h.p && k_chan_has(h.p); }}\n")
        cp_put(output, "static {name} {name}_clone({name} x) {{ return ({name}){{k_chan_ref(x.p)}}; }}\n")
        cp_put(output, "static void {name}_drop({name} *x) {{\n\tif (x->p && k_chan_unref(x->p)) {{\n")
        if owns {
            cp_put(output, "\t\t{item} v;\n\t\twhile (k_chan_take_left(x->p, &v)) {cp_drop(element)}(&v);\n")
        }
        cp_put(output, "\t\tk_chan_free(x->p);\n\t}}\n\tx->p = 0;\n}}\n")
    case TcTypeKind.Shared:
        cp_put(output, "static {name} {name}_new({item} v) {{\n\t{name} s = {{({name}B *)k_alloc(sizeof({name}B))}};\n\tk_lock_init(&s.p->l);\n\ts.p->value = v;\n\treturn s;\n}}\n")
        cp_put(output, "static {item} *{name}_at({name} s, const char *where) {{\n\tif (!s.p) k_panic(where, \"shared не создан: s := shared[T](значение)\");\n\treturn &s.p->value;\n}}\n")
        cp_put(output, "static {name} {name}_clone({name} x) {{\n\tif (x.p) k_lock_ref(&x.p->l);\n\treturn x;\n}}\n")
        cp_put(output, "static void {name}_drop({name} *x) {{\n\tif (x->p && k_lock_unref(&x->p->l)) {{\n")
        if owns {
            cp_put(output, "\t\t{cp_drop(element)}(&x->p->value);\n")
        }
        cp_put(output, "\t\tk_lock_free(&x->p->l);\n\t\tfree(x->p);\n\t}}\n\tx->p = 0;\n}}\n")
    case TcTypeKind.Atomic:
        cp_atomic_support(output, element, name, item)
    case TcTypeKind.Mutex:
        cp_mutex_support(output, type_id, element, name, item)
    case TcTypeKind.Pool:
        cp_pool_support(output, element, name, item)
    default:
    }
}

fun cp_union_support(output, type_id: int, name: &string) {
    count := kc_tc_type(type_id, 19)
    cp_put(output, "static void {name}_drop({name} *x) {{\n\tswitch (x->tag) {{\n")
    for index in 0..count {
        variant := kc_tc_item(6, type_id, index)
        if kc_tc_type(variant, 12) != 0 {
            cp_put(output, "\tcase {index + 1}: {cp_drop(variant)}(&x->u.v{index}); break;\n")
        }
    }
    cp_put(output, "\t}}\n\t*x = ({name}){{0}};\n}}\n")
    cp_put(output, "static {name} {name}_clone({name} x) {{\n\t{name} r = x;\n\tswitch (x.tag) {{\n")
    for index in 0..count {
        variant := kc_tc_item(6, type_id, index)
        if kc_tc_type(variant, 12) != 0 {
            clone := cp_clone(variant, "x.u.v{index}")
            cp_put(output, "\tcase {index + 1}: r.u.v{index} = {clone}; break;\n")
        }
    }
    cp_put(output, "\t}}\n\treturn r;\n}}\n")
}

fun cp_support(output, type_id: int) {
    kind := tc_kind(type_id)
    name := cp_type(type_id)
    element := kc_tc_type(type_id, 1)
    switch kind {
    case TcTypeKind.Box:
        cp_box_support(output, type_id)
    case TcTypeKind.List:
        cp_list_support(output, type_id)
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        cp_record_support(output, type_id)
    case TcTypeKind.Array:
        clone := cp_clone(element, "x.a[i]")
        cp_put(output, "static void {name}_drop({name} *x) {{\n\tfor (int i = {kc_tc_type(type_id, 8)} - 1; i >= 0; i--) {cp_drop(element)}(&x->a[i]);\n}}\n")
        cp_put(output, "static {name} {name}_clone({name} x) {{\n\t{name} r;\n\tfor (int i = 0; i < {kc_tc_type(type_id, 8)}; i++) r.a[i] = {clone};\n\treturn r;\n}}\n")
    case TcTypeKind.Option:
        clone := cp_clone(element, "x.value")
        cp_put(output, "static void {name}_drop({name} *x) {{\n\tif (x->ok) {cp_drop(element)}(&x->value);\n\tx->ok = false;\n}}\n")
        cp_put(output, "static {name} {name}_clone({name} x) {{\n\t{name} r = {{0}};\n\tif (x.ok) {{ r.value = {clone}; r.ok = true; }}\n\treturn r;\n}}\n")
    case TcTypeKind.Result:
        cp_result_support(output, type_id)
    case TcTypeKind.Union:
        cp_union_support(output, type_id, &name)
    case TcTypeKind.Thread, TcTypeKind.Channel, TcTypeKind.Future, TcTypeKind.Shared, TcTypeKind.Atomic, TcTypeKind.Mutex, TcTypeKind.Pool:
        cp_holder_support(output, type_id, element, &name, cp_type(element))
    case TcTypeKind.Map:
        cp_map_support(output, type_id)
    default:
        return
    }
    // Moving out of an arena has to detach the allocation. Ordinary moves
    // clear storage directly, without invoking a user Default factory.
    if kind == TcTypeKind.List && kc_tc_type(type_id, 18) == 0 {
        item := cp_type(element)
        cp_put(output, "static {name} {name}_take({name} *x) {{\n\t{name} r = *x;\n\tif (x->in) {{\n\t\tr.in = 0;\n\t\tr.cap = x->len;\n\t\tr.data = 0;\n")
        cp_put(output, "\t\tif (x->len) {{\n\t\t\tr.data = ({item} *)k_alloc(sizeof({item}) * (size_t)x->len);\n\t\t\tmemcpy(r.data, x->data, sizeof({item}) * (size_t)x->len);\n\t\t}}\n\t\tx->len = 0;\n\t\treturn r;\n\t}}\n")
        cp_put(output, "\t*x = ({name}){{0}};\n\treturn r;\n}}\n")
    } else if kind == TcTypeKind.Map {
        cp_put(output, "static {name} {name}_take({name} *x) {{\n\t{name} r = *x;\n\tif (x->in) {{\n\t\tr = ({name}){{0}};\n\t\t{name}_reserve(&r, x->len, \"take\");\n\t\tif (x->len) memcpy(r.e, x->e, sizeof(*r.e) * (size_t)x->len);\n\t\tr.len = x->len;\n\t\tfor (k_int i = 0; i < r.len; i++) {name}_place(&r, i);\n\t\tx->len = 0;\n\t\t{name}_clear(x);\n\t}} else *x = ({name}){{0}};\n\treturn r;\n}}\n")
    } else if kc_tc_type(type_id, 12) != 0 {
        cp_put(output, "static {name} {name}_take({name} *x) {{\n\t{name} r = *x;\n\t*x = {cp_default(type_id, false)};\n\treturn r;\n}}\n")
    }
    if kc_tc_type(type_id, 12) != 0 && kind != TcTypeKind.List && kind != TcTypeKind.Map {
        cp_put(output, "static {name} {name}_move({name} *x) {{\n\t{name} r = *x;\n\t*x = ({name}){{0}};\n\treturn r;\n}}\n")
    }
}

