    // Names shared by --pretty, --asm and the detailed region listing.
    fun rg_label(v: RegionValue) -> string = switch v.op {
    case RegionOp.Source:
        tr_text(hg_nodes[v.node].op)
    case RegionOp.Parameter:
        "parameter"
    case RegionOp.Load:
        "load"
    case RegionOp.Resolve:
        "resolve"
    case RegionOp.Move:
        "move"
    case RegionOp.Place:
        "place"
    case RegionOp.PlaceIndex:
        "place.index"
    case RegionOp.PlaceField:
        "place.field"
    case RegionOp.IndexChecked:
        "load.index.checked"
    case RegionOp.Index:
        "load.index"
    case RegionOp.Foreign:
        "foreign.call"
    case RegionOp.Intrinsic:
        "intrinsic"
    case RegionOp.Integer:
        "int"
    case RegionOp.Boolean:
        "bool"
    case RegionOp.Argument:
        "block.arg"
    case RegionOp.Has:
        "has.payload"
    case RegionOp.Payload:
        "payload"
    case RegionOp.ErrorDrop:
        "error.drop"
    case RegionOp.Failure:
        "failure"
    case RegionOp.IsError:
        "is.error"
    case RegionOp.TempOpen:
        "temp.open"
    case RegionOp.TempDrop:
        "temp.drop.live"
    case RegionOp.Drop:
        "drop.live"
    case RegionOp.GroupBegin:
        "group.begin"
    case RegionOp.GroupWait:
        "group.wait"
    case RegionOp.Unlock:
        "unlock"
    case RegionOp.BindPayload:
        "bind.payload"
    case RegionOp.Fork:
        "parallel.fork"
    case RegionOp.Chunk:
        "parallel.chunk"
    case RegionOp.Join:
        "parallel.join"
    case RegionOp.Iterate:
        "iterator.start"
    case RegionOp.Next:
        "iterator.next"
    case RegionOp.Schedule:
        "schedule.init"
    case RegionOp.Poll:
        "schedule.poll"
    case RegionOp.BindItem:
        "bind.item"
    case RegionOp.Select:
        "channel.select"
    case RegionOp.Send:
        "channel.send.commit"
    case RegionOp.Receive:
        "channel.receive.commit"
    case RegionOp.BindCase:
        "bind.case"
    case RegionOp.Match:
        "match"
    case RegionOp.Lower:
        "match.lower"
    case RegionOp.UpperInclusive:
        "match.upper.inclusive"
    case RegionOp.UpperExclusive:
        "match.upper.exclusive"
    case RegionOp.DeferRegister:
        "defer.register"
    case RegionOp.OnErrorRegister:
        "errdefer.register"
    case RegionOp.DeferRun:
        "defer.run"
    case RegionOp.OnErrorRun:
        "errdefer.run"
    case RegionOp.Return:
        "return.value"
    }

    fun rg_position(node: int) -> int = hg_nodes[node].position

    fun listing_region_op(v: RegionValue) -> string {
        op := rg_label(v)
        token := LexKind(hg_nodes[v.node].token)
        if op == "unary" {
            part switch token {
            case LexKind.Amp:
                return "addr"
            case LexKind.Star:
                return "deref"
            case LexKind.Plus:
                return "positive"
            case LexKind.Minus:
                return "neg"
            case LexKind.Bang:
                return "not"
            case LexKind.Tilde:
                return "bit.not"
            }
        } else if op == "binary" {
            part switch token {
            case LexKind.Plus:
                return "add"
            case LexKind.Minus:
                return "sub"
            case LexKind.Star:
                return "mul"
            case LexKind.Slash:
                return "div"
            case LexKind.Shl:
                return "shl"
            case LexKind.Shr:
                return "shr"
            }
            operation := typed_hir_operator(token, false, kc_gg_checked_math())
            if operation != SsaOp.Bad {
                return mir_op_label(operation)
            }
        } else {
            return op
        }
        return "{op}.{int(token)}"
    }

    fun listing_target(node: int, marked: bool) -> string {
        target := hg_nodes[node].target
        if target == 0 {
            return ""
        }
        callee := listing_targets.get(tr_text(target)) or 0
        if callee != 0 {
            return listing_name(callee)
        }
        if marked {
            return "@{tr_text(target)}"
        }
        return tr_text(target)
    }

    fun rg_hir_field(field, node: int) -> string {
        switch field {
        case 8:
            return tr_text(hg_nodes[node].role_name)
        case 9:
            return tr_text(hg_nodes[node].op)
        case 10:
            return tr_text(hg_nodes[node].type_name)
        case 11:
            return listing_position(rg_position(node))
        case 12:
            if hg_nodes[node].target != 0 {
                return listing_target(node, false)
            }
            return cp_escape(tr_text(hg_nodes[node].name))
        case 13:
            return cp_escape(tr_text(hg_nodes[node].text))
        default:
            assert(false)
        }
        return ""
    }

    fun rg_listing_field(field: int, v: RegionValue, marked: bool = false) -> string {
        node := v.node
        kind := hg_nodes[node].kind
        code := hg_nodes[node].code
        switch field {
        case 11:
            return listing_region_op(v)
        case 12:
            return tr_text(hg_nodes[node].type_name)
        case 13:
            return listing_position(rg_position(node))
        case 14:
            if hg_nodes[node].target != 0 {
                return listing_target(node, marked)
            }
            if kind == RegionKind.Expression && !v.constant {
                return cp_escape(tr_text(hg_nodes[node].name))
            }
        case 15:
            text := hg_nodes[node].text
            if kind == RegionKind.Expression && text != 0 {
                return "\"{cp_escape(tr_text(text))}\""
            }
        case 16:
            if v.constant || (kind == RegionKind.Expression && (code == int(ExprKind.Integer) || code == int(ExprKind.Boolean))) {
                value := v.constant ? v.literal : hg_nodes[node].literal
                if rg_label(v) == "bool" {
                    return value != 0 ? "true" : "false"
                }
                return "{value}"
            }
        case 17:
            if kind == RegionKind.Case {
                return tr_text(hg_nodes[node].op)
            }
            if kind == RegionKind.Statement && code == int(StmtKind.Assign) && rg_label(v) == "store" {
                token := hg_nodes[node].token
                if token >= int(LexKind.PlusAssign) && token <= int(LexKind.StarWrapAssign) {
                    return da_tok_text(LexKind(token))
                }
            }
        case 18:
            if rg_label(v) == "intrinsic" {
                return "{hg_nodes[node].intrinsic}"
            }
        default:
            assert(false)
        }
        return ""
    }

    fun rg_listing_flags(out: *string, node: int, simd: bool = false) {
        flags := hg_nodes[node].flags
        if (flags & RG_COPY) != 0 {
            out.push(" copy")
        }
        if (flags & RG_BORROW) != 0 {
            out.push(" borrow")
        }
        if simd && (flags & RG_SIMD) != 0 {
            out.push(" simd")
        }
        if (flags & RG_TRANSFER) != 0 {
            out.push(" move.on-selection")
        }
    }

    // The sequencing token names a block argument when negative and the last
    // effectful instruction when positive. Read the verified graph in place.
    fun rg_memory(id: int) -> string {
        if id < 0 {
            return "%mb{-id}"
        }
        return "%m{id}"
    }

    fun rg_term(term: Terminator) -> string = switch term {
    case Terminator.Open:
        "open"
    case Terminator.Jump:
        "jump"
    case Terminator.Branch:
        "branch"
    case Terminator.Select:
        "select"
    case Terminator.Return:
        "return"
    case Terminator.Finish:
        "finish"
    case Terminator.Trap:
        "trap"
    }

    fun rg_dump_places(out: int, r: &RegionGraph) {
        for i in 1..r.uses.len {
            u := r.uses[i]
            t := hg_places[i].type_id
            name := t == 0 ? "unknown" : tr_text(t)
            cp_put(out, "  place ${i} type=@{name} scope={hg_places[i].scope}")
            if hg_places[i].own {
                cp_put(out, " own")
            }
            bits := hg_places[i].bits
            if bits != 0 {
                cp_put(out, " storage.element_bits={bits}")
            }
            if hg_places[i].reserve {
                cp_put(out, " reserve.bytes={ListReserveBytes}")
            }
            if hg_places[i].flat {
                cp_put(out, " storage.flat.rows")
            }
            if hg_places[i].borrowed {
                cp_put(out, " borrow")
            }
            origin := hg_places[i].origin
            if origin != 0 {
                cp_put(out, " origin=${origin}")
            }
            if u.aliases {
                cp_put(out, " may.alias")
            }
            if u.escapes {
                cp_put(out, " escapes")
            }
            if u.first != 0 {
                cp_put(out, " uses={u.uses} first=%{u.first} last=%{u.last}")
            }
            cp_put(out, "\n")
        }
    }

    fun rg_dump_value(out: int, r: &RegionGraph, id: int) {
        v := r.values[id]
        n := v.node
        op := rg_label(v)
        cp_put(out, "    %{id}")
        if v.memory != 0 {
            cp_put(out, ", %m{id}")
        }
        cp_put(out, " = {op}")
        target := hg_nodes[n].target
        if target != 0 {
            cp_put(out, " @{tr_text(target)}")
        }
        kind := hg_nodes[n].kind
        if kind == RegionKind.Expression {
            t := hg_nodes[n].type_name
            if t != 0 {
                cp_put(out, " type=\"{cp_escape(tr_text(t))}\"")
            }
            name := tr_text(hg_nodes[n].name)
            if name.len != 0 && !v.constant {
                cp_put(out, " name=\"{cp_escape(&name)}\"")
            }
            argument := hg_nodes[n].argument
            if argument != 0 {
                cp_put(out, " param={argument}")
            }
            text := rg_listing_field(15, v)
            if text.len != 0 {
                cp_put(out, " value={text}")
            }
            code := hg_nodes[n].code
            if v.constant || code == int(ExprKind.Integer) || code == int(ExprKind.Boolean) {
                value := v.constant ? v.literal : hg_nodes[n].literal
                cp_put(out, " value={value}")
            }
            if op == "intrinsic" {
                cp_put(out, " opcode={hg_nodes[n].intrinsic}")
            }
            flags: string
            rg_listing_flags(*flags, n, true)
            if flags.len != 0 {
                cp_put(out, &flags)
            }
            temp := hg_nodes[n].temporary
            if temp != 0 {
                cp_put(out, " temporary={temp}")
            }
        } else if kind == RegionKind.Case {
            cp_put(out, " case={tr_text(hg_nodes[n].op)}")
            for k in 0..hg_variants(n) {
                cp_put(out, " variant={kc_sc_item(5, hg_nodes[n].clause, k)}")
            }
        }
        token := hg_nodes[n].token
        if token != 0 && !v.constant {
            cp_put(out, " operator={token}")
        }
        if v.place > 0 {
            cp_put(out, " ${v.place}")
        }
        if v.place < 0 {
            cp_put(out, " temp={-v.place}")
        }
        if v.action != 0 {
            cp_put(out, " action=b{v.action}")
        }
        if op == "parallel.fork" {
            for k in 0..hg_nodes[n].captures.len {
                cp_put(out, " capture=${hg_nodes[n].captures[k]}")
            }
        }
        if op == "declare" || kf_prefix(&op, 0, "bind.") {
            for k in 0..kc_bindings(n) {
                cp_put(out, " binds=${kc_binding(n, k)}")
            }
        }
        for k in 0..v.count {
            cp_put(out, " %{rg_operand(r, id, k)}")
        }
        if v.memory != 0 {
            cp_put(out, " {rg_memory(v.memory)}")
            ir_effects_text(out, v.effects)
        }
        hg_end(out, rg_position(n))
    }

    fun kc_region_dump(out: int) {
        r := &rg_verified
        rg_dump_places(out, r)
        for i in 1..r.blocks.len {
            b := r.blocks[i]
            if !b.reachable {
                continue
            }
            cp_put(out, "  b{i}(%mb{i}")
            if b.argument != 0 {
                cp_put(out, ", %{b.argument}")
            }
            cp_put(out, b.root && i != 1 ? ") action:\n" : "):\n")
            id := b.first
            for id != 0 {
                v := r.values[id]
                if !v.removed && id != b.argument {
                    rg_dump_value(out, r, id)
                }
                id = v.next
            }
            cp_put(out, "    {rg_term(b.term)}")
            if b.result != 0 && b.term != Terminator.Jump {
                cp_put(out, " %{b.result}")
            }
            if b.successors == 0 {
                cp_put(out, " {rg_memory(b.memory)}")
            }
            for k in 0..b.successors {
                cp_put(out, " b{r.edges[b.edge + k]}({rg_memory(b.memory)}")
                if b.term == Terminator.Jump && b.result != 0 {
                    cp_put(out, ", %{b.result}")
                }
                cp_put(out, ")")
            }
            hg_end(out, rg_position(b.node))
        }
        cp_put(out, "  passes folded={r.folded} dead={r.dead} branches={r.branches} bounds={r.bounds} aliases={r.aliases} escapes={r.escapes}\n")
    }

    fun kc_region_branches() -> int {
        count := 0
        for b in &rg_verified.blocks {
            if b.reachable && (b.term == Terminator.Branch || b.term == Terminator.Select) {
                count += 1
            }
        }
        return count
    }

    fun listing_region_value(out: *string, r: &RegionGraph, id: int) {
        v := r.values[id]
        n := v.node
        op := listing_region_op(v)
        listing_op(*out, &op, true)
        out.push("v{id}")
        for field in 14..18 {
            text := rg_listing_field(field, v, true)
            if text.len != 0 {
                out.push(", {text}")
            }
        }
        if op == "intrinsic" {
            out.push(", opcode={hg_nodes[n].intrinsic}")
        }
        if op == "cast" || op == "aggregate" {
            t := hg_nodes[n].type_name
            out.push(", ")
            out.push(t == 0 ? "?" : tr_text(t))
        }
        for i in 0..hg_variants(n) {
            out.push(", variant={kc_sc_item(5, hg_nodes[n].clause, i)}")
        }
        if v.place > 0 {
            out.push(", ${v.place}")
        }
        if v.place < 0 {
            out.push(", temp{-v.place}")
        }
        if v.action != 0 {
            out.push(", .b{v.action}")
        }
        if op == "parallel.fork" {
            for i in 0..hg_nodes[n].captures.len {
                out.push(", capture=${hg_nodes[n].captures[i]}")
            }
        }
        if op == "declare" || kf_prefix(&op, 0, "bind.") {
            for i in 0..kc_bindings(n) {
                out.push(", ${kc_binding(n, i)}")
            }
        }
        for i in 0..v.count {
            out.push(", v{rg_operand(r, id, i)}")
        }
        rg_listing_flags(*out, n)
        listing_line(*out, rg_position(n))
    }

    fun listing_region(out: *string, r: &RegionGraph) {
        blocks: list[ListingBlock]
        blocks.reserve(r.blocks.len)
        for _ in &r.blocks {
            blocks.push(ListingBlock{})
        }
        for i in 1..r.blocks.len {
            b := r.blocks[i]
            if !b.reachable {
                continue
            }
            position := rg_position(b.node)
            blocks[i].reachable = true
            blocks[i].position = position
            if b.root && i != 1 || b.argument != 0 {
                blocks[i].label = true
            }
            blocks[i].formal = b.argument
            code: string
            id := b.first
            for id != 0 {
                v := r.values[id]
                if !v.removed && id != b.argument {
                    listing_region_value(*code, r, id)
                    if v.action != 0 {
                        blocks[v.action].label = true
                    }
                }
                id = v.next
            }
            if b.term == Terminator.Jump || b.term == Terminator.Branch {
                blocks[i].yes = r.edges[b.edge]
                if b.term == Terminator.Branch {
                    blocks[i].no = r.edges[b.edge + 1]
                    blocks[i].test = "v{b.result}"
                } else {
                    blocks[i].argument = b.result
                }
            } else {
                op := b.term == Terminator.Return ? "ret" : b.term == Terminator.Select ? "select" : b.term == Terminator.Finish ? "finish" : "trap"
                listing_op(*code, &op, b.result != 0)
                if b.result != 0 {
                    code.push("v{b.result}")
                }
                for k in 0..b.successors {
                    dest := r.edges[b.edge + k]
                    blocks[dest].label = true
                    code.push(", .b{dest}")
                }
                listing_line(*code, position)
            }
            blocks[i].code = code.take()
        }
        listing_layout(*out, *blocks)
    }

    enum ListingKind {
        External,
        Scalar,
        Region
    }

    fun kc_listing(output, p, kind: int) {
        mode := ListingKind(kind)
        out: string
        if ir_settings.pretty {
            pretty_owner = p
            body := mode != ListingKind.External
            positions := ir_settings.positions
            pretty_header(*out, kc_tc_proc(p, 6), body, positions)
            if body {
                if mode == ListingKind.Region {
                    mir_pretty_region_body(*out, &rg_verified, positions)
                } else {
                    mir_pretty_ssa(*out, &mir_verified, positions)
                }
                out.push("}}\n")
            }
        } else {
            listing_header(*out, p)
            if mode == ListingKind.Scalar {
                listing_scalar(*out, p, &mir_verified)
            } else if mode == ListingKind.Region {
                listing_region(*out, &rg_verified)
            }
        }
        cp_put(output, &out)
    }
