// spirv-val checks module validity. This second check is specific to the
// one-dimensional @compute ABI. Track where a value came from, irrespective
// of the numeric IDs chosen by glslang or reassigned by spirv-opt.
enum ShSource {
    Other,
    Zero,
    Constant,
    Invocation,
    LaneAddress,
    Lane,
    Length,
    InBounds,
    Data,
    Settings,
    Element,
    Field,
    Workgroup,
    FloatType,
    IntegerType,
    VectorType,
    RecordType,
    Elements,
    StorageBlock,
    StoragePointer,
    Member
}

struct ShValue {
    source: ShSource
    set_zero, precise: bool
    constant: int
}

struct ShKernel {
    ids: list[ShValue]
    entry, local, storage, settings, workgroup: int
    block, guarded, merge, labels, writes: int
    fields, written, glsl: int
    returned, ended, shape: bool
    data_declared, settings_declared: bool
}

// The frontend emits a straight-line formula under one conditional. A
// transformed graph outside this subset cannot inherit the bounds proof.
fun sh_kernel_instruction(k: *ShKernel, w: &list[int], i, op, count: int) -> bool {
    a := count > 1 ? w[i + 1] : 0
    b := count > 2 ? w[i + 2] : 0
    c := count > 3 ? w[i + 3] : 0
    d := count > 4 ? w[i + 4] : 0
    e := count > 5 ? w[i + 5] : 0
    n := k.ids.len
    inside := k.block != 0 && k.block == k.guarded
    switch op {
    case 11:
        // GLSL.std.450. Arbitrary imports never grant extended operations.
        if count == 6 && a > 0 && a < n && b == 0x4c534c47 && c == 0x6474732e && d == 0x3035342e && e == 0 {
            k.glsl = a
        }
    case 12:
        // FMin/FMax are pure. No pointer, implicit derivative or texture ops.
        if !inside || k.fields == 0 || count != 7 || c == 0 || c != k.glsl || (d != 37 && d != 40) {
            return false
        }
    case 15:
        // OpEntryPoint GLCompute main
        if k.entry != 0 || count < 5 || a != 5 || b == 0 || b >= n || c != 0x6e69616d || d != 0 {
            return false
        }
        k.entry = b
    case 16:
        if count != 6 || k.local != 0 || a == 0 || b != 17 || c != 64 || d != 1 || e != 1 {
            return false
        }
        k.local = a
    case 21, 22:
        if a == 0 || a >= n || b != 32 || (op == 21 ? count != 4 : count != 3) {
            return false
        }
        k.ids[a].source = op == 22 ? ShSource.FloatType : ShSource.IntegerType
    case 23:
        if count != 4 || a == 0 || a >= n || b >= n {
            return false
        }
        if c == 4 && (k.ids[b].source == ShSource.FloatType || k.ids[b].source == ShSource.IntegerType) {
            k.ids[a].source = ShSource.VectorType
        }
    case 29:
        // OpTypeRuntimeArray. Its ArrayStride must cover the entire record.
        if count != 3 || a == 0 || a >= n || b >= n {
            return false
        }
        if k.ids[b].source == ShSource.RecordType && k.ids[a].constant == 16 * k.ids[b].constant {
            k.ids[a].source = ShSource.Elements
            k.ids[a].constant = k.ids[b].constant
        } else if k.ids[b].source == ShSource.FloatType && k.ids[a].constant == 4 {
            k.ids[a].source = ShSource.Elements
            k.ids[a].constant = 0
        }
    case 30:
        if a == 0 || a >= n || count < 3 || b >= n {
            return false
        }
        if count == 3 && k.ids[b].source == ShSource.Elements && k.ids[a].constant == 1 {
            k.ids[a].source = ShSource.StorageBlock
            k.ids[a].constant = k.ids[b].constant
        } else if count <= 18 && k.ids[a].constant == (1 << (count - 2)) - 1 {
            for j in 2..count {
                field := w[i + j]
                if field >= n || k.ids[field].source != ShSource.VectorType {
                    return true
                }
            }
            k.ids[a].source = ShSource.RecordType
            k.ids[a].constant = count - 2
        }
    case 32:
        if count != 4 || a == 0 || a >= n || c >= n {
            return false
        }
        if b == 2 && k.ids[c].source == ShSource.StorageBlock {
            k.ids[a].source = ShSource.StoragePointer
            k.ids[a].constant = k.ids[c].constant
        }
    case 72:
        // OpMemberDecorate Offset. A bit marks an exact 16-byte field.
        if count == 5 && a > 0 && a < n && c == 35 && b < 16 && d == b * 16 {
            k.ids[a].constant |= 1 << b
        }
    case 71:
        if count < 3 || a == 0 || a >= n {
            return false
        }
        if b == 6 && count == 4 {
            k.ids[a].constant = c
        } else if b == 11 && c == 28 {
            k.ids[a].source = ShSource.Invocation
        } else if b == 11 && c == 25 {
            k.ids[a].source = ShSource.Workgroup
            k.workgroup = a
        } else if b == 33 {
            if count != 4 || c > 1 || k.ids[a].source != ShSource.Other {
                return false
            }
            if c == 0 {
                if k.storage != 0 {
                    return false
                }
                k.storage = a
                k.ids[a].source = ShSource.Data
            } else {
                if k.settings != 0 {
                    return false
                }
                k.settings = a
                k.ids[a].source = ShSource.Settings
            }
        } else if b == 34 {
            if count != 4 || c != 0 {
                return false
            }
            k.ids[a].set_zero = true
        } else if b == 42 {
            k.ids[a].precise = true
        }
    case 43:
        if count != 4 || b == 0 || b >= n {
            return false
        }
        k.ids[b].source = c == 0 ? ShSource.Zero : ShSource.Constant
        k.ids[b].constant = c
    case 44:
        if b == k.workgroup && b != 0 {
            k.shape = count == 6 && c < n && d < n && e < n && k.ids[c].constant == 64 &&
            k.ids[d].constant == 1 && k.ids[e].constant == 1
        }
    case 54:
        if count != 5 || b != k.entry || k.ended {
            return false
        }
    case 56:
        if !k.returned || k.ended {
            return false
        }
        k.ended = true
    case 59:
        if count != 4 || b == 0 || b >= n || (c != 1 && c != 2) {
            return false
        }
        if c == 2 && b != k.storage && b != k.settings {
            return false
        }
        if b == k.storage {
            if k.data_declared || c != 2 || a >= n || k.ids[a].source != ShSource.StoragePointer {
                return false
            }
            k.data_declared = true
            k.fields = k.ids[a].constant
        } else if b == k.settings {
            if k.settings_declared || c != 2 || a >= n {
                return false
            }
            k.settings_declared = true
        }
    case 65, 66:
        // OpAccessChain / OpInBoundsAccessChain
        if count < 5 || b == 0 || b >= n || c >= n || d >= n {
            return false
        }
        base := k.ids[c].source
        if base == ShSource.Invocation && count == 5 && k.ids[d].source == ShSource.Zero {
            k.ids[b].source = ShSource.LaneAddress
        } else if base == ShSource.Data && inside && (count == 6 || count == 7) && e < n &&
        k.ids[d].source == ShSource.Zero && k.ids[e].source == ShSource.Lane {
            if count == 6 {
                k.ids[b].source = ShSource.Element
            } else {
                field := w[i + 6]
                if field >= n || (k.ids[field].source != ShSource.Zero && k.ids[field].source != ShSource.Constant) ||
                k.ids[field].constant >= k.fields {
                    return false
                }
                k.ids[b].source = ShSource.Member
                k.ids[b].constant = 1 << k.ids[field].constant
            }
        } else if base == ShSource.Settings || base == ShSource.Field {
            for j in 4..count {
                index := w[i + j]
                if index >= n || (k.ids[index].source != ShSource.Zero && k.ids[index].source != ShSource.Constant) {
                    return false
                }
            }
            k.ids[b].source = ShSource.Field
        } else {
            return false
        }
    case 61:
        if count < 4 || b >= n || c >= n {
            return false
        }
        address := k.ids[c].source
        if address == ShSource.LaneAddress {
            k.ids[b].source = ShSource.Lane
        } else if address != ShSource.Field && !((address == ShSource.Element || address == ShSource.Member) && inside) {
            return false
        }
    case 62:
        // Only values[gl_GlobalInvocationID.x] can be written.
        if count < 3 || a >= n || !inside {
            return false
        }
        if k.ids[a].source == ShSource.Element {
            k.writes += 1
        } else if k.ids[a].source == ShSource.Member && (k.written & k.ids[a].constant) == 0 {
            // Optimizers can split a whole-record store. Require each
            // distinct member of the same guarded lane exactly once.
            k.written |= k.ids[a].constant
        } else {
            return false
        }
    case 68:
        if count != 5 || b >= n || c == 0 || c != k.storage || d != 0 {
            return false
        }
        k.ids[b].source = ShSource.Length
    case 124:
        // glslang may round-trip the length through a signed 32-bit value.
        if count != 4 || b >= n || c >= n {
            return false
        }
        if k.ids[c].source == ShSource.Length || k.ids[c].source == ShSource.Lane {
            k.ids[b].source = k.ids[c].source
        }
    case 169, 184:
        // A branchless select or an ordered float comparison in a record.
        if k.fields == 0 || !inside || count != (op == 169 ? 6 : 5) {
            return false
        }
    case 172, 176:
        if count != 5 || b >= n || c >= n || d >= n {
            return false
        }
        left := op == 176 ? c : d
        right := op == 176 ? d : c
        if k.ids[left].source == ShSource.Lane && k.ids[right].source == ShSource.Length {
            k.ids[b].source = ShSource.InBounds
        }
    case 247:
        if count != 3 || k.labels != 1 || k.merge != 0 || a == 0 || a >= n {
            return false
        }
        k.merge = a
    case 248:
        if count != 2 || a == 0 || a >= n || k.labels >= 3 ||
        (k.labels == 1 && a != k.guarded) || (k.labels == 2 && a != k.merge) {
            return false
        }
        k.labels += 1
        k.block = a
    case 249:
        if !inside || a != k.merge || count != 2 {
            return false
        }
    case 250:
        if count < 4 || k.labels != 1 || k.guarded != 0 || a >= n || k.ids[a].source != ShSource.InBounds ||
        b == 0 || b >= n || b == c || k.merge != c || c == 0 {
            return false
        }
        k.guarded = b
    case 253:
        if k.labels != 3 || k.block != k.merge || k.returned {
            return false
        }
        k.returned = true
    case 129, 131, 133, 142, 143, 144, 145, 146, 148:
        // NoContraction is required on each generated floating operation.
        if count < 5 || b >= n || !k.ids[b].precise {
            return false
        }
    default:
        // Only inert declarations, debug information, composites and
        // negation remain. No calls, loops, atomics, image or pointer casts.
        if !((op >= 2 && op <= 8) || op == 14 || op == 17 ||
            op == 19 || op == 20 || op == 24 || op == 28 || op == 33 ||
            (op >= 79 && op <= 83) || op == 127 || op == 317 || op == 330) {
            return false
        }
    }
    return true
}

