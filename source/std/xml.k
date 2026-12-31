package xml

import "std:strings"

// A UTF-8, XML 1.0 tree with lexical preservation. Names (including colons and
// xmlns attributes) are retained literally; namespace URI resolution is not
// performed. DTDs, custom/external entities and encodings other than UTF-8 fail.
// Parser limits apply to input; callers control the size of subsequent edits.
pub struct Limits {
    pub bytes, nodes, depth, attributes, text_bytes, entity_refs: int
}

pub fun default_limits() -> Limits {
    return Limits{
        bytes: 67108864, nodes: 2000000, depth: 256, attributes: 2000000, text_bytes: 67108864, entity_refs: 1000000
    }
}

struct Counts {
    attributes, text, entities: int
}

pub enum Kind u8 {
    Element
    Text        // decoded text between elements
    CData       // <![CDATA[...]]> preserved verbatim
    Comment     // <!--...--> preserved verbatim
    Pi          // Processing instruction, including an XML declaration.
}

// Range from..to in the original text. A negative start refers to a string owned by the document.
// (extra[-from - 1]).
pub struct Span {
    from: int
    to: int
}

// An explicit empty value; package internals remain private.
pub fun empty_span() -> Span {
    return Span{}
}

pub struct Attr {
    pub name: Span
    pub value: Span   // decoded value
    raw: Span         // original spelling, preserved on write until the value changes
    raw_ok: bool
    lead: Span
    quote: u8
}

pub struct Node {
    pub kind: Kind
    pub name: Span    // tag name for an element
    pub text: Span    // decoded Text, CData, Comment or Pi
    raw: Span         // original spelling of a Text node
    raw_ok: bool
    pub attrs: list[Attr]
    pub children: list[int]
    pub parent: int   // -1 means absent
    close_raw, tail: Span
    paired: bool      // preserve the explicit closing tag in <a></a> even for an empty element
}

// The whole document, including content before and after the root.
pub struct Doc {
    src: string
    bom: bool
    extra: list[string]
    pub nodes: list[Node]
    pub top: list[int]    // root among surrounding processing instructions, comments and whitespace
    pub root: int
    pub changes: int      // revision counter for detecting changes since the last undo snapshot
}

// An explicit empty value; package internals remain private.
pub fun empty_doc() -> Doc {
    return Doc{}
}

// Borrow the text covered by a span.
pub fun text(d: &Doc, s: &Span) -> &string {
    if s.from < 0 {
        return d.extra[-s.from - 1]
    }
    return d.src[s.from..s.to]
}

// Store a string in the document and return its span.
fun keep(d: *Doc, s: &string) -> Span {
    d.extra.push((s).clone())
    return Span{
        from: -d.extra.len, to: 0
    }
}

fun new_node(d: *Doc, kind: &Kind, name: &Span, parent: int) -> int {
    d.changes += 1
    d.nodes.push({kind: kind, name: name, parent: parent})
    return d.nodes.len - 1
}

fun add(d: *Doc, stack: &list[int], n: int) {
    if stack.len > 0 {
        p := stack[stack.len - 1]
        d.nodes[n].parent = p
        d.nodes[p].children.push(n)
    } else {
        d.top.push(n)
    }
}

fun is_space(c: u8) -> bool {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r'
}

// Find byte b in s starting at from. Return -1 if absent.
fun find_byte(s: &string, from: int, b: u8) -> int {
    for i in from..s.len {
        if s[i] == b {
            return i
        }
    }
    return -1
}

// Find sub in s starting at from. Return -1 if absent.
fun find(s: &string, from: int, sub: &string) -> int {
    i := strings.index(s[from..s.len], sub) or return -1
    return from + i
}

fun xml_char(c: int) -> bool {
    return c == 9 || c == 10 || c == 13 || (c >= 0x20 && c <= 0xd7ff) || (c >= 0xe000 && c <= 0xfffd) || (c >= 0x10000 && c <= 0x10ffff)
}

fun name_start(c: int) -> bool {
    return c == ':' || c == '_' || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= 0xc0 && c <= 0xd6) || (c >= 0xd8 && c <= 0xf6) || (c >= 0xf8 && c <= 0x2ff) || (c >= 0x370 && c <= 0x37d) || (c >= 0x37f && c <= 0x1fff) || (c >= 0x200c && c <= 0x200d) || (c >= 0x2070 && c <= 0x218f) || (c >= 0x2c00 && c <= 0x2fef) || (c >= 0x3001 && c <= 0xd7ff) || (c >= 0xf900 && c <= 0xfdcf) || (c >= 0xfdf0 && c <= 0xfffd) || (c >= 0x10000 && c <= 0xeffff)
}

fun valid_name(value: &string) -> bool {
    if value == "" {
        return false
    }
    first := true
    for char in &value {
        c := int(char)
        if !name_start(c) && (first || !(c == '-' || c == '.' || (c >= '0' && c <= '9') || c == 0xb7 || (c >= 0x300 && c <= 0x36f) || (c >= 0x203f && c <= 0x2040))) {
            return false
        }
        first = false
    }
    return true
}

fun only_space(value: &string) -> bool {
    for c in &value {
        if c != ' ' && c != '\t' && c != '\r' && c != '\n' {
            return false
        }
    }
    return true
}

