// Resolve build flags lazily. An editor process can check many targets,
// and an override supplied by a project must win over a platform default.
fun conditional_flag(name: &string) -> int = kc_tc_name(1, tc_native_text(name), 0, 0)

// Standalone .k programs using the engine do not pass through the project
// builder. Resolve their backend for the current target in check, C, run
// and build alike. Never persist a target's fallback in the flag table.
fun conditional_renderer() -> int {
    renderer := conditional_flag("renderer")
    if renderer != 0 {
        return renderer
    }
    return tc_native_text(tc_text(13, 0) == "web" ? "webgl2" : "native")
}

fun conditional_renderers() -> string {
    explicit := conditional_flag("renderer_chain")
    if explicit != 0 {
        return tr_text(explicit)
    }
    renderer := tr_text(conditional_renderer())
    switch renderer {
    case "native":
        switch tc_text(13, 0) {
        case "windows":
            return "d3d12,d3d11,gl,gl2"
        case "android":
            return "vulkan,gles,gles2"
        case "linux":
            return "vulkan,gl,gl2"
        case "macos", "ios":
            return "metal"
        }
        return ""
    case "gl":
        return "gl,gl2"
    case "gles":
        return "gles,gles2"
    case "webgl2":
        return "webgl2,webgl1"
    }
    return renderer
}

fun conditional_enabled(chain, id: &string) -> bool {
    start := 0
    for start < chain.len {
        stop := start
        for stop < chain.len && chain[stop] != ',' {
            stop += 1
        }
        first, last := start, stop
        for first < last && sh_space(chain[first]) {
            first += 1
        }
        for last > first && sh_space(chain[last - 1]) {
            last -= 1
        }
        if chain[first..last] == id {
            return true
        }
        start = stop + 1
    }
    return false
}

@safe extern fun kc_store_build_flag(name, value: int)

fun cli_define(text: &string) {
    end := 0
    for end < text.len && text[end] != '=' {
        end += 1
    }
    name := &text[..end]
    if name.len == 0 || !letter(name[0]) || name == "os" || name == "arch" || name == "debug" || name == "hotreload" {
        kc_cli_fatal(tc_native_text((kc_english() ? "-D{text}: flag name cannot be empty, os, arch, debug or hotreload" : "-D{text}: имя флага не может быть пустым, os, arch, debug или hotreload")))
        return
    }
    for i in 0..name.len {
        if !letter(name[i]) && !digit(name[i]) {
            kc_cli_fatal(tc_native_text((kc_english() ? "-D{text}: flag name must be an identifier" : "-D{text}: имя флага — идентификатор")))
            return
        }
    }
    value := end < text.len ? tc_native_text(text[end + 1..]) : tc_native_text("true")
    kc_store_build_flag(tc_native_text(name), value)
}

fun build_flag(name: &string) -> int {
    explicit := conditional_flag(name)
    if explicit != 0 {
        return explicit
    }
    if name == "model_compact_only" || name == "inter_medium_only" || name == "external_diagnostic_font" {
        return tc_native_text("false")
    }
    if name == "renderer" {
        return conditional_renderer()
    }
    if name == "renderer_chain" {
        return tc_native_text(conditional_renderers())
    }
    if tc_instance_starts(name, "renderer_") {
        id := &name[9..]
        switch id {
        case "gl", "gl2", "gles", "gles2", "vulkan", "d3d11", "d3d12", "metal", "webgl1", "webgl2", "webgpu", "noop":
            return tc_native_text(conditional_enabled(conditional_renderers(), id) ? "true" : "false")
        }
    }
    return 0
}

// Conditional sections operate on the lexer's original token spans.
// A discarded branch is never parsed. Nested selections append directly
// to the same output so a token is copied at most once.
@safe extern fun kc_token_find(kind, begin, limit: int) -> int

@safe extern fun kc_token_append(begin, limit, separator: int)

struct WhenCursor {
    at, end, depth: int
    bad: bool
}

struct WhenValue {
    text: string
    is_string, truth: bool
    target: int
}

fun when_kind(w: &WhenCursor) -> LexKind = w.at < w.end ? LexKind(kc_token_kind(w.at)) : LexKind.EOF

fun when_error(w: *WhenCursor, at: int, message: &string) -> WhenValue {
    if !w.bad {
        syntax_error(at < w.end ? at : w.end - 1, message)
    }
    w.bad = true
    return {}
}

