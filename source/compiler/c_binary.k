const CpLittleEndian: string = "#if (defined(__BYTE_ORDER__) && defined(__ORDER_LITTLE_ENDIAN__) && __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__) || defined(_WIN32)\n"

fun cp_binary_symbol(name: &string) -> int {
    return kc_tc_name(0, tc_native_text(name), kc_tc_package_scope(binary_owner), 0)
}

fun cp_binary_proc(name: &string) -> string {
    procedure := kc_tc_item(2, cp_binary_symbol(name), 0)
    kc_ca_set(procedure, 1, 1)
    return cp_name(CpName.Procedure, procedure)
}

// Only fixed-width scalars whose in-memory bits equal the wire encoding.
// Never copy padding, unchecked tags, ZigZag int or compact f32/f64.
fun cp_binary_width(element: int, compact: bool) -> int {
    kind := tc_kind(element)
    bits := kc_tc_type(element, 14)
    if kind == TcTypeKind.Int && element != builtins.int_id ||
    kind == TcTypeKind.Float && (!compact || bits == 16) {
        return bits / 8
    }
    return 0
}

// A homogeneous span may also contain fixed records. Prove that the wire
// and C object layouts agree at every level, including trailing padding.
// Track the nesting a bulk read bypasses so it keeps the decoder's limit.
struct CpBinaryBlock {
    width, nesting: int
}

fun cp_binary_shape(t: int, compact: bool, level: int, budget: *int) -> CpBinaryBlock {
    if budget <= 0 || level > 12 {
        return {}
    }
    budget -= 1
    scalar := cp_binary_width(t, compact)
    if scalar != 0 {
        return CpBinaryBlock{width: scalar}
    }
    kind := tc_kind(t)
    block: CpBinaryBlock
    if kind == TcTypeKind.Array {
        count := kc_tc_type(t, 8)
        part := cp_binary_shape(kc_tc_type(t, 1), compact, level + 1, *budget)
        if part.width == 0 || count < 1 || count > 2147483646 / part.width {
            return {}
        }
        block.width = count * part.width
        block.nesting = part.nesting + 1
    } else if kind == TcTypeKind.Struct || kind == TcTypeKind.Tuple {
        fields := kc_tc_type(t, 23)
        if fields == 0 || fields > budget {
            return {}
        }
        for i in 0..fields {
            part := cp_binary_shape(kc_tc_field(t, i, 0), compact, level + 1, *budget)
            if part.width == 0 || part.width > 2147483646 - block.width {
                return {}
            }
            member := ce_member(t, i, block.width)
            if member.offset != block.width || member.size != part.width {
                return {}
            }
            block.width += part.width
            if block.nesting <= part.nesting {
                block.nesting = part.nesting + 1
            }
        }
    } else {
        return {}
    }
    if !tc_constant_layout(t) || ce_layout(t).size != block.width {
        return {}
    }
    return block
}

fun cp_binary_block(t: int, compact: bool) -> CpBinaryBlock {
    // Avoid exponential walks through shared type graphs.
    budget := 256
    return cp_binary_shape(t, compact, 0, *budget)
}

