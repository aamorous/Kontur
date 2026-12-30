fun self_quote_line(out: *string, line: &string) {
    out.push("\t\"")
    start := 0
    for i in 0..line.len {
        ch := line[i]
        if ch == 92 || ch == 34 || ch == '?' || ch == '\t' {
            out.push(line[start..i])
            switch ch {
            case 92:
                out.push("\\\\")
            case 34:
                out.push("\\\"")
            case '?':
                out.push("\\?")
            case '\t':
                out.push("\\t")
            }
            start = i + 1
        }
    }
    out.push(line[start..])
    out.push("\\n\"\n")
}

fun self_resources(raw: &string, browser: bool) -> string {
    out: string = "\n"
    at := 0
    emit, inside, web_runtime: bool
    skip_depth := 0
    for at < raw.len {
        range := source_line(raw, at)
        line := source_text(raw, range)
        at = range.next
        if !inside {
            if line == "//@engine-archive" {
                break
            }
            if !sh_starts(line, "//@file ") {
                continue
            }
            name := &line[8..]
            web_runtime = browser && name == "runtime/k.h"
            emit = sh_starts(name, "runtime/") || sh_starts(name, "std/") || name == "vendor/xz/decoder.c"
            if browser && (name == "runtime/client_windows.h" || name == "runtime/profile.h" || name == "runtime/smoke.k" ||
                name == "runtime/kontur_gdb.py") {
                emit = false
            }
            inside = true
        }
        // cp_features exclusively emits K_SINGLE for Web. Do not ship
        // the unreachable OS scheduler and native sockets to each browser.
        // Match only known positive guards in our own runtime header.
        // Keep the guard, any fallback arm, and its closing directive.
        if web_runtime && skip_depth > 0 {
            if line == "//@end" {
                cli_fatal((kc_english() ? "kontur self web: unterminated K_THREADS section in runtime/k.h" : "kontur self web: незакрытая секция K_THREADS в runtime/k.h"))
            }
            if sh_starts(line, "#if") {
                skip_depth += 1
            } else if sh_starts(line, "#endif") {
                skip_depth -= 1
            } else if skip_depth == 1 && (sh_starts(line, "#else") || sh_starts(line, "#elif")) {
                skip_depth = 0
            }
            if skip_depth != 0 {
                continue
            }
        } else if web_runtime && (line == "#ifdef K_THREADS" || line == "#if defined(K_THREADS)" ||
            line == "#if defined(K_STD_NET) && defined(K_THREADS) && !defined(_WIN32)") {
            skip_depth = 1
        }
        if emit {
            out.push(line)
            out.push(u8(10))
        }
        if line == "//@end" {
            inside = false
            emit = false
        }
    }
    if emit {
        cli_fatal((kc_english() ? "kontur self files: unterminated embedded file" : "kontur self files: незакрытый встроенный файл"))
    }
    return out
}

fun self_library(path: int, browser: bool) -> string {
    source := cli_text(path)
    if source.error != 0 || source.nul {
        cli_fatal((kc_english() ? "cannot read {tr_text(path)}" : "не прочитать {tr_text(path)}"))
    }
    unsafe {
        return self_resources(string(ptr[u8](source.data)), browser)
    }
}

fun self_files_header(path: int, browser: bool) -> int {
    library := self_library(path, browser)
    out: string = "static const char SELF_TEXT[] =\n"
    at := 0
    for at < library.len {
        range := source_line(&library, at)
        self_quote_line(*out, source_text(&library, range))
        at = range.next
    }
    out.push("\t\"\";\n")
    return tc_native_text(&out)
}

export fun kc_self_files(path: int) -> int = self_files_header(path, false)
