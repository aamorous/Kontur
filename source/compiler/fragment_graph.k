    // Cache identities depend on semantic calls and calls retained by MIR.
    // Keep the graph local to one build, including the procedure index.
    struct FragmentVertex {
        procedure, body: int
        calls, callers: list[int]
        mark, cursor, component: int
    }

    struct FragmentSpan {
        file, first, end, vertex: int
    }

    enum IrProcField {
        Binding,
        Key,
        Region,
        Callees,
        Callee,
        PlanHit,
        ViewResult,
        Runtime,
        Layouts,
        Layout,
        ValueCode,
        LayoutBuffer,
        Loops,
        Proof
    }

    @safe extern fun kc_ir_proc(procedure, field, index: int) -> int

    @safe extern fun kc_ir_digest() -> int

    @safe extern fun kc_ir_finish(digest: int) -> int

    @safe extern fun kc_ir_buffer_text(output: int) -> int

    @safe extern fun kc_ir_source_offset(position: int) -> int

    @safe extern fun kc_ir_source_byte(file, offset: int) -> int

    @safe extern fun kc_ir_hash_source(digest, file, first, end: int)

    fun ir_fragment_result(hit: bool) {
        if hit {
            build_metrics.fragment_hits += 1
        } else {
            build_metrics.fragment_built += 1
        }
    }

    fun ir_proc(p: int, field: IrProcField, index: int = 0) -> int = kc_ir_proc(p, int(field), index)

    fun fragment_after(a, b: &FragmentSpan) -> bool {
        if a.file != b.file {
            return a.file > b.file
        }
        if a.first != b.first {
            return a.first > b.first
        }
        return a.end > b.end
    }

    fun fragment_sift(spans: *list[FragmentSpan], index, count: int) {
        root := index
        for root < count / 2 {
            child := root * 2 + 1
            if child + 1 < count && fragment_after(&spans[child + 1], &spans[child]) {
                child += 1
            }
            if !fragment_after(&spans[child], &spans[root]) {
                break
            }
            saved := spans[root]
            spans[root] = spans[child]
            spans[child] = saved
            root = child
        }
    }

    fun fragment_sort(spans: *list[FragmentSpan]) {
        count := spans.len
        i := count / 2
        for i > 0 {
            i -= 1
            fragment_sift(*spans, i, count)
        }
        last := spans.len - 1
        for last > 0 {
            saved := spans[0]
            spans[0] = spans[last]
            spans[last] = saved
            fragment_sift(*spans, 0, last)
            last -= 1
        }
    }

    // Only a top-level body with an independent key can be left out of the
    // shared digest. Imports, signatures, generics and unknown spans stay in it.
    fun fragment_span(spans: *list[FragmentSpan], i, p: int) {
        body := kc_tc_proc(p, 17)
        owner := kc_tc_proc(p, 4)
        if body == 0 || owner == 0 || kc_sp_package(owner, 0) != 0 || kc_sp_package(owner, 1) != 0 ||
        kc_tc_proc(p, 7) != 0 || kc_sp_proc(p, 4) != 0 || kc_sp_proc(p, 1) != 0 ||
        kc_tc_proc(p, 9) != 0 || kc_tc_proc(p, 21) != 0 {
            return
        }
        file := kc_ts_proc(p, 6, 0)
        start := kc_sc_position(1, body)
        finish := kc_sc_position(3, body)
        if kc_vs_read(4, start, 0) != file || kc_vs_read(4, finish, 0) != file {
            return
        }
        first := kc_ir_source_offset(start)
        end := kc_ir_source_offset(finish)
        if first < 0 || end <= first {
            return
        }
        if kc_ir_source_byte(file, first) != 123 || kc_ir_source_byte(file, end - 1) != 125 {
            if kc_tc_proc(p, 19) != 1 ||
            ScReturnSyntax(kc_sc_statement(kc_task_item(5, body, 0), 34)) != ScReturnSyntax.Expression {
                return
            }
        }
        spans.push(FragmentSpan{file: file, first: first, end: end, vertex: i})
    }

    fun fragment_environment(prefix, context: int, vertices: *list[FragmentVertex]) -> int {
        digest := kc_ir_digest()
        ir_key_text(digest, "kontur-emitter-input-v1")
        kc_ir_hash_text(digest, context)
        kc_ir_hash_text(digest, kc_ir_buffer_text(prefix))
        flags := (cp_flag(CpFlag.SingleMaps) ? 1 : 0) | ((cp_flag(CpFlag.Spawns) ? 1 : 0) << 1) |
        ((cp_flag(CpFlag.Threads) ? 1 : 0) << 2) | ((cp_flag(CpFlag.Tasks) ? 1 : 0) << 3)
        kc_ir_hash_number(digest, flags)
        spans: list[FragmentSpan]
        for i in 0..vertices.len {
            p := vertices[i].procedure
            binding := ir_proc(p, IrProcField.Binding)
            key := binding != 0 ? binding : ir_proc(p, IrProcField.Key)
            vertices[i].body = key
            if key != 0 {
                fragment_span(*spans, i, p)
            }
        }
        fragment_sort(*spans)
        at := 0
        for file in 0..kc_ir_source_count() {
            kc_ir_hash_text(digest, kc_ir_path(file))
            cursor := 0
            for at < spans.len && spans[at].file == file {
                span := spans[at]
                at += 1
                if span.first < cursor {
                    continue
                }
                p := vertices[span.vertex].procedure
                kc_ir_hash_number(digest, span.first - cursor)
                kc_ir_hash_source(digest, file, cursor, span.first)
                kc_ir_hash_text(digest, kc_hg_identity(p))
                cursor = span.end
                binding := ir_proc(p, IrProcField.Binding)
                if binding != 0 {
                    body := kc_ir_digest()
                    kc_ir_hash_text(body, binding)
                    kc_ir_hash_source(body, file, span.first, span.end)
                    vertices[span.vertex].body = kc_ir_finish(body)
                }
            }
            kc_ir_hash_source(digest, file, cursor, -1)
        }
        return kc_ir_finish(digest)
    }

    // Deduplicate an edge in the order in which it was first observed. A
    // single traversal of both call tables covers folded and direct calls.
    fun fragment_edges(vertices: *list[FragmentVertex]) {
        numbers: map[int, int]
        for i in 0..vertices.len {
            numbers[vertices[i].procedure] = i
        }
        for i in 0..vertices.len {
            p := vertices[i].procedure
            semantic := kc_task_procedure(p, 4)
            total := semantic + ir_proc(p, IrProcField.Callees)
            for j in 0..total {
                callee := j < semantic ? kc_task_item(10, p, j) : ir_proc(p, IrProcField.Callee, j - semantic)
                target := numbers.get(callee) or -1
                if target < 0 || target == i || vertices[target].mark == i + 1 {
                    continue
                }
                vertices[target].mark = i + 1
                vertices[i].calls.push(target)
                vertices[target].callers.push(i)
            }
        }
    }

    // Both passes are iterative so a long chain cannot exhaust the C stack.
    // Components form a DAG. Assign numbers in caller-to-callee order.
    fun fragment_components(vertices: *list[FragmentVertex]) -> list[list[int]] {
        order: list[int]
        stack: list[int]
        order.reserve(vertices.len)
        for root in 0..vertices.len {
            if vertices[root].mark < 0 {
                continue
            }
            vertices[root].mark = -1
            stack.push(root)
            for stack.len != 0 {
                i := stack[stack.len - 1]
                k := vertices[i].cursor
                if k == vertices[i].calls.len {
                    _ = stack.pop()
                    order.push(i)
                    continue
                }
                child := vertices[i].calls[k]
                vertices[i].cursor += 1
                if vertices[child].mark >= 0 {
                    vertices[child].mark = -1
                    stack.push(child)
                }
            }
        }
        components: list[list[int]]
        for order.len != 0 {
            root := order.pop() or break
            if vertices[root].component != 0 {
                continue
            }
            group: list[int]
            id := components.len + 1
            vertices[root].component = id
            stack.push(root)
            for stack.len != 0 {
                i := stack.pop() or break
                group.push(i)
                for j in 0..vertices[i].callers.len {
                    parent := vertices[i].callers[j]
                    if vertices[parent].component == 0 {
                        vertices[parent].component = id
                        stack.push(parent)
                    }
                }
            }
            components.push(group)
        }
        return components
    }

    fun fragment_component(vertices: &list[FragmentVertex], group, keys: &list[int], id: int) -> int {
        first := group [0]
        if group.len == 1 && vertices[first].calls.len == 0 && vertices[first].body != 0 {
            return vertices[first].body
        }
        h := kc_ir_digest()
        ir_key_text(h, "kontur-call-component-v1")
        for i in &group {
            kc_ir_hash_text(h, kc_gi_c_name(vertices[i].procedure))
            kc_ir_hash_text(h, vertices[i].body)
            kc_ir_hash_number(h, vertices[i].calls.len)
            for target in &vertices[i].calls {
                child := vertices[target].component
                if child == id {
                    ir_key_text(h, "local")
                } else {
                    assert(child > id && keys[child] != 0)
                    kc_ir_hash_text(h, keys[child])
                }
            }
        }
        return kc_ir_finish(h)
    }

    fun fragment_load(p, environment, component: int) {
        region := ir_proc(p, IrProcField.Region)
        if region == 0 || cp_omit(p) {
            return
        }
        if kc_cp_proc(p, 5) != 0 && kc_cp_proc(p, 9) != 0 {
            ir_fragment_result(ir_proc(p, IrProcField.PlanHit) != 0)
            return
        }
        key := kc_ir_digest()
        kc_ir_hash_text(key, environment)
        kc_ir_hash_text(key, region)
        kc_ir_hash_text(key, kc_gi_c_name(p))
        kc_ir_hash_text(key, component)
        kc_ir_hash_number(key, kc_task_procedure(p, 2))
        flags := kc_task_procedure(p, 9) | (kc_cp_proc(p, 0) << 1) | (kc_task_procedure(p, 5) << 2) |
        (kc_cp_proc(p, 3) << 3) | (ir_proc(p, IrProcField.ViewResult) << 4)
        kc_ir_hash_number(key, flags)
        ir_fragment_result(ir_fragment_load(p, kc_ir_finish(key)))
    }

    fun fragment_prepare(prefix: int) {
        if !ir_settings.active || build_metrics.regions == 0 {
            return
        }
        context := ir_settings.context
        if context == 0 || cp_flag(CpFlag.Hot) || cp_flag(CpFlag.Readable) || cp_flag(CpFlag.CopyLog) {
            return
        }
        vertices: list[FragmentVertex]
        count := cp_count(CpTable.Procedures)
        vertices.reserve(count)
        for i in 0..count {
            vertices.push(FragmentVertex{procedure: cp_item(CpTable.Procedures, i)})
        }
        environment := fragment_environment(prefix, context, *vertices)
        fragment_edges(*vertices)
        components := fragment_components(*vertices)
        keys: list[int]
        keys.reserve(components.len + 1)
        for i in 0..(components.len + 1) {
            keys.push(0)
        }
        id := components.len
        for id > 0 {
            key := fragment_component(&vertices, &components[id - 1], &keys, id)
            keys[id] = key
            for i in &components[id - 1] {
                fragment_load(vertices[i].procedure, environment, key)
            }
            id -= 1
        }
    }