fun sh_kernel_checked(words: &list[int], uniform_block: bool) -> bool {
    if words.len < 5 || words[0] != 0x07230203 || words[1] != 0x10000 || words[4] != 0 {
        return false
    }
    limit := words[3]
    if limit < 2 || limit > words.len * 2 || limit > 4194303 {
        return false
    }
    k: ShKernel
    k.ids.reserve(limit)
    for _ in 0..limit {
        k.ids.push(ShValue{})
    }
    i := 5
    for i < words.len {
        count := words[i] >> 16
        op := words[i] & 65535
        if count < 1 || count > words.len - i || !sh_kernel_instruction(*k, words, i, op, count) {
            return false
        }
        i += count
    }
    complete := (k.writes == 1 && k.written == 0) ||
    (k.writes == 0 && k.fields > 0 && k.written == (1 << k.fields) - 1)
    return k.entry != 0 && k.local == k.entry && (k.workgroup == 0 || k.shape) &&
    k.ended && complete && k.data_declared && k.storage != 0 && k.ids[k.storage].set_zero &&
    (uniform_block ? k.settings_declared && k.settings != 0 && k.ids[k.settings].set_zero : k.settings == 0)
}

fun kc_shader_audit(data: ptr[u8], length: int, uniform_block: bool) -> bool {
    if length < 20 || length % 4 != 0 || length > 128 * 1024 * 1024 {
        return false
    }
    words: list[int]
    words.reserve(length / 4)
    unsafe {
        for i in 0..(length / 4) {
            pos := i * 4
            words.push(int(data[pos]) | (int(data[pos + 1]) << 8) |
                (int(data[pos + 2]) << 16) | (int(data[pos + 3]) << 24))
        }
    }
    return sh_kernel_checked(&words, uniform_block)
}