fun count_text(counts: *Counts, size: int, limits: &Limits) -> void or string {
    if size > limits.text_bytes - counts.text {
        return fail "xml: text limit exceeded"
    }
    counts.text += size
    return ok
}

fun normalized_span(d: *Doc, s: &string, from, to: int, counts: *Counts, limits: &Limits) -> Span or string {
    if !strings.contains(s[from..to], "\r") {
        count_text(*counts, to - from, limits)?
        return ok Span{from: from, to: to}
    }
    value: string
    at := from
    for at < to {
        end := at
        for end < to && s[end] != '\r' {
            end += 1
        }
        if end - at > limits.text_bytes - counts.text - value.len {
            return fail "xml: text limit exceeded"
        }
        value.push(s[at..end])
        at = end
        if at < to {
            if value.len >= limits.text_bytes - counts.text {
                return fail "xml: text limit exceeded"
            }
            value.push('\n')
            at += 1
            if at < to && s[at] == '\n' {
                at += 1
            }
        }
    }
    count_text(*counts, value.len, limits)?
    return ok keep(*d, &value)
}

fun number_entity(value: &string) -> int or string {
    base, at := 10, 1
    if value.len > 1 && value[1] == 'x' {
        base = 16
        at = 2
    }
    if at == value.len {
        return fail "xml: empty character reference"
    }
    out := 0
    for i in at..value.len {
        c := value[i]
        digit := c >= '0' && c <= '9' ? int(c - '0') : c >= 'a' && c <= 'f' ? int(c - 'a') + 10 : c >= 'A' && c <= 'F' ? int(c - 'A') + 10 : -1
        if digit < 0 || digit >= base || out > (0x10ffff - digit) / base {
            return fail "xml: invalid character reference"
        }
        out = out * base + digit
    }
    if !xml_char(out) {
        return fail "xml: forbidden XML character reference"
    }
    return ok out
}

// XML line-end and attribute whitespace normalization affects decoded values,
// while the original lexical spelling remains available for unchanged output.
fun decode(d: *Doc, s: &string, from, to: int, attribute: bool, counts: *Counts, limits: &Limits) -> Span or string {
    changed := false
    for i in from..to {
        if s[i] == '&' || s[i] == '\r' || (attribute && (s[i] == '\n' || s[i] == '\t')) {
            changed = true
        }
        if attribute && s[i] == '<' {
            return fail "xml: '<' in attribute value"
        }
    }
    if !changed {
        count_text(*counts, to - from, limits)?
        return ok Span{from: from, to: to}
    }
    out: string
    i := from
    for i < to {
        if out.len >= limits.text_bytes - counts.text {
            return fail "xml: text limit exceeded"
        }
        if s[i] == '&' {
            counts.entities += 1
            if counts.entities > limits.entity_refs {
                return fail "xml: entity reference limit exceeded"
            }
            end := i + 1
            for end < to && s[end] != ';' && end - i <= 32 {
                end += 1
            }
            if end >= to || s[end] != ';' || end - i > 32 {
                return fail "xml: unterminated or oversized entity reference"
            }
            value := s[i + 1..end]
            if value == "lt" {
                out.push("<")
            }
            else if value == "gt" {
                out.push(">")
            }
            else if value == "amp" {
                out.push("&")
            }
            else if value == "quot" {
                out.push("\"")
            }
            else if value == "apos" {
                out.push("'")
            }
            else if value.starts("#") {
                code := number_entity(value)?
                out.push("{rune(code)}")
            } else {
                return fail "xml: unknown entity (DTDs and external entities are unsupported)"
            }
            i = end + 1
        } else if s[i] == '\r' {
            out.push(attribute ? ' ' : '\n')
            i += 1
            if i < to && s[i] == '\n' {
                i += 1
            }
        } else if attribute && (s[i] == '\n' || s[i] == '\t') {
            out.push(' ')
            i += 1
        } else {
            end := i + 1
            for end < to && s[end] != '&' && s[end] != '\r' && !(attribute && (s[end] == '\n' || s[end] == '\t')) {
                end += 1
            }
            if end - i > limits.text_bytes - counts.text - out.len {
                return fail "xml: text limit exceeded"
            }
            out.push(s[i..end])
            i = end
        }
    }
    count_text(*counts, out.len, limits)?
    return ok keep(*d, &out)
}

fun declaration(s: &string) -> void or string {
    at := 5
    stage := 0
    for at < s.len - 2 {
        if !is_space(s[at]) {
            return fail "xml: malformed XML declaration"
        }
        for at < s.len - 2 && is_space(s[at]) {
            at += 1
        }
        if at == s.len - 2 {
            break
        }
        start := at
        for at < s.len - 2 && !is_space(s[at]) && s[at] != '=' {
            at += 1
        }
        key := s[start..at]
        for at < s.len - 2 && is_space(s[at]) {
            at += 1
        }
        if at >= s.len - 2 || s[at] != '=' {
            return fail "xml: malformed XML declaration"
        }
        at += 1
        for at < s.len - 2 && is_space(s[at]) {
            at += 1
        }
        if at >= s.len - 2 || (s[at] != '\'' && s[at] != '"') {
            return fail "xml: malformed XML declaration"
        }
        quote := s[at]
        at += 1
        value_start := at
        for at < s.len - 2 && s[at] != quote {
            at += 1
        }
        if at == s.len - 2 {
            return fail "xml: malformed XML declaration"
        }
        value := s[value_start..at]
        at += 1
        if key == "version" && stage == 0 && value == "1.0" {
            stage = 1
        }
        else if key == "encoding" && stage == 1 && strings.to_lower(value) == "utf-8" {
            stage = 2
        }
        else if key == "standalone" && (stage == 1 || stage == 2) && (value == "yes" || value == "no") {
            stage = 3
        }
        else {
            return fail "xml: unsupported or malformed XML declaration (UTF-8 / XML 1.0 required)"
        }
    }
    if stage == 0 {
        return fail "xml: XML declaration requires version 1.0"
    }
    return ok
}

