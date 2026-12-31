import "std:json"
import "std:markdown"
import "std:strings"

@test fun fractional_digits_and_names() {
    a := 1.25
    b := 1.75
    c := -9.999
    assert("{a:.1} {b:.1} {c:.2}" == "1.2 1.8 -10.00")
    for x in & {1e308, -1e308, 1.7976931348623157e308, -1.7976931348623157e308} {
        s := "{x:.99}"
        assert(s.len - (strings.index(&s, ".") or -1) == 100)
    }
    assert(strings.compare_ru("Émile", "émile") == 0)
    assert(strings.compare_ru("Álvaro", "álvaro") == 0)
    assert(strings.compare_ru("Łukasz", "łukasz") == 0)
    assert(strings.compare_ru("е", "Ё") < 0 && strings.compare_ru("Ё", "ж") < 0)
}

@test fun strict_json_strings() -> void or string {
    raw: json.Raw
    json.decode("\"é\\u00ff🤍\"", *raw)?
    for bad in & {"\"\xff\"", "\"12345678\xc0\x80\"", "\"\\t\xed\xa0\x80\"", "[\"\xe2\x82\"]", "{{\"\xff\":1}}"} {
        switch json.decode(bad, *raw) {
        case ok:
            assert(false)
        case fail:
        }
    }
    return ok
}

@test fun markdown_whitespace() -> void or string {
    for text in & {"a  \nb", "a  \r\nb", "a  \rb", "a\\\nb", "a\\\r\nb", "a\\\rb"} {
        body := markdown.inline(text)?
        assert(strings.contains(&body, "<br"))
    }
    block := markdown.render("    # Hi")?
    assert(markdown.render("\t# Hi")? == block)
    assert(markdown.render("  \t# Hi")? == block)
    assert(markdown.render("   # Hi")? != block)
    assert(markdown.render("\t\tb")? == markdown.render("    \tb")?)
    return ok
}