fun cp_binary_write_sequence(output, type_id: int, compact: bool, prefix: &string) {
    element := kc_tc_type(type_id, 1)
    width := cp_binary_block(element, compact).width
    dynamic := tc_kind(type_id) == TcTypeKind.List
    if dynamic && element == builtins.int_id {
        cp_put(output, "\t{cp_binary_proc(\"write_ints\")}(out, *x);\n")
        return
    }
    if dynamic && compact && tc_kind(element) == TcTypeKind.Float && kc_tc_type(element, 14) > 16 {
        element_size := kc_tc_type(element, 14) / 8
        cp_put(output, "\t{cp_binary_proc(\"write_varuint\")}(out, (u64)x->len);\n")
        cp_put(output, "\tk_int i = 0;\n")
        cp_put(output, CpLittleEndian)
        cp_put(output, "\ti = k_binary_push_full(out, (const u8 *)x->data, x->len, {element_size});\n")
        cp_put(output, "#endif\n\tfor (; i < x->len; i++) {prefix}_write_{cp_name(CpName.TypePart, element)}(out, &x->data[i]);\n")
        return
    }
    if width > 1 {
        cp_put(output, CpLittleEndian)
    }
    if width != 0 {
        if !dynamic {
            cp_put(output, "\tk_String_push(out, (k_str){{(const u8 *)x->a, (k_int){kc_tc_type(type_id, 8)} * {width}}});\n")
        } else if width == 1 {
            cp_put(output, "\t{cp_binary_proc(\"write_bytes\")}(out, (k_str){{(const u8 *)x->data, x->len}});\n")
        } else {
            cp_put(output, "\tif ((u64)x->len > INT64_MAX / {width}) k_panic(\"binary.encode\", \"list too large\");\n")
            cp_put(output, "\t{cp_binary_proc(\"write_block\")}(out, x->len, (k_str){{(const u8 *)x->data, x->len * {width}}});\n")
        }
    }
    if width > 1 {
        cp_put(output, "#else\n")
    }
    if width != 1 {
        if dynamic {
            cp_put(output, "\t{cp_binary_proc(\"write_varuint\")}(out, (u64)x->len);\n\tfor (k_int i = 0; i < x->len; i++) {prefix}_write_{cp_name(CpName.TypePart, element)}(out, &x->data[i]);\n")
        } else {
            cp_put(output, "\tfor (k_int i = 0; i < {kc_tc_type(type_id, 8)}; i++) {prefix}_write_{cp_name(CpName.TypePart, element)}(out, &x->a[i]);\n")
        }
    }
    if width > 1 {
        cp_put(output, "#endif\n")
    }
}

fun cp_binary_read_sequence(output, type_id: int, compact: bool, prefix: &string) {
    element := kc_tc_type(type_id, 1)
    block := cp_binary_block(element, compact)
    width := block.width
    dynamic := tc_kind(type_id) == TcTypeKind.List
    if dynamic {
        cp_put(output, "\tk_int n;\n\tif (!{cp_binary_proc(\"read_count\")}(data, r, sizeof({cp_type(element)}), &n)) return false;\n")
    } else {
        cp_put(output, "\tconst k_int n = {kc_tc_type(type_id, 8)};\n")
    }
    if block.nesting != 0 {
        cp_put(output, "\tif (n && depth >= {128 - block.nesting}) return false;\n")
    }
    // Check the complete input before reserving storage or multiplying by width.
    if width > 1 || (!dynamic && width != 0) {
        cp_put(output, "\tif (n > (data.len - r->at) / {width}) return false;\n")
    }
    if dynamic {
        name := cp_type(type_id)
        cp_put(output, "\t{name}_reserve(x, n, \"binary.decode\");\n")
    }
    if dynamic && element == builtins.int_id {
        cp_put(output, "\tx->len = n;\n\treturn {cp_binary_proc(\"read_ints\")}(data, r, x);\n")
        return
    }
    if dynamic && compact && tc_kind(element) == TcTypeKind.Float && kc_tc_type(element, 14) > 16 {
        element_size := kc_tc_type(element, 14) / 8
        cp_put(output, CpLittleEndian)
        cp_put(output, "\tx->len = k_binary_read_full(data, &r->at, (u8 *)x->data, n, {element_size});\n")
        cp_put(output, "#endif\n\tfor (; x->len < n; x->len++)\n\t\tif (!{prefix}_read_{cp_name(CpName.TypePart, element)}(data, r, &x->data[x->len], depth + 1)) return false;\n\treturn true;\n")
        return
    }
    if width > 1 {
        cp_put(output, CpLittleEndian)
    }
    if width != 0 {
        destination := dynamic ? "x->data" : "x->a"
        cp_put(output, "\tif (n) memcpy({destination}, data.ptr + r->at, (size_t)n * {width});\n\tr->at += n * {width};\n")
        if dynamic {
            cp_put(output, "\tx->len = n;\n")
        }
    }
    if width > 1 {
        cp_put(output, "#else\n")
    }
    if width != 1 {
        if dynamic {
            cp_put(output, "\tfor (k_int i = 0; i < n; i++) {{\n\t\t{cp_type(element)} *item = &x->data[x->len++];\n\t\t*item = ({cp_type(element)}){{0}};\n\t\tif (!{prefix}_read_{cp_name(CpName.TypePart, element)}(data, r, item, depth + 1)) return false;\n\t}}\n")
        } else {
            cp_put(output, "\tfor (k_int i = 0; i < n; i++)\n\t\tif (!{prefix}_read_{cp_name(CpName.TypePart, element)}(data, r, &x->a[i], depth + 1)) return false;\n")
        }
    }
    if width > 1 {
        cp_put(output, "#endif\n")
    }
    cp_put(output, "\treturn true;\n")
}

