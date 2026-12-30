@safe extern fun kc_cli_base(path: int) -> int

@safe extern fun kc_cc_header_group(owner: int, cpp: bool) -> int

fun cli_env(name: &string) -> string = tr_text(kc_path_environment(tc_native_text(name)))

fun cli_word(args: int, word: &string) {
    kc_cli_push(args, tc_native_text(word))
}

fun cli_append(out, source, first: int) {
    for i in first..kc_native_word(source, -1) {
        kc_cli_push(out, kc_native_word(source, i))
    }
}

// Parse CC as arguments without evaluating shell expansions. In particular,
// backslashes in unquoted Windows paths must not disappear.
fun cli_words(out: int, text: &string) {
    i := 0
    for i < text.len {
        if sh_space(text[i]) {
            i += 1
            continue
        }
        word: string
        quote := u8(0)
        for i < text.len {
            ch := text[i]
            if quote == 0 && sh_space(ch) {
                break
            }
            if ch == '\\' && quote != '\'' && i + 1 < text.len {
                next := text[i + 1]
                if (next == '\\' && quote == '"') || next == '"' ||
                (quote == 0 && (next == '\'' || sh_space(next))) {
                    word.push(next)
                    i += 2
                    continue
                }
            }
            if quote != 0 && ch == quote {
                quote = 0
            } else if quote == 0 && (ch == '\'' || ch == '"') {
                quote = ch
            } else {
                word.push(ch)
            }
            i += 1
        }
        if quote != 0 {
            cli_fatal((kc_english() ? "unclosed quote in C compiler command: {text}" : "команда компилятора C: незакрытая кавычка в {text}"))
        }
        cli_word(out, &word)
    }
}

export fun kc_command_words(out, source: int) {
    cli_words(out, tr_text(source))
}

fun cc_cpp_driver(out, cc, count: int) {
    for key in & {"KONTUR_CXX", "CXX"} {
        configured := cli_env(key)
        if configured.len != 0 {
            cli_words(out, &configured)
            return
        }
    }
    if count == 0 {
        cli_word(out, "clang++")
        return
    }
    raw := kc_native_word(cc, 0)
    path := tr_text(raw)
    base := tr_text(kc_cli_base(raw))
    prefix := path.len - base.len
    if kb_contains(&base, "clang") && !kb_contains(&base, "clang++") {
        for i in 0..base.len {
            if sh_starts(base[i..], "clang") {
                cut := prefix + i + 5
                cli_word(out, "{path[..cut]}++{path[cut..]}")
                break
            }
        }
    } else if base == "emcc" {
        cli_word(out, "{path[..prefix]}em++")
    } else if kb_contains(&base, "++") {
        kc_cli_push(out, raw)
    } else {
        cli_word(out, "clang++")
        return
    }
    for i in 1..count {
        kc_cli_push(out, kc_native_word(cc, i))
    }
}

fun kc_cpp_command(out, cc, flags_at: int) {
    count := kc_native_word(cc, -1)
    cc_cpp_driver(out, cc, flags_at < 0 ? count : flags_at)
    if flags_at < 0 {
        return
    }
    standard := false
    for i in 0..kc_native_word(out, -1) {
        arg := tr_text(kc_native_word(out, i))
        if sh_starts(&arg, "-std=c++") || sh_starts(&arg, "-std=gnu++") {
            standard = true
        }
    }
    if !standard {
        cli_word(out, "-std=c++20")
    }
    for i in flags_at..count {
        raw := kc_native_word(cc, i)
        flag := tr_text(raw)
        if !sh_starts(&flag, "-std=") && flag != "-Wno-pointer-sign" && flag != "-Werror=implicit-function-declaration" {
            kc_cli_push(out, raw)
        }
    }
}
