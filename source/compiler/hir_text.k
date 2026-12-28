    // Canonical HIR doubles as a cache input. Escape source bytes exactly as
    // the C writer does and always number children in the order of evaluation.
    @safe extern fun kc_hg_type_id(t: int) -> int

    @safe extern fun kc_hg_identity(procedure: int) -> int

    @safe extern fun kc_hg_path(position: int) -> int

    fun kc_hg_position(output, position: int) {
        cp_put(output, " @ \"")
        kc_cp_raw(output, kc_hg_path(position))
        cp_put(output, "\":{kc_vs_read(4, position, 1)}:{kc_vs_read(4, position, 2)}")
    }

    fun hg_end(output, position: int) {
        kc_hg_position(output, position)
        cp_put(output, "\n")
    }

    fun hg_type(output, t: int) {
        if t == 0 {
            return
        }
        cp_put(output, " type=\"{cp_escape(tc_name(t))}\" type-id=@")
        kc_cp_raw(output, kc_hg_type_id(t))
        pkg := kc_tc_type(t, 24)
        if pkg != 0 {
            cp_put(output, " package=\"{cp_escape(tc_text(10, pkg))}\"")
        }
        if kc_tc_type(t, 12) != 0 {
            cp_put(output, " owned")
        }
        if kc_tc_type(t, 17) != 0 {
            cp_put(output, " view")
        }
        if kc_tc_type(t, 18) != 0 {
            cp_put(output, " soa")
        }
        width := kc_gu_type(t, 2, 0)
        if width != 0 {
            cp_put(output, " aosoa={width}")
        }
        if kc_tc_type(t, 5) != 0 {
            cp_put(output, " simd")
        }
        if kc_tc_type(t, 10) != 0 || kc_tc_type(t, 30) != 0 {
            cp_put(output, " foreign.abi")
        }
    }

    fun hg_header(output, id, parent: int, role: &string, label: int) {
        cp_put(output, "  {id} parent={parent} {role} ")
        kc_cp_raw(output, label)
    }

    fun hg_dump_expression(h: &HirWalk, id, e, parent: int, role: &string, label, arg, flags, place, literal, text: int) {
        output := h.output
        kind := tc_expr_kind(e)
        hg_header(output, id, parent, role, label)
        hg_type(output, cg_type(e))
        if arg != 0 {
            cp_put(output, " param={arg}")
            caller := hg_nodes[parent].expression
            if caller != 0 && tc_expr_kind(caller) == ExprKind.Literal && arg <= kc_tc_expr(caller, 35) {
                member := tc_text(18, caller, arg - 1)
                if member.len != 0 {
                    cp_put(output, " member=\"{cp_escape(&member)}\"")
                }
            }
        }
        group := kc_tc_expr(e, 27)
        if group != 0 {
            cp_put(output, " group={group}")
        }
        if flags & RG_TRANSFER != 0 {
            cp_put(output, " move.on-selection")
        }
        name := tc_text(0, e)
        if name.len != 0 {
            cp_put(output, " name=\"{cp_escape(&name)}\"")
        }
        qualifier := tc_text(1, e)
        if qualifier.len != 0 {
            cp_put(output, " qualifier=\"{cp_escape(&qualifier)}\"")
        }
        if place != 0 {
            cp_put(output, " place={place}")
        }
        target := kc_tc_expr(e, 7)
        if target != 0 {
            cp_put(output, " callee=@")
            kc_cp_raw(output, kc_hg_identity(target))
        }
        if flags & RG_FOREIGN != 0 {
            cp_put(output, " foreign.call")
        }
        part switch kind {
        case ExprKind.Integer:
            cp_put(output, " value={literal}")
        case ExprKind.Boolean:
            cp_put(output, literal != 0 ? " value=true" : " value=false")
        case ExprKind.Float, ExprKind.String:
            if text != 0 {
                cp_put(output, " value=\"{cp_escape(tr_text(text))}\"")
            }
        case ExprKind.Binary, ExprKind.Unary:
            cp_put(output, " operator={kc_tc_expr(e, 1)}")
        case ExprKind.Call:
            if label == hg_word("intrinsic") {
                cp_put(output, " opcode={kc_tc_expr(e, 19)}")
            }
        }
        if flags & RG_MOVE != 0 {
            cp_put(output, " move")
        }
        if flags & RG_COPY != 0 {
            cp_put(output, " copy")
        }
        if flags & RG_BORROW != 0 {
            cp_put(output, " borrow")
        }
        temporary := kc_tc_expr(e, 48)
        if temporary != 0 {
            cp_put(output, " temporary={temporary}")
        }
        if flags & RG_SIMD != 0 {
            cp_put(output, " simd")
        }
        if flags & RG_INCLUSIVE != 0 {
            cp_put(output, " inclusive")
        }
        if kind == ExprKind.Index {
            cp_put(output, flags & RG_PROVEN != 0 ? " index.proven" : " index.check")
        }
        if flags & RG_RETURN_ERROR != 0 {
            cp_put(output, " on-error.return")
        }
        hg_end(output, cg_position(e))
    }

    fun hg_dump_statement(h: &HirWalk, id, s, parent: int, role: &string, label, flags: int) {
        output := h.output
        kind := cg_statement_kind(s)
        hg_header(output, id, parent, role, label)
        if flags & RG_UNSAFE != 0 {
            cp_put(output, " unsafe")
        }
        if flags & RG_BORROW != 0 {
            cp_put(output, " borrow")
        }
        if flags & RG_SCHEDULE != 0 {
            cp_put(output, " schedule")
        }
        if kc_sc_statement(s, 33) != 0 {
            cp_put(output, " label=\"{cp_escape(tr_text(kc_sc_text(1, s)))}\"")
        }
        for i in 0..kc_ob_read(4, s, 0) {
            cp_put(output, " name=\"{cp_escape(tr_text(kc_ob_item(1, s, i)))}\"")
        }
        for i in 0..hg_nodes[id].bindings.len {
            binding := hg_nodes[id].bindings[i]
            cp_put(output, " binds={binding}")
            bits := hg_places[binding].bits
            if bits != 0 {
                cp_put(output, " storage.element_bits={bits}")
            }
            if hg_places[binding].reserve {
                cp_put(output, " reserve.bytes={CgReserveBytes}")
            }
            if hg_places[binding].flat {
                cp_put(output, " storage.flat.rows")
            }
        }
        for i in 0..hg_nodes[id].captures.len {
            cp_put(output, " capture={hg_nodes[id].captures[i]}")
        }
        if kc_sc_statement(s, 29) != 0 {
            cp_put(output, " bind=\"{cp_escape(tr_text(kc_sc_text(0, s)))}\"")
        }
        if kind == StmtKind.Assign {
            cp_put(output, " operator={kb_s(s, 16)}")
        }
        if kind == StmtKind.Break || kind == StmtKind.Continue {
            cp_put(output, " outer={kc_sc_statement(s, 14)}")
        }
        if kind == StmtKind.Assembly {
            for i in 0..kc_cg_asm_part(s, 0, 0) {
                literal := kc_cg_asm_part(s, i, 1)
                if literal != 0 {
                    cp_put(output, " text=\"{cp_escape(tr_text(literal))}\"")
                } else {
                    cp_put(output, " operand={kc_cg_asm_part(s, i, 2)}")
                }
            }
        }
        hg_end(output, kc_sc_statement_position(s))
        for i in 0..kc_cg_temporary(s, 0, 0) {
            cp_put(output, "  cleanup parent={id} temporary={kc_cg_temporary(s, i, 2)}")
            hg_type(output, kc_cg_temporary(s, i, 1))
            cp_put(output, "\n")
        }
    }

    fun hg_dump_case(h: &HirWalk, id, arm, parent: int, label: &string) {
        cp_put(h.output, "  {id} parent={parent} case {label}")
        for i in 0..hg_nodes[id].bindings.len {
            cp_put(h.output, " binds={hg_nodes[id].bindings[i]}")
        }
        for i in 0..kc_sc_case(arm, 8) {
            cp_put(h.output, " variant={kc_sc_item(5, arm, i)}")
        }
        hg_end(h.output, kc_sc_position(2, arm))
    }

    fun hg_dump_parameter(output, procedure, i: int) {
        mode := ParameterMode(kc_tc_parameter(procedure, i, 1))
        word := mode == ParameterMode.Mutate ? "mut" : mode == ParameterMode.Read ? "view" : "own"
        name := cp_escape(tr_text(kc_ob_parameter(procedure, i, 0)))
        cp_put(output, "  argument {i + 1} {word} \"{name}\"")
        hg_type(output, kc_tc_parameter(procedure, i, 0))
        hg_end(output, kc_ob_parameter(procedure, i, 1))
    }

    fun hg_dump_places(h: &HirWalk, count: int) {
        output := h.output
        cp_put(output, "  result")
        hg_type(output, kc_tc_proc(h.procedure, 1))
        paths := kc_vf_proc(h.procedure, 1)
        for i in 0..kc_vc_read(9, paths, 0) {
            cp_put(output, " origin=\"{cp_escape(tr_text(kc_vc_item(9, paths, i)))}\"")
        }
        cp_put(output, "\n")
        for i in 0..count {
            symbol := kc_task_item(14, h.procedure, i)
            name := cp_escape(tc_text(4, symbol))
            cp_put(output, "  place {i + 1} \"{name}\" scope={kc_vs_read(1, symbol, 2)}")
            hg_type(output, cg_symbol_type(symbol))
            if kc_tc_symbol(symbol, 3) != 0 || cg_reference(symbol) {
                cp_put(output, " borrow")
            }
            if kc_tc_symbol(symbol, 30) != 0 {
                cp_put(output, " alias={hg_places[i + 1].origin}")
            }
            if kc_tc_symbol(symbol, 4) != 0 {
                cp_put(output, " scope.drop")
            }
            hg_end(output, kc_tc_symbol(symbol, 35))
        }
    }

    fun hg_package_name(pkg: int) -> string = cp_escape(tc_text(10, pkg))

    fun hg_package_path(pkg: int) -> string = cp_escape(tr_text(kc_sp_package(pkg, 6)))

    fun hg_dump_package(output, pkg: int) {
        cp_put(output, "package \"{hg_package_name(pkg)}\" path=\"{hg_package_path(pkg)}\"")
        cp_put(output, kc_sp_package(pkg, 0) != 0 ? " builtin\n" : "\n")
        imports := kc_call_package(pkg, 2, 0)
        for i in 0..kc_call_map(imports, 0, 0) {
            dependency := kc_call_map(imports, 1, i)
            key := cp_escape(tr_text(kc_call_map(imports, 2, i)))
            cp_put(output, "  import \"{key}\" package=\"{hg_package_name(dependency)}\" path=\"{hg_package_path(dependency)}\"\n")
        }
    }

    fun hg_type_link(output, t: int, label: &string) {
        if t != 0 {
            cp_put(output, label)
            kc_cp_raw(output, kc_hg_type_id(t))
        }
    }

    fun hg_dump_type(output, t: int, id: &string) {
        cp_put(output, "type @{id}")
        hg_type(output, t)
        hg_type_link(output, kc_tc_type(t, 1), " element=@")
        hg_type_link(output, kc_tc_type(t, 2), " key=@")
        hg_type_link(output, kc_tc_type(t, 13), " base=@")
        extent := kc_tc_type(t, 8)
        if extent != 0 {
            cp_put(output, " extent={extent}")
        }
        cp_put(output, "\n")
        for i in 0..kc_tc_type(t, 23) {
            cp_put(output, "  field \"{cp_escape(tc_text(15, t, i))}\"")
            hg_type(output, kc_tc_field(t, i, 0))
            owner := kc_tc_field(t, i, 2)
            if owner != 0 {
                cp_put(output, " arena-field={owner}")
            }
            alignment := kc_task_field(t, i, 1)
            if alignment != 0 {
                cp_put(output, " align={alignment}")
            }
            cp_put(output, "\n")
        }
        for i in 0..kc_tc_type(t, 19) {
            hg_type_link(output, kc_tc_item(6, t, i), "  case @")
            cp_put(output, "\n")
        }
        for i in 0..kc_tc_type(t, 11) {
            value := i < kc_tc_type(t, 34) ? kc_tc_item(7, t, i) : i
            cp_put(output, "  variant \"{cp_escape(tc_text(7, t, i))}\" bits={u64(value)}\n")
        }
        for i in 0..2 {
            drop := kc_tc_type(t, 26 + i)
            if drop != 0 {
                cp_put(output, i == 0 ? "  drop @" : "  foreign.drop @")
                kc_cp_raw(output, kc_hg_identity(drop))
                cp_put(output, "\n")
            }
        }
    }

    fun kc_hg_module(output: int) {
        for i in 0..cp_count(CpTable.Packages) {
            hg_dump_package(output, cp_item(CpTable.Packages, i))
        }
        seen: map[string, bool]
        for i in 0..cp_count(CpTable.Types) {
            t := cp_item(CpTable.Types, i)
            id := tr_text(kc_hg_type_id(t))
            if !seen.has(id) {
                hg_dump_type(output, t, &id)
                seen[id] = true
            }
        }
        for i in 0..cp_count(CpTable.Values) {
            declaration := cp_item(CpTable.Values, i)
            kind := kc_gv_read(declaration, 5) != 0 ? "constant" : "global"
            name := cp_escape(tr_text(kc_gv_read(declaration, 6)))
            visibility := kc_gv_read(declaration, 7) != 0 ? "public" : "private"
            cp_put(output, "{kind} \"{name}\" {visibility}")
            hg_type(output, cg_symbol_type(kc_gv_read(declaration, 1)))
            hg_end(output, kc_gv_read(declaration, 8))
        }
    }