// Slice of a validated kernel, with unrelated debug and type declarations
// omitted. Exercise the additional invariants even without a Vulkan device
// or external shader tools on the bootstrap host.
fun kc_verify_shader_kernel() {
    words: list[int] = {
        0x07230203, 0x10000, 0, 32, 0,
        0x6000f, 5, 2, 0x6e69616d, 0, 3,
        0x60010, 2, 17, 64, 1, 1,
        0x40047, 3, 11, 28,
        0x40047, 5, 33, 0,
        0x40047, 5, 34, 0,
        0x30047, 9, 42,
        0x40047, 29, 6, 4,
        0x50048, 30, 0, 35, 0,
        0x30016, 24, 32,
        0x3001d, 29, 24,
        0x3001e, 30, 29,
        0x40020, 31, 2, 30,
        0x4003b, 31, 5, 2,
        0x4002b, 10, 4, 0,
        0x50036, 11, 2, 0, 12,
        0x200f8, 13,
        0x50041, 14, 15, 3, 4,
        0x4003d, 10, 16, 15,
        0x50044, 10, 17, 5, 0,
        0x500b0, 18, 19, 16, 17,
        0x300f7, 20, 0,
        0x400fa, 19, 21, 20,
        0x200f8, 21,
        0x60041, 22, 23, 5, 4, 16,
        0x4003d, 24, 25, 23,
        0x50085, 24, 9, 25, 25,
        0x3003e, 23, 9,
        0x200f9, 20,
        0x200f8, 20,
        0x100fd,
        0x10038
    }
    assert(sh_kernel_checked(&words, false))
    assert(!sh_kernel_checked(&words, true))
    sh_check_record_cases(&words)
    i := 5
    for i < words.len {
        count := words[i] >> 16
        op := words[i] & 65535
        changed := 0
        replacement := 0
        if op == 16 {
            changed = i + 3
            replacement = 32
        } else if op == 71 && words[i + 2] == 33 {
            changed = i + 3
            replacement = 3
        } else if op == 71 && words[i + 2] == 6 {
            changed = i + 3
            replacement = 8
        } else if op == 59 {
            changed = i + 3
            replacement = 1
        } else if op == 71 && words[i + 2] == 42 {
            changed = i + 2
        } else if op == 176 {
            changed = i
            replacement = 0x500ae
        } else if op == 250 {
            changed = i + 2
            replacement = 20
        } else if op == 65 && count == 6 {
            changed = i + 5
            replacement = 4
        } else if op == 62 {
            changed = i + 1
            replacement = 15
        }
        if changed != 0 {
            saved := words[changed]
            words[changed] = replacement
            assert(!sh_kernel_checked(&words, false))
            words[changed] = saved
        }
        i += count
    }
    _ = words.pop()
    assert(!sh_kernel_checked(&words, false))
}

