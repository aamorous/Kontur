    // AAPCS64. X31 may mean SP or XZR depending on the opcode. Reject the SP
    // forms before using the zero register, and keep W writes zero extended.
    fun val_arm_write(cpu: *ValCpu, rd, value, width: int) {
        if rd == 31 {
            return
        }
        if rd >= 18 {
            _ = val_reject("write to platform, callee-saved or link register")
        }
        cpu.regs[rd] = val_low(value, width)
    }

    fun val_arm_condition(cpu: &ValCpu, cond: int) -> int {
        flag := 0
        switch cond / 2 {
        case 0:
            flag = cpu.zero
        case 1:
            flag = cpu.carry
        case 2:
            flag = cpu.sign
        case 3:
            flag = cpu.overflow
        case 4:
            flag = val_binary("bvand", cpu.carry, val_not(cpu.zero))
        case 5:
            flag = val_test("=", cpu.sign, cpu.overflow)
        case 6:
            flag = val_binary("bvand", val_not(cpu.zero), val_test("=", cpu.sign, cpu.overflow))
        default:
            return proof_one
        }
        if flag == 0 {
            return val_reject("condition depends on unknown flags")
        }
        return (cond & 1) != 0 ? val_not(flag) : flag
    }

    fun val_arm_shift(arg, kind, count, width: int) -> int {
        x := val_low(arg, width)
        switch kind {
        case 0:
            return val_low(val_binary("bvshl", x, count), width)
        case 1:
            return val_binary("bvlshr", x, count)
        case 2:
            return val_low(val_binary("bvashr", val_sext(x, width), count), width)
        default:
            other := val_binary("bvsub", val_lit(width), count)
            high := val_binary("bvshl", x, other)
            return val_low(val_binary("bvor", val_binary("bvlshr", x, count), high), width)
        }
    }

    // Logical immediate = repeated, rotated runs of ones. Decode the element
    // size separately so no host shift ever has a count of 64.
    fun val_arm_mask(word, width: int) -> int {
        n := (word >> 22) & 1
        s := (word >> 10) & 63
        if width == 32 && n != 0 {
            return val_reject("invalid 32-bit logical immediate")
        }
        pattern := (n << 6) | (s ^ 63)
        size := 64
        for size > 1 && (pattern & size) == 0 {
            size >>= 1
        }
        count := (s & (size - 1)) + 1
        if size < 2 || count >= size {
            return val_reject("invalid logical immediate")
        }
        rotate := (word >> 16) & (size - 1)
        bits := 0
        for i in 0..width {
            if ((i + rotate) & (size - 1)) < count {
                bits |= 1 << i
            }
        }
        return val_lit(bits)
    }

    fun val_arm_bitfield(word, arg, width, opc: int) -> int {
        r := (word >> 16) & 63
        s := (word >> 10) & 63
        if (opc != 0 && opc != 2) || ((word >> 22) & 1) != (word >> 31) || s >= width || r >= width {
            return val_reject("unsupported bitfield instruction")
        }
        value := arg
        count := s + 1
        if r <= s {
            value = val_binary("bvlshr", value, val_lit(r))
            count -= r
        }
        value = opc == 0 ? val_sext(value, count) : val_low(value, count)
        if r > s {
            value = val_binary("bvshl", value, val_lit(width - r))
        }
        return value
    }

    fun val_arm_run(code: ValCode, start, depth: int, initial: &ValCpu) -> int {
        if depth > 64 {
            return val_reject("too many ARM64 branches")
        }
        cpu := initial
        reader := ValReader{code: code, pc: start}
        for reader.pc < code.size {
            proof_steps += 1
            if proof_steps > 4096 {
                return val_reject("machine path budget exceeded")
            }
            at := reader.pc
            word := val_imm(*reader, 4) & 0xffffffff
            if word == 0xd65f03c0 {
                return val_return(cpu)
            }
            if word == 0xd503201f || word == 0xd503245f {
                continue
            }
            width := word >> 31 == 0 ? 32 : 64
            rd := word & 31
            rn := (word >> 5) & 31
            rm := (word >> 16) & 31
            opc := (word >> 29) & 3
            branch := (word & 0xfc000000) == 0x14000000
            cond := (word & 0xff000010) == 0x54000000
            compare := (word & 0x7e000000) == 0x34000000
            test := (word & 0x7e000000) == 0x36000000
            if branch || cond || compare || test {
                distance := val_signed((word >> 5) & 0x7ffff, 19)
                if branch {
                    distance = val_signed(word & 0x3ffffff, 26)
                } else if test {
                    distance = val_signed((word >> 5) & 0x3fff, 14)
                }
                target := at + 4 * distance
                if target < reader.pc || target >= code.size {
                    return val_reject("backward or external ARM64 branch")
                }
                if branch {
                    reader.pc = target
                    continue
                }
                flag := 0
                if cond {
                    flag = val_arm_condition(cpu, word & 15)
                } else {
                    operand := val_low(cpu.regs[rd], width)
                    if test {
                        bit := ((word >> 19) & 31) | ((word >> 26) & 32)
                        operand = val_binary("bvand", operand, val_lit(1 << bit))
                    }
                    flag = val_test((word & 0x01000000) != 0 ? "distinct" : "=", operand, proof_zero)
                }
                yes := val_arm_run(code, target, depth + 1, cpu)
                no := val_arm_run(code, reader.pc, depth + 1, cpu)
                return val_select(flag, yes, no)
            }
            x := val_low(cpu.regs[rn], width)
            y := val_low(cpu.regs[rm], width)
            imm := word & 0x1f800000
            arithmetic := (word & 0x1f200000) == 0x0b000000
            logical := (word & 0x1f000000) == 0x0a000000
            value := 0
            if arithmetic || logical || imm == 0x11000000 || imm == 0x12000000 {
                if arithmetic || logical {
                    shift := (word >> 22) & 3
                    amount := (word >> 10) & 63
                    if amount >= width || (arithmetic && shift == 3) {
                        return val_reject("invalid shifted register")
                    }
                    y = val_arm_shift(y, shift, val_lit(amount), width)
                    if logical && (word & 0x200000) != 0 {
                        y = val_low(val_def("(bvnot v{y})"), width)
                    }
                } else if imm == 0x11000000 {
                    if rn == 31 || (rd == 31 && (opc & 1) == 0) {
                        return val_reject("stack-based arithmetic")
                    }
                    y = val_lit(((word >> 10) & 4095) << (12 * ((word >> 22) & 1)))
                } else {
                    if rd == 31 && opc != 3 {
                        return val_reject("stack-based bitwise instruction")
                    }
                    y = val_arm_mask(word, width)
                }
                kind := ""
                flags := false
                if logical || imm == 0x12000000 {
                    kind = opc == 1 ? "bvor" : opc == 2 ? "bvxor" : "bvand"
                    flags = opc == 3
                } else {
                    kind = opc >= 2 ? "bvsub" : "bvadd"
                    flags = (opc & 1) != 0
                }
                value = val_low(val_binary(kind, x, y), width)
                if flags {
                    val_set_flags(*cpu, kind, x, y, value, width, true)
                }
            } else if (word & 0x3fe00800) == 0x1a800000 {
                flag := val_arm_condition(cpu, (word >> 12) & 15)
                if (word & 0x40000000) != 0 {
                    y = val_def("(bvnot v{y})")
                }
                if (word & 0x400) != 0 {
                    y = val_binary("bvadd", y, proof_one)
                }
                value = val_select(flag, x, y)
            } else if imm == 0x12800000 {
                shift := ((word >> 21) & 3) * 16
                if opc == 1 || shift >= width {
                    return val_reject("invalid wide move")
                }
                value = val_lit(((word >> 5) & 65535) << shift)
                if opc == 0 {
                    value = val_def("(bvnot v{value})")
                } else if opc == 3 {
                    other := val_binary("bvand", cpu.regs[rd], val_lit(~(65535 << shift)))
                    value = val_binary("bvor", value, other)
                }
            } else if (word & 0x7ffff000) == 0x5ac00000 {
                operation := (word >> 10) & 3
                if operation == 0 {
                    value = val_reverse(x, width, 1, width)
                } else {
                    group := 8 << operation
                    if group > width {
                        return val_reject("invalid ARM64 byte reversal")
                    }
                    value = val_reverse(x, width, 8, group)
                }
            } else if (word & 0x7fe00000) == 0x1b000000 {
                addend := cpu.regs[(word >> 10) & 31]
                value = val_binary((word & 32768) != 0 ? "bvsub" : "bvadd", addend, val_binary("bvmul", x, y))
            } else if (word & 0x7fe0f000) == 0x1ac02000 {
                count := val_binary("bvand", y, val_lit(width - 1))
                value = val_arm_shift(x, (word >> 10) & 3, count, width)
            } else if imm == 0x13000000 {
                value = val_arm_bitfield(word, x, width, opc)
            } else {
                return val_reject("unsupported ARM64 instruction at byte {at}")
            }
            val_arm_write(*cpu, rd, value, width)
        }
        return val_reject("missing ARM64 return")
    }