fun cp_binary_encode(output, type_id: int, compact: bool, prefix: &string) {
    kind := tc_kind(type_id)
    name := cp_type(type_id)
    part_name := cp_name(CpName.TypePart, type_id)
    bits := kc_tc_type(type_id, 14)
    element := kc_tc_type(type_id, 1)
    fixed := cp_binary_proc("write_fixed")
    varint := cp_binary_proc("write_varuint")
    bytes := cp_binary_proc("write_bytes")
    cp_put(output, "static void {prefix}_write_{part_name}(k_String *out, const {name} *x) {{\n")
    switch kind {
    case TcTypeKind.Int:
        if type_id == builtins.int_id {
            cp_put(output, "\t{cp_binary_proc(\"write_int\")}(out, *x);\n")
        } else {
            cp_put(output, "\t{fixed}(out, (u64)*x, {bits / 8});\n")
        }
    case TcTypeKind.Float:
        cp_put(output, "\tu{bits} bits;\n\tmemcpy(&bits, x, sizeof bits);\n")
        if compact && bits > 16 {
            cp_put(output, "\t{cp_binary_proc(\"write_float\")}(out, bits, {bits / 8}, (f64)*x);\n")
        } else {
            cp_put(output, "\t{fixed}(out, bits, {bits / 8});\n")
        }
    case TcTypeKind.Bool:
        cp_put(output, "\t{fixed}(out, *x, 1);\n")
    case TcTypeKind.String, TcTypeKind.Str:
        value := kind == TcTypeKind.String ? "k_String_view(*x)" : "*x"
        cp_put(output, "\t{bytes}(out, {value});\n")
    case TcTypeKind.Enum:
        if kc_tc_type(type_id, 33) != 0 {
            cp_put(output, "\t{varint}(out, (u64)kE_{name}_index((i64)*x));\n")
        } else {
            cp_put(output, "\t{varint}(out, (u64)*x);\n")
        }
    case TcTypeKind.Set:
        cp_put(output, "\t{varint}(out, *x);\n")
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        if kc_tc_type(type_id, 23) == 0 {
            cp_put(output, "\t(void)x;\n\t{fixed}(out, 0, 1);\n")
        }
        for i in 0..kc_tc_type(type_id, 23) {
            cp_put(output, "\t{prefix}_write_{cp_name(CpName.TypePart, kc_tc_field(type_id, i, 0))}(out, &x->{cp_name(CpName.Field, type_id, i)});\n")
        }
    case TcTypeKind.List, TcTypeKind.Array:
        cp_binary_write_sequence(output, type_id, compact, prefix)
    case TcTypeKind.Map:
        cp_put(output, "\t{varint}(out, (u64)x->len);\n\tfor (k_int i = 0; i < x->len; i++) {{\n\t\t{bytes}(out, k_String_view(x->e[i].key));\n\t\t{prefix}_write_{cp_name(CpName.TypePart, element)}(out, &x->e[i].value);\n\t}}\n")
    case TcTypeKind.Option:
        cp_put(output, "\t{fixed}(out, x->ok, 1);\n\tif (x->ok) {prefix}_write_{cp_name(CpName.TypePart, element)}(out, &x->value);\n")
    default:
        kc_cli_fatal(tc_native_text("internal error: unsupported std:binary encoder for {tc_name(type_id)}"))
    }
    cp_put(output, "}}\nstatic K_UNUSED k_String {prefix}encode_{part_name}(const {name} *x) {{\n\tk_String out = {{0}};\n\t{prefix}_write_{part_name}(&out, x);\n\treturn out;\n}}\n")
}