// Parse a single complete document. Limits are checked before creating nodes,
// attributes or decoded text; numeric/predefined references never recurse.
pub fun parse(src: &string, limits: Limits = default_limits()) -> Doc or string {
    if limits.bytes < 0 || limits.nodes < 0 || limits.depth < 1 || limits.depth > 1024 || limits.attributes < 0 || limits.text_bytes < 0 || limits.entity_refs < 0 {
        return fail "xml: invalid limits"
    }
    if src.len > limits.bytes {
        return fail "xml: input byte limit exceeded"
    }
    if !strings.valid_utf8(src) {
        return fail "xml: input is not UTF-8"
    }
    for c in &src {
        if !xml_char(int(c)) {
            return fail "xml: forbidden XML character"
        }
    }
    d: Doc = {root: -1, src: src.clone(), bom: src.starts("\xef\xbb\xbf")}
    stack: list[int]
    counts: Counts
    s := &src
    start := d.bom ? 3 : 0
    i := start
    for i < s.len {
        if s[i] == '<' && s[i..].starts("</") {
            j := find_byte(s, i + 2, '>')
            if j < 0 {
                return fail "незакрытый тег"
            }
            end := i + 2
            for end < j && !is_space(s[end]) {
                end += 1
            }
            tag := s[i + 2..end]
            if !valid_name(tag) || !only_space(s[end..j]) {
                return fail "xml: malformed closing tag"
            }
            if stack.len == 0 || text(&d, d.nodes[stack[stack.len - 1]].name) != tag {
                return fail "теги не совпадают: </{tag}>"
            }
            n := stack[stack.len - 1]
            d.nodes[n].close_raw = {from: i, to: j + 1}
            _ = stack.pop()
            i = j + 1
            continue
        }
        if d.nodes.len >= limits.nodes {
            return fail "xml: node limit exceeded"
        }
        if s[i] != '<' {
            j := find_byte(s, i, '<')
            end := j < 0 ? s.len : j
            if stack.len == 0 && !only_space(s[i..end]) {
                return fail "xml: text outside the root element"
            }
            if strings.contains(s[i..end], "]]>") {
                return fail "xml: ']]>' in ordinary text"
            }
            decoded := decode(*d, s, i, end, false, *counts, limits)?
            n := new_node(*d, Kind.Text, {}, -1)
            d.nodes[n].raw = {from: i, to: end}
            d.nodes[n].raw_ok = true
            d.nodes[n].text = decoded
            add(*d, &stack, n)
            i = end
        } else if s[i..].starts("<!--") {
            j := find(s, i + 4, "-->")
            if j < 0 {
                return fail "незакрытый комментарий"
            }
            value := s[i + 4..j]
            if strings.contains(value, "--") || value.ends("-") {
                return fail "xml: '--' in comment"
            }
            normalized := normalized_span(*d, s, i + 4, j, *counts, limits)?
            n := new_node(*d, Kind.Comment, {}, -1)
            d.nodes[n].text = normalized
            d.nodes[n].raw = {from: i, to: j + 3}
            d.nodes[n].raw_ok = true
            add(*d, &stack, n)
            i = j + 3
        } else if s[i..].starts("<![CDATA[") {
            if stack.len == 0 {
                return fail "xml: CDATA outside the root element"
            }
            j := find(s, i + 9, "]]>")
            if j < 0 {
                return fail "незакрытый CDATA"
            }
            normalized := normalized_span(*d, s, i + 9, j, *counts, limits)?
            n := new_node(*d, Kind.CData, {}, -1)
            d.nodes[n].text = normalized
            d.nodes[n].raw = {from: i, to: j + 3}
            d.nodes[n].raw_ok = true
            add(*d, &stack, n)
            i = j + 3
        } else if s[i..].starts("<?") {
            j := find(s, i + 2, "?>")
            if j < 0 {
                return fail "незакрытая инструкция"
            }
            target_end := i + 2
            for target_end < j && !is_space(s[target_end]) {
                target_end += 1
            }
            target := s[i + 2..target_end]
            if !valid_name(target) {
                return fail "xml: invalid processing instruction target"
            }
            if strings.to_lower(target) == "xml" {
                if target != "xml" || i != start {
                    return fail "xml: misplaced XML declaration"
                }
                declaration(s[i..j + 2])?
            }
            normalized := normalized_span(*d, s, i, j + 2, *counts, limits)?
            n := new_node(*d, Kind.Pi, {}, -1)
            d.nodes[n].text = normalized
            d.nodes[n].raw = {from: i, to: j + 2}
            d.nodes[n].raw_ok = true
            add(*d, &stack, n)
            i = j + 2
        } else if s[i..].starts("<!") {
            return fail "xml: DTDs and external/custom entities are unsupported"
        } else {
            if stack.len >= limits.depth {
                return fail "xml: depth limit exceeded"
            }
            if stack.len == 0 && d.root >= 0 {
                return fail "xml: more than one root element"
            }
            k := i + 1
            for k < s.len && !is_space(s[k]) && s[k] != '>' && s[k] != '/' {
                k += 1
            }
            if !valid_name(s[i + 1..k]) {
                return fail "xml: invalid element name"
            }
            n := new_node(*d, Kind.Element, {from: i + 1, to: k}, -1)
            names: map[string, bool]
            closed := false
            for {
                lead := k
                for k < s.len && is_space(s[k]) {
                    k += 1
                }
                if k >= s.len {
                    return fail "обрыв файла в теге"
                }
                if s[k] == '>' {
                    d.nodes[n].tail = {from: lead, to: k}
                    k += 1
                    break
                }
                if s[k] == '/' && k + 1 < s.len && s[k + 1] == '>' {
                    d.nodes[n].tail = {from: lead, to: k}
                    k += 2
                    closed = true
                    break
                }
                if k == lead {
                    return fail "xml: attributes require separating whitespace"
                }
                a := k
                for k < s.len && !is_space(s[k]) && s[k] != '=' {
                    k += 1
                }
                tag := s[a..k]
                if !valid_name(tag) {
                    return fail "xml: invalid attribute name"
                }
                if names.has(tag) {
                    return fail "xml: duplicate attribute"
                }
                names[tag.clone()] = true
                counts.attributes += 1
                if counts.attributes > limits.attributes {
                    return fail "xml: attribute limit exceeded"
                }
                an := Span{from: a, to: k}
                for k < s.len && is_space(s[k]) {
                    k += 1
                }
                if k >= s.len || s[k] != '=' {
                    return fail "атрибут без значения"
                }
                k += 1
                for k < s.len && is_space(s[k]) {
                    k += 1
                }
                if k >= s.len || (s[k] != '"' && s[k] != '\'') {
                    return fail "значение без кавычек"
                }
                quote := s[k]
                e := find_byte(s, k + 1, quote)
                if e < 0 {
                    return fail "незакрытое значение"
                }
                value := decode(*d, s, k + 1, e, true, *counts, limits)?
                d.nodes[n].attrs.push({name: an, value: value, raw: {from: k + 1, to: e}, raw_ok: true, lead: {from: lead, to: k + 1}, quote: quote})
                k = e + 1
            }
            d.nodes[n].raw = {from: i, to: k}
            d.nodes[n].raw_ok = true
            add(*d, &stack, n)
            if stack.len == 0 {
                d.root = n
            }
            if !closed {
                d.nodes[n].paired = true
                stack.push(n)
            }
            i = k
        }
    }
    if stack.len > 0 {
        return fail "файл обрывается: не все теги закрыты"
    }
    if d.root < 0 {
        return fail "нет корневого элемента"
    }
    d.changes = 0
    return ok d
}

