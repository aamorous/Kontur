    // A copy can refer to a loop phi. A phi is a definition, never an alias
    // chain link. In particular a uniform phi may refer to itself on a backedge.
    fun mir_uncopy(values: &list[MirValue], id: int) -> int {
        source := id
        remaining := values.len
        for source != 0 && values[source].op == SsaOp.Copy {
            remaining -= 1
            if remaining == 0 {
                panic("cyclic MIR copy")
            }
            source = values[source].a
        }
        return source
    }

    fun mir_constant(v: &MirValue) -> bool = v.op == SsaOp.Integer || v.op == SsaOp.Boolean

    fun mir_literal(v: &MirValue, value: int) -> MirValue {
        op := v.type == Ssa_Int ? SsaOp.Integer : SsaOp.Boolean
        return MirValue{op: op, type: v.type, block: v.block, literal: value}
    }

    fun mir_copy(v: *MirValue, from: int) {
        v.op = SsaOp.Copy
        v.a = from
        v.b = 0
        v.c = 0
        v.effects = 0
    }

    // A phi can join different SSA definitions of the same function. Keep
    // the phi as the dominating address, and only specialize its target.
    // Unknown incoming addresses (including null) retain the checked call.
    fun mir_known_target(g: &MirGraph, input: int) -> int {
        address := mir_uncopy(g.values, input)
        if address == 0 {
            return -1
        }
        value := g.values[address]
        if value.op == SsaOp.Procedure_Address {
            return value.literal
        }
        if value.op != SsaOp.Phi || value.inputs < 0 || value.inputs >= g.phis.len {
            return -1
        }
        target := -1
        for edge in &g.phis[value.inputs] {
            from := &g.blocks[edge.predecessor]
            if !from.reachable || !verify_edge(from, value.block) {
                continue
            }
            id := mir_uncopy(g.values, edge.value)
            if id == address {
                continue
            }
            item := g.values[id]
            if item.op != SsaOp.Procedure_Address || item.type != value.type || (target >= 0 && target != item.literal) {
                return -1
            }
            target = item.literal
        }
        return target
    }

    fun mir_known_procedures(g: *MirGraph) {
        for id in 1..g.values.len {
            v := g.values[id]
            if v.op != SsaOp.Procedure_Check && v.op != SsaOp.Call_Indirect {
                continue
            }
            address := mir_uncopy(g.values, v.a)
            target := mir_known_target(g, address)
            if target < 0 {
                continue
            }
            if v.op == SsaOp.Procedure_Check {
                mir_copy(*v, address)
            } else {
                v.op = SsaOp.Call
                v.literal = target
                v.a = 0
            }
            g.values[id] = v
        }
    }

    fun mir_plain(t: SsaType) -> bool = t == Ssa_Int || t == Ssa_Bool

    enum MirIdentity {
        Keep,
        Left,
        Right,
        Zero,
        One,
        Ones
    }

    // Inputs are SSA values. Their own calls, panics and writes remain roots
    // even when the result of this instruction no longer needs the value.
    fun mir_identity(op: SsaOp, same, known_left, known_right: bool, left, right: int) -> MirIdentity {
        if same {
            part switch op {
            case SsaOp.Sub, SsaOp.Checked_Sub, SsaOp.Bit_Xor, SsaOp.Ne, SsaOp.Lt, SsaOp.Gt:
                return MirIdentity.Zero
            case SsaOp.Eq, SsaOp.Le, SsaOp.Ge:
                return MirIdentity.One
            case SsaOp.Bit_And, SsaOp.Bit_Or:
                return MirIdentity.Left
            }
        }
        if known_right && right == 0 {
            part switch op {
            case SsaOp.Add, SsaOp.Checked_Add, SsaOp.Sub, SsaOp.Checked_Sub, SsaOp.Bit_Or, SsaOp.Bit_Xor,
                SsaOp.Shl, SsaOp.Shr, SsaOp.Shl_Checked, SsaOp.Shr_Checked:
                return MirIdentity.Left
            case SsaOp.Mul, SsaOp.Checked_Mul, SsaOp.Bit_And:
                return MirIdentity.Zero
            }
        }
        if known_left && left == 0 {
            part switch op {
            case SsaOp.Add, SsaOp.Checked_Add, SsaOp.Bit_Or, SsaOp.Bit_Xor:
                return MirIdentity.Right
            case SsaOp.Mul, SsaOp.Checked_Mul, SsaOp.Bit_And:
                return MirIdentity.Zero
            }
        }
        if known_right && right == 1 && (op == SsaOp.Div || op == SsaOp.Div_Checked || op == SsaOp.Mul || op == SsaOp.Checked_Mul) {
            return MirIdentity.Left
        }
        if known_left && left == 1 && (op == SsaOp.Mul || op == SsaOp.Checked_Mul) {
            return MirIdentity.Right
        }
        if known_right && (right == 1 || right == -1) && op == SsaOp.Rem {
            return MirIdentity.Zero
        }
        if op == SsaOp.Bit_And {
            if known_right && right == -1 {
                return MirIdentity.Left
            }
            if known_left && left == -1 {
                return MirIdentity.Right
            }
        }
        if op == SsaOp.Bit_Or && ((known_left && left == -1) || (known_right && right == -1)) {
            return MirIdentity.Ones
        }
        return MirIdentity.Keep
    }

    // Recheck a folded, potentially trapping operation when the final value is
    // an alias. This includes a folded literal that value numbering reused.
    fun kc_identity_copy(op, a, b, from: int, known_left, known_right, known_from: bool,
        left, right, value: int) -> bool {
        if a == 0 || b == 0 {
            return false
        }
        switch mir_identity(SsaOp(op), a == b, known_left, known_right, left, right) {
        case MirIdentity.Left:
            return from == a
        case MirIdentity.Right:
            return from == b
        case MirIdentity.Zero:
            return known_from && value == 0
        case MirIdentity.One:
            return known_from && value == 1
        case MirIdentity.Ones:
            return known_from && value == -1
        case MirIdentity.Keep:
            return false
        }
    }

    fun mir_propagate(g: *MirGraph, mixed: bool = false) {
        for id in 1..g.values.len {
            v := g.values[id]
            v.a = mir_uncopy(g.values, v.a)
            v.b = mir_uncopy(g.values, v.b)
            v.c = mir_uncopy(g.values, v.c)
            if v.op == SsaOp.Call || v.op == SsaOp.Call_Indirect || v.op == SsaOp.Task_Start || v.op == SsaOp.List_Make {
                for slot in 0..g.calls[v.arguments].len {
                    source := mir_uncopy(g.values, g.calls[v.arguments][slot])
                    g.calls[v.arguments][slot] = source
                }
            }
            // Mixed procedures also contain IEEE, narrow, or owned values.
            // Only consume immutable, non-owning constructors here. Never
            // turn a take, a borrowed projection or a drop into a scalar copy.
            if mixed && v.a != 0 && (v.op == SsaOp.Tag || v.op == SsaOp.Payload || v.op == SsaOp.Error) {
                wrapped := g.values[v.a]
                if !ssa_owned_type(wrapped.type) && (ssa_wraps(wrapped.op) || wrapped.op == SsaOp.None) {
                    present := wrapped.op == SsaOp.Some || wrapped.op == SsaOp.Ok
                    if v.op == SsaOp.Tag {
                        g.values[id] = mir_literal(&v, present ? 1 : 0)
                        g.folded += 1
                        continue
                    }
                    if wrapped.a != 0 && !ssa_owned_type(v.type) && g.values[wrapped.a].type == v.type &&
                    ((v.op == SsaOp.Payload && present) || (v.op == SsaOp.Error && wrapped.op == SsaOp.Fail)) {
                        mir_copy(*v, wrapped.a)
                        g.values[id] = v
                        g.copies += 1
                        continue
                    }
                }
            }
            if mixed && (!mir_plain(v.type) || (v.a != 0 && !mir_plain(g.values[v.a].type)) ||
                (v.b != 0 && !mir_plain(g.values[v.b].type))) {
                g.values[id] = v
                continue
            }
            literal: int?
            if v.op == SsaOp.Phi {
                common := 0
                uniform := true
                constant := true
                for slot in 0..g.phis[v.inputs].len {
                    input := g.phis[v.inputs][slot]
                    pred := &g.blocks[input.predecessor]
                    if !pred.reachable || !verify_edge(pred, v.block) {
                        continue
                    }
                    arg := mir_uncopy(g.values, input.value)
                    g.phis[v.inputs][slot].value = arg
                    if arg == id {
                        continue
                    }
                    if common == 0 {
                        common = arg
                    } else if common != arg {
                        uniform = false
                    }
                    if !mir_constant(g.values[arg]) || g.values[arg].literal != g.values[common].literal {
                        constant = false
                    }
                }
                if common != 0 && constant {
                    literal = g.values[common].literal
                } else if common != 0 && uniform {
                    mir_copy(*v, common)
                    g.copies += 1
                }
            }
            a := g.values[v.a]
            b := g.values[v.b]
            present := a.op == SsaOp.Some || a.op == SsaOp.Ok
            if v.op == SsaOp.Tag && (present || a.op == SsaOp.None || a.op == SsaOp.Fail) {
                literal = present ? 1 : 0
            }
            if (v.op == SsaOp.Payload && present) || (v.op == SsaOp.Error && a.op == SsaOp.Fail) {
                mir_copy(*v, a.a)
                g.copies += 1
                a = g.values[v.a]
            }
            if literal == none && v.a != 0 && mir_constant(a) && (v.b == 0 || mir_constant(b)) {
                literal = fold_scalar(v.op, a.literal, b.literal)
            }
            if literal == none && v.a != 0 && v.b != 0 && mir_plain(v.type) && mir_plain(a.type) && mir_plain(b.type) {
                side := mir_identity(v.op, v.a == v.b, mir_constant(a), mir_constant(b), a.literal, b.literal)
                part switch side {
                case MirIdentity.Left, MirIdentity.Right:
                    source := side == MirIdentity.Left ? v.a : v.b
                    mir_copy(*v, source)
                    g.copies += 1
                case MirIdentity.Zero:
                    literal = 0
                case MirIdentity.One:
                    literal = 1
                case MirIdentity.Ones:
                    literal = -1
                }
            }
            if value := literal {
                v = mir_literal(v, value)
                g.folded += 1
            }
            g.values[id] = v
        }
        for block in 1..g.blocks.len {
            result := mir_uncopy(g.values, g.blocks[block].value)
            g.blocks[block].value = result
        }
    }

    // Value numbering uses the defining block as a proof, not as part of
    // the key. A definition in one arm cannot be used in its sibling or join.
    fun mir_dominates(g: &MirGraph, definition, use: int) -> bool {
        return definition == use || (g.dominators[use][definition / 64] & (u64(1) << u64(definition % 64))) != 0
    }

    fun mir_key(v: MirValue) -> MirValue {
        key := v
        if v.b != 0 && v.a > v.b {
            part switch v.op {
            case SsaOp.Add, SsaOp.Mul, SsaOp.Bit_And, SsaOp.Bit_Or, SsaOp.Bit_Xor, SsaOp.Eq, SsaOp.Ne:
                key.a, key.b = v.b, v.a
            case SsaOp.Lt, SsaOp.Le, SsaOp.Gt, SsaOp.Ge:
                key.a, key.b = v.b, v.a
                key.op = guard_reverse(v.op)
            }
        }
        return key
    }

    fun mir_numbered(g: &MirGraph, v: MirValue) -> bool {
        if v.effects != 0 || !mir_plain(v.type) || v.c != 0 {
            return false
        }
        if mir_constant(v) {
            return true
        }
        if !mir_plain(g.values[v.a].type) || (v.b != 0 && !mir_plain(g.values[v.b].type)) {
            return false
        }
        return (v.op >= SsaOp.Add && v.op <= SsaOp.Ge) || v.op == SsaOp.Shl || v.op == SsaOp.Shr
    }

    fun mir_common(g: *MirGraph) {
        if g.values.len < 3 {
            return
        }
        if g.blocks.len > 2 && g.dominators.len == 0 {
            mir_dominators(*g)
        }
        slots := 8
        for slots < g.values.len {
            slots *= 2
        }
        heads: list[int]
        next: list[int]
        heads.reserve(slots)
        next.reserve(g.values.len)
        for _ in 0..slots {
            heads.push(0)
        }
        for _ in &g.values {
            next.push(0)
        }
        for block in 1..g.blocks.len {
            if !g.blocks[block].reachable {
                continue
            }
            for id in &g.blocks[block].code {
                v := g.values[id]
                if !mir_numbered(g, v) {
                    continue
                }
                v.a = mir_uncopy(g.values, v.a)
                v.b = mir_uncopy(g.values, v.b)
                key := mir_key(v)
                hash := ((int(key.op) *% 16777619 +% key.a) *% 16777619 +% key.b) *% 16777619 +% key.literal
                slot := (hash ^ (hash >> 16)) & (slots - 1)
                prior := heads[slot]
                // Bound the cost on adversarial hash collisions. A miss only
                // loses an optimization. Every hit checks the complete key.
                fuel := 64
                for prior != 0 && fuel > 0 {
                    u := mir_key(g.values[prior])
                    if key.op == u.op && key.type == u.type && key.a == u.a && key.b == u.b &&
                    key.literal == u.literal && mir_dominates(g, u.block, block) {
                        mir_copy(*v, prior)
                        g.common += 1
                        break
                    }
                    fuel -= 1
                    prior = next[prior]
                }
                if v.op != SsaOp.Copy {
                    next[id] = heads[slot]
                    heads[slot] = id
                }
                g.values[id] = v
            }
        }
    }

    // The endpoints are inclusive. Unknown covers both unavailable inputs and
    // an arithmetic result whose mathematical interval overflows a Kontur int.
    struct MirRange {
        lo, hi: int
        known: bool
    }

    // A packed index such as ((row & 15) << 4) | (col & 15) is never
    // negative. Fill every lower bit below the highest possible set bit;
    // using just a.hi | b.hi would miss e.g. 2 | 1 in two [0, 2] ranges.
    fun mir_packed_range(op: SsaOp, a, b: MirRange) -> MirRange {
        if !a.known || !b.known || a.lo < 0 || b.lo < 0 {
            return {}
        }
        cap := a.hi | b.hi
        cap |= cap >> 1
        cap |= cap >> 2
        cap |= cap >> 4
        cap |= cap >> 8
        cap |= cap >> 16
        cap |= cap >> 32
        bottom := op == SsaOp.Bit_Xor ? 0 : a.lo > b.lo ? a.lo : b.lo
        return MirRange{lo: bottom, hi: cap, known: true}
    }

    // The extrema of multiplication over two closed intervals occur at
    // corners. A single overflowing corner invalidates the proof even for
    // wrapping arithmetic, where the wrapped image need not be monotone.
    fun mir_product_range(a, b: MirRange) -> MirRange {
        if !a.known || !b.known {
            return {}
        }
        first := fold_scalar(SsaOp.Checked_Mul, a.lo, b.lo) or return MirRange{}
        result := MirRange{lo: first, hi: first, known: true}
        left: int[3] = {a.lo, a.hi, a.hi}
        right: int[3] = {b.hi, b.lo, b.hi}
        for i in 0..3 {
            item := fold_scalar(SsaOp.Checked_Mul, left[i], right[i]) or return MirRange{}
            if item < result.lo {
                result.lo = item
            }
            if item > result.hi {
                result.hi = item
            }
        }
        return result
    }

    // Only an exact nonzero divisor or an exact shift is used. The input
    // can still span every signed int. Keep the original arithmetic and its
    // effects, and simplify only uses proven by the resulting bounds.
    fun mir_scaled_range(op: SsaOp, a, b: MirRange) -> MirRange {
        if !b.known || b.lo != b.hi {
            return {}
        }
        n := b.lo
        lo := a.known ? a.lo : -9223372036854775808
        hi := a.known ? a.hi : 9223372036854775807
        if op == SsaOp.Rem {
            if n == 0 {
                return {}
            }
            // abs(INT_MIN) cannot be represented. abs(INT_MIN) - 1 can.
            last := n < 0 ? -(n + 1) : n - 1
            lower := lo >= 0 ? 0 : lo < -last ? -last : lo
            upper := hi <= 0 ? 0 : hi > last ? last : hi
            return MirRange{lo: lower, hi: upper, known: true}
        }
        if op == SsaOp.Div || op == SsaOp.Div_Checked {
            // Even wrapping division must reject INT_MIN / -1 here.
            first := fold_scalar(SsaOp.Div_Checked, lo, n) or return MirRange{}
            last := fold_scalar(SsaOp.Div_Checked, hi, n) or return MirRange{}
            return MirRange{lo: n < 0 ? last : first, hi: n < 0 ? first : last, known: true}
        }
        if op == SsaOp.Shl || op == SsaOp.Shl_Checked {
            if !a.known || (op == SsaOp.Shl_Checked && (n < 0 || n >= 64)) {
                return {}
            }
            shift := n & 63
            // A wrapped result can change sign between two endpoints.
            if lo < (-9223372036854775808 >> shift) || hi > (9223372036854775807 >> shift) {
                return {}
            }
            return MirRange{lo: lo << shift, hi: hi << shift, known: true}
        }
        if op == SsaOp.Shr || op == SsaOp.Shr_Checked {
            first := fold_scalar(op, lo, n) or return MirRange{}
            last := fold_scalar(op, hi, n) or return MirRange{}
            return MirRange{lo: first, hi: last, known: true}
        }
        return {}
    }

    fun mir_arithmetic_range(op: SsaOp, a, b: MirRange) -> MirRange {
        // A non-negative operand bounds every possible bitwise intersection,
        // even if the other value is negative or comes from an unknown input.
        if op == SsaOp.Bit_And {
            if a.known && a.lo >= 0 && (!b.known || b.lo < 0 || a.hi <= b.hi) {
                return MirRange{lo: 0, hi: a.hi, known: true}
            }
            if b.known && b.lo >= 0 {
                return MirRange{lo: 0, hi: b.hi, known: true}
            }
        }
        if !a.known || !b.known {
            return MirRange{}
        }
        if (op == SsaOp.Eq || op == SsaOp.Ne) && (a.hi < b.lo || b.hi < a.lo) {
            value := op == SsaOp.Ne ? 1 : 0
            return MirRange{lo: value, hi: value, known: true}
        }
        if op == SsaOp.Add || op == SsaOp.Checked_Add {
            lo := fold_scalar(SsaOp.Checked_Add, a.lo, b.lo) or return MirRange{}
            hi := fold_scalar(SsaOp.Checked_Add, a.hi, b.hi) or return MirRange{}
            return MirRange{lo: lo, hi: hi, known: true}
        }
        if op == SsaOp.Sub || op == SsaOp.Checked_Sub {
            lo := fold_scalar(SsaOp.Checked_Sub, a.lo, b.hi) or return MirRange{}
            hi := fold_scalar(SsaOp.Checked_Sub, a.hi, b.lo) or return MirRange{}
            return MirRange{lo: lo, hi: hi, known: true}
        }
        if op >= SsaOp.Lt && op <= SsaOp.Ge {
            rising := op == SsaOp.Gt || op == SsaOp.Ge
            lo := fold_scalar(op, rising ? a.lo : a.hi, rising ? b.hi : b.lo) or return MirRange{}
            hi := fold_scalar(op, rising ? a.hi : a.lo, rising ? b.lo : b.hi) or return MirRange{}
            if lo == hi {
                return MirRange{lo: lo, hi: hi, known: true}
            }
        }
        return MirRange{}
    }

    fun mir_phi_range(ranges: &list[MirRange], inputs: &list[SsaInput], id: int) -> MirRange {
        result: MirRange
        for input in &inputs {
            if input.value == id {
                continue
            }
            r := ranges[input.value]
            if !r.known {
                return MirRange{}
            }
            if !result.known || r.lo < result.lo {
                result.lo = r.lo
            }
            if !result.known || r.hi > result.hi {
                result.hi = r.hi
            }
            result.known = true
        }
        return result
    }

    fun mir_length_guard(g: &MirGraph, pred, dest, base: int) -> int {
        block := &g.blocks[pred]
        if block.term != SsaOp.Branch {
            return 0
        }
        test := g.values[block.value]
        a := g.values[test.a]
        b := g.values[test.b]
        op := test.op
        if b.op == SsaOp.Length && mir_constant(a) {
            temp := a
            a = b
            b = temp
            op = guard_reverse(op)
        }
        if a.op != SsaOp.Length || a.a != base || !mir_constant(b) || b.literal < 0 {
            return 0
        }
        positive := dest == block.yes
        if positive ? (op == SsaOp.Ge || op == SsaOp.Eq) : op == SsaOp.Lt {
            return b.literal
        }
        if (positive ? op == SsaOp.Gt : op == SsaOp.Le) && b.literal < 9223372036854775807 {
            return b.literal + 1
        }
        return 0
    }

    // Take the weakest lower bound across all reachable predecessors. A loop
    // backedge starts without a proof and may only strengthen an existing bound.
    fun mir_lengths(g: &MirGraph, base: int) -> list[int] {
        lower: list[int]
        lower.reserve(g.blocks.len)
        for _ in 0..g.blocks.len {
            lower.push(0)
        }
        for _ in 0..g.blocks.len {
            changed := false
            for block in 2..g.blocks.len {
                if !g.blocks[block].reachable {
                    continue
                }
                minimum := 9223372036854775807
                found := false
                for pred in 1..g.blocks.len {
                    if !g.blocks[pred].reachable || !verify_edge(g.blocks[pred], block) {
                        continue
                    }
                    found = true
                    edge := mir_length_guard(g, pred, block, base)
                    bound := edge > lower[pred] ? edge : lower[pred]
                    if bound < minimum {
                        minimum = bound
                    }
                }
                if found && minimum > lower[block] {
                    lower[block] = minimum
                    changed = true
                }
            }
            if !changed {
                break
            }
        }
        return lower
    }

    // A runtime size parameter can be bounded by an earlier return or
    // enclosing branch. Only an edge dominating the loop establishes a
    // relation. Exclude loop-carried values and changing list headers.
    fun mir_size_guard(g: &MirGraph, base, limit, guard: int, strict: bool) -> bool {
        if g.values[base].op != SsaOp.Param || g.values[limit].op != SsaOp.Param ||
        g.values[limit].type != Ssa_Int {
            return false
        }
        for v in &g.values {
            if v.op == SsaOp.List_Push || v.op == SsaOp.Give_Poll || v.op == SsaOp.List_Clear ||
            v.op == SsaOp.Move || v.op == SsaOp.Write || v.op == SsaOp.Record_Replace ||
            v.op == SsaOp.Field_List_Replace {
                return false
            }
        }
        for pred in 1..g.blocks.len {
            b := &g.blocks[pred]
            if pred == guard || b.term != SsaOp.Branch || b.yes == b.no {
                continue
            }
            test := g.values[mir_uncopy(g.values, b.value)]
            if test.op < SsaOp.Eq || test.op > SsaOp.Ge {
                continue
            }
            op := test.op
            a := mir_uncopy(g.values, test.a)
            n := mir_uncopy(g.values, test.b)
            if a == limit {
                a, n = n, a
                op = guard_reverse(op)
            }
            if n != limit || g.values[a].op != SsaOp.Length || mir_uncopy(g.values, g.values[a].a) != base {
                continue
            }
            for truth in 0..2 {
                relation := truth == 0 ? op : guard_negate(op)
                if relation == SsaOp.Gt || !strict && (relation == SsaOp.Ge || relation == SsaOp.Eq) {
                    bypass := mir_reachable(g.blocks, pred, truth == 0 ? b.yes : b.no)
                    if !bypass[guard] {
                        return true
                    }
                }
            }
        }
        return false
    }

    fun mir_induction_index(g: &MirGraph, access: &MirValue, ranges: &list[MirRange], stable: bool) -> bool {
        base := g.values[access.a]
        index := mir_uncopy(g.values, access.b)
        next := false
        sum := g.values[index]
        if (sum.op == SsaOp.Add || sum.op == SsaOp.Checked_Add) && sum.type == Ssa_Int {
            one := g.values[mir_uncopy(g.values, sum.b)]
            if one.op == SsaOp.Integer && one.literal == 1 {
                next = true
                index = mir_uncopy(g.values, sum.a)
            }
        }
        for loop in &g.induction {
            if mir_uncopy(g.values, loop.value) != index || (next && loop.inclusive) {
                continue
            }
            first := ranges[mir_uncopy(g.values, loop.first)]
            if !first.known || first.lo < 0 {
                continue
            }
            last := mir_uncopy(g.values, loop.last)
            if verify_list(base.type) {
                length := g.values[last]
                if !stable {
                    continue
                }
                // i < n proves xs[i] when n <= len. An inclusive limit
                // or a one-element lookahead requires the strict relation.
                strict := loop.inclusive || next
                if (strict || length.op != SsaOp.Length || length.a != access.a) &&
                !mir_size_guard(g, access.a, last, loop.guard, strict) {
                    continue
                }
            } else {
                upper := ranges[last]
                extent := ssa_packet(base.type) ? ssa_lanes(base.type) : base.extent
                if !upper.known || ((loop.inclusive || next) ? upper.hi >= extent : upper.hi > extent) {
                    continue
                }
            }
            // An exit or a join can bypass the range check. The guard edge
            // must dominate this exact load or store.
            without := mir_reachable(g.blocks, loop.guard, loop.body)
            if !without[access.block] {
                return true
            }
        }
        return false
    }

    fun mir_proven_access(v: *MirValue) {
        v.op = v.op == SsaOp.Load_Checked ? SsaOp.Load :
        v.op == SsaOp.Element_Address_Checked ? SsaOp.Element_Address : SsaOp.Store
        v.literal = 0
        v.effects &= ~MEMORY_PANIC
    }

    // Local list lengths belong to a particular descriptor. Reset the epoch at
    // each block boundary and call instead of clearing a table per instruction.
    struct MirLength {
        epoch, lower: int
    }

    fun mir_local_lengths(g: *MirGraph, ranges: &list[MirRange]) {
        lengths: list[MirLength]
        lengths.reserve(g.values.len)
        for _ in 0..g.values.len {
            lengths.push(MirLength{})
        }
        epoch := 0
        for block in 1..g.blocks.len {
            epoch += 1
            for id in &g.blocks[block].code {
                v := g.values[id]
                lower := lengths[v.a].epoch == epoch ? lengths[v.a].lower : 0
                part switch v.op {
                case SsaOp.Call:
                    epoch += 1
                case SsaOp.List_Make:
                    lengths[id] = MirLength{epoch: epoch, lower: g.calls[v.arguments].len}
                case SsaOp.Move, SsaOp.Clone:
                    lengths[id] = lengths[v.a]
                    if v.op == SsaOp.Move {
                        lengths[v.a] = MirLength{}
                    }
                case SsaOp.List_Push:
                    if verify_owner(g.values[v.a].op, g.values[v.a].type) && lower < 9223372036854775807 {
                        lengths[v.a] = MirLength{epoch: epoch, lower: lower + 1}
                    }
                case SsaOp.Write, SsaOp.List_Clear, SsaOp.Drop:
                    lengths[v.a] = MirLength{}
                case SsaOp.Load_Checked, SsaOp.Store_Checked:
                    index := ranges[v.b]
                    if index.known && index.lo >= 0 && index.hi < lower {
                        mir_proven_access(*g.values[id])
                        g.bounds += 1
                    }
                }
            }
        }
    }

    // Reuse a completed check for exactly the same SSA base and subscript.
    // Writing one of the element's fields cannot replace its descriptor.
    // Other writes, calls and lifetime changes invalidate the proof.
    fun mir_repeat_bounds(g: *MirGraph) {
        for block in 1..g.blocks.len {
            base, index := 0, 0
            for id in &g.blocks[block].code {
                v := g.values[id]
                if (mir_element_address(v.op) || mir_access_read(v.op) || mir_access_write(v.op)) &&
                verify_element(g.values[v.a].type) != Ssa_No_Type {
                    if base == v.a && index == v.b && (v.op == SsaOp.Element_Address_Checked ||
                        v.op == SsaOp.Load_Checked || v.op == SsaOp.Store_Checked) {
                        mir_proven_access(*g.values[id])
                        g.bounds += 1
                    }
                    base = v.a
                    index = v.b
                } else if (v.effects & (MEMORY_WRITE | MEMORY_CALL | MEMORY_LIFETIME | MEMORY_SCHEDULE)) != 0 {
                    if base != 0 && v.op == SsaOp.Write_Ref {
                        root := mir_field_root(g, v.a)
                        if mir_element_address(g.values[root].op) && g.values[root].a == base {
                            continue
                        }
                    }
                    base = 0
                }
            }
        }
    }

    // Only trace signed machine-int arithmetic. A conversion, a narrow
    // wrap or a floating-point operation must not inherit an int proof.
    fun mir_integer_range(op: SsaOp, a, b: MirRange) -> MirRange {
        part switch op {
        case SsaOp.Rem, SsaOp.Div, SsaOp.Div_Checked, SsaOp.Shr, SsaOp.Shr_Checked,
            SsaOp.Shl, SsaOp.Shl_Checked:
            return mir_scaled_range(op, a, b)
        case SsaOp.Bit_Or, SsaOp.Bit_Xor:
            return mir_packed_range(op, a, b)
        case SsaOp.Mul, SsaOp.Checked_Mul:
            return mir_product_range(a, b)
        case SsaOp.Bit_And, SsaOp.Add, SsaOp.Checked_Add, SsaOp.Sub, SsaOp.Checked_Sub:
            return mir_arithmetic_range(op, a, b)
        }
        return {}
    }

    // Keep the payload completely opaque in mixed graphs. Track only the
    // int index and a fixed extent or a dominating loop guard. In particular
    // an arbitrary conversion can produce a negative or out-of-range index.
    fun mir_typed_bounds(g: *MirGraph, stable_lengths: bool) {
        stable := stable_lengths
        accesses := false
        for v in &g.values {
            part switch v.op {
            case SsaOp.Load_Checked, SsaOp.Store_Checked, SsaOp.Element_Address_Checked, SsaOp.Lane_Load, SsaOp.Lane_Store:
                accesses = true
            case SsaOp.Write, SsaOp.List_Clear, SsaOp.Move, SsaOp.Give_Poll, SsaOp.Field_List_Replace,
                SsaOp.Field_Text_Replace, SsaOp.Record_Replace:
                stable = false
            }
        }
        if !accesses {
            return
        }
        ranges: list[MirRange]
        ranges.reserve(g.values.len)
        for _ in &g.values {
            ranges.push({})
        }
        for id in 1..g.values.len {
            v := g.values[id]
            if v.type == Ssa_Int {
                if v.op == SsaOp.Integer {
                    ranges[id] = MirRange{lo: v.literal, hi: v.literal, known: true}
                } else if v.op == SsaOp.Copy {
                    ranges[id] = ranges[v.a]
                } else if v.op == SsaOp.Phi {
                    ranges[id] = mir_phi_range(&ranges, g.phis[v.inputs], id)
                } else if v.a != 0 && v.b != 0 && g.values[v.a].type == Ssa_Int && g.values[v.b].type == Ssa_Int {
                    ranges[id] = mir_integer_range(v.op, ranges[v.a], ranges[v.b])
                }
            }
            lane := v.op == SsaOp.Lane_Load || v.op == SsaOp.Lane_Store
            if !lane && v.op != SsaOp.Load_Checked && v.op != SsaOp.Store_Checked && v.op != SsaOp.Element_Address_Checked {
                continue
            }
            base := g.values[v.a]
            if !lane && verify_element(base.type) == Ssa_No_Type {
                continue
            }
            index := ranges[v.b]
            extent := lane ? ssa_lanes(base.type) : base.extent
            fixed := !verify_list(base.type) && index.known && index.lo >= 0 && index.hi < extent
            if fixed || mir_induction_index(g, v, &ranges, stable) {
                if lane {
                    g.values[id].op = v.op == SsaOp.Lane_Load ? SsaOp.Lane_Read_Proven : SsaOp.Lane_Write_Proven
                    g.values[id].effects &= ~MEMORY_PANIC
                } else {
                    mir_proven_access(*g.values[id])
                }
                g.bounds += 1
            }
        }
    }

    fun mir_ranges(g: *MirGraph, stable_lengths, owners: bool) {
        // Most scalar functions have no list operands. Allocate the per-parameter
        // path facts only when a checked access actually needs them.
        lengths: list[list[int]]
        ranges: list[MirRange]
        ranges.reserve(g.values.len)
        for _ in 0..g.values.len {
            ranges.push(MirRange{})
        }
        stable := stable_lengths
        if stable {
            for v in &g.values {
                if v.op == SsaOp.Write || v.op == SsaOp.Field_List_Replace ||
                v.op == SsaOp.Field_Text_Replace || v.op == SsaOp.Record_Replace ||
                v.op == SsaOp.List_Clear || v.op == SsaOp.Move {
                    stable = false
                    break
                }
            }
        }
        for id in 1..g.values.len {
            v := g.values[id]
            a := ranges[v.a]
            b := ranges[v.b]
            if mir_constant(v) {
                ranges[id] = MirRange{lo: v.literal, hi: v.literal, known: true}
            } else if v.op == SsaOp.Copy {
                ranges[id] = a
            } else if v.op == SsaOp.Phi {
                ranges[id] = mir_phi_range(&ranges, g.phis[v.inputs], id)
            } else if v.op == SsaOp.Load_Checked || v.op == SsaOp.Store_Checked {
                safe := v.literal == 1 || mir_induction_index(g, v, &ranges, stable)
                if !safe && b.known && b.lo >= 0 {
                    base := g.values[v.a]
                    length := base.extent
                    if verify_list(base.type) && base.op == SsaOp.Param && stable {
                        param := base.literal
                        for lengths.len <= param {
                            lengths.push({})
                        }
                        if lengths[param].len == 0 {
                            lengths[param] = mir_lengths(g, v.a)
                        }
                        length = lengths[param][v.block]
                    }
                    safe = b.hi < length
                }
                if safe {
                    mir_proven_access(*g.values[id])
                    g.bounds += 1
                }
            } else if v.type == Ssa_Int && v.a != 0 && v.b != 0 &&
            g.values[v.a].type == Ssa_Int && g.values[v.b].type == Ssa_Int {
                ranges[id] = mir_integer_range(v.op, a, b)
            } else if a.known && b.known && v.op >= SsaOp.Eq && v.op <= SsaOp.Ge {
                r := mir_arithmetic_range(v.op, a, b)
                ranges[id] = r
                if r.known {
                    g.values[id] = mir_literal(v, r.lo)
                    g.folded += 1
                }
            }
        }
        if owners {
            mir_local_lengths(*g, &ranges)
        }
    }

    // Only two known integer constants on the same base prove a disjoint
    // access. Different SSA numbers (or different parameters) do not.
    fun mir_distinct_offsets(g: &MirGraph, a, b: int) -> bool {
        if a == b {
            return false
        }
        left := g.values[mir_uncopy(g.values, a)]
        right := g.values[mir_uncopy(g.values, b)]
        return left.op == SsaOp.Integer && right.op == SsaOp.Integer &&
        left.type == Ssa_Int && right.type == Ssa_Int && left.literal != right.literal
    }

    fun mir_common_memory(g: *MirGraph) {
        barrier := MEMORY_WRITE | MEMORY_CALL | MEMORY_LIFETIME | MEMORY_SCHEDULE
        for block in 1..g.blocks.len {
            ids := &g.blocks[block].code
            for j, id in &ids {
                v := g.values[id]
                if !memory_read(v.op) {
                    continue
                }
                v.a = mir_uncopy(g.values, v.a)
                v.b = mir_uncopy(g.values, v.b)
                k := j
                limit := j > 64 ? j - 64 : 0
                for k > limit {
                    k -= 1
                    previous := ids[k]
                    u := g.values[previous]
                    // A successful element store never changes this list's
                    // length. Keep the store, including its possible trap.
                    if mir_access_write(u.op) && mir_uncopy(g.values, u.a) == v.a {
                        if v.op == SsaOp.Length {
                            continue
                        }
                        if mir_access_read(v.op) {
                            if mir_distinct_offsets(g, u.b, v.b) {
                                continue
                            }
                            if mir_uncopy(g.values, u.b) == v.b && mir_plain(v.type) && g.values[u.c].type == v.type {
                                if v.op == SsaOp.Load_Checked {
                                    g.bounds += 1
                                }
                                mir_copy(*v, u.c)
                                v.literal = 0
                                g.common += 1
                                break
                            }
                        }
                    }
                    if u.op == SsaOp.Write_Ref && v.op == SsaOp.Read_Ref && v.a == u.a &&
                    mir_plain(v.type) && g.values[u.b].type == v.type {
                        mir_copy(*v, u.b)
                        g.common += 1
                        break
                    }
                    if (u.effects & barrier) != 0 {
                        break
                    }
                    load := v.op == SsaOp.Load || v.op == SsaOp.Load_Checked
                    same := v.op == u.op || (load && (u.op == SsaOp.Load || u.op == SsaOp.Load_Checked))
                    if same && u.type == v.type && mir_uncopy(g.values, u.a) == v.a && mir_uncopy(g.values, u.b) == v.b {
                        if v.op == SsaOp.Load_Checked {
                            g.bounds += 1
                        }
                        mir_copy(*v, previous)
                        v.literal = 0
                        g.common += 1
                        break
                    }
                }
                g.values[id] = v
            }
        }
    }

    // A successful access proves the bound on that path. Only a single
    // dominating read, with no intervening writes, proves the element value.
    fun mir_access_read(op: SsaOp) -> bool = op == SsaOp.Load || op == SsaOp.Load_Checked

    fun mir_access_write(op: SsaOp) -> bool = op == SsaOp.Store || op == SsaOp.Store_Checked

    // Return zero for unknown, -1 for a bound alone, or the reusable read.
    // The backwards walk stops at definitions as well as effects. Crossing
    // a loop phi could otherwise confuse two dynamic values of the same SSA id.
    fun mir_access_proof(g: &MirGraph, incoming: &list[list[int]], v: &MirValue, slot: int) -> int {
        queue: int[256]
        seen: bool[256]
        queue[0] = v.block
        seen[v.block] = true
        count := 1
        cursor := 0
        witness := 0
        share := mir_access_read(v.op)
        budget := 128
        barrier := MEMORY_WRITE | MEMORY_LIFETIME | MEMORY_CALL | MEMORY_SCHEDULE
        for cursor < count {
            block := queue[cursor]
            cursor += 1
            code := &g.blocks[block].code
            at := block == v.block ? slot : code.len
            found := false
            for at > 0 {
                at -= 1
                budget -= 1
                id := code[at]
                if budget < 0 || id == v.a || id == v.b {
                    return 0
                }
                u := g.values[id]
                write := mir_access_write(u.op)
                if write && u.a == v.a {
                    // Same index forwards the stored SSA value. A different
                    // expression can alias it, so retain only the bounds proof.
                    if u.b != v.b && !mir_distinct_offsets(g, u.b, v.b) {
                        share = false
                    }
                } else if (u.effects & barrier) != 0 {
                    return 0
                }
                if u.a == v.a && u.b == v.b && (write || mir_access_read(u.op)) {
                    if witness != 0 && witness != id {
                        share = false
                    }
                    witness = id
                    found = true
                    break
                }
            }
            if found {
                continue
            }
            if block == 1 || incoming[block].len == 0 {
                return 0
            }
            for pred in &incoming[block] {
                budget -= 1
                if budget < 0 || pred == v.block {
                    return 0
                }
                if !seen[pred] {
                    seen[pred] = true
                    queue[count] = pred
                    count += 1
                }
            }
        }
        if witness == 0 {
            return 0
        }
        if share && mir_access_write(g.values[witness].op) {
            source := g.values[witness].c
            return mir_plain(v.type) && g.values[source].type == v.type ? source : -1
        }
        return share ? witness : -1
    }

    fun mir_accesses(g: *MirGraph) {
        accesses := 0
        for v in &g.values {
            if mir_access_read(v.op) || mir_access_write(v.op) {
                accesses += 1
                if accesses == 2 {
                    break
                }
            }
        }
        if accesses < 2 {
            return
        }
        incoming := mir_incoming(g)
        for block in 1..g.blocks.len {
            if !g.blocks[block].reachable {
                continue
            }
            for slot, id in &g.blocks[block].code {
                v := g.values[id]
                if !mir_access_read(v.op) && v.op != SsaOp.Store_Checked {
                    continue
                }
                proof := mir_access_proof(g, &incoming, v, slot)
                if proof > 0 {
                    if v.op == SsaOp.Load_Checked {
                        g.bounds += 1
                    }
                    mir_copy(*v, proof)
                    v.literal = 0
                    g.values[id] = v
                    g.common += 1
                } else if proof < 0 && (v.op == SsaOp.Load_Checked || v.op == SsaOp.Store_Checked) {
                    mir_proven_access(*g.values[id])
                    g.bounds += 1
                }
            }
        }
    }

    // Facts belong to CFG edges, never to shared condition values. Only scalar
    // parameters (through copies) are admitted: mutable memory and loop phis
    // cannot accidentally inherit a fact about an older value.
    struct GuardPredicate {
        parameter: int
        op: SsaOp
        literal: int
    }

    struct GuardEdge {
        yes, no, condition: int
        reachable: bool
        test: GuardPredicate
    }

    struct GuardSearch {
        seen, queue: int[256]
        outcomes: u8[256]
        generation: int
    }

    fun guard_reverse(op: SsaOp) -> SsaOp = switch op {
    case SsaOp.Lt:
        SsaOp.Gt
    case SsaOp.Le:
        SsaOp.Ge
    case SsaOp.Gt:
        SsaOp.Lt
    case SsaOp.Ge:
        SsaOp.Le
    default:
        op
    }

    fun guard_negate(op: SsaOp) -> SsaOp = switch op {
    case SsaOp.Eq:
        SsaOp.Ne
    case SsaOp.Ne:
        SsaOp.Eq
    case SsaOp.Lt:
        SsaOp.Ge
    case SsaOp.Le:
        SsaOp.Gt
    case SsaOp.Gt:
        SsaOp.Le
    case SsaOp.Ge:
        SsaOp.Lt
    default:
        op
    }

    fun guard_predicate(values: &list[MirValue], id: int) -> GuardPredicate {
        source := mir_uncopy(values, id)
        negate := false
        for source != 0 && values[source].op == SsaOp.Not {
            negate = !negate
            source = mir_uncopy(values, values[source].a)
        }
        v := values[source]
        result: GuardPredicate
        if v.op == SsaOp.Param && v.type == Ssa_Bool {
            result = GuardPredicate{parameter: source, op: SsaOp.Eq, literal: 1}
        } else if v.op >= SsaOp.Eq && v.op <= SsaOp.Ge {
            a := mir_uncopy(values, v.a)
            b := mir_uncopy(values, v.b)
            op := v.op
            if values[a].op == SsaOp.Integer || values[a].op == SsaOp.Boolean {
                temporary := a
                a = b
                b = temporary
                op = guard_reverse(op)
            }
            if values[a].op == SsaOp.Param && (values[a].type == Ssa_Int || values[a].type == Ssa_Bool) &&
            (values[b].op == SsaOp.Integer || values[b].op == SsaOp.Boolean) {
                result = GuardPredicate{parameter: a, op: op, literal: values[b].literal}
            }
        }
        if negate {
            result.op = guard_negate(result.op)
        }
        return result
    }

    // With a nonzero edge, the missing blocks are exactly those dominated by
    // that edge. With (0, 0), this visits the entire reachable subgraph.
    fun mir_reachable(blocks: &list[MirBlock], from, to: int) -> bool[256] {
        seen: bool[256]
        queue: list[int] = {1}
        seen[1] = true
        cursor := 0
        for cursor < queue.len {
            id := queue[cursor]
            cursor += 1
            block := &blocks[id]
            for successor in & {
                block.yes, block.no
            } {
                if successor != 0 && !(id == from && successor == to) && !seen[successor] {
                    seen[successor] = true
                    queue.push(successor)
                }
            }
        }
        return seen
    }

    // Follow the whole CFG with one immutable parameter fixed. Other branches
    // remain nondeterministic. Each block enters the queue at most once, even
    // when a backedge leads to an earlier test of the same parameter.
    fun guard_visit(edges: &list[GuardEdge], parameter, argument: int, state: *GuardSearch) {
        state.generation += 1
        state.queue[0] = 1
        state.seen[1] = state.generation
        cursor := 0
        count := 1
        for cursor < count {
            id := state.queue[cursor]
            cursor += 1
            edge := edges[id]
            if edge.test.parameter == parameter {
                value := fold_scalar(edge.test.op, argument, edge.test.literal) or -1
                if value == 1 {
                    state.outcomes[id] |= 1
                    edge.no = 0
                } else if value == 0 {
                    state.outcomes[id] |= 2
                    edge.yes = 0
                } else {
                    state.outcomes[id] = 3
                }
            }
            if edge.yes != 0 && state.seen[edge.yes] != state.generation {
                state.seen[edge.yes] = state.generation
                state.queue[count] = edge.yes
                count += 1
            }
            if edge.no != 0 && state.seen[edge.no] != state.generation {
                state.seen[edge.no] = state.generation
                state.queue[count] = edge.no
                count += 1
            }
        }
    }

    // Comparisons are constant on every interval cut by a literal and its
    // successor. Only visit the first point of each possible interval. The
    // total number of walks is bounded by three times the number of tests.
    fun guard_partition(edges: &list[GuardEdge], values: &list[MirValue]) -> u8[256] {
        state: GuardSearch
        for i in 1..edges.len {
            t := edges[i].test
            if t.parameter == 0 {
                continue
            }
            first := true
            unique := true
            for earlier in 1..i {
                other := edges[earlier].test
                if other.parameter == t.parameter {
                    first = false
                    if other.literal == t.literal && other.op == t.op {
                        unique = false
                        break
                    }
                }
            }
            if values[t.parameter].type == Ssa_Bool {
                if first {
                    guard_visit(edges, t.parameter, 0, *state)
                    guard_visit(edges, t.parameter, 1, *state)
                }
                continue
            }
            if first {
                guard_visit(edges, t.parameter, -9223372036854775808, *state)
            }
            if unique && t.literal != -9223372036854775808 && t.op != SsaOp.Le && t.op != SsaOp.Gt {
                guard_visit(edges, t.parameter, t.literal, *state)
            }
            if unique && t.literal != 9223372036854775807 && t.op != SsaOp.Lt && t.op != SsaOp.Ge {
                guard_visit(edges, t.parameter, t.literal + 1, *state)
            }
        }
        return state.outcomes
    }

    // A short-circuit expression may end with a branch on a boolean phi.
    // An incoming jump identifies the exact operand of that phi. Only the
    // analysis may follow this virtual edge. Executable edges and effects in
    // the join block stay intact. Unknown inputs still take both successors.
    fun guard_outcomes(edges: &list[GuardEdge], g: &MirGraph) -> u8[256] {
        if g.phis.len == 0 {
            return guard_partition(edges, g.values)
        }
        projected := edges.clone()
        for target, branch in &edges {
            if branch.condition == 0 || branch.no == 0 {
                continue
            }
            phi := g.values[mir_uncopy(g.values, branch.condition)]
            if phi.op != SsaOp.Phi || phi.type != Ssa_Bool || phi.block != target ||
            phi.inputs < 0 || phi.inputs >= g.phis.len {
                continue
            }
            for input in &g.phis[phi.inputs] {
                pred := input.predecessor
                if pred <= 0 || pred >= edges.len || !edges[pred].reachable || edges[pred].no != 0 ||
                edges[pred].yes != target || input.value <= 0 || input.value >= g.values.len {
                    continue
                }
                value := g.values[mir_uncopy(g.values, input.value)]
                if value.op == SsaOp.Boolean {
                    projected[pred] = {yes: value.literal != 0 ? branch.yes : branch.no}
                } else {
                    predicate := guard_predicate(g.values, input.value)
                    if predicate.parameter != 0 {
                        projected[pred] = {test: predicate, yes: branch.yes, no: branch.no}
                    }
                }
            }
        }
        outcomes := guard_partition(&projected, g.values)
        for id in 1..edges.len {
            if edges[id].test.parameter == 0 {
                outcomes[id] = 0
            }
        }
        return outcomes
    }

    fun mir_guard_facts(g: *MirGraph) {
        candidate := false
        for block in &g.blocks {
            if block.reachable && block.term == SsaOp.Branch {
                candidate = true
                break
            }
        }
        if !candidate {
            return
        }
        edges: list[GuardEdge]
        edges.reserve(g.blocks.len)
        for block in &g.blocks {
            edge := GuardEdge{yes: block.yes, no: block.no, reachable: block.reachable}
            if block.reachable && block.term == SsaOp.Branch {
                edge.condition = block.value
                edge.test = guard_predicate(g.values, block.value)
            }
            edges.push(edge)
        }
        // Publish together. Never use an unobserved edge as proof of a jump.
        outcomes := guard_outcomes(&edges, g)
        for id in 1..g.blocks.len {
            if outcomes[id] == 1 || outcomes[id] == 2 {
                mir_jump(*g, id, outcomes[id] == 1)
            }
        }
    }

    // Reconstruct the pre-optimization CFG. A jump cannot prove itself by
    // removing the opposite path. Iterations can use only proven earlier
    // rewrites. Preserve the original targets until the choice is justified.
    fun guard_replay(g: &MirGraph, source: &SsaBuilder) -> bool {
        edges: list[GuardEdge]
        edges.reserve(g.blocks.len)
        pending := 0
        for id, old in &source.blocks {
            edge := GuardEdge{yes: old.yes, no: old.no, reachable: old.reachable}
            if old.reachable && old.term == SsaOp.Branch {
                if g.blocks[id].term == SsaOp.Jump && mir_constant(g.values[mir_uncopy(g.values, old.value)]) {
                    edge.yes = g.blocks[id].yes
                    edge.no = 0
                } else {
                    edge.condition = old.value
                    edge.test = guard_predicate(g.values, old.value)
                    if g.blocks[id].term == SsaOp.Jump {
                        pending += 1
                    }
                }
            }
            edges.push(edge)
        }
        for pending > 0 {
            outcomes := guard_outcomes(&edges, g)
            previous := pending
            for id in 1..edges.len {
                if g.blocks[id].term != SsaOp.Jump || edges[id].no == 0 || (outcomes[id] != 1 && outcomes[id] != 2) {
                    continue
                }
                chosen := outcomes[id] == 1 ? edges[id].yes : edges[id].no
                if chosen != g.blocks[id].yes {
                    return false
                }
                edges[id] = {yes: chosen, reachable: true}
                pending -= 1
            }
            if previous == pending {
                return false
            }
        }
        return true
    }

    // Late scalar passes consume a single view of the verified, simplified CFG.
    fun mir_eliminate_stores(g: *MirGraph) {
        for block in 1..g.blocks.len {
            previous := 0
            for id in &g.blocks[block].code {
                v := g.values[id]
                if v.op == SsaOp.Write_Ref {
                    if previous != 0 && g.values[previous].a == v.a {
                        g.values[previous].discarded = true
                    }
                    previous = id
                } else if v.effects != 0 {
                    // A read may alias and a panic can expose the first write.
                    previous = 0
                }
            }
        }
    }

    fun mir_empty_drops(g: *MirGraph) {
        // An epoch names a part of one block without an intervening call.
        // An empty descriptor owns no allocation, but its lifetime still ends.
        empty: list[int]
        empty.reserve(g.values.len)
        for _ in 0..g.values.len {
            empty.push(0)
        }
        epoch := 0
        for block in 1..g.blocks.len {
            epoch += 1
            for id in &g.blocks[block].code {
                v := g.values[id]
                part switch v.op {
                case SsaOp.List_Empty:
                    empty[id] = epoch
                case SsaOp.Move:
                    empty[id] = empty[v.a]
                    empty[v.a] = epoch
                case SsaOp.Write, SsaOp.List_Push, SsaOp.List_Reserve, SsaOp.List_Hint:
                    empty[v.a] = 0
                case SsaOp.Call:
                    epoch += 1
                case SsaOp.Drop:
                    if empty[v.a] == epoch {
                        g.values[id].op = SsaOp.End_Lifetime
                        g.values[id].effects = MEMORY_LIFETIME
                    }
                }
            }
        }
    }

    fun mir_keep(values: *list[MirValue], pending: *list[int], id: int) {
        if id != 0 && !values[id].live {
            values[id].live = true
            pending.push(id)
        }
    }

    // Immutable SSA aggregates have no aliasing writes. A projection may
    // bypass inserts into sibling fields, or use the last inserted value.
    // Keep memory accesses, calls, checked arithmetic and control flow in the
    // graph. Ordinary effect-aware DCE decides which producers are still live.
    fun mir_record_fields(g: *MirGraph) {
        for id in 1..g.values.len {
            v := g.values[id]
            if v.op != SsaOp.Field_Get && v.op != SsaOp.Field_Put {
                continue
            }
            v.a = mir_uncopy(g.values, v.a)
            if v.op == SsaOp.Field_Get {
                for g.values[v.a].op == SsaOp.Field_Put {
                    prior := g.values[v.a]
                    if prior.literal == v.literal {
                        mir_copy(*v, mir_uncopy(g.values, prior.b))
                        g.copies += 1
                        break
                    }
                    v.a = mir_uncopy(g.values, prior.a)
                }
            } else {
                v.b = mir_uncopy(g.values, v.b)
                prior := g.values[v.a]
                item := g.values[v.b]
                if item.op == SsaOp.Field_Get && item.a == v.a && item.literal == v.literal {
                    mir_copy(*v, v.a)
                    g.copies += 1
                } else if prior.op == SsaOp.Field_Put && prior.literal == v.literal {
                    v.a = prior.a
                }
            }
            g.values[id] = v
        }
        for id in 1..g.blocks.len {
            source := mir_uncopy(g.values, g.blocks[id].value)
            g.blocks[id].value = source
        }
    }

    fun mir_dead_code(g: *MirGraph) {
        pending: list[int]
        pending.reserve(g.values.len)
        roots := MEMORY_PANIC | MEMORY_WRITE | MEMORY_LIFETIME | MEMORY_CALL | MEMORY_SCHEDULE
        for block in 1..g.blocks.len {
            if !g.blocks[block].reachable {
                continue
            }
            result := g.blocks[block].value
            mir_keep(*g.values, *pending, result)
            for id in &g.blocks[block].code {
                v := g.values[id]
                if !v.discarded && (v.effects & roots) != 0 {
                    mir_keep(*g.values, *pending, id)
                }
            }
        }
        // Mark before pushing, so a loop-carried phi cannot enqueue itself twice.
        for pending.len > 0 {
            id := pending.pop() or break
            v := g.values[id]
            switch v.op {
            case SsaOp.Phi:
                for input in &g.phis[v.inputs] {
                    from := &g.blocks[input.predecessor]
                    if from.reachable && verify_edge(from, v.block) {
                        mir_keep(*g.values, *pending, input.value)
                    }
                }
            case SsaOp.Call, SsaOp.Call_Indirect, SsaOp.Task_Start, SsaOp.List_Make:
                mir_keep(*g.values, *pending, v.a)
                for argument in &g.calls[v.arguments] {
                    mir_keep(*g.values, *pending, argument)
                }
            default:
                mir_keep(*g.values, *pending, v.a)
                mir_keep(*g.values, *pending, v.b)
                mir_keep(*g.values, *pending, v.c)
            }
        }
    }

    // A counted loop records its preheader on the guard. A pure operation
    // in the first body block can also move there, even on a zero trip.
    // Only consider the immediate loop. A loop inside it has its own target.
    fun mir_hoist_target(g: &MirGraph, block: int) -> int {
        pre := g.blocks[block].preheader
        if pre == 0 {
            for loop in &g.induction {
                if loop.body == block && loop.guard != 0 && g.blocks[loop.guard].yes == block {
                    pre = g.blocks[loop.guard].preheader
                    break
                }
            }
        }
        if pre == 0 || pre == block || !g.blocks[pre].reachable || !mir_dominates(g, pre, block) {
            return 0
        }
        return pre
    }

    fun mir_hoist(g: *MirGraph) {
        for block in 2..g.blocks.len {
            pre := mir_hoist_target(g, block)
            if pre == 0 || !g.blocks[block].reachable {
                continue
            }
            for id in &g.blocks[block].code {
                v := g.values[id]
                scalar := int(v.op) <= int(SsaOp.Ge) || v.op == SsaOp.Shl || v.op == SsaOp.Shr
                if !scalar || !v.live || v.effects != 0 || v.c != 0 || !mir_plain(v.type) {
                    continue
                }
                a := g.values[v.a].block
                b := g.values[v.b].block
                // Earlier hoists can make later instructions invariant.
                if (a == 0 || mir_dominates(g, a, pre)) && (b == 0 || mir_dominates(g, b, pre)) {
                    g.values[id].block = pre
                }
            }
        }
    }

    // Simplify constant terminators and update reachability before propagating
    // through phi inputs. Edges only disappear, so this fixed point is finite.
    fun mir_branches(g: *MirGraph) {
        for id in 1..g.blocks.len {
            cond := g.values[g.blocks[id].value]
            if g.blocks[id].term == SsaOp.Branch && mir_constant(cond) {
                mir_jump(*g, id, cond.literal != 0)
            }
        }
        seen := mir_reachable(g.blocks, 0, 0)
        for id in 1..g.blocks.len {
            g.blocks[id].reachable = seen[id]
        }
    }

    fun mir_jump(g: *MirGraph, id: int, truth: bool) {
        g.blocks[id].term = SsaOp.Jump
        if !truth {
            g.blocks[id].yes = g.blocks[id].no
        }
        g.blocks[id].no = 0
        g.blocks[id].value = 0
        g.branches += 1
    }

    // Check the transformation against the unmodified SSA, independently of the
    // optimiser's liveness and effect flags. A later check verifies the complete
    // instruction graph, including dominance, aliases, borrows and lifetimes.
    fun mir_preserves_argument(g: &MirGraph, source, after: int) -> bool {
        if after < 0 || after >= g.values.len {
            return false
        }
        return source == after || (source != 0 && after != 0 && g.values[source].type == g.values[after].type &&
            mir_uncopy(g.values, source) == mir_uncopy(g.values, after))
    }

    fun mir_replay_fold(g: &MirGraph, source: SsaValue, result: MirValue, from: int) -> bool {
        if mir_op_effects(source.op) != MEMORY_PANIC || source.type != Ssa_Int {
            return false
        }
        left := mir_uncopy(g.values, source.a)
        right := mir_uncopy(g.values, source.b)
        a := g.values[left]
        b := g.values[right]
        if kc_identity_copy(int(source.op), left, right, from, mir_constant(a), mir_constant(b),
            mir_constant(result), a.literal, b.literal, result.literal) {return true}
        if !mir_constant(result) || !mir_constant(a) || (source.b != 0 && !mir_constant(b)) {
            return false
        }
        value := fold_scalar(source.op, a.literal, b.literal) or return false
        return result.literal == value
    }

    fun mir_valid_change(g: &MirGraph, old: SsaValue, v: MirValue) -> bool {
        if old.type != v.type {
            return false
        }
        if old.op == v.op {
            return old.literal == v.literal
        }
        if old.op == SsaOp.Drop && v.op == SsaOp.End_Lifetime {
            return old.a == v.a && v.b == 0 && v.c == 0 && old.literal == v.literal
        }
        if old.op == SsaOp.Procedure_Check && v.op == SsaOp.Copy {
            return v.a != 0 && v.b == 0 && v.c == 0 && v.literal == 0 &&
            v.a == mir_uncopy(g.values, old.a) && mir_known_target(g, v.a) >= 0 && g.values[v.a].type == v.type
        }
        if old.op == SsaOp.Call_Indirect && v.op == SsaOp.Call {
            address := mir_uncopy(g.values, old.a)
            return address != 0 && v.a == 0 && v.b == 0 && v.c == 0 &&
            v.literal >= 0 && mir_known_target(g, address) == v.literal
        }
        if (old.op == SsaOp.Lane_Load && v.op == SsaOp.Lane_Read_Proven) ||
        (old.op == SsaOp.Lane_Store && v.op == SsaOp.Lane_Write_Proven) {
            return v.literal == 0 && v.a == old.a && v.b == old.b && v.c == old.c
        }
        if old.op == SsaOp.Element_Address_Checked && v.op == SsaOp.Element_Address {
            return v.literal == 0 && v.a == old.a && v.b == old.b && v.c == 0
        }
        if (old.op == SsaOp.Load_Checked && v.op == SsaOp.Load) ||
        (old.op == SsaOp.Store_Checked && v.op == SsaOp.Store) {
            return v.literal == 0
        }
        effects := mir_op_effects(old.op)
        if v.op == SsaOp.Copy && v.a != 0 && v.b == 0 && v.c == 0 && g.values[v.a].type == v.type {
            return effects == 0 || old.op == SsaOp.Length || old.op == SsaOp.Read_Ref ||
            mir_access_read(old.op) || mir_replay_fold(g, old, g.values[v.a], v.a)
        }
        if (v.op == SsaOp.Integer && v.type == Ssa_Int) ||
        (v.op == SsaOp.Boolean && v.type == Ssa_Bool && (v.literal == 0 || v.literal == 1)) {
            return v.a == 0 && v.b == 0 && v.c == 0 && old.op != SsaOp.Param &&
            (effects == 0 || mir_replay_fold(g, old, v, 0))
        }
        return false
    }

    fun mir_rewrite_inputs(g: &MirGraph, source: &SsaBuilder) -> bool {
        if source.phis.len != g.phis.len || source.calls.len != g.calls.len {
            return false
        }
        for id, group in &g.phis {
            if group.len != source.phis[id].len {
                return false
            }
            for slot, input in &group {
                old := source.phis[id][slot]
                if old.predecessor != input.predecessor || !mir_preserves_argument(g, old.value, input.value) {
                    return false
                }
            }
        }
        for id, group in &g.calls {
            if group.len != source.calls[id].len {
                return false
            }
            for slot, value in &group {
                if !mir_preserves_argument(g, source.calls[id][slot], value) {
                    return false
                }
            }
        }
        return true
    }

    // Synthetic rewrites exercise the optimiser boundary without relying on a
    // source program happening to trigger a particular transformation.
    fun mir_verify_rewrites() -> int {
        g: MirGraph
        g.values.push(MirValue{})
        g.values.push(MirValue{op: SsaOp.Param, type: Ssa_Int, block: 1, live: true})
        g.values.push(MirValue{op: SsaOp.Integer, type: Ssa_Int, block: 1, live: true})
        old := SsaValue{op: SsaOp.Checked_Add, type: Ssa_Int, block: 1, a: 1, b: 2}
        copy := MirValue{op: SsaOp.Copy, type: Ssa_Int, block: 1, a: 1, live: true}
        literal := MirValue{op: SsaOp.Integer, type: Ssa_Int, block: 1, live: true}
        checks := 0
        ops: SsaOp[2] = {SsaOp.Checked_Add, SsaOp.Checked_Sub}
        for op in &ops {
            old.op = op
            g.values[2].literal = 0
            assert(mir_valid_change(&g, old, copy))
            g.values[2].literal = 1
            assert(!mir_valid_change(&g, old, copy))
            assert(!mir_valid_change(&g, old, literal))
            checks += 3
        }
        g.values[1].op = SsaOp.Integer
        g.values[1].literal = -9223372036854775808
        literal.literal = 9223372036854775807
        assert(!mir_valid_change(&g, old, literal))
        old.op = SsaOp.Checked_Add
        g.values[1].literal = 9223372036854775807
        literal.literal = -9223372036854775808
        assert(!mir_valid_change(&g, old, literal))
        g.values[1].literal = 6
        g.values[2].literal = 3
        literal.literal = 9
        assert(mir_valid_change(&g, old, literal))
        literal.literal = 8
        assert(!mir_valid_change(&g, old, literal))
        old.op = SsaOp.Div_Checked
        literal.literal = 2
        assert(mir_valid_change(&g, old, literal))
        g.values[2].literal = 0
        assert(!mir_valid_change(&g, old, literal))
        old.op = SsaOp.Call
        assert(!mir_valid_change(&g, old, copy))
        assert(!mir_valid_change(&g, old, literal))
        assert(!mir_preserves_argument(&g, 1, 2))
        g.values.push(copy)
        assert(mir_preserves_argument(&g, 1, 3))
        assert(!mir_preserves_argument(&g, 2, 3))
        return checks + 11
    }

    fun mir_rewrite_valid(g: &MirGraph, source: &SsaBuilder) -> bool {
        if g.blocks.len < 2 || g.blocks.len > 256 || g.values.len < 1 ||
        g.blocks.len != source.blocks.len || g.values.len != source.values.len || !g.blocks[1].reachable ||
        g.inline_slots < 0 || g.inline_slots > MirInlineOwners || g.inline_slots > g.inline_owners ||
        g.inline_owners > g.values.len || (g.inline_owners != 0 && g.inline_slots == 0) ||
        g.folded < 0 || g.folded >= g.values.len || g.copies < 0 || g.copies >= g.values.len ||
        g.common < 0 || g.common >= g.values.len || g.bounds < 0 || g.bounds >= g.values.len {return false}
        // Check all operand handles before following any copy chains.
        for i in 1..g.values.len {
            v := g.values[i]
            if v.a < 0 || v.a >= g.values.len || v.b < 0 || v.b >= g.values.len || v.c < 0 || v.c >= g.values.len ||
            v.block <= 0 || v.block >= g.blocks.len || v.type != source.values[i].type ||
            (v.op == SsaOp.Copy && (v.a == 0 || v.a == i)) {return false}
        }
        if !mir_rewrite_inputs(g, source) {
            return false
        }
        branches := 0
        for id in 1..g.blocks.len {
            old := &source.blocks[id]
            block := &g.blocks[id]
            if (block.reachable && !old.reachable) || old.preheader != block.preheader {
                return false
            }
            if old.term == SsaOp.Branch && block.term == SsaOp.Jump {
                if !old.reachable {
                    return false
                }
                if (block.yes != old.yes && block.yes != old.no) || block.no != 0 || block.value != 0 {
                    return false
                }
                test := g.values[mir_uncopy(g.values, old.value)]
                if mir_constant(test) && block.yes != (test.literal != 0 ? old.yes : old.no) {
                    return false
                }
                branches += 1
            } else if block.term != old.term || block.yes != old.yes || block.no != old.no ||
            !mir_preserves_argument(g, old.value, block.value) {return false}
        }
        if branches != g.branches || (branches > 0 && !guard_replay(g, source)) {
            return false
        }
        observable := MEMORY_PANIC | MEMORY_WRITE | MEMORY_LIFETIME | MEMORY_CALL | MEMORY_SCHEDULE
        for i in 1..g.values.len {
            v := g.values[i]
            old := source.values[i]
            from := &g.blocks[old.block]
            if !mir_valid_change(g, old, v) {
                return false
            }
            effects := mir_op_effects(v.op)
            if v.discarded && (v.live || v.op != SsaOp.Write_Ref) {
                return false
            }
            if !v.live && !v.discarded && from.reachable && (effects & observable) != 0 {
                return false
            }
            if v.block != old.block {
                if v.block != mir_hoist_target(g, old.block) || !from.reachable || !g.blocks[v.block].reachable ||
                v.c != 0 || !mir_plain(v.type) ||
                (v.a != 0 && !mir_dominates(g, g.values[v.a].block, v.block)) ||
                (v.b != 0 && !mir_dominates(g, g.values[v.b].block, v.block)) ||
                !v.live || effects != 0 || (int(v.op) > int(SsaOp.Ge) && v.op != SsaOp.Shl && v.op != SsaOp.Shr) {return false}
            }
            if v.storage != 0 && (!v.live || v.op != SsaOp.List_Empty || v.literal != 8 ||
                v.storage < 1 || v.storage > g.inline_slots) {return false}
            if v.header_stable && (!v.live || v.op != SsaOp.Param || !verify_list(v.type)) {
                return false
            }
        }
        return true
    }

    fun mir_commit_hoists(g: *MirGraph) {
        for id in 1..g.blocks.len {
            code := g.blocks[id].code.take()
            for value in &code {
                dest := g.values[value].block
                g.blocks[dest].code.push(value)
            }
        }
    }

    fun mir_commit(g: *MirGraph) -> bool {
        if !mir_rewrite_valid(g, &ssa_pending) {
            panic("invalid MIR rewrite")
        }
        scalar_meta.changes = scalar_changes(g)
        if scalar_meta.changes.hoisted != 0 {
            mir_commit_hoists(*g)
        }
        for v in *g.values {
            v.effects = mir_op_effects(v.op)
        }
        reachable := mir_reachable(g.blocks, 0, 0)
        for i in 1..g.blocks.len {
            if reachable[i] != g.blocks[i].reachable {
                panic("invalid optimized MIR reachability")
            }
        }
        if !mir_check(*g) {
            return false
        }
        mir_verified = g.take()
        return true
    }

    fun kc_optimize_ssa(procedure: int) -> bool {
        if !mir_ready(procedure) {
            return false
        }
        g := mir_verified.take()
        stable_lengths := g.targets.len == 0
        owners := false
        for i in 0..g.values.len {
            g.values[i].live = false
            if !owners && verify_owner(g.values[i].op, g.values[i].type) {
                owners = true
            }
        }
        // Integer identities (including x == x) do not apply to IEEE values.
        // Text compares bytes rather than the addresses of the descriptors.
        // The i64 folder cannot represent narrow wraps, unsigned comparisons
        // or checked conversion domains. Use only type-preserving passes here.
        strict_values := false
        for v in &g.values {
            if int(v.type) > int(Ssa_Type_Count) || ssa_packet(v.type) || v.type == Ssa_F16 || ssa_float(v.type) || ssa_text(v.type) || ssa_fixed(v.type) || v.op == SsaOp.Convert || v.op == SsaOp.Convert_Checked {
                strict_values = true
                break
            }
        }
        if strict_values {
            mir_record_fields(*g)
            mir_known_procedures(*g)
            mir_propagate(*g, true)
            mir_common(*g)
            mir_propagate(*g, true)
            mir_branches(*g)
            mir_propagate(*g, true)
            mir_typed_bounds(*g, stable_lengths)
            mir_repeat_bounds(*g)
            mir_dead_code(*g)
            mir_finalize(*g, owners)
            return mir_commit(*g)
        }
        mir_propagate(*g)
        mir_common(*g)
        mir_propagate(*g)
        mir_ranges(*g, stable_lengths, owners)
        mir_common_memory(*g)
        mir_accesses(*g)
        mir_propagate(*g)
        for {
            previous := g.branches
            mir_guard_facts(*g)
            mir_branches(*g)
            if g.branches == previous {
                break
            }
            mir_propagate(*g)
        }
        mir_eliminate_stores(*g)
        if owners {
            mir_empty_drops(*g)
        }
        mir_dead_code(*g)
        mir_hoist(*g)
        mir_finalize(*g, owners)
        return mir_commit(*g)
    }

    // Assign private inline buffers by interference of explicit MIR lifetimes.
    // Colors are abstract region slots; the backend chooses layout/alignment.
    struct InlineState {
        active: int
        visited: bool
    }

    // The checked MIR already contains the instructions and edges. Work on
    // that graph directly. Start with distinct slots as the conservative plan.
    fun mir_plan_inline(g: *MirGraph) -> bool {
        index: list[int]
        ids: list[int]
        index.reserve(g.values.len)
        for id in 0..g.values.len {
            v := g.values[id]
            slot := 0
            if v.live && v.op == SsaOp.List_Empty && v.literal == 8 {
                ids.push(id)
                slot = ids.len
                g.values[id].storage = slot
            }
            index.push(slot)
        }
        g.inline_slots = ids.len
        g.inline_owners = ids.len
        count := ids.len
        if count == 0 {
            return true
        }
        if count > MirInlineOwners {
            return false
        }
        conflicts: list[int]
        colors: list[int]
        for _ in 0..count {
            conflicts.push(0)
            colors.push(0)
        }
        states: list[InlineState]
        for _ in 0..g.blocks.len {
            states.push(InlineState{})
        }
        states[1].visited = true
        queue: list[int] = {1}
        at := 0
        for at < queue.len {
            block := queue[at]
            at += 1
            active := states[block].active
            for id in &g.blocks[block].code {
                v := g.values[id]
                if !v.live {
                    continue
                }
                if index[id] != 0 {
                    current := index[id] - 1
                    for k in 0..count {
                        if (active & (1 << k)) != 0 {
                            conflicts[current] |= 1 << k
                            conflicts[k] |= 1 << current
                        }
                    }
                    active |= 1 << current
                } else if (v.op == SsaOp.Drop || v.op == SsaOp.End_Lifetime) && index[v.a] != 0 {
                    active &= ~(1 << (index[v.a] - 1))
                }
            }
            if g.blocks[block].term == SsaOp.Return && active != 0 {
                return false
            }
            nexts: int[2] = {g.blocks[block].yes, g.blocks[block].no}
            for to in &nexts {
                if to == 0 {
                    continue
                }
                if states[to].visited {
                    if states[to].active != active {
                        return false
                    }
                } else {
                    states[to] = InlineState{active: active, visited: true}
                    queue.push(to)
                }
            }
        }
        maximum := 0
        for i in 0..count {
            used := 0
            for k in 0..i {
                if (conflicts[i] & (1 << k)) != 0 {
                    used |= 1 << colors[k]
                }
            }
            color := 0
            for (used & (1 << color)) != 0 {
                color += 1
            }
            colors[i] = color
            maximum = color + 1 > maximum ? color + 1 : maximum
        }
        for i, id in &ids {
            g.values[id].storage = colors[i] + 1
        }
        g.inline_slots = maximum
        return true
    }

    fun mir_plan_headers(g: *MirGraph) {
        needed := false
        for v in &g.values {
            if v.live && (mir_access_write(v.op) || mir_element_address(v.op)) {
                needed = true
                break
            }
        }
        if needed && mir_header_safe(g) {
            for p in *g.values {
                if p.live && p.op == SsaOp.Param && verify_list(p.type) {
                    p.header_stable = true
                }
            }
        }
    }

    fun mir_finalize(g: *MirGraph, owners: bool) {
        mir_plan_headers(*g)
        if owners {
            _ = mir_plan_inline(*g)
        }
    }

