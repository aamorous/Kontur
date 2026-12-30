@safe extern fun kc_english() -> bool

@safe extern fun kc_cli_fatal(message: int)

@safe extern fun kc_cli_args() -> int

@safe extern fun kc_native_word(words, index: int) -> int

@safe extern fun kc_cli_push(words, text: int)

@safe extern fun kc_cli_sort(words: int)

@safe extern fun kc_cli_write(text: int, stderr: bool)

fun driver_arg(args, index: int) -> string = tr_text(kc_native_word(args, index))

@safe extern fun kc_cli_save(path: int, text: ptr[u8], size: int) -> bool

fun cli_save(path: int, text: &string) -> bool {
    unsafe {
        return kc_cli_save(path, ptr[u8](text), text.len)
    }
}

fun text_indent(out: *string, depth: int) {
    for _ in 0..depth {
        out.push("    ")
    }
}

fun cli_write(text: &string, errors: bool = false) {
    kc_cli_write(tc_native_text(text), errors)
}

@safe extern fun kc_cli_text(path: int, problem: ptr[int], nul: ptr[bool]) -> int

struct CliText {
    data, error: int
    nul: bool
}

fun cli_text(path: int) -> CliText {
    data, problem: int
    nul: bool
    unsafe {
        data = kc_cli_text(path, addr(problem), addr(nul))
    }
    return CliText{data: data, error: problem, nul: nul}
}

fun cli_end(text: &string) -> Location {
    unsafe {
        s := Scanner{bytes: ptr[u8](text), limit: text.len, at: Location{line: 1, column: 1}, probe: true}
        for s.at.offset < s.limit {
            step(*s)
        }
        return s.at
    }
}