// Serialize the whole document.
pub fun write(d: &Doc) -> string {
    out: string
    if d.bom {
        out.push("\xef\xbb\xbf")
    }
    skip: map[int, bool]
    marked := false
    for n in &d.top {
        write_node(d, n, *out, &skip, *marked, PARTS_MARK)
    }
    return out
}

// Serialize a node and its descendants as XML, e.g. a separate .elmt definition.
pub fun node_xml(d: &Doc, n: int) -> string {
    out: string
    skip: map[int, bool]
    marked := false
    write_node(d, n, *out, &skip, *marked, PARTS_MARK)
    return out
}

// Split selected subtrees from the common XML. The marker cannot occur in a
// parsed XML document. Subtrees are regrouped at the first selected position;
// callers needing exact placement should select consecutive sibling nodes.
pub const PARTS_MARK = "\x00xml-parts\x00"

pub fun write_parts(d: &Doc, apart: &list[int], marker: &string = PARTS_MARK) -> list[string] {
    skip: map[int, bool]
    for n in &apart {
        skip[n] = true
    }
    rest: string
    if d.bom {
        rest.push("\xef\xbb\xbf")
    }
    marked := false
    for n in &d.top {
        write_node(d, n, *rest, &skip, *marked, marker)
    }
    parts: list[string]
    parts.push(rest)
    for n in &apart {
        parts.push(node_xml(d, n))
    }
    return parts
}

pub fun join_parts(parts: &list[string], marker: &string = PARTS_MARK) -> string {
    if parts.len == 0 {
        return ""
    }
    rest := (parts[0]).clone()
    at := strings.index(&rest, marker) or rest.len
    out := rest[0..at].clone()
    for i in 1..parts.len {
        out.push(parts[i])
    }
    if at < rest.len {
        out.push(rest[at + marker.len..rest.len])
    }
    return out
}

