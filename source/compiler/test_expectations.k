when build.os != "web" {
    struct TestExpectation {
        output, err_output, panic, copies, seed, locale, exit_code: string
        has_out, has_err, has_copies, checked_panic: bool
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
        None
        Output
        Errors
    }

    // Whitespace in expected output is significant, including blank comment lines.
    fun suite_expectation(source: &string) -> TestExpectation {
        expect: TestExpectation
        stream := TestStream.None
        // Only standalone line comments can be directives. Reuse the
        // formatter's token boundaries for block comments and quoted text.
        doc := KfDocument{source: source.clone()}
        lines := kf_lines(*doc)
        for item in &lines {
            token := doc.tokens[item.tokens[0]]
            if item.blank != 0 {
                stream = TestStream.None
            }
            if token.kind != 'C' || !kf_prefix(source, token.first, "//") {
                stream = TestStream.None
                continue
            }
            end := token.last
            if end < source.len && source[end - 1] == '\r' {
                end -= 1
            }
            raw := &source[token.first..end]
            body := 2
            if body < raw.len && raw[body] == ' ' {
                body += 1
            }
            line := sh_trim(raw)
            if stream != TestStream.Errors && (line == "// В stderr:" || line == "// в stderr:" || line == "// stderr:") {
                stream = TestStream.Errors
                expect.has_err = true
            } else if stream != TestStream.Output && (line == "// Вывод:" || line == "// вывод:" || line == "// output:") {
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
                case "// ошибка", "// error":
                    expect.locale = line[..colon] == "// error" ? "en" : "ru"
                    expect.errors.push(sh_trim(value))
                case "// паника", "// panic", "// checked panic", "// паника с проверками":
                    expect.checked_panic = line[..colon] == "// checked panic" || line[..colon] == "// паника с проверками"
                    expect.panic = sh_trim(value)
                case "// код выхода", "// exit":
                    expect.exit_code = sh_trim(value)
                case "// зерно", "// seed":
                    expect.seed = sh_trim(value)
                case "// копии", "// copies":
                    expect.has_copies = true
                    expect.copies = sh_trim(value)
                    if expect.copies == "none" {
                        expect.copies = "нет"
                    }
                case "// нужна переменная", "// requires env":
                    expect.variables.push(sh_trim(value))
                case "// нужен заголовок", "// requires header":
                    expect.headers.push(sh_trim(value))
                case "// нужна программа", "// requires program":
                    suite_csv(*expect.programs, value)
                case "// не для", "// skip":
                    suite_csv(*expect.excluded, value)
                }
            }
        }
        return expect
    }

    fun suite_copies(text: &string) -> string {
        result: string
        for line in library_split(text, u8('\n')) {
            if line.len == 0 || line[0] == ' ' {
                continue
            }
            for i in 0..line.len {
                if line[i] != ':' || (!sh_starts(line[i..], ": копия — ") && !sh_starts(line[i..], ": copy — ")) {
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

    fun verify_test_expectations() {
        assert(ed_probe("// Test the package helpers.\npackage calc\n").name == "calc")
        assert(ed_probe("// package ignored\nfun main() {{}}").name.len == 0)
        expected := suite_expectation("// output:\r\n// Ready  \r\n//\r\n")
        assert(expected.output == "Ready  \n\n")
        assert(!suite_expectation("// паника: переполнение").checked_panic)
        assert(suite_expectation("// checked panic: overflow").checked_panic)
        assert(suite_diagnostic("C:\\my src\\test.k:2:3: error: wrong type\n", "wrong type", false))
        assert(suite_diagnostic("a.k:1:5: ошибка: тип\n", "тип", false))
        assert(!suite_diagnostic("a.k:2:3: error: bool\n    x = true // string\n", "string", false))
        assert(suite_expectation("/*\n// error: hidden\n*/\n").errors.len == 0)
        assert(suite_expectation("x := \"/*\"\n// error: visible\n").errors.len == 1)
        assert(suite_expectation("// output:\n// ok\n\n// unrelated\n").output == "ok\n")
        panic_text := "panic: first\npanic: bad.k:1:2: \x1eboom\nsecond\x1f\n  stack\n"
        assert(suite_diagnostic(&panic_text, "boom", true))
        assert(suite_diagnostic(&panic_text, "second", true))
        assert(!suite_diagnostic(&panic_text, "first", true))
        assert(!suite_diagnostic(&panic_text, "bad.k", true))
        assert(!suite_diagnostic(&panic_text, "stack", true))
        assert(!suite_diagnostic("panic: boom\n", "boom", true))
        output := suite_expectation("// output:\n// actual\n")
        assert(suite_main(&output, CliProcess{output: "actual\n\0rest\n"}).len != 0)
    }

    // Test binaries frame the runtime message independently of stderr
    // lines, so debug output and stack frames cannot satisfy a panic.
    fun suite_diagnostic(text, reason: &string, runtime: bool) -> bool {
        if runtime {
            first := text_find(text, "\x1e", 0)
            if first < 0 {
                return false
            }
            last := text_find(text, "\x1f", first + 1)
            return last > first && kb_contains(text[first + 1..last], reason)
        }
        for line in library_split(text, u8('\n')) {
            if line.len == 0 || sh_space(line[0]) {
                continue
            }
            for i in 0..line.len {
                if line[i] != ':' {
                    continue
                }
                row := toc_digits(&line, i + 1)
                if row == i + 1 || row >= line.len || line[row] != ':' {
                    continue
                }
                col := toc_digits(&line, row + 1)
                if col == row + 1 {
                    continue
                }
                marker := kf_prefix(&line, col, ": error: ") ? ": error: " : ": ошибка: "
                if kf_prefix(&line, col, &marker) && kb_contains(line[col + marker.len..], reason) {
                    return true
                }
            }
        }
        return false
    }
}