fun when_atom(w: *WhenCursor) -> WhenValue {
    at := w.at
    part switch when_kind(w) {
    case LexKind.LParen:
        if w.depth >= 128 {
            return when_error(*w, at, (kc_english() ? "when condition nested too deeply" : "слишком глубокая вложенность условия when"))
        }
        w.depth += 1
        w.at += 1
        value := when_logic(*w, false)
        w.depth -= 1
        if when_kind(w) != LexKind.RParen {
            return when_error(*w, w.at, (kc_english() ? "missing ')' in when condition" : "в условии when не закрыта скобка «)»"))
        }
        w.at += 1
        return value
    case LexKind.KwTrue, LexKind.KwFalse:
        w.at += 1
        return WhenValue{truth: LexKind(kc_token_kind(at)) == LexKind.KwTrue}
    case LexKind.String:
        w.at += 1
        return WhenValue{is_string: true, text: token_spelling(at)}
    case LexKind.Ident:
        if word_is(at, "build") && at + 2 < w.end && LexKind(kc_token_kind(at + 1)) == LexKind.Dot {
            name := token_spelling(at + 2)
            w.at += 3
            if LexKind(kc_token_kind(at + 2)) == LexKind.Ident && (name == "os" || name == "arch") {
                target := name == "os" ? 13 : 14
                return WhenValue{is_string: true, target: target, text: tc_text(target, 0)}
            }
            if name == "debug" || name == "hotreload" {
                return WhenValue{truth: tc_context(name == "debug" ? 13 : 14) != 0}
            }
            flag := build_flag(&name)
            if flag != 0 {
                value := tr_text(flag)
                if value == "true" || value == "false" {
                    return WhenValue{truth: value == "true"}
                }
                return WhenValue{is_string: true, text: value}
            }
            return when_error(*w, at + 2, (kc_english() ? "build exposes os, arch, debug and -D flags. Example: when build.os == \"windows\" {{ ... }}" : "в build есть os, arch, debug и флаги -D: when build.os == \"windows\" {{ ... }}"))
        }
    }
    return when_error(*w, at, (kc_english() ? "when requires a compile-time condition using build.os, build.arch, strings, true, false or == != && || !. Example: when build.os == \"android\" {{ ... }}" : "условие when известно при сборке: build.os, build.arch, строки, true, false и == != && || ! — when build.os == \"android\" {{ ... }}"))
}

fun when_target(w: *WhenCursor, at: int, a, b: &WhenValue) {
    if a.target == 0 || b.target != 0 || !b.is_string {
        return
    }
    os := a.target == 13
    if file_platform(b.text, os) {
        return
    }
    values := os ? TargetSystems : TargetMachines
    field := os ? "build.os" : "build.arch"
    _ = when_error(*w, at, (kc_english() ? "{field} cannot be \"{b.text}\". Valid values: {values}" : "{field} не бывает \"{b.text}\": есть {values}"))
}

fun when_compare(w: *WhenCursor) -> WhenValue {
    prefix := w.at
    for when_kind(w) == LexKind.Bang {
        w.at += 1
    }
    negations := w.at - prefix
    a := when_atom(*w)
    op := when_kind(w)
    if !w.bad && (op == LexKind.Eq || op == LexKind.Ne) {
        at := w.at
        w.at += 1
        b := when_atom(*w)
        if a.is_string != b.is_string {
            return when_error(*w, at, (kc_english() ? "compare two strings in when, as in build.os == \"linux\"" : "в when сравнивают строку со строкой: build.os == \"linux\""))
        }
        when_target(*w, at, &a, &b)
        when_target(*w, at, &b, &a)
        same := a.is_string ? a.text == b.text : a.truth == b.truth
        a = WhenValue{truth: op == LexKind.Eq ? same : !same}
    }
    if negations > 0 && a.is_string {
        return when_error(*w, prefix + negations - 1, (kc_english() ? "! expects a condition, got a string" : "! — у условия, а здесь строка"))
    }
    if (negations & 1) != 0 {
        a.truth = !a.truth
    }
    return a
}

