when build.os != "web" {
    fun doc_root_method(out: *string, name, kind, note: &string, y: f64) {
        out.push("<g class=\"zx\" data-ex=\"*|{name}()\"><rect x=\"8\" y=\"{y:.1}\" width=\"172\" height=\"18\"/>")
        out.push("<text x=\"14\" y=\"{y + 13.0:.1}\" class=\"zt-{kind}\">.{name}()</text>")
        out.push("<text x=\"96\" y=\"{y + 13.0:.1}\" class=\"zt-note\">{note}</text></g>")
    }

    fun doc_root(out: *string, y: f64) {
        out.push("<g class=\"zn zn-root\"><rect x=\"0\" y=\"{y - 48.0:.1}\" width=\"200\" height=\"96\" rx=\"0\"/>\n")
        out.push((kc_english() ? "<text x=\"14\" y=\"{y - 22.0:.1}\" class=\"zt-root\">Type methods</text>\n" : "<text x=\"14\" y=\"{y - 22.0:.1}\" class=\"zt-root\">Методы у типов</text>\n"))
        out.push((kc_english() ? "<text x=\"14\" y=\"{y + 2.0:.1}\" class=\"zt-note\">common:</text>\n" : "<text x=\"14\" y=\"{y + 2.0:.1}\" class=\"zt-note\">у всех:</text>\n"))
        doc_root_method(*out, "clone", "make", (kc_english() ? "copy" : "копия"), y + 9.0)
        out.push("\n")
        doc_root_method(*out, "take", "take", (kc_english() ? "take" : "забрать"), y + 27.0)
        out.push("</g>\n")
    }

    fun doc_draw(out: *string, node: &DocNode) {
        x := node.x
        y := node.y
        label := html_escape(node.label)
        note := html_escape(node.note)
        switch node.kind {
        case 'g':
            out.push("<g class=\"zn zn-g\"><rect x=\"{x}\" y=\"{y - 15.0:.1}\" width=\"{node.width:.1}\" height=\"30\"/>")
            out.push("<text x=\"{x + 12}\" y=\"{y + 5.0:.1}\">{label}</text>")
        case 't':
            out.push("<g class=\"zn zn-t\" data-t=\"{label}\"><rect x=\"{x}\" y=\"{y - 22.0:.1}\" width=\"{node.width:.1}\" height=\"44\"/>")
            out.push("<text x=\"{x + 12}\" y=\"{y - 3.0:.1}\" class=\"zt-type\">{label}</text>")
            out.push("<text x=\"{x + 12}\" y=\"{y + 14.0:.1}\" class=\"zt-note\">{note}</text>")
        case 'm':
            owner := html_escape(node.owner)
            out.push("<g class=\"zn zn-m zn-{node.method}\" data-t=\"{owner}\" data-ex=\"{owner}|{label}\">")
            out.push("<rect x=\"{x}\" y=\"{y - 11.0:.1}\" width=\"{node.width:.1}\" height=\"22\"/>")
            out.push("<text x=\"{x + 9}\" y=\"{y + 4.5:.1}\" class=\"zt-m zt-{node.method}\">{label}</text>")
            if note.len > 0 {
                start := f64(x + 9) + doc_width(node.label, 12.5) + 10.0
                out.push("<text x=\"{start:.1}\" y=\"{y + 4.0:.1}\" class=\"zt-note\">{note}</text>")
            }
        }
        out.push("</g>\n")
    }

    fun doc_method_outputs(builder: *DocBuilder) -> string {
        examples := doc_methods(builder.root)
        js: string
        js.push("{{")
        for i in 0..kc_jv_key(examples, -1) {
            key := tr_text(kc_jv_key(examples, i))
            code := tr_text(kc_jv_text(kc_jv_at(examples, i)))
            result := doc_run(*builder, &code, "run", "docs/methods/examples.json: {key}")
            if i > 0 {
                js.push(", ")
            }
            js.push(jv_quote(&key, false))
            js.push(": {{\"code\": ")
            js.push(jv_quote(&code, false))
            js.push(", \"out\": ")
            js.push(jv_quote(&result.shown, false))
            js.push("}}")
        }
        js.push("}}")
        return text_replace(&js, "</", "<\\/")
    }

    fun doc_diagram(builder: *DocBuilder) -> string {
        graph := doc_graph()
        w := int(graph.width + 40.0)
        h := int(graph.y + 20.0)
        out: string
        out.push("<div class=\"zoom\" data-w=\"{w}\" data-h=\"{h}\">\n")
        out.push((kc_english() ? "<div class=\"zoom-bar\"><button type=\"button\" data-z=\"in\" aria-label=\"Zoom in\">+</button>" : "<div class=\"zoom-bar\"><button type=\"button\" data-z=\"in\" aria-label=\"крупнее\">+</button>"))
        out.push((kc_english() ? "<button type=\"button\" data-z=\"out\" aria-label=\"Zoom out\">−</button>" : "<button type=\"button\" data-z=\"out\" aria-label=\"мельче\">−</button>"))
        out.push((kc_english() ? "<button type=\"button\" data-z=\"fit\">Fit</button>" : "<button type=\"button\" data-z=\"fit\">вписать</button>"))
        out.push((kc_english() ? "<button type=\"button\" data-z=\"full\">Full screen</button>" : "<button type=\"button\" data-z=\"full\">во весь экран</button>"))
        out.push((kc_english() ? "<span>Use Ctrl + wheel or pinch to zoom. Drag to pan.</span></div>\n" : "<span>Ctrl + колесо, щипок или два пальца — масштаб; тянуть — сдвиг</span></div>\n"))
        out.push((kc_english() ? "<svg class=\"zoom-svg\" viewBox=\"0 0 {w} {h}\" role=\"img\" aria-label=\"Type methods diagram\">\n" : "<svg class=\"zoom-svg\" viewBox=\"0 0 {w} {h}\" role=\"img\" aria-label=\"Методы у типов: схема\">\n"))
        out.push("<g class=\"zoom-world\">\n")
        out.push(cg_join(&graph.edges, "\n"))
        out.push("\n")
        doc_root(*out, graph.root)
        for node in &graph.nodes {
            doc_draw(*out, node)
        }
        out.push("</g></svg>\n")
        out.push("<script type=\"application/json\" class=\"zoom-ex\">{doc_method_outputs(*builder)}</script>\n")
        out.push("<div class=\"zoom-panel\" hidden></div>\n")
        out.push("<div class=\"mdia-legend\">")
        kinds: list[string] = {"look", "change", "take", "wait", "make"}
        labels: list[string] = { (kc_english() ? "reads" : "читает"), (kc_english() ? "changes" : "меняет"), (kc_english() ? "takes" : "забирает"), (kc_english() ? "waits" : "ждёт"), (kc_english() ? "creates" : "создаёт")}
        for i in 0..kinds.len {
            out.push("<span class=\"m m-{kinds[i]}\">{labels[i]}</span>")
        }
        out.push((kc_english() ? "<span class=\"zoom-tip\">Select a method for an example</span></div>\n</div>" : "<span class=\"zoom-tip\">нажмите на метод — пример</span></div>\n</div>"))
        return out
    }
}
