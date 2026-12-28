when build.os != "web" {
    struct DocNode {
        kind: u8
        x: int
        y, width: f64
        label, note, method, owner: string
    }

    struct MethodDiagram {
        nodes: list[DocNode]
        edges: list[string]
        y, width, root: f64
    }

    fun doc_width(text: &string, size: f64) -> f64 = f64(source_width(text)) * size * 0.61

    fun doc_edge(kind, owner: &string, x, y, target, row: f64) -> string {
        mid := (x + target) / 2.0
        path := "M{x:.1} {y:.1} C{mid:.1} {y:.1} {mid:.1} {row:.1} {target:.1} {row:.1}"
        return "<path class=\"ze ze-{kind}\" data-t=\"{html_escape(owner)}\" d=\"{path}\"/>"
    }

    fun doc_type_node(graph: *MethodDiagram, t: &DocType) -> f64 {
        rows: list[f64]
        total := 0.0
        for method in &t.methods {
            rows.push(graph.y)
            total += graph.y
            w := 18.0 + doc_width(method.name, 12.5)
            if method.note.len != 0 {
                w += 10.0 + doc_width(method.note, 11.0)
            }
            graph.nodes.push({kind: 'm', x: 720, y: graph.y, width: w, label: method.name.clone(),
                note: method.note.clone(), method: method.kind.clone(), owner: t.name.clone()})
            graph.y += 28.0
        }
        y := total / f64(rows.len)
        a := doc_width(t.name, 14.0)
        b := doc_width(t.description, 11.0)
        width := 24.0 + (a > b ? a : b)
        graph.nodes.push({kind: 't', x: 470, y: y, width: width, label: t.name.clone(), note: t.description.clone()})
        for row in &rows {
            graph.edges.push(doc_edge("leaf", t.name, 470.0 + width, y, 720.0, row))
        }
        graph.y += 14.0
        return y
    }

    fun doc_group_node(graph: *MethodDiagram, group: &DocGroup) -> f64 {
        rows: list[f64]
        sum := 0.0
        for t in &group.types {
            row := doc_type_node(*graph, t)
            rows.push(row)
            sum += row
        }
        y := sum / f64(rows.len)
        width := 24.0 + doc_width(group.name, 13.5)
        graph.nodes.push({kind: 'g', x: 250, y: y, width: width, label: group.name.clone()})
        for i in 0..rows.len {
            graph.edges.push(doc_edge("type", group.types[i].name, 250.0 + width, y, 470.0, rows[i]))
        }
        graph.y += 14.0
        return y
    }

    fun doc_graph() -> MethodDiagram {
        graph := MethodDiagram{y: 40.0}
        rows: list[f64]
        total := 0.0
        for group in doc_groups() {
            row := doc_group_node(*graph, &group)
            rows.push(row)
            total += row
        }
        graph.root = total / f64(rows.len)
        for row in &rows {
            graph.edges.push(doc_edge("group", "", 200.0, graph.root, 250.0, row))
        }
        for node in &graph.nodes {
            extent := f64(node.x) + node.width
            if extent > graph.width {
                graph.width = extent
            }
        }
        return graph
    }
}
