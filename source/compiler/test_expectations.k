when build.os != "web" {
    struct TestExpectation {
        output, err_output, panic, copies, seed: string
        has_out, has_err, has_copies: bool
        errors, excluded, variables, headers, programs: list[string]
    }

    fun suite_csv(items: *list[string], value: &string) {
        start := 0
        for i in 0..value.len + 1 {
            if i == value.len || value[i] == ',' {
                items.push(sh_trim(value[start..i]))
                start = i + 1
            }
        }
    }

    // Only decimal digits can enter the scheduler environment. Reject overflow too.
    fun suite_seed(text: &string) -> bool {
        if text.len == 0 {
            return false
        }
        value := u64(0)
        for i in 0..text.len {
            if !digit(text[i]) {
                return false
            }
            part := u64(text[i] - '0')
            if value > (u64(0xffffffffffffffff) - part) / 10 {
                return false
            }
            value = value * 10 + part
        }
        return true
    }

    enum TestStream {
        None,
        Output,
        Errors
    }

    // Whitespace in expected output is significant, including blank comment lines.
    fun suite_expectation(source: &string) -> TestExpectation {
        expect: TestExpectation
        stream := TestStream.None
        first := 0
        for i in 0..source.len + 1 {
            if i < source.len && source[i] != '\n' {
                continue
            }
            raw := &source[first..i]
            first = i + 1
            start := 0
            for start < raw.len && (raw[start] == ' ' || raw[start] == '\t' || raw[start] == '\r') {
                start += 1
            }
            if !sh_starts(raw[start..], "//") {
                stream = TestStream.None
                continue
            }
            body := start + 2
            if body < raw.len && raw[body] == ' ' {
                body += 1
            }
            line := sh_trim(raw[start..])
            if stream != TestStream.Errors && (line == "// В stderr:" || line == "// в stderr:") {
                stream = TestStream.Errors
                expect.has_err = true
            } else if stream != TestStream.Output && (line == "// Вывод:" || line == "// вывод:") {
                stream = TestStream.Output
                expect.has_out = true
            } else if stream == TestStream.Output {
                expect.output.push(raw[body..])
                expect.output.push(u8('\n'))
            } else if stream == TestStream.Errors {
                expect.err_output.push(raw[body..])
                expect.err_output.push(u8('\n'))
            } else {
                colon := 0
                for colon < line.len && line[colon] != ':' {
                    colon += 1
                }
                if colon == line.len {
                    continue
                }
                value := &line[colon + 1..]
                switch line[..colon] {
                case "// ошибка":
                    expect.errors.push(sh_trim(value))
                case "// паника":
                    expect.panic = sh_trim(value)
                case "// зерно":
                    expect.seed = sh_trim(value)
                case "// копии":
                    expect.has_copies = true
                    expect.copies = sh_trim(value)
                case "// нужна переменная":
                    expect.variables.push(sh_trim(value))
                case "// нужен заголовок":
                    expect.headers.push(sh_trim(value))
                case "// нужна программа":
                    suite_csv(*expect.programs, value)
                case "// не для":
                    suite_csv(*expect.excluded, value)
                }
            }
        }
        return expect
    }

    fun suite_copies(text: &string) -> string {
        result: string
        for line in library_split(text, u8('\n')) {
            if line[0] == ' ' {
                continue
            }
            for i in 0..line.len {
                if line[i] != ':' || !sh_starts(line[i..], ": копия — ") {
                    continue
                }
                start := i
                for start > 0 && digit(line[start - 1]) {
                    start -= 1
                }
                if result.len != 0 {
                    result.push(", ")
                }
                result.push(line[start..i])
                break
            }
        }
        if result.len == 0 {
            return "нет"
        }
        return result
    }

    fun suite_checked_only(reason: &string) -> bool =
    kb_contains(reason, "переполнение") || kb_contains(reason, "не помещается в") ||
    kb_contains(reason, "режет букву") || kb_contains(reason, "сдвиг: число разрядов")
}
