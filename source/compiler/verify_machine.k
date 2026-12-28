    // Registers, including subregisters, are modelled as 64-bit bit-vectors.
    // The raw bytes come from the selected ELF symbol. No target code is run.
    struct ValCode {
        bytes: ptr[u8]
        size: int
    }

    struct ValCpu {
        regs: int[32]
        carry, zero, sign, overflow: int
    }

    struct ValReader {
        code: ValCode
        pc: int
    }

    fun val_byte(r: *ValReader) -> int {
        if r.pc < 0 || r.pc >= r.code.size {
            return val_reject("truncated instruction or missing return")
        }
        at := r.pc
        r.pc += 1
        unsafe {
            return int(r.code.bytes[at])
        }
    }

    fun val_signed(x, width: int) -> int {
        if width == 64 {
            return x
        }
        sign := 1 << (width - 1)
        return (x ^ sign) - sign
    }

    fun val_imm(r: *ValReader, count: int) -> int {
        x := 0
        for i in 0..count {
            x |= val_byte(*r) << (i * 8)
        }
        return val_signed(x, count * 8)
    }

    fun val_low(v, width: int) -> int {
        if v == 0 {
            return val_reject("missing machine value")
        }
        if width == 64 {
            return v
        }
        return val_def("((_ zero_extend {64 - width}) ((_ extract {width - 1} 0) v{v}))")
    }

    fun val_sext(v, width: int) -> int {
        if width == 64 {
            return v
        }
        return val_def("((_ sign_extend {64 - width}) ((_ extract {width - 1} 0) v{v}))")
    }

    fun val_fresh(i: int) -> int {
        proof_smt.push("(declare-fun r{i} () (_ BitVec 64))\n")
        return val_def("r{i}")
    }

    fun val_start_cpu(arm: bool) -> ValCpu {
        cpu: ValCpu
        count := arm ? 31 : 16
        for i in 0..count {
            cpu.regs[i] = val_fresh(i)
        }
        cpu.regs[31] = proof_zero
        sysv: int[6] = {7, 6, 2, 1, 8, 9}
        for i, arg in &proof_args {
            dest := arm ? i : sysv[i]
            if proof_bools[i] {
                // SysV clang extends bool to 32 bits. AAPCS64 only promises
                // the low byte. Leave every other incoming bit unconstrained.
                mask := arm ? -256 : -4294967296
                upper := val_binary("bvand", cpu.regs[dest], val_lit(mask))
                cpu.regs[dest] = val_binary("bvor", upper, arg)
            } else {
                cpu.regs[dest] = arg
            }
        }
        return cpu
    }

    fun val_return(cpu: &ValCpu) -> int {
        return proof_result_bool ? val_low(cpu.regs[0], 8) : cpu.regs[0]
    }

    fun val_sign(v, width: int) -> int {
        mask := val_lit(1 << (width - 1))
        return val_test("distinct", val_binary("bvand", v, mask), proof_zero)
    }

    fun val_set_flags(cpu: *ValCpu, op: &string, x, y, result, width: int, arm: bool = false) {
        cpu.zero = val_test("=", result, proof_zero)
        cpu.sign = val_sign(result, width)
        if op == "bvadd" || op == "bvsub" {
            subtract := op == "bvsub"
            borrow := val_test("bvult", x, y)
            cpu.carry = subtract ? (arm ? val_not(borrow) : borrow) : val_test("bvult", result, x)
            sx := val_sign(x, width)
            sy := val_sign(y, width)
            trigger := val_test(subtract ? "distinct" : "=", sx, sy)
            changed := val_test("distinct", cpu.sign, sx)
            cpu.overflow = val_binary("bvand", trigger, changed)
        } else {
            cpu.carry = proof_zero
            cpu.overflow = proof_zero
        }
    }

    fun val_x86_condition(cpu: &ValCpu, cc: int) -> int {
        flag := 0
        switch cc / 2 {
        case 0:
            flag = cpu.overflow
        case 1:
            flag = cpu.carry
        case 2:
            flag = cpu.zero
        case 3:
            flag = val_binary("bvor", cpu.carry, cpu.zero)
        case 4:
            flag = cpu.sign
        case 6:
            flag = val_binary("bvxor", cpu.sign, cpu.overflow)
        case 7:
            flag = val_binary("bvor", cpu.zero, val_binary("bvxor", cpu.sign, cpu.overflow))
        default:
            return val_reject("unsupported x86 condition")
        }
        if flag == 0 {
            return val_reject("condition depends on undefined flags")
        }
        return (cc & 1) != 0 ? val_not(flag) : flag
    }

    // ROL/ROR and RBIT/REV are common results of optimizing a pattern of
    // shifts and masks. Specify them by bit positions, independently of the
    // source arithmetic above. Unit and group sizes are fixed by the decoder.
    fun val_reverse(value, width, unit, group: int) -> int {
        expression: string
        for i in 0..(width / unit) {
            offset := width - group -(i * unit / group) * group +(i * unit) % group
            if i + 1 < width / unit {
                expression.push("(concat ")
            }
            expression.push("((_ extract {offset + unit - 1} {offset}) v{value}) ")
        }
        for _ in 1..(width / unit) {
            expression.push(")")
        }
        if width < 64 {
            return val_def("((_ zero_extend {64 - width}) {expression})")
        }
        return val_def(&expression)
    }

    fun val_rotate(x, distance, width: int, right: bool) -> int {
        count := val_binary("bvand", distance, val_lit(width - 1))
        other := val_binary("bvsub", val_lit(width), count)
        high := val_binary("bvshl", x, right ? other : count)
        low := val_binary("bvlshr", x, right ? count : other)
        return val_low(val_binary("bvor", high, low), width)
    }

    fun val_x86_write(cpu: *ValCpu, dst, result, width: int) {
        if dst == 3 || dst == 4 || dst == 5 || dst >= 12 {
            _ = val_reject("stack or callee-saved register write")
        }
        v := val_low(result, width)
        if width == 8 || width == 16 {
            upper := val_binary("bvand", cpu.regs[dst], val_lit(width == 8 ? -256 : -65536))
            v = val_binary("bvor", upper, v)
        }
        cpu.regs[dst] = v
    }

    fun val_x86_byte_reg(reg, rex: int) -> int {
        if rex == 0 && reg >= 4 && reg < 8 {
            return val_reject("high byte register")
        }
        return reg
    }

    fun val_x86_address(r: *ValReader, cpu: &ValCpu, rex, mod, rm: int) -> int {
        if mod == 3 || (mod == 0 && (rm & 7) == 5) {
            return val_reject("invalid or PC-relative address")
        }
        base := rm
        result := proof_zero
        if (rm & 7) == 4 {
            sib := val_byte(*r)
            index := ((sib >> 3) & 7) | ((rex & 2) << 2)
            base = (sib & 7) | ((rex & 1) << 3)
            if index != 4 {
                result = val_binary("bvshl", cpu.regs[index], val_lit(sib >> 6))
            }
        }
        if mod == 0 && (base & 7) == 5 {
            return val_binary("bvadd", result, val_lit(val_imm(*r, 4)))
        }
        result = val_binary("bvadd", result, cpu.regs[base])
        if mod != 0 {
            result = val_binary("bvadd", result, val_lit(val_imm(*r, mod == 1 ? 1 : 4)))
        }
        return result
    }

    fun val_x86_run(code: ValCode, start, depth: int, initial: &ValCpu) -> int {
        if depth > 64 {
            return val_reject("too many machine branches")
        }
        cpu := initial
        r := ValReader{code: code, pc: start}
        for r.pc < code.size {
            proof_steps += 1
            if proof_steps > 4096 {
                return val_reject("machine path budget exceeded")
            }
            at := r.pc
            op := val_byte(*r)
            narrow := op == 0x66
            if narrow {
                op = val_byte(*r)
            }
            rex := 0
            if op >= 0x40 && op <= 0x4f {
                rex = op
                op = val_byte(*r)
            }
            width := (rex & 8) != 0 ? 64 : narrow ? 16 : 32
            long_op := op == 0x0f
            if long_op {
                op = val_byte(*r)
            }
            shift_group := !long_op && (op == 0xc0 || op == 0xc1 || (op >= 0xd0 && op <= 0xd3))
            if narrow && !shift_group {
                return val_reject("unsupported operand-size prefix at byte {at}")
            }
            if long_op && op >= 0xc8 && op <= 0xcf {
                index := (op & 7) | ((rex & 1) << 3)
                value := val_reverse(cpu.regs[index], width, 8, width)
                val_x86_write(*cpu, index, value, width)
                continue
            }
            if !long_op && op == 0xc3 {
                return val_return(cpu)
            }
            if !long_op && op == 0x90 && (rex & 1) == 0 {
                continue
            }
            conditional := long_op ? op >= 0x80 && op <= 0x8f : op >= 0x70 && op <= 0x7f
            if conditional || (!long_op && (op == 0xeb || op == 0xe9)) {
                offset := val_imm(*r, long_op || op == 0xe9 ? 4 : 1)
                target := r.pc + offset
                if target < r.pc || target >= code.size {
                    return val_reject("backward or external jump")
                }
                if conditional {
                    test := val_x86_condition(cpu, op & 15)
                    yes := val_x86_run(code, target, depth + 1, cpu)
                    no := val_x86_run(code, r.pc, depth + 1, cpu)
                    return val_select(test, yes, no)
                }
                r.pc = target
                continue
            }
            if !long_op && op >= 0xb0 && op <= 0xbf {
                reg := (op & 7) | ((rex & 1) << 3)
                if op < 0xb8 {
                    width = 8
                    reg = val_x86_byte_reg(reg, rex)
                }
                val_x86_write(*cpu, reg, val_lit(val_imm(*r, width / 8)), width)
                continue
            }
            // 00..3d encode the same ALU operations with register, r/m or
            // accumulator-immediate operands. Memory is never dereferenced.
            basic := !long_op && op < 0x40 && (op & 7) < 6
            acc := basic && (op & 7) >= 4
            modrm := acc ? 0 : val_byte(*r)
            mod := modrm >> 6
            rm := (modrm & 7) | ((rex & 1) << 3)
            group := (modrm >> 3) & 7
            reg := group | ((rex & 4) << 1)
            if !long_op && op == 0x8d {
                address := val_x86_address(*r, cpu, rex, mod, rm)
                val_x86_write(*cpu, reg, address, width)
                continue
            }
            if !acc && mod != 3 {
                return val_reject("memory, stack or unknown instruction at byte {at}")
            }
            if long_op && op >= 0x40 && op <= 0x4f {
                test := val_x86_condition(cpu, op & 15)
                result := val_select(test, cpu.regs[rm], cpu.regs[reg])
                val_x86_write(*cpu, reg, result, width)
                continue
            }
            if long_op && op >= 0x90 && op <= 0x9f {
                flag := val_x86_condition(cpu, op & 15)
                val_x86_write(*cpu, val_x86_byte_reg(rm, rex), flag, 8)
                continue
            }
            if long_op && (op == 0xb6 || op == 0xbe || op == 0xb7 || op == 0xbf) {
                bits := (op & 1) == 0 ? 8 : 16
                if bits == 8 {
                    rm = val_x86_byte_reg(rm, rex)
                }
                value := op >= 0xbe ? val_sext(cpu.regs[rm], bits) : val_low(cpu.regs[rm], bits)
                val_x86_write(*cpu, reg, value, width)
                continue
            }
            if long_op && op == 0xaf || !long_op && (op == 0x69 || op == 0x6b) {
                second := long_op ? cpu.regs[reg] : val_lit(val_imm(*r, op == 0x69 ? 4 : 1))
                product := val_binary("bvmul", cpu.regs[rm], second)
                val_x86_write(*cpu, reg, product, width)
                cpu.carry, cpu.zero, cpu.sign, cpu.overflow = 0, 0, 0, 0
                continue
            }
            if long_op {
                return val_reject("unsupported two-byte x86 instruction at byte {at}")
            }
            if op == 0xc7 && group == 0 {
                val_x86_write(*cpu, rm, val_lit(val_imm(*r, 4)), width)
                continue
            }
            if op >= 0x88 && op <= 0x8b {
                if (op & 1) == 0 {
                    width = 8
                    reg = val_x86_byte_reg(reg, rex)
                    rm = val_x86_byte_reg(rm, rex)
                }
                dst := (op & 2) == 0 ? rm : reg
                src := (op & 2) == 0 ? reg : rm
                val_x86_write(*cpu, dst, cpu.regs[src], width)
                continue
            }
            if op == 0x63 && width == 64 {
                val_x86_write(*cpu, reg, val_sext(cpu.regs[rm], 32), width)
                continue
            }
            if shift_group {
                if group != 0 && group != 1 && group != 4 && group != 5 && group != 7 {
                    return val_reject("unsupported x86 shift group")
                }
                if (op & 1) == 0 {
                    width = 8
                    rm = val_x86_byte_reg(rm, rex)
                }
                x := val_low(cpu.regs[rm], width)
                count := op < 0xd0 ? val_lit(val_byte(*r)) : op <= 0xd1 ? proof_one : cpu.regs[1]
                if group == 0 || group == 1 {
                    val_x86_write(*cpu, rm, val_rotate(x, count, width, group == 1), width)
                    // Count zero preserves flags. Other counts may change CF
                    // and OF, but never ZF or SF. Fail if CF or OF is needed.
                    cpu.carry, cpu.overflow = 0, 0
                } else {
                    count = val_binary("bvand", count, val_lit(width == 64 ? 63 : 31))
                    if group == 7 {
                        x = val_sext(x, width)
                    }
                    kind := group == 4 ? "bvshl" : group == 5 ? "bvlshr" : "bvashr"
                    val_x86_write(*cpu, rm, val_binary(kind, x, count), width)
                    cpu.carry, cpu.zero, cpu.sign, cpu.overflow = 0, 0, 0, 0
                }
                continue
            }
            if op == 0xf7 && (group == 2 || group == 3) {
                arg := val_low(cpu.regs[rm], width)
                if group == 2 {
                    val_x86_write(*cpu, rm, val_def("(bvnot v{arg})"), width)
                } else {
                    result := val_low(val_def("(bvneg v{arg})"), width)
                    val_set_flags(*cpu, "bvsub", proof_zero, arg, result, width)
                    val_x86_write(*cpu, rm, result, width)
                }
                continue
            }
            is_test := op == 0x85 || op == 0x84 || ((op == 0xf7 || op == 0xf6) && group == 0)
            immediate := op == 0x80 || op == 0x81 || op == 0x83 || op == 0xf7 || op == 0xf6
            single := op == 0xff && group <= 1
            if !basic && !is_test && !single && op != 0x80 && op != 0x81 && op != 0x83 {
                return val_reject("unsupported x86 instruction at byte {at}")
            }
            if (basic && (op & 1) == 0) || op == 0x84 || op == 0x80 || op == 0xf6 {
                width = 8
                if !acc {
                    rm = val_x86_byte_reg(rm, rex)
                    if !immediate {
                        reg = val_x86_byte_reg(reg, rex)
                    }
                }
            }
            flipped := basic && (op & 2) != 0
            dst := acc ? 0 : flipped ? reg : rm
            src := flipped ? rm : reg
            first := val_low(cpu.regs[dst], width)
            other := single ? proof_one : (immediate || acc) ? val_lit(val_imm(*r, width == 8 || op == 0x83 ? 1 : 4)) : cpu.regs[src]
            second := val_low(other, width)
            subop := basic ? (op >> 3) : is_test ? 4 : single ? (group == 0 ? 0 : 5) : group
            kind := ""
            switch subop {
            case 0:
                kind = "bvadd"
            case 1:
                kind = "bvor"
            case 4:
                kind = "bvand"
            case 5, 7:
                kind = "bvsub"
            case 6:
                kind = "bvxor"
            default:
                return val_reject("unsupported carry operation")
            }
            answer := val_low(val_binary(kind, first, second), width)
            carry := cpu.carry
            val_set_flags(*cpu, kind, first, second, answer, width)
            if single {
                cpu.carry = carry
            }
            if !is_test && subop != 7 {
                val_x86_write(*cpu, dst, answer, width)
            }
        }
        return val_reject("missing return instruction")
    }

    fun prove_native(bytes: ptr[u8], size: int, arm: bool, job: int) -> int {
        val_resume(job)
        if size <= 0 || size > 4096 || (arm && size % 4 != 0) {
            return val_reject("unsupported architecture or symbol size")
        }
        code := ValCode{bytes: bytes, size: size}
        initial := val_start_cpu(arm)
        proof_steps = 0
        if arm {
            return val_finish(val_arm_run(code, 0, 0, initial))
        }
        return val_finish(val_x86_run(code, 0, 0, initial))
    }
