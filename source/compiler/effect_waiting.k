@safe extern fun kc_ep_wait_name(procedure, text: int)

@safe extern fun kc_ep_proc_file(procedure: int) -> int

@safe extern fun kc_ep_game_entry(procedure: int) -> bool

fun ep_waiting(call: int) -> int {
    work: list[EpWork] = {{node: call}}
    seen: map[int, bool]
    for {
        current := work.pop() or break
        node := current.node
        if current.statement {
            package_id := kc_tc_proc(node, 4)
            if package_id != 0 && kc_sp_package(package_id, 0) != 0 && tc_text(10, package_id) == "time" && tc_text(6, node) == "sleep" {
                kc_ep_wait_name(node, tc_native_text("time.sleep"))
            }
            if kc_ep_read(11, node, 1) != 0 {
                return node
            }
            if borrow_table(node) == 0 || (seen.get(node) or false) {
                continue
            }
            seen[node] = true
            count := loan_tables[borrow_table(node)].calls.len
            for count > 0 {
                count -= 1
                work.push({node: loan_tables[borrow_table(node)].calls[count].expression})
            }
            continue
        }
        tag := tc_call_kind(node)
        callee := kc_tc_expr(node, 7)
        if tag == CallKind.Proc && callee != 0 {
            work.push({node: callee, statement: true})
        } else if tag == CallKind.ProcValue {
            targets := ep_callees(node, false)
            count := targets.len
            for count > 0 {
                count -= 1
                work.push({node: targets[count], statement: true})
            }
        }
    }
    return 0
}

fun kc_check_lock_call(site: LoanCall) {
    call := site.expression
    callee := kc_tc_expr(call, 7)
    if !site.locked || callee == 0 {
        return
    }
    waiting := ep_waiting(call)
    if waiting != 0 {
        name := tc_call_kind(call) == CallKind.ProcValue ? tc_expr_name(kc_tc_expr(call, 3)) : tc_text(6, callee)
        operation := tc_text(11, kc_ep_read(11, waiting, 1))
        tc_error(call, (kc_english() ? "{name} may wait inside lock (operation {operation} in {tc_text(6, waiting)}). Release the lock before calling it" : "{name} может ждать внутри lock (операция {operation} в {tc_text(6, waiting)}). Выйдите из lock перед вызовом"))
    }
}

// A game is an ordinary package. Inspect just the unconditional settings
// declaration, before target-specific imports, when clauses or user code run.
// Reuse the parser's expression tree, never evaluate or launch the package.
@safe extern fun kc_game_node(id: int) -> int

fun game_string(node: int, out: *string) {
    text := tc_text(2, node)
    out.push('"')
    i := 0
    for i < text.len {
        ch := text[i]
        i += 1
        if ch == '{' || ch == '}' {
            if i == text.len || text[i] != ch {
                tc_error(node, "engine:config: interpolated settings are not static")
                return
            }
            i += 1
        }
        if ch == 0xc0 || ch < 32 {
            tc_error(node, "engine:config: expected a single-line string")
            return
        }
        if ch == '"' || ch == '\\' {
            out.push('\\')
        }
        out.push(ch)
    }
    out.push('"')
}

fun game_value(node: int, out: *string, array: bool) {
    switch tc_expr_kind(node) {
    case Integer:
        out.push("{kc_tc_expr(node, 17)}")
    case Float:
        out.push(tc_text(2, node))
    case String:
        game_string(node, *out)
    case Boolean:
        out.push(kc_tc_expr(node, 31) != 0 ? "true" : "false")
    case Literal:
        if array || kc_tc_expr(node, 12) != kc_tc_expr(node, 35) {
            tc_error(node, "engine:config: expected a flat array")
            return
        }
        out.push('[')
        for i in 0..kc_tc_expr(node, 12) {
            if tc_text(18, node, i) != "" {
                tc_error(node, "engine:config: expected a list of values")
                return
            }
            if i != 0 {
                out.push(',')
            }
            game_value(kc_tc_item(0, node, i), *out, true)
        }
        out.push(']')
    default:
        tc_error(node, "engine:config: settings require literal values")
    }
}

fun game_fields(node: int, prefix: &string, out: *string) {
    if tc_expr_kind(node) != ExprKind.Literal || kc_tc_expr(node, 12) != kc_tc_expr(node, 35) {
        tc_error(node, "engine:config: expected a structure literal with named fields")
        return
    }
    seen: map[string, bool]
    for i in 0..kc_tc_expr(node, 12) {
        field := tc_text(18, node, i)
        value := kc_tc_item(0, node, i)
        if field == "" || seen.has(field) {
            tc_error(value, "engine:config: missing or duplicate field «{field}»")
            return
        }
        seen[field.clone()] = true
        key := "{prefix}.{field}"
        if prefix == "" {
            switch field {
            case "title", "version", "version_code", "scripts", "script_order":
                key = "game.{field}"
            case "window", "assets", "android", "apple", "web", "renderers", "optimize", "stores", "network", "audio", "effects", "resources", "performance", "project":
                game_fields(value, &field, *out)
                continue
            case "defines":
                key = "game.defines"
            default:
                tc_error(value, "engine:config: unknown Game field «{field}»")
                return
            }
        } else if key == "assets.atlas" {
            game_fields(value, &key, *out)
            continue
        }
        out.push("{key} = ")
        game_value(value, *out, false)
        out.push('\n')
    }
}