// Check the optimized, split store form used by typed visibility kernels.
// Like the scalar fixture above, this exercises the post-validator ABI
// checks in isolation. It is not a driver input.
fun sh_check_record_cases(scalar: &list[int]) {
    record: list[int]
    for i in 0..5 {
        record.push(scalar[i])
    }
    stride, offset, member, store, variable: int
    i := 5
    for i < scalar.len {
        count := scalar[i] >> 16
        op := scalar[i] & 65535
        if op == 71 && scalar[i + 2] == 6 {
            stride = record.len + 3
            for word in & {0x40047, 29, 6, 32, 0x50048, 28, 0, 35, 0, 0x50048, 28, 1, 35, 16} {
                record.push(word)
            }
            offset = record.len - 1
        } else if op == 29 {
            for word in & {0x40017, 27, 24, 4, 0x4001e, 28, 27, 27, 0x3001d, 29, 28, 0x4002b, 10, 26, 1} {
                record.push(word)
            }
        } else if op == 62 {
            for word in & {0x70041, 22, 6, 5, 4, 16, 4, 0x3003e, 6, 9,
                0x70041, 22, 7, 5, 4, 16, 26, 0x3003e, 7, 9} {
                record.push(word)
            }
            member = record.len - 4
            store = record.len - 3
        } else {
            if op == 59 {
                variable = record.len + 2
            }
            for j in i..i + count {
                record.push(scalar[j])
            }
        }
        i += count
    }
    assert(sh_kernel_checked(&record, false))
    for position in & {stride, offset, member, store, variable} {
        saved := record[position]
        record[position] = position == stride ? 16 : position == member ? 4 : position == store ? 0x30047 : 0
        assert(!sh_kernel_checked(&record, false))
        record[position] = saved
    }
}
