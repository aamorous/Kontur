    // Scalar folding uses Kontur arithmetic explicitly. A failing checked
    // operation stays in the program so its panic and source position survive.
    fun fold_scalar(op: SsaOp, a, b: int) -> int? {
        minimum := -9223372036854775808
        maximum := 9223372036854775807
        part switch op {
        case SsaOp.Checked_Add:
            if (b > 0 && a > maximum - b) || (b < 0 && a < minimum - b) {
                return none
            }
            return a +% b
        case SsaOp.Add:
            return a +% b
        case SsaOp.Checked_Sub:
            if (b < 0 && a > maximum + b) || (b > 0 && a < minimum + b) {
                return none
            }
            return a -% b
        case SsaOp.Sub:
            return a -% b
        case SsaOp.Checked_Mul:
            if (a > 0 && b > 0 && a > maximum / b) || (a > 0 && b < 0 && b < minimum / a) ||
            (a < 0 && b > 0 && a < minimum / b) || (a < 0 && b < 0 && b < maximum / a) {
                return none
            }
            return a *% b
        case SsaOp.Mul:
            return a *% b
        case SsaOp.Checked_Neg:
            if a == minimum {
                return none
            }
            return 0 -% a
        case SsaOp.Neg:
            return 0 -% a
        case SsaOp.Div, SsaOp.Div_Checked:
            if b == 0 || (op == SsaOp.Div_Checked && a == minimum && b == -1) {
                return none
            }
            return a == minimum && b == -1 ? minimum : a / b
        case SsaOp.Rem:
            if b == 0 {
                return none
            }
            return b == -1 ? 0 : a % b
        case SsaOp.Shl, SsaOp.Shl_Checked, SsaOp.Shr, SsaOp.Shr_Checked:
            if (op == SsaOp.Shl_Checked || op == SsaOp.Shr_Checked) && (b < 0 || b >= 64) {
                return none
            }
            shift := b & 63
            return op == SsaOp.Shl || op == SsaOp.Shl_Checked ? a << shift : a >> shift
        case SsaOp.Bit_And:
            return a & b
        case SsaOp.Bit_Or:
            return a | b
        case SsaOp.Bit_Xor:
            return a ^ b
        case SsaOp.Bit_Not:
            return ~a
        case SsaOp.Not:
            return a == 0 ? 1 : 0
        case SsaOp.Eq:
            return a == b ? 1 : 0
        case SsaOp.Ne:
            return a != b ? 1 : 0
        case SsaOp.Lt:
            return a < b ? 1 : 0
        case SsaOp.Le:
            return a <= b ? 1 : 0
        case SsaOp.Gt:
            return a > b ? 1 : 0
        case SsaOp.Ge:
            return a >= b ? 1 : 0
        }
        return none
    }