// Only an actual top-level import opts in. A string, a comment or an import
// inside a platform guard must not redirect a normal build to the game tools.
export fun kc_game_settings(probe: bool) -> int {
    depth := 0
    alias: string
    declaration := -1
    call := false
    for peek() != LexKind.EOF {
        if depth == 0 && peek() == LexKind.KwImport {
            group := peek(1) == LexKind.LParen
            offset := group ? 2 : 1
            for {
                if group && (peek(offset) == LexKind.Semi || peek(offset) == LexKind.Comma) {
                    offset += 1
                    continue
                }
                renamed := peek(offset) == LexKind.Ident
                if renamed {
                    offset += 1
                }
                if peek(offset) != LexKind.String {
                    break
                }
                if word_is(kc_cursor() + offset, "engine:config") {
                    if probe {
                        return 1
                    }
                    alias = renamed ? token_spelling(kc_cursor() + offset - 1) : "config"
                    break
                }
                if !group {
                    break
                }
                offset += 1
            }
        }
        // The lexer places the declared name before the declaration keyword.
        direct := depth == 0 && alias != "" && game_call() && word_is(kc_cursor(), &alias)
        if direct || (depth == 0 && peek() == LexKind.Ident && peek(1) == LexKind.KwFun && word_is(kc_cursor(), "settings")) {
            call = direct
            if declaration >= 0 && !probe {
                syntax_error(kc_cursor(), "engine:config: duplicate game configuration")
                return 0
            }
            declaration = kc_cursor()
        }
        if peek() == LexKind.LBrace {
            depth += 1
        } else if peek() == LexKind.RBrace {
            depth -= 1
        }
        _ = kc_advance()
    }
    if alias == "" {
        return 0
    }
    if declaration < 0 {
        syntax_error(0, "engine:config: expected {alias}.game({{...}}) in main.k")
        return 0
    }
    if call {
        kc_seek(declaration + 4)
    } else {
        kc_seek(declaration + 2)
        if !consume(LexKind.LParen) || !consume(LexKind.RParen) || !consume(LexKind.Arrow) || peek() != LexKind.Ident ||
        !word_is(kc_cursor(), &alias) || peek(1) != LexKind.Dot || peek(2) != LexKind.Ident || !word_is(kc_cursor() + 2, "Game") ||
        peek(3) != LexKind.Assign {
            syntax_error(declaration, "engine:config: expected fun settings() -> {alias}.Game = {{...}}")
            return 0
        }
        kc_seek(kc_cursor() + 4)
    }
    kc_skip_lines()
    if peek() != LexKind.LBrace {
        syntax_error(kc_cursor(), "engine:config: expected a literal")
        return 0
    }
    value := kc_game_node(parse_expression())
    if value == 0 {
        return 0
    }
    if call {
        kc_skip_lines()
        if !consume(LexKind.RParen) {
            syntax_error(kc_cursor(), "engine:config: expected )")
            return 0
        }
    }
    result: string = "# engine:config\n"
    game_fields(value, "", *result)
    return tc_native_text(&result)
}

// Android enters a shared library without argv. A user-supplied platform
// entry keeps precedence. The generated adapter is checked like ordinary code.
export fun kc_android_main(arguments, fallible: bool) -> int {
    call := arguments ? "main({{}})" : "main()"
    if !fallible {
        return tc_native_text("export fun kengine_main() {{\n    {call}\n}}\n")
    }
    return tc_native_text("import app_host \"engine:internal/platform\"\n\nexport fun kengine_main() {{\n    switch reason in {call} {{\n    case ok:\n    case fail:\n        app_host.report_error(&reason)\n    }}\n}}\n")
}

fun ep_script_file(file: &string) -> bool {
    suffix := "_script.k"
    if file.len < suffix.len {
        return false
    }
    for index in 0..suffix.len {
        if file[file.len - suffix.len + index] != suffix[index] {
            return false
        }
    }
    return true
}

fun kc_check_script_bindings() {
    for index in 0..kc_ep_read(10, 0, 0) {
        binding := kc_ep_item(10, 0, index)
        value := kc_ep_read(9, binding, 0)
        targets: list[int]
        _ = ep_targets(value, *targets)
        for target in &targets {
            if !tc_proc_compatible(kc_ep_read(9, binding, 1), kc_ep_proc_type(target)) {
                continue
            }
            file := tc_text(11, kc_ep_proc_file(target))
            if !ep_script_file(&file) && !kc_ep_game_entry(target) {
                name := tc_text(6, target)
                field := tc_text(11, kc_ep_read(9, binding, 2))
                tc_error(value, (kc_english() ? "system.Script.{field}: callback {name.len != 0 ? name : \"fun\"} is defined in {file}. Lifecycle functions belong in main.k or *_script.k" : "system.Script.{field}: callback {name.len != 0 ? name : \"fun\"} определён в {file}; процедуры жизненного цикла должны находиться в main.k или *_script.k"))
            }
        }
    }
}

