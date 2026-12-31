import "std:xml"
import "std:markdown"

@test fun adjacent_text() -> void or string {
    for source in & {"<r>A\n</r>", "<r>A\r</r>"} {
        doc := xml.parse(source)?
        _ = xml.append_text(*doc, doc.root, "")
        _ = xml.append_text(*doc, doc.root, "\nB")
        back := xml.parse(xml.write(&doc))?
        assert(xml.node_text(&back, back.root) == "A\n\nB")
    }
    for source in & {"<r>]]<x/>></r>", "<r>]<x/>]></r>", "<r>]]<x/>&gt;</r>", "<r>A\r<x/>\nB</r>"} {
        doc := xml.parse(source)?
        gone := xml.detach(*doc, xml.child(&doc, doc.root, "x"))
        wire := xml.write(&doc)
        back := xml.parse(&wire)?
        assert(xml.node_text(&back, back.root) == xml.node_text(&doc, doc.root))
        xml.restore(*doc, &gone)
        assert(xml.write(&doc) == source)
    }
    return ok
}

@test fun detached_subtrees() -> void or string {
    doc := xml.parse("<root><a>\n  <b/></a></root>")?
    a := xml.child(&doc, doc.root, "a")
    b := xml.child(&doc, a, "b")
    gone := xml.detach(*doc, b)
    assert(doc.nodes[b].parent == -1 && doc.nodes[gone.whitespace].parent == -1)
    xml.restore(*doc, &gone)
    assert(doc.nodes[b].parent == a && doc.nodes[gone.whitespace].parent == a)
    _ = xml.detach(*doc, b)
    _ = xml.detach(*doc, a)
    xml.insert_child(*doc, b, 0, a)
    xml.dev_validate(&doc)?
    xml.insert_child(*doc, doc.root, 0, b)
    xml.dev_validate(&doc)?
    assert(doc.nodes[a].parent == b && doc.nodes[b].parent == doc.root)
    return ok
}

@test fun indented_blocks() -> void or string {
    want := "<pre><code>x\n</code></pre>\n<p>text</p>\n"
    assert(markdown.render("    x\n\ntext")? == want)
    assert(markdown.render("\tx\n\n\ntext")? == want)
    assert(markdown.render("    x\n\n    y\n\n")? == "<pre><code>x\n\ny\n</code></pre>\n")
    return ok
}