fun when_logic(w: *WhenCursor, conjunction: bool) -> WhenValue {
    operator := conjunction ? LexKind.AndAnd : LexKind.OrOr
    a := conjunction ? when_compare(*w) : when_logic(*w, true)
    for !w.bad && when_kind(w) == operator {
        at := w.at
        w.at += 1
        b := conjunction ? when_compare(*w) : when_logic(*w, true)
        if a.is_string || b.is_string {
            return when_error(*w, at, (kc_english() ? "both operands of && and || in when must be boolean" : "обе части && и || в when должны быть логическими"))
        }
        a.truth = conjunction ? a.truth && b.truth : a.truth || b.truth
    }
    return a
}

fun when_condition(start, end: int) -> bool {
    if end <= start {
        syntax_error(start - 1, (kc_english() ? "missing when condition. Example: when build.os == \"windows\" {{ ... }}" : "when без условия: when build.os == \"windows\" {{ ... }}"))
        return false
    }
    w := WhenCursor{at: start, end: end}
    value := when_logic(*w, false)
    if w.at < end {
        _ = when_error(*w, w.at, (kc_english() ? "unexpected tokens in when condition" : "лишнее в условии when"))
    } else if value.is_string {
        _ = when_error(*w, start, (kc_english() ? "when requires a boolean condition, as in build.os == \"linux\"" : "условие when — да или нет: build.os == \"linux\""))
    }
    return !w.bad && value.truth
}

fun when_semis(at, limit: int) -> int {
    for at < limit && LexKind(kc_token_kind(at)) == LexKind.Semi {
        at += 1
    }
    return at
}

fun when_branches(start, limit, depth: int) -> int {
    at := start + 1
    keep, stop := -1, -1
    fallback := false
    for {
        enabled := true
        if !fallback {
            first := at
            for at < limit {
                kind := LexKind(kc_token_kind(at))
                if kind == LexKind.LBrace || kind == LexKind.EOF ||
                (kind == LexKind.Semi && at + 1 < limit && LexKind(kc_token_kind(at + 1)) != LexKind.LBrace) {
                    break
                }
                at += 1
            }
            last := at
            if last > first && LexKind(kc_token_kind(last - 1)) == LexKind.Semi {
                last -= 1
            }
            enabled = when_condition(first, last)
        }
        at = when_semis(at, limit)
        if at >= limit || LexKind(kc_token_kind(at)) != LexKind.LBrace {
            syntax_error(at < limit ? at : limit - 1, (kc_english() ? "expected '{{' in when condition {{ ... }}" : "ожидалось «{{»: when условие {{ ... }}"), true)
            break
        }
        first := at + 1
        at = first
        balance := 1
        for at < limit && balance > 0 {
            kind := LexKind(kc_token_kind(at))
            if kind == LexKind.EOF {
                break
            }
            if kind == LexKind.LBrace {
                balance += 1
            } else if kind == LexKind.RBrace {
                balance -= 1
            }
            at += 1
        }
        if balance > 0 {
            syntax_error(first - 1, (kc_english() ? "missing '}}' after when" : "у when не закрыта «}}»"))
            break
        }
        if enabled && keep < 0 {
            keep, stop = first, at - 1
        }
        next := when_semis(at, limit)
        if fallback || next >= limit || LexKind(kc_token_kind(next)) != LexKind.KwElse {
            break
        }
        at = next + 1
        fallback = at == limit || LexKind(kc_token_kind(at)) != LexKind.KwWhen
        if !fallback {
            at += 1
        }
    }
    if keep >= 0 {
        if depth >= 128 {
            syntax_error(start, (kc_english() ? "when blocks nested too deeply" : "слишком глубокая вложенность when"))
            return at
        }
        kc_token_append(keep, keep, int(LexKind.Semi))
        when_range(keep, stop, depth + 1)
        kc_token_append(keep, keep, int(LexKind.Semi))
    }
    return at
}

fun when_range(start, limit, depth: int) {
    for start < limit {
        next := kc_token_find(int(LexKind.KwWhen), start, limit)
        if next > start {
            kc_token_append(start, next, -1)
        }
        if next == limit {
            break
        }
        start = when_branches(next, limit, depth)
    }
}

export fun kc_select_tokens(count: int) -> bool {
    first := kc_token_find(int(LexKind.KwWhen), 0, count)
    if first == count {
        return false
    }
    if first != 0 {
        kc_token_append(0, first, -1)
    }
    when_range(first, count, 0)
    return true
}
