import "std:glob"
import "std:regex"
import "std:strings"
import "std:xml"

@test fun original_glob_ranges() {
    for ch in & {"І", "і", "А", "а", "Я", "я"} {
        assert(glob.match("[І-Я]", ch, false))
        assert(!glob.match("[!І-Я]", ch, false))
    }
    assert(!glob.match("[І-Я]", "і"))
    assert(!glob.match("[І-Я]", "Є", false))
    assert(glob.match("[À-ÿ]", "ß", false))
    assert(glob.match("**/Ё*.K", "а/ёж.k", false))
    assert(glob.match("[A-Z]", "[a-z]", false, false))
    assert(!glob.match("[Z-A]", "z", false))
}

@test fun negated_classes() -> void or string {
    letters := regex.compile("(?i)[a]")?
    others := regex.compile("(?i)[^a]")?
    for ch in & {"a", "A", "b", "я"} {
        assert(letters.full(ch) != others.full(ch))
    }
    assert(!others.full("a") && !others.full("A") && others.full("b"))
    russian := regex.compile("(?i)[^а-яё]")?
    assert(russian.replace("Ёжик-42", "") == "Ёжик")
    exact := regex.compile("[^А]")?
    assert(exact.full("а") && !exact.full("А"))
    return ok
}

@test fun explicit_regex_iterator() -> void or string {
    r := regex.compile("[a-z]+")?
    it: regex.Matches
    text := "one two"
    first := r.each(text, *it) or return fail "one"
    second := r.each(text, *it) or return fail "two"
    assert(first.text == "one" && second.text == "two")
    assert(r.each(text, *it) == none)
    return ok
}

@test fun mixed_content() -> void or string {
    for source in & {"<p>Hello <b/>world</p>", "<p>Hello <b/></p>", "<p><b/>world</p>", "<p><a/>mid<b/></p>", "<p><![CDATA[ x ]]></p>"} {
        d := xml.parse(source)?
        root := d.root
        before := xml.node_text(&d, root)
        n := xml.add_element(*d, root, "br")
        assert(xml.node_text(&d, root) == before)
        assert(xml.write(&d) == "{source[..source.len - 4]}<br/></p>")
        assert(xml.name(&d, n) == "br")
    }
    tree := xml.parse("<p>\n  <b/>\n</p>")?
    parent := tree.root
    _ = xml.add_element(*tree, parent, "br")
    assert(xml.write(&tree) == "<p>\n  <b/>\n  <br/>\n</p>")
    return ok
}

@test fun decimal_length() -> void or string {
    for n in & {254, 255, 256, 257, 4096} {
        value := "1.{strings.repeat("0", n - 2)}"
        assert(value.len == n)
        assert(strings.parse_float(&value)? == 1)
        slice := "{value}e-2!"
        assert(strings.parse_float(slice[..slice.len - 1])? == 0.01)
        assert((strings.parse_float(&slice) or -1) == -1)
    }
    for bad in & {"", "+", "-", ".", "1e", "-1E+", "nan", "0xff", "1\0", "01.2x"} {
        assert((strings.parse_float(bad) or -1) == -1)
    }
    digits := strings.repeat("9", 4096)
    switch x in strings.parse_float(&digits) {
    case ok:
        return fail "overflow"
    case fail:
        assert(x.contains("слишком большое"))
    }
    return ok
}