fun write_node(d: &Doc, i: int, out: *string, skip: &map[int, bool], marked: *bool, marker: &string) {
    if skip.has(i) {
        if !marked {
            out.push(marker)
        }
        marked = true
        return
    }
    n := &d.nodes[i]
    switch n.kind {
    case Text:
        // After edits two text nodes can touch. Preserve the original
        // spelling except where XML would fold CR + LF or reject "]]>".
        value := &text(d, n.raw_ok ? n.raw : n.text)
        start := 0
        end := out.len
        if end > 0 && value.len > 0 {
            if out[end - 1] == '\r' && value[0] == '\n' {
                out.push("&#xa;")
                start = 1
            } else if n.raw_ok && out[end - 1] == ']' {
                if value[0] == '>' && end >= 2 && out[end - 2] == ']' {
                    out.push("&gt;")
                    start = 1
                } else if value[0] == ']' && value.len >= 2 && value[1] == '>' {
                    out.push("]&gt;")
                    start = 2
                }
            }
        }
        if n.raw_ok {
            out.push(value[start..])
        } else {
            escape(value[start..], false, *out)
        }
    case CData:
        if n.raw_ok {
            out.push(text(d, n.raw))
        }
        else {
            out.push("<![CDATA[")
            out.push(text(d, n.text))
            out.push("]]>")
        }
    case Comment:
        if n.raw_ok {
            out.push(text(d, n.raw))
        }
        else {
            out.push("<!--")
            out.push(text(d, n.text))
            out.push("-->")
        }
    case Pi:
        out.push(text(d, n.raw_ok ? n.raw : n.text))
    case Element:
        if n.raw_ok && (n.paired || n.children.len == 0) {
            out.push(text(d, n.raw))
        } else {
            out.push("<")
            out.push(text(d, n.name))
            for a in &n.attrs {
                quote := a.quote == '\'' ? u8('\'') : u8('"')
                if text(d, a.lead).len > 0 {
                    out.push(text(d, a.lead))
                } else {
                    out.push(" ")
                    out.push(text(d, a.name))
                    out.push("=\"")
                }
                if a.raw_ok {
                    out.push(text(d, a.raw))
                } else {
                    escape_quote(text(d, a.value), quote, *out)
                }
                out.push(quote)
            }
            out.push(text(d, n.tail))
            out.push(n.children.len == 0 && !n.paired ? "/>" : ">")
        }
        if n.children.len == 0 && !n.paired {
            return
        }
        for c in &n.children {
            write_node(d, c, *out, skip, *marked, marker)
        }
        if text(d, n.close_raw).len > 0 {
            out.push(text(d, n.close_raw))
        } else {
            out.push("</")
            out.push(text(d, n.name))
            out.push(">")
        }
    }
}

// Follow Qt when escaping quotation marks and line breaks in attributes.
fun escape(s: &string, attr: bool, out: *string) {
    escape_value(s, attr, '"', *out)
}

fun escape_quote(s: &string, quote: u8, out: *string) {
    escape_value(s, true, quote, *out)
}

fun escape_value(s: &string, attr: bool, quote: u8, out: *string) {
    a := 0
    for i in 0..s.len {
        c := s[i]
        rep: string
        if c == '<' {
            rep = "&lt;"
        } else if c == '>' && !attr {
            rep = "&gt;"           // Qt leaves > unescaped in attributes.
        } else if c == '&' {
            rep = "&amp;"
        } else if attr && c == quote {
            rep = quote == '\'' ? "&apos;" : "&quot;"
        } else if attr && c == '\n' {
            rep = "&#xa;"
        } else if attr && c == '\t' {
            rep = "&#x9;"
        } else if c == '\r' {
            rep = "&#xd;"
        } else {
            continue
        }
        out.push(s[a..i])
        out.push(rep)
        a = i + 1
    }
    out.push(s[a..s.len])
}

// Reading and editing the tree

// Return the attribute value or fallback.
pub fun attr(d: &Doc, n: int, name: &string, fallback: &string = "") -> &string {
    if n < 0 {
        return fallback
    }
    for a in &d.nodes[n].attrs {
        if text(d, a.name) == name {
            return text(d, a.value)
        }
    }
    return fallback
}

pub fun has_attr(d: &Doc, n: int, name: &string) -> bool {
    if n < 0 {
        return false
    }
    for a in &d.nodes[n].attrs {
        if text(d, a.name) == name {
            return true
        }
    }
    return false
}

pub fun attr_f(d: &Doc, n: int, name: &string, fallback: f32 = 0) -> f32 {
    v := strings.parse_float(attr(d, n, name)) or return fallback
    return f32(v)
}

pub fun attr_i(d: &Doc, n: int, name: &string, fallback: int = 0) -> int {
    s := attr(d, n, name)
    switch result_value in strings.parse_int(s) {
    case fail:
        e := result_value

        f := strings.parse_float(s) or return fallback
        return int(f)

    case ok:
        v := result_value

        return v
    }
}

// Update an attribute in place or append it if missing.
pub fun set_attr(d: *Doc, n: int, name: &string, value: &string) {
    for i in 0..d.nodes[n].attrs.len {
        if text(d, d.nodes[n].attrs[i].name) == name {
            if text(d, d.nodes[n].attrs[i].value) != value {
                v := keep(*d, value.clone())
                d.nodes[n].attrs[i].value = v
                d.nodes[n].attrs[i].raw_ok = false
                d.nodes[n].raw_ok = false
                d.changes += 1
            }
            return
        }
    }
    d.changes += 1
    d.nodes[n].raw_ok = false
    an := keep(*d, name.clone())
    av := keep(*d, value.clone())
    d.nodes[n].attrs.push({name: an, value: av})
}

