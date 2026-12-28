    // Independently evaluate the boundary corpus. Checked addition/subtraction
    // use sign bits, multiplication/division use unsigned magnitudes and shifts
    // operate on the bit pattern. These paths never call the folding pass.
    fun reference_magnitude(x: int) -> u64 = x < 0 ? (~(x as u64) + 1) : (x as u64)

    fun reference_compare(op: SsaOp, a, b: int) -> bool {
        part switch op {
        case SsaOp.Eq:
            return a == b
        case SsaOp.Ne:
            return a != b
        case SsaOp.Lt:
            return a < b
        case SsaOp.Le:
            return a <= b
        case SsaOp.Gt:
            return a > b
        case SsaOp.Ge:
            return a >= b
        }
        panic("unexpected reference comparison")
    }

    fun reference_fold(op: SsaOp, a, b: int) -> int? {
        x := a as u64
        y := b as u64
        part switch op {
        case SsaOp.Add, SsaOp.Checked_Add:
            result := (x +% y) as int
            if op == SsaOp.Checked_Add && ((a ^ result) & (b ^ result)) < 0 {
                return none
            }
            return result
        case SsaOp.Sub, SsaOp.Checked_Sub:
            result := (x -% y) as int
            if op == SsaOp.Checked_Sub && ((a ^ b) & (a ^ result)) < 0 {
                return none
            }
            return result
        case SsaOp.Mul, SsaOp.Checked_Mul:
            sign := u64(1) << 63
            limit := (a < 0) != (b < 0) ? sign : sign - 1
            if op == SsaOp.Checked_Mul && b != 0 && reference_magnitude(a) > limit / reference_magnitude(b) {
                return none
            }
            return (x *% y) as int
        case SsaOp.Neg, SsaOp.Checked_Neg:
            result := (~x +% 1) as int
            if op == SsaOp.Checked_Neg && a != 0 && result == a {
                return none
            }
            return result
        case SsaOp.Div, SsaOp.Div_Checked, SsaOp.Rem:
            if b == 0 {
                return none
            }
            dividend := reference_magnitude(a)
            divisor := reference_magnitude(b)
            quotient := dividend / divisor
            if op == SsaOp.Rem {
                remainder := dividend - quotient * divisor
                return (a < 0 ? u64(0) -% remainder : remainder) as int
            }
            if (a < 0) != (b < 0) {
                return (u64(0) -% quotient) as int
            }
            if op == SsaOp.Div_Checked && (quotient >> 63) != 0 {
                return none
            }
            return quotient as int
        case SsaOp.Shl, SsaOp.Shl_Checked, SsaOp.Shr, SsaOp.Shr_Checked:
            if (op == SsaOp.Shl_Checked || op == SsaOp.Shr_Checked) && y >= 64 {
                return none
            }
            shift := y % 64
            if op == SsaOp.Shl || op == SsaOp.Shl_Checked {
                return (x << shift) as int
            }
            return (a < 0 ? ~(~x >> shift) : x >> shift) as int
        case SsaOp.Bit_And:
            return (x & y) as int
        case SsaOp.Bit_Or:
            return (x | y) as int
        case SsaOp.Bit_Xor:
            return (x ^ y) as int
        case SsaOp.Bit_Not:
            return (~x) as int
        case SsaOp.Not:
            return x == 0 ? 1 : 0
        case SsaOp.Eq, SsaOp.Ne, SsaOp.Lt, SsaOp.Le, SsaOp.Gt, SsaOp.Ge:
            return reference_compare(op, a, b) ? 1 : 0
        }
        return none
    }

    fun verify_packed_bounds(values: &list[int]) -> int {
        checks := 0
        for a in &values {
            for b in &values {
                if a < 0 || b < 0 {
                    continue
                }
                x := MirRange{lo: 0, hi: a, known: true}
                y := MirRange{lo: b / 2, hi: b, known: true}
                for op in & {SsaOp.Bit_Or, SsaOp.Bit_Xor} {
                    r := mir_packed_range(op, x, y)
                    for i in & {0, a > 0 ? a - 1 : 0, a} {
                        for j in & {y.lo, b} {
                            expected := reference_fold(op, i, j) or 0
                            if !r.known || expected < r.lo || expected > r.hi {
                                panic("packed range missed {i} {int(op)} {j}")
                            }
                            checks += 1
                        }
                    }
                }
            }
        }
        return checks
    }

    // Check every interval formed by two sorted boundary samples. The oracle
    // uses unsigned magnitudes, independently of the range pass. A proof may
    // not convert a trapping expression into a successful access.
    fun verify_scaled_bounds(values: &list[int]) -> int {
        checks := 0
        operations: list[SsaOp] = {SsaOp.Div, SsaOp.Div_Checked, SsaOp.Rem, SsaOp.Shr, SsaOp.Shr_Checked, SsaOp.Shl, SsaOp.Shl_Checked}
        for i, lo in &values {
            for j in i..values.len {
                hi := values[j]
                a := MirRange{lo: lo, hi: hi, known: true}
                for op in &operations {
                    for n in &values {
                        b := MirRange{lo: n, hi: n, known: true}
                        r := mir_scaled_range(op, a, b)
                        left_shift := op == SsaOp.Shl || op == SsaOp.Shl_Checked
                        shift := left_shift || op == SsaOp.Shr || op == SsaOp.Shr_Checked
                        checked := op == SsaOp.Shl_Checked || op == SsaOp.Shr_Checked
                        invalid := shift ? (checked && (n < 0 || n >= 64)) :
                        (n == 0 || (op != SsaOp.Rem && lo == -9223372036854775808 && n == -1))
                        if left_shift && !invalid {
                            // Detect lost bits independently with a signed round trip.
                            first := reference_fold(op, lo, n) or 0
                            last := reference_fold(op, hi, n) or 0
                            invalid = (first >> (n & 63)) != lo || (last >> (n & 63)) != hi
                        }
                        if r.known == invalid {
                            panic("invalid range proof for {int(op)} on [{lo},{hi}] with {n}")
                        }
                        checks += 1
                        if !r.known {
                            continue
                        }
                        for k in i..=j {
                            expected := reference_fold(op, values[k], n)
                            if expected == none {
                                panic("unexpected trap during range check")
                            }
                            value := expected or 0
                            if value < r.lo || value > r.hi {
                                panic("range missed {value} for {int(op)} on [{lo},{hi}] with {n}")
                            }
                            checks += 1
                        }
                    }
                }
            }
        }
        r := mir_scaled_range(SsaOp.Rem, {}, {lo: 16, hi: 16, known: true})
        if !r.known || r.lo != -15 || r.hi != 15 {
            panic("unknown signed dividend was narrowed unsafely")
        }
        varying := MirRange{lo: 1, hi: 3, known: true}
        divided := mir_scaled_range(SsaOp.Div, varying, varying)
        product := mir_product_range({}, varying)
        if divided.known || product.known {
            panic("range proof with missing operand")
        }
        return checks + 2
    }

    fun verify_product_bounds(values: &list[int]) -> int {
        checks := 0
        for i, lo in &values {
            for j in i..values.len {
                a := MirRange{lo: lo, hi: values[j], known: true}
                for k, left in &values {
                    for l in k..values.len {
                        b := MirRange{lo: left, hi: values[l], known: true}
                        r := mir_product_range(a, b)
                        exact := true
                        for x in & {a.lo, a.hi} {
                            for y in & {b.lo, b.hi} {
                                expected := reference_fold(SsaOp.Checked_Mul, x, y)
                                if expected == none {
                                    exact = false
                                } else if r.known && ((expected or 0) < r.lo || (expected or 0) > r.hi) {
                                    panic("product range missed {x} * {y}")
                                }
                            }
                        }
                        if exact != r.known {
                            panic("invalid product proof [{a.lo},{a.hi}] by [{b.lo},{b.hi}]")
                        }
                        checks += 1
                    }
                }
            }
        }
        return checks
    }

    fun verify_scalar_folds() -> int {
        values: list[int] = {-9223372036854775808, -9223372036854775807, -3037000500, -65, -64, -63,
            -2, -1, 0, 1, 2, 31, 32, 63, 64, 65, 9223372036854775806, 9223372036854775807}
        checks := verify_scaled_bounds(&values) + verify_product_bounds(&values) + verify_packed_bounds(&values)
        for operation in 0..=int(SsaOp.List_Hint) {
            op := SsaOp(operation)
            for a in &values {
                for b in &values {
                    expected := reference_fold(op, a, b)
                    actual := fold_scalar(op, a, b)
                    if (expected == none) != (actual == none) || (expected or 0) != (actual or 0) {
                        panic("scalar fold mismatch: op={operation} a={a} b={b}")
                    }
                    checks += 1
                }
            }
        }
        return checks
    }