fun cp_binary_decode(output, type_id: int, reader: &string, compact: bool, prefix: &string) {
    kind := tc_kind(type_id)
    name := cp_type(type_id)
    part_name := cp_name(CpName.TypePart, type_id)
    bits := kc_tc_type(type_id, 14)
    element := kc_tc_type(type_id, 1)
    fixed := cp_binary_proc("read_fixed")
    varint := cp_binary_proc("read_varuint")
    read_count := cp_binary_proc("read_count")
    cp_put(output, "static bool {prefix}_read_{part_name}(k_str data, {reader} *r, {name} *x, unsigned depth) {{\n")
    switch kind {
    case TcTypeKind.Struct, TcTypeKind.Tuple, TcTypeKind.List, TcTypeKind.Array, TcTypeKind.Map, TcTypeKind.Option:
        cp_put(output, "\tif (depth >= 128) return false;\n")
    default:
        cp_put(output, "\t(void)depth;\n")
    }
    switch kind {
    case TcTypeKind.Int, TcTypeKind.Float, TcTypeKind.Bool:
        if type_id == builtins.int_id {
            cp_put(output, "\treturn {cp_binary_proc(\"read_int\")}(data, r, x);\n")
        } else {
            read_proc := compact && kind == TcTypeKind.Float && bits > 16 ? cp_binary_proc("read_float") : fixed
            size := kind == TcTypeKind.Bool ? 1 : bits / 8
            cp_put(output, "\tu64 raw;\n\tif (!{read_proc}(data, r, {size}, &raw)) return false;\n")
            if kind == TcTypeKind.Bool {
                cp_put(output, "\tif (raw > 1) return false;\n\t*x = raw != 0;\n")
            } else if kind == TcTypeKind.Float || kc_tc_type(type_id, 7) != 0 {
                cp_put(output, "\tu{bits} bits = (u{bits})raw;\n\tmemcpy(x, &bits, sizeof bits);\n")
            } else {
                cp_put(output, "\t*x = ({name})raw;\n")
            }
            cp_put(output, "\treturn true;\n")
        }
    case TcTypeKind.String:
        cp_put(output, "\treturn {cp_binary_proc(\"read_bytes\")}(data, r, x);\n")
    case TcTypeKind.Enum:
        cp_put(output, "\tu64 ordinal;\n\tif (!{varint}(data, r, &ordinal) || ordinal >= {kc_tc_type(type_id, 11)}) return false;\n\t*x = kE_{name}_values[ordinal];\n\treturn true;\n")
    case TcTypeKind.Set:
        cp_put(output, "\tu64 bits;\n\tif (!{varint}(data, r, &bits)) return false;\n")
        if kc_tc_type(element, 11) < 64 {
            cp_put(output, "\tif (bits >> {kc_tc_type(element, 11)}) return false;\n")
        }
        cp_put(output, "\t*x = bits;\n\treturn true;\n")
    case TcTypeKind.Struct, TcTypeKind.Tuple:
        if kc_tc_type(type_id, 23) == 0 {
            cp_put(output, "\t(void)x;\n\tu64 tag;\n\treturn {fixed}(data, r, 1, &tag) && tag == 0;\n")
        } else {
            for i in 0..kc_tc_type(type_id, 23) {
                cp_put(output, "\tif (!{prefix}_read_{cp_name(CpName.TypePart, kc_tc_field(type_id, i, 0))}(data, r, &x->{cp_name(CpName.Field, type_id, i)}, depth + 1)) return false;\n")
            }
            cp_put(output, "\treturn true;\n")
        }
    case TcTypeKind.List, TcTypeKind.Array:
        cp_binary_read_sequence(output, type_id, compact, prefix)
    case TcTypeKind.Map:
        cp_put(output, "\tk_int n;\n\tif (!{read_count}(data, r, sizeof({name}E) + 2 * sizeof(int32_t), &n) || n > INT32_MAX) return false;\n\t{name}_reserve(x, n, \"binary.decode\");\n")
        cp_put(output, "\tfor (k_int i = 0; i < n; i++) {{\n\t\tk_int key_len;\n\t\tif (!{read_count}(data, r, 1, &key_len)) return false;\n\t\tk_str key = {{data.ptr + r->at, key_len}};\n\t\tr->at += key_len;\n\t\tu64 hash = k_hash_str(key);\n\t\tif ({name}_find(x, key, hash) >= 0) return false;\n")
        cp_put(output, "\t\t{cp_type(element)} value = {{0}};\n\t\tif (!{prefix}_read_{cp_name(CpName.TypePart, element)}(data, r, &value, depth + 1)) {{\n")
        if kc_tc_type(element, 12) != 0 {
            cp_put(output, "\t\t\t{cp_drop(element)}(&value);\n")
        }
        cp_put(output, "\t\t\treturn false;\n\t\t}}\n\t\t{name}_insert(x, key, value, hash);\n\t}}\n\treturn true;\n")
    case TcTypeKind.Option:
        cp_put(output, "\tu64 tag;\n\tif (!{fixed}(data, r, 1, &tag) || tag > 1) return false;\n\tx->ok = tag != 0;\n\treturn !x->ok || {prefix}_read_{cp_name(CpName.TypePart, element)}(data, r, &x->value, depth + 1);\n")
    default:
        kc_cli_fatal(tc_native_text("internal error: unsupported std:binary decoder for {tc_name(type_id)}"))
    }
    // Decode into a fresh zeroed value. Drop it on failure and only replace
    // the caller's value after checking that the entire message was consumed.
    cp_put(output, "}}\nstatic K_UNUSED k_Error {prefix}decode_{part_name}(k_str data, {name} *x, k_int max_alloc) {{\n")
    cp_put(output, "\tif (max_alloc < 0) return k_error_from_str(K_STR(\"binary: max_alloc must be nonnegative\"));\n")
    if kind == TcTypeKind.List {
        cp_put(output, "\tif (x->in) return k_error_from_str(K_STR(\"binary: destination list belongs to an arena\"));\n")
    }
    cp_put(output, "\t{reader} r = {{0, max_alloc}};\n\t{name} value = {{0}};\n\tbool ok = {prefix}_read_{part_name}(data, &r, &value, 0);\n\tif (!ok || r.at != data.len) {{\n")
    if kc_tc_type(type_id, 12) != 0 {
        cp_put(output, "\t\t{cp_drop(type_id)}(&value);\n")
    }
    cp_put(output, "\t\treturn k_error_from_str(ok ? K_STR(\"binary: trailing bytes\") : K_STR(\"binary: invalid message or limit exceeded\"));\n\t}}\n")
    if kc_tc_type(type_id, 12) != 0 {
        cp_put(output, "\t{cp_drop(type_id)}(x);\n")
    }
    cp_put(output, "\t*x = value;\n\treturn (k_Error){{0}};\n}}\n")
}