// Find the first child element with this tag or return -1.
pub fun remove_attr(d: *Doc, n: int, key: &string) {
    for i in 0..d.nodes[n].attrs.len {
        if text(d, d.nodes[n].attrs[i].name) == key {
            d.nodes[n].attrs.remove(i)
            d.nodes[n].raw_ok = false
            d.changes += 1
            return
        }
    }
}

pub fun child(d: &Doc, n: int, name: &string) -> int {
    if n < 0 {
        return -1
    }
    for c in &d.nodes[n].children {
        if d.nodes[c].kind == Kind.Element && text(d, d.nodes[c].name) == name {
            return c
        }
    }
    return -1
}

// Element name.
pub fun name(d: &Doc, n: int) -> &string {
    if n < 0 || n >= d.nodes.len {
        return ""
    }
    return text(d, d.nodes[n].name)
}

// Concatenate the element's Text and CData content.
pub fun node_text(d: &Doc, n: int) -> string {
    if n < 0 {
        return ""
    }
    out: string
    for c in &d.nodes[n].children {
        k := d.nodes[c].kind
        if k == Kind.Text || k == Kind.CData {
            out.push(text(d, d.nodes[c].text))
        }
    }
    return out
}

// Preserve mixed XML content exactly by skipping automatic indentation.
pub fun append_text(d: *Doc, parent: int, value: &string) -> int {
    t := new_node(*d, Kind.Text, {}, parent)
    d.nodes[t].text = keep(*d, value.clone())
    d.nodes[parent].children.push(t)
    d.changes += 1
    return t
}

pub fun append_element(d: *Doc, parent: int, tag: &string) -> int {
    n := new_node(*d, Kind.Element, keep(*d, tag.clone()), parent)
    d.nodes[parent].children.push(n)
    d.changes += 1
    return n
}

pub fun set_text(d: *Doc, n: int, value: &string) {
    d.changes += 1
    for i in 0..d.nodes[n].children.len {
        child := d.nodes[n].children[i]
        d.nodes[child].parent = -1
    }
    d.nodes[n].children.clear()
    if value.len == 0 {
        return
    }
    t := new_node(*d, Kind.Text, {}, n)
    v := keep(*d, value.clone())
    d.nodes[t].text = v
    d.nodes[n].children.push(t)
}

// Append a child to parent with a newline and indentation
// matching its neighbor, as QElectroTech would.
pub fun add_element(d: *Doc, parent: int, tag: &string) -> int {
    kids := d.nodes[parent].children.len
    // Whitespace in mixed content is significant. Avoid inferring indentation
    // from text or moving the final text node past the new tag.
    for i in 0..kids {
        child := d.nodes[parent].children[i]
        kind := d.nodes[child].kind
        if kind == Kind.CData || (kind == Kind.Text && !only_space(text(d, d.nodes[child].text))) {
            return append_element(*d, parent, tag)
        }
    }
    indent: string
    if kids >= 2 && d.nodes[d.nodes[parent].children[0]].kind == Kind.Text {
        indent.push(text(d, d.nodes[d.nodes[parent].children[0]].text))
    } else {
        indent.push("\n")
        p := parent
        for p >= 0 {
            indent.push("    ")
            p = d.nodes[p].parent
        }
    }
    closing: string
    last := kids > 0 ? d.nodes[parent].children[kids - 1] : -1
    if last >= 0 && d.nodes[last].kind == Kind.Text {
        closing.push(text(d, d.nodes[last].text))
        _ = d.nodes[parent].children.pop()
    } else {
        closing.push("\n")
        p := d.nodes[parent].parent
        for p >= 0 {
            closing.push("    ")
            p = d.nodes[p].parent
        }
    }
    ws := new_node(*d, Kind.Text, {}, parent)
    wt := keep(*d, &indent)
    d.nodes[ws].text = wt
    d.nodes[parent].children.push(ws)
    n := append_element(*d, parent, tag)
    tail := new_node(*d, Kind.Text, {}, parent)
    tt := keep(*d, &closing)
    d.nodes[tail].text = tt
    d.nodes[parent].children.push(tail)
    return n
}

// Return matching descendants of n at any depth in document order.
pub fun find_all(d: &Doc, n: int, tag: &string, out: *list[int]) {
    for c in &d.nodes[n].children {
        if d.nodes[c].kind != Kind.Element {
            continue
        }
        if text(d, d.nodes[c].name) == tag {
            out.push(c)
        }
        find_all(d, c, tag, *out)
    }
}

// Import a subtree from another document. Each Span belongs to its own Doc,
// so move the text into the destination document's storage. The caller
// chooses where to insert the returned node in its parent's children.
pub fun copy_node(d: *Doc, src: &Doc, n: int, parent: int) -> int {
    tag := keep(*d, name(src, n).clone())
    out := new_node(*d, src.nodes[n].kind, tag, parent)
    d.nodes[out].text = keep(*d, text(src, src.nodes[n].text).clone())
    d.nodes[out].paired = src.nodes[n].paired
    for a in &src.nodes[n].attrs {
        an := keep(*d, text(src, a.name).clone())
        av := keep(*d, text(src, a.value).clone())
        raw := keep(*d, text(src, a.raw).clone())
        lead := keep(*d, text(src, a.lead).clone())
        d.nodes[out].attrs.push({name: an, value: av, raw: raw, raw_ok: a.raw_ok, lead: lead, quote: a.quote})
    }
    d.nodes[out].close_raw = keep(*d, text(src, src.nodes[n].close_raw).clone())
    d.nodes[out].tail = keep(*d, text(src, src.nodes[n].tail).clone())
    if src.nodes[n].raw_ok {
        d.nodes[out].raw = keep(*d, text(src, src.nodes[n].raw).clone())
        d.nodes[out].raw_ok = true
    }
    for c in &src.nodes[n].children {
        next := copy_node(*d, src, c, out)
        d.nodes[out].children.push(next)
    }
    return out
}

