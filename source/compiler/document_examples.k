when build.os != "web" {
    fun doc_block(language, code: &string, tag: &string = "") -> string {
        label := tag.len == 0 ? "" : "<span class=\"tag\">{html_escape(tag)}</span>"
        class := language == "k" ? " class=\"k\"" : ""
        return "<div class=\"code\">{label}<pre{class}>{html_escape(code)}</pre></div>"
    }

    fun doc_box(kind, title, text: &string) -> string =
    "<div class=\"box {kind}\"><div class=\"h\">{html_escape(title)}</div><pre>{html_escape(text)}</pre></div>"

    fun doc_interactive(block, boxes, verb: &string) -> string {
        action := verb == "build" ? (kc_english() ? "build" : "собрать") : (kc_english() ? "run" : "запустить")
        out: string
        out.push("<div class=\"ex\" data-verb=\"{verb}\">{block}<div class=\"ex-bar example-fallback\">")
        out.push("<button class=\"run\" type=\"button\" disabled>▶ {action}</button>")
        out.push((kc_english() ? "<span class=\"took\">To run this example, open the HTML in a browser with JavaScript enabled.</span></div>" : "<span class=\"took\">Для запуска откройте HTML в браузере с JavaScript.</span></div>"))
        out.push("<div class=\"ex-out\" hidden>{boxes}</div></div>")
        return out
    }

    fun doc_native(block, boxes, requirements: &string) -> string {
        note := doc_box("note", (kc_english() ? "Native environment" : "Нативная среда"), requirements.len > 0 ? requirements.clone() : (kc_english() ? "Requires the native compiler and the specified environment." : "Нужен нативный компилятор и указанное окружение."))
        return "<div class=\"native-example\">{block}{note}{boxes}</div>"
    }

    fun doc_example(builder: *DocBuilder, fence: &DocFence, where: &string) -> string {
        native := fence.availability == "native"
        if fence.language != "k" || fence.mode.len == 0 {
            block := doc_block(fence.language, fence.code)
            if native {
                return doc_native(&block, "", fence.requirements)
            }
            return block
        }
        result := doc_run(*builder, fence.code, fence.mode, where)
        boxes, tag: string
        switch fence.mode {
        case "run":
            boxes.push(doc_box("out", (kc_english() ? "Output" : "Вывод"), result.shown.len > 0 ? result.shown.clone() : (kc_english() ? "(no output)" : "(ничего не напечатала)")))
            if result.extra.len != 0 {
                boxes.push(doc_box("out", "stderr", &result.extra))
            }
            tag = builder.rule ? (kc_english() ? "correct" : "так правильно") : (kc_english() ? "program" : "программа")
        case "error":
            messages: list[string]
            for line in sh_lines(&result.shown) {
                error := doc_error(&line)
                if error.line.len != 0 {
                    messages.push((kc_english() ? "// error, line {error.line}: {error.message}" : "// ошибка, строка {error.line}: {error.message}").clone())
                }
            }
            result.code.push("\n")
            result.code.push(cg_join(&messages, "\n"))
            boxes.push(doc_box("err", (kc_english() ? "Compile error" : "Ошибка компиляции"), &result.shown))
            tag = builder.rule ? (kc_english() ? "invalid" : "так нельзя") : (kc_english() ? "will not compile" : "не соберётся")
        case "panic":
            if result.extra.len != 0 {
                boxes.push(doc_box("out", (kc_english() ? "Output" : "Вывод"), &result.extra))
            }
            boxes.push(doc_box("panic", (kc_english() ? "Panic" : "Паника"), &result.shown))
            tag = (kc_english() ? "will panic" : "упадёт").clone()
        }
        block := doc_block("k", &result.code, &tag)
        if native {
            return doc_native(&block, &boxes, fence.requirements)
        }
        if fence.mode == "check" {
            return block
        }
        return doc_interactive(&block, &boxes, fence.mode == "error" ? "build" : "run")
    }
}