fun cp_binary_span(type_id: int) -> bool {
    kind := tc_kind(type_id)
    return kind == TcTypeKind.String || kind == TcTypeKind.Str ||
    (kind == TcTypeKind.List && cp_binary_width(kc_tc_type(type_id, 1), true) == 1)
}

// At most 6 header bytes + 24 scalars (10 bytes each) + 10 bytes for length.
fun cp_binary_small(type_id, fields: int, record: bool) -> bool {
    if fields > 24 {
        return false
    }
    for i in 0..fields {
        item := record ? kc_tc_field(type_id, i, 0) : type_id
        switch tc_kind(item) {
        case TcTypeKind.Int, TcTypeKind.Float, TcTypeKind.Bool, TcTypeKind.Enum, TcTypeKind.Set:
            continue
        default:
            return false
        }
    }
    return true
}

fun cp_binary_send(output, type_id: int, append: bool) {
    kind := tc_kind(type_id)
    record := kind == TcTypeKind.Struct || kind == TcTypeKind.Tuple
    fields := record ? kc_tc_type(type_id, 23) : 1
    last := fields == 0 ? 0 : record ? kc_tc_field(type_id, fields - 1, 0) : type_id
    // Only an immediate send may borrow a trailing span. Enqueue copies any
    // unsent suffix before releasing its lock. A batch owns the whole frame.
    span := !append && last != 0 && cp_binary_span(last)
    leading := span ? fields - 1 : fields
    small := cp_binary_small(type_id, leading, record)
    name := cp_type(type_id)
    action := append ? "append" : "send"
    param := append ? "k_String *batch" : "i64 id"
    cp_put(output, "static K_UNUSED bool kbc_{action}_{cp_name(CpName.TypePart, type_id)}(const {name} *x, {param}, k_int tag, k_int version, k_int limit) {{\n")
    if small {
        cp_put(output, "\tu8 local[256];\n\tk_String head = {{local, 0, sizeof local}};\n")
    } else {
        cp_put(output, "\tk_String head = {{0}};\n\tk_String_reserve(&head, 64);\n")
    }
    cp_put(output, "\thead.len = tag < 0 ? 5 : 6;\n")
    if span {
        value := record ? "x->{cp_name(CpName.Field, type_id, fields - 1)}" : "(*x)"
        if tc_kind(last) == TcTypeKind.List {
            cp_put(output, "\tk_str tail = {{(const u8 *){value}.data, {value}.len}};\n")
        } else {
            tail := tc_kind(last) == TcTypeKind.String ? "k_String_view({value})" : value
            cp_put(output, "\tk_str tail = {tail};\n")
        }
        for i in 0..leading {
            cp_put(output, "\tkbc_write_{cp_name(CpName.TypePart, kc_tc_field(type_id, i, 0))}(&head, &x->{cp_name(CpName.Field, type_id, i)});\n")
        }
        cp_put(output, "\t{cp_binary_proc(\"write_varuint\")}(&head, (u64)tail.len);\n")
    } else {
        if !append {
            cp_put(output, "\tk_str tail = {{0}};\n")
        }
        cp_put(output, "\tkbc_write_{cp_name(CpName.TypePart, type_id)}(&head, x);\n")
    }
    if append {
        cp_put(output, "\tbool ok = k_net_append_frame(batch, head, tag, version, limit);\n")
    } else {
        cp_put(output, "\tbool ok = k_net_enqueue_frame(id, head, tail, tag, version, limit);\n")
    }
    if !small {
        cp_put(output, "\tk_String_drop(&head);\n")
    }
    cp_put(output, "\treturn ok;\n}}\n")
}