// Remove the node and a preceding whitespace-only Text node. Preserve meaningful text.
// Keep the node in Doc so other node IDs remain stable and undo can restore it.
pub struct Detached {
    pub node: int
    pub parent: int
    pub at: int
    pub whitespace: int
}

pub fun detach(d: *Doc, n: int) -> Detached {
    result: Detached = {node: n, parent: -1, at: -1, whitespace: -1}
    if n < 0 || n >= d.nodes.len {
        return result
    }
    parent := d.nodes[n].parent
    result.parent = parent
    if parent < 0 {
        return result
    }
    for i in 0..d.nodes[parent].children.len {
        if d.nodes[parent].children[i] != n {
            continue
        }
        result.at = i
        _ = d.nodes[parent].children.remove(i)
        d.nodes[n].parent = -1
        if i > 0 {
            prev := d.nodes[parent].children[i - 1]
            if d.nodes[prev].kind == Kind.Text && strings.trim(text(d, d.nodes[prev].text)) == "" {
                result.whitespace = prev
                result.at -= 1
                _ = d.nodes[parent].children.remove(i - 1)
                d.nodes[prev].parent = -1
            }
        }
        d.changes += 1
        return result
    }
    return result
}

// Insert a reference without copying the subtree.
pub fun insert_child(d: *Doc, parent: int, at: int, n: int) {
    d.nodes[parent].children.push(n)
    i := d.nodes[parent].children.len - 1
    for i > at {
        d.nodes[parent].children[i] = d.nodes[parent].children[i - 1]
        i -= 1
    }
    d.nodes[parent].children[at] = n
    d.nodes[n].parent = parent
    d.changes += 1
}

pub fun restore(d: *Doc, removed: &Detached) {
    if removed.at < 0 || removed.parent < 0 {
        return
    }
    at := removed.at
    if at > d.nodes[removed.parent].children.len {
        at = d.nodes[removed.parent].children.len
    }
    if removed.whitespace >= 0 {
        insert_child(*d, removed.parent, at, removed.whitespace)
        at += 1
    }
    insert_child(*d, removed.parent, at, removed.node)
}

// An explicitly paired empty node (QET properties must be <property></property>).
pub fun pair(d: *Doc, n: int) {
    if !d.nodes[n].paired {
        d.nodes[n].paired = true
        d.nodes[n].raw_ok = false
        d.changes += 1
    }
}

// Snapshot descriptors contain no application policy or external owners.

// Validate every stored span/link before a dev snapshot becomes an XML owner.
// Node order (including detached nodes) is retained for selections and drags.
fun dev_span(d: &Doc, s: &Span) -> bool {
    return s.from < 0 ? (-(i64(s.from) + 1) < i64(d.extra.len)) : (s.to >= s.from && s.to <= d.src.len)
}

pub fun dev_validate_optional(d: &Doc) -> void or string {
    if d.nodes.len == 0 {
        return ok
    }
    return dev_validate(d)
}

pub fun dev_validate(d: &Doc) -> void or string {
    if d.nodes.len == 0 || d.nodes.len > 2000000 || d.root < 0 || d.root >= d.nodes.len || d.nodes[d.root].kind != Kind.Element {
        return fail "dev snapshot: invalid XML root"
    }
    for n, node in &d.nodes {
        if node.parent < -1 || node.parent >= d.nodes.len || node.parent == n || !dev_span(d, node.name) || !dev_span(d, node.text) || !dev_span(d, node.raw) || !dev_span(d, node.close_raw) || !dev_span(d, node.tail) {
            return fail "dev snapshot: invalid XML span/parent"
        }
        for attr in &node.attrs {
            if !dev_span(d, attr.name) || !dev_span(d, attr.value) || !dev_span(d, attr.raw) || !dev_span(d, attr.lead) || (attr.quote != 0 && attr.quote != 34 && attr.quote != 39) {
                return fail "dev snapshot: invalid XML attribute"
            }
        }
        for child in &node.children {
            if child < 0 || child >= d.nodes.len || child == n || d.nodes[child].parent != n {
                return fail "dev snapshot: invalid XML child"
            }
        }
    }
    // Parent links strictly reduce depth in a valid forest. Detect cycles with
    // colors, once per node, without recursion through a corrupted tree.
    colors: list[u8]
    colors.reserve(d.nodes.len)
    depths: list[u16]
    depths.reserve(d.nodes.len)
    for _ in 0..d.nodes.len {
        colors.push(0)
        depths.push(0)
    }
    for first in 0..d.nodes.len {
        at := first
        chain := 0
        for at >= 0 && colors[at] == 0 {
            colors[at] = 1
            at = d.nodes[at].parent
            chain += 1
        }
        if at >= 0 && colors[at] == 1 {
            return fail "dev snapshot: XML parent cycle"
        }
        depth := at < 0 ? 0 : int(depths[at])
        // Parsed elements are at most 1024 deep, with one text/comment child.
        // Reject deeper snapshots before exposing them to recursive tree APIs.
        if chain > 1025 - depth {
            return fail "dev snapshot: XML depth limit exceeded"
        }
        depth += chain
        at = first
        for at >= 0 && colors[at] == 1 {
            colors[at] = 2
            depths[at] = u16(depth)
            depth -= 1
            at = d.nodes[at].parent
        }
    }
    for n in &d.top {
        if n < 0 || n >= d.nodes.len || d.nodes[n].parent != -1 {
            return fail "dev snapshot: invalid XML top node"
        }
    }
    return ok
}