fun cp_binary_mode(output: int, reader: &string, compact: bool, enc, dec: &CodecTypes) {
    prefix := compact ? "kbc" : "kb"
    for type_id in &enc.types {
        cp_put(output, "static void {prefix}_write_{cp_name(CpName.TypePart, type_id)}(k_String *out, const {cp_type(type_id)} *x);\n")
    }
    for type_id in &dec.types {
        cp_put(output, "static bool {prefix}_read_{cp_name(CpName.TypePart, type_id)}(k_str data, {reader} *r, {cp_type(type_id)} *x, unsigned depth);\n")
    }
    for type_id in &enc.types {
        cp_binary_encode(output, type_id, compact, prefix)
    }
    for type_id in &dec.types {
        cp_binary_decode(output, type_id, reader, compact, prefix)
    }
}

fun cp_binary(output: int) {
    if binary_owner == 0 {
        return
    }
    reader := cp_type(kc_tc_symbol(cp_binary_symbol("ValueReader"), 1))
    cp_binary_mode(output, &reader, false, &binary_encode, &binary_decode)
    cp_binary_mode(output, &reader, true, &compact_encode, &compact_decode)
    for type_id in &binary_send.types {
        cp_binary_send(output, type_id, false)
    }
    for type_id in &binary_append.types {
        cp_binary_send(output, type_id, true)
    }
}