// Public CPU snapshot data is distinct from runtime owners and their private fields.
pub struct DevSpan {
    pub from: int
    pub to: int
}

pub fun dev_capture_span(value: &Span) -> DevSpan {
    result: DevSpan
    result.from = value.from.clone()
    result.to = value.to.clone()
    return result
}

pub fun dev_restore_span(value: &DevSpan) -> Span {
    result: Span
    result.from = value.from.clone()
    result.to = value.to.clone()
    return result
}

pub struct DevAttr {
    pub name: DevSpan
    pub value: DevSpan
    pub raw: DevSpan
    pub raw_ok: bool
    pub lead: DevSpan
    pub quote: u8
}

pub fun dev_capture_attr(value: &Attr) -> DevAttr {
    result: DevAttr
    result.name = dev_capture_span(value.name)
    result.value = dev_capture_span(value.value)
    result.raw = dev_capture_span(value.raw)
    result.raw_ok = value.raw_ok.clone()
    result.lead = dev_capture_span(value.lead)
    result.quote = value.quote
    return result
}

pub fun dev_restore_attr(value: &DevAttr) -> Attr {
    result: Attr
    result.name = dev_restore_span(value.name)
    result.value = dev_restore_span(value.value)
    result.raw = dev_restore_span(value.raw)
    result.raw_ok = value.raw_ok.clone()
    result.lead = dev_restore_span(value.lead)
    result.quote = value.quote
    return result
}

pub struct DevNode {
    pub kind: Kind
    pub name: DevSpan
    pub text: DevSpan
    pub raw: DevSpan
    pub raw_ok: bool
    pub attrs: list[DevAttr]
    pub children: list[int]
    pub parent: int
    pub paired: bool
    pub close_raw, tail: DevSpan
}

pub fun dev_capture_node(value: &Node) -> DevNode {
    result: DevNode
    result.kind = value.kind.clone()
    result.name = dev_capture_span(value.name)
    result.text = dev_capture_span(value.text)
    result.raw = dev_capture_span(value.raw)
    result.raw_ok = value.raw_ok.clone()
    for item in &value.attrs {
        result.attrs.push(dev_capture_attr(item))
    }
    result.children = value.children.clone()
    result.parent = value.parent.clone()
    result.paired = value.paired.clone()
    result.close_raw = dev_capture_span(value.close_raw)
    result.tail = dev_capture_span(value.tail)
    return result
}

pub fun dev_restore_node(value: &DevNode) -> Node {
    result: Node
    result.kind = value.kind.clone()
    result.name = dev_restore_span(value.name)
    result.text = dev_restore_span(value.text)
    result.raw = dev_restore_span(value.raw)
    result.raw_ok = value.raw_ok.clone()
    for item in &value.attrs {
        result.attrs.push(dev_restore_attr(item))
    }
    result.children = value.children.clone()
    result.parent = value.parent.clone()
    result.paired = value.paired.clone()
    result.close_raw = dev_restore_span(value.close_raw)
    result.tail = dev_restore_span(value.tail)
    return result
}

pub struct DevDoc {
    pub src: string
    pub bom: bool
    pub extra: list[string]
    pub nodes: list[DevNode]
    pub top: list[int]
    pub root: int
    pub changes: int
}

pub fun dev_capture_doc(value: &Doc) -> DevDoc {
    result: DevDoc
    result.src = value.src.clone()
    result.bom = value.bom
    result.extra = value.extra.clone()
    for item in &value.nodes {
        result.nodes.push(dev_capture_node(item))
    }
    result.top = value.top.clone()
    result.root = value.root.clone()
    result.changes = value.changes.clone()
    return result
}

fun dev_restore_doc_unchecked(value: &DevDoc) -> Doc {
    result: Doc
    result.src = value.src.clone()
    result.bom = value.bom
    result.extra = value.extra.clone()
    for item in &value.nodes {
        result.nodes.push(dev_restore_node(item))
    }
    result.top = value.top.clone()
    result.root = value.root.clone()
    result.changes = value.changes.clone()
    return result
}

// Validate a snapshot before exposing an XML owner to another package.
pub fun dev_restore_doc(value: &DevDoc) -> Doc {
    result := dev_restore_doc_unchecked(value)
    switch failure in dev_validate_optional(&result) {
    case fail:

        panic("invalid XML snapshot: {failure}")

    case ok:
    }

    return result
}

pub fun dev_validate_snapshot(value: &DevDoc) -> void or string {
    restored := dev_restore_doc_unchecked(value)
    return dev_validate_optional(&restored)
}
