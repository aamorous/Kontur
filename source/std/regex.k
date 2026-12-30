// std:regex finds, tests, replaces and splits text with regular expressions.
//   r := regex.compile("(\\d+)-(\\d+)")?
//   if m := regex.find(&r, "code 12-34") { fmt.println("{m.groups[1]} and {m.groups[2]}") }
//   t := regex.replace(&r, "1-2, 3-4", "$2-$1")  // 2-1, 4-3
// For a fixed pattern, matching takes linear time in the input length without backtracking.
// Match UTF-8 code points. A dot matches one code point. [а-яё] matches lowercase Russian letters.
//   abc  .  [abc] [^a-z] [а-яё]   \d \w \s \D \W \S   \. \\ \n \t \r
//   ^ $ (start and end of text)   \b \B (word boundary and its inverse)
//   (capture)  (?:noncapturing group)  a|b
//   * + ? {n} {n,} {n,m} repeat a pattern. Append ? for lazy matching, as in *? +? ?? {n,m}?
//   A leading (?i) ignores case, including for Russian letters.
// \w includes Latin letters, digits, underscores and Russian letters.
package regex

import "std:strings"
import "std:temp"

pub struct Regex {
    pattern: string
    groups: int                         // number of capturing groups, excluding group zero (the entire match)
    icase: bool
    ascii_repeat: Span?                 // capture-free greedy repetition of one ASCII range
    prog: list[Inst]                    // search anywhere in the text
    whole: list[Inst]                   // match the entire text
    classes: list[Class]
}

pub struct Match {
    pub start: int                          // byte offset of the match
    pub end: int                            // byte offset just after the match
    pub text: string                           // matched text
    pub groups: list[string]                   // [0] is the entire match. Later entries hold captured groups, with "" for an unmatched group.
}

// Compile a pattern or report a syntax error.
pub fun compile(pattern: &string) -> Regex or string {
    p: Parser
    for c in &pattern {
        p.rs.push(c)
    }
    if p.rs.len >= 4 && p.rs[0] == '(' && p.rs[1] == '?' && p.rs[2] == 'i' && p.rs[3] == ')' {
        p.icase = true
        p.at = 4
    }
    switch result_value in alt(*p) {
    case fail:
        e := result_value

        return fail "regex «{pattern}»: {e}"

    case ok:
        n := result_value
        if p.at < p.rs.len {
            return fail "regex «{pattern}»: «)» без «(»"
        }
        r: Regex = {pattern: (pattern).clone(), groups: p.groups, icase: p.icase}
        r.classes = p.classes.take()
        if r.groups == 0 && !r.icase {
            part switch rep in n {
            case Rep:
                if rep.min == 1 && rep.max == -1 && rep.greedy {
                    r.ascii_repeat = ascii_atom(rep.x, r.classes)
                }
            }
        }
        r.prog.push({op: Save, x: 0})
        emit(*r.prog, &n)
        r.prog.push({op: Save, x: 1})
        r.prog.push({op: Done})
        r.whole.push({op: Save, x: 0})
        r.whole.push({op: Begin})
        emit(*r.whole, &n)
        r.whole.push({op: End})
        r.whole.push({op: Save, x: 1})
        r.whole.push({op: Done})
        return ok r
    }
}

// The leftmost match, or none.
pub fun find(r: &Regex, s: &string) -> Match? {
    vm: Vm
    if !search(r, s, 0, *vm) {
        return none
    }
    return match_of(r, vm.found, s)
}

// All nonoverlapping matches from left to right.
pub fun find_all(r: &Regex, s: &string) -> list[Match] {
    out: list[Match]
    vm: Vm
    it: Matches
    for {
        m := find_next(r, s, *it, *vm) or break
        out.push(m)
    }
    return out
}

// Iterate without building a list using for m in regex.each(&r, &text) { ... }.
// The loop creates a Matches cursor automatically. To resume later, declare
// it: regex.Matches and call regex.each(&r, &text, *it) explicitly.
pub struct Matches {
    from: int
    done: bool
}

pub fun each(r: &Regex, s: &string, it: *Matches) -> Match? {
    vm: Vm
    return find_next(r, s, *it, *vm)
}

fun find_next(r: &Regex, s: &string, it: *Matches, vm: *Vm) -> Match? {
    if it.done || it.from > s.len {
        return none
    }
    if !search(r, s, it.from, *vm) {
        it.done = true
        return none
    }
    m := match_of(r, vm.found, s)
    it.from = vm.found[1]
    if vm.found[1] == vm.found[0] {                                 // Advance by one code point after an empty match.
        _, n := rune_at(s, it.from)
        it.from += n
    }
    return m
}

// Check for a match anywhere in the text.
pub fun has(r: &Regex, s: &string) -> bool {
    vm: Vm
    return search(r, s, 0, *vm)
}

// Check whether the whole string matches.
pub fun full(r: &Regex, s: &string) -> bool {
    vm: Vm
    return run(r, r.whole, s, 0, *vm)
}

// Replace each match with the replacement text. Use $0 for the entire match, $1..$9 for groups and $$ for $.
pub fun replace(r: &Regex, s: &string, with: &string) -> string {
    out: string
    vm: Vm
    expand := false
    for c in &with {
        if c == '$' {
            expand = true
            break
        }
    }
    last := 0
    from := 0
    for from <= s.len && search(r, s, from, *vm) {
        from = vm.found[1]
        if vm.found[1] == vm.found[0] {
            _, n := rune_at(s, from)
            from += n
        }
        out.push(s[last..vm.found[0]])
        last = vm.found[1]
        if !expand {
            out.push(with)
            continue
        }
        i := 0
        for i < with.len {
            c := with[i]
            if c == '$' && i + 1 < with.len && with[i + 1] == '$' {
                out.push("$")
                i += 2
            } else if c == '$' && i + 1 < with.len && with[i + 1] >= '0' && with[i + 1] <= '9' {
                g := int(with[i + 1] - '0')
                if g <= r.groups && vm.found[2 * g] >= 0 && vm.found[2 * g + 1] >= 0 {
                    out.push(s[vm.found[2 * g]..vm.found[2 * g + 1]])
                }
                i += 2
            } else {
                out.push(c)
                i += 1
            }
        }
    }
    out.push(s[last..s.len])
    return out
}

// Return the pieces of text between matches.
pub fun split(r: &Regex, s: &string) -> list[string] {
    parts: list[string]
    last := 0
    for m in &find_all(r, s) {
        if m.end == m.start && m.start == 0 {
            continue
        }
        parts.push((s[last..m.start]).clone())
        last = m.end
    }
    parts.push((s[last..s.len]).clone())
    return parts
}

// Escape literal text for use in a pattern. regex.escape("1.5$") yields 1\.5\$.
pub fun escape(s: &string) -> string {
    out := ("").clone()
    for c in &s {
        if is_special(c) {
            out.push("\\")
        }
        out.push(c)
    }
    return (out).clone()
}

// Implementation

enum Op {
    Char
    Any
    Set
    Split
    Jump
    Save
    Done
    Begin
    End
    Word
    NotWord
}

struct Inst {
    op: Op
    c: rune
    x: int                              // Split's preferred path, Jump target, Set class or Save slot
    y: int                              // Split's second path
}

struct Span {
    lo: rune
    hi: rune
}

struct Class {
    neg: bool
    spans: list[Span]
}

// pattern tree
struct Lit {
    c: rune
}

pub struct Dot {}

pub struct Cls {
    id: int
}

pub struct Mark {
    op: Op
}

pub struct Seq {
    items: list[Node]
}

pub struct Alt {
    items: list[Node]
}

pub struct Rep {
    x: box[Node]
    min: int
    max: int                            // -1 means unbounded
    greedy: bool
}

struct Grp {
    x: box[Node]
    idx: int                            // -1 means noncapturing
}

union Node {
    Lit
    Dot
    Cls
    Mark
    Seq
    Alt
    Rep
    Grp
}

struct Parser {
    rs: list[rune]
    at: int
    groups: int
    icase: bool
    classes: list[Class]
}

fun peek(p: &Parser) -> rune {
    if p.at >= p.rs.len {
        return -1
    }
    return p.rs[p.at]
}

fun alt(p: *Parser) -> Node or string {
    first := seq(*p)?
    if peek(p) != '|' {
        return ok first
    }
    a: Alt
    a.items.push(first)
    for peek(p) == '|' {
        p.at += 1
        n := seq(*p)?
        a.items.push(n)
    }
    return ok a
}

fun seq(p: *Parser) -> Node or string {
    s: Seq
    for p.at < p.rs.len && p.rs[p.at] != '|' && p.rs[p.at] != ')' {
        a := atom(*p)?
        n := repeat(*p, a)?
        s.items.push(n)
    }
    // A singleton sequence emits exactly its child. Keep the actual node
    // visible to compile() so a lone greedy repetition can use ASCII search.
    if s.items.len == 1 {
        if single := s.items.pop() {
            return ok single
        }
    }
    return ok s
}

// An atom followed by a repetition such as * + ? or {n,m}. A trailing ? makes it lazy.
fun repeat(p: *Parser, a: Node) -> Node or string {
    c := peek(p)
    min := 0
    max := -1
    if c == '*' {
        p.at += 1
    } else if c == '+' {
        min = 1
        p.at += 1
    } else if c == '?' {
        max = 1
        p.at += 1
    } else if c == '{' && counts(p) {
        p.at += 1
        min = number(*p)
        max = min
        if peek(p) == ',' {
            p.at += 1
            max = peek(p) == '}' ? -1 : number(*p)
        }
        p.at += 1
        if max >= 0 && max < min {
            return fail "{{{min},{max}}} — меньше, чем {min}"
        }
        if min > 1000 || max > 1000 {
            return fail "повторов больше 1000"
        }
    } else {
        return ok a
    }
    greedy := true
    if peek(p) == '?' {
        greedy = false
        p.at += 1
    }
    d := peek(p)
    if d == '*' || d == '+' || d == '?' {
        return fail "повтор повтора: «{d}» после «{c}»"
    }
    return ok Rep{x: box(a), min: min, max: max, greedy: greedy}
}

// Parse {n}, {n,} or {n,m} as a repetition. Otherwise treat the opening brace literally.
fun counts(p: &Parser) -> bool {
    i := p.at + 1
    digits := 0
    for i < p.rs.len && p.rs[i] >= '0' && p.rs[i] <= '9' {
        i += 1
        digits += 1
    }
    if digits == 0 {
        return false
    }
    if i < p.rs.len && p.rs[i] == ',' {
        i += 1
        for i < p.rs.len && p.rs[i] >= '0' && p.rs[i] <= '9' {
            i += 1
        }
    }
    return i < p.rs.len && p.rs[i] == '}'
}

fun number(p: *Parser) -> int {
    n := 0
    for p.at < p.rs.len && p.rs[p.at] >= '0' && p.rs[p.at] <= '9' {
        n = n * 10 + int(p.rs[p.at] - '0')
        p.at += 1
    }
    return n
}

fun atom(p: *Parser) -> Node or string {
    c := p.rs[p.at]
    p.at += 1
    switch c {
    case '.':
        return ok Dot{}
    case '^':
        return ok Mark{op: Begin}
    case '$':
        return ok Mark{op: End}
    case '[':
        return class(*p)
    case '\\':
        return escaped(*p)
    case '*', '+', '?':
        return fail "«{c}» — повторять нечего"
    case '(':
        idx := -1
        if peek(p) == '?' {
            if p.at + 1 >= p.rs.len || p.rs[p.at + 1] != ':' {
                return fail "(? — только (?:...) и (?i) в начале"
            }
            p.at += 2
        } else {
            p.groups += 1
            idx = p.groups
        }
        n := alt(*p)?
        if peek(p) != ')' {
            return fail "нет «)»"
        }
        p.at += 1
        return ok Grp{x: box(n), idx: idx}
    }
    return ok Lit{c: p.icase ? strings.lower_rune(c) : c}
}

fun escaped(p: *Parser) -> Node or string {
    if p.at >= p.rs.len {
        return fail "«\\» в конце"
    }
    e := p.rs[p.at]
    p.at += 1
    switch e {
    case 'b':
        return ok Mark{op: Word}
    case 'B':
        return ok Mark{op: NotWord}
    case 'd', 'w', 's', 'D', 'W', 'S':
        cl: Class
        named(*cl, e)
        p.classes.push(cl)
        return ok Cls{id: p.classes.len - 1}
    }
    c := plain(e)
    return ok Lit{c: p.icase ? strings.lower_rune(c) : c}
}

// [abc] [^a-z] [\d_]
fun class(p: *Parser) -> Node or string {
    cl: Class
    if peek(p) == '^' {
        cl.neg = true
        p.at += 1
    }
    first := true
    for {
        if p.at >= p.rs.len {
            return fail "нет «]»"
        }
        c := p.rs[p.at]
        p.at += 1
        if c == ']' && !first {
            break
        }
        first = false
        lo := c
        if c == '\\' {
            if p.at >= p.rs.len {
                return fail "нет «]»"
            }
            e := p.rs[p.at]
            p.at += 1
            if e == 'd' || e == 'w' || e == 's' {
                named(*cl, e)
                continue
            }
            if e == 'D' || e == 'W' || e == 'S' {
                return fail "\\{e} внутри [...] нельзя: [^...]"
            }
            lo = plain(e)
        }
        hi := lo
        if peek(p) == '-' && p.at + 1 < p.rs.len && p.rs[p.at + 1] != ']' {
            p.at += 1
            hi = p.rs[p.at]
            p.at += 1
            if hi == '\\' && p.at < p.rs.len {
                hi = plain(p.rs[p.at])
                p.at += 1
            }
            if hi < lo {
                return fail "[{lo}-{hi}] — наоборот: [{hi}-{lo}]"
            }
        }
        cl.spans.push({lo: lo, hi: hi})
    }
    p.classes.push(cl)
    return ok Cls{id: p.classes.len - 1}
}

// \d \w \s and their complements \D \W \S
fun named(cl: *Class, e: &rune) {
    if e == 'D' || e == 'W' || e == 'S' {
        cl.neg = true
    }
    if e == 'd' || e == 'D' {
        cl.spans.push({lo: '0', hi: '9'})
    } else if e == 'w' || e == 'W' {
        cl.spans.push({lo: '0', hi: '9'})
        cl.spans.push({lo: 'A', hi: 'Z'})
        cl.spans.push({lo: 'a', hi: 'z'})
        cl.spans.push({lo: '_', hi: '_'})
        cl.spans.push({lo: 'А', hi: 'я'})
        cl.spans.push({lo: 'Ё', hi: 'Ё'})
        cl.spans.push({lo: 'ё', hi: 'ё'})
    } else {
        cl.spans.push({lo: ' ', hi: ' '})
        cl.spans.push({lo: '\t', hi: '\r'})                // \t \n \v \f \r
    }
}

// \n \t \r expand to control characters. Other escapes give literals such as \. \\ \(.
fun plain(e: &rune) -> rune {
    switch e {
    case 'n':
        return '\n'
    case 't':
        return '\t'
    case 'r':
        return '\r'
    case 'f':
        return 12
    case 'v':
        return 11
    }
    return e
}

fun is_special(c: &rune) -> bool {
    switch c {
    case '.', '^', '$', '*', '+', '?', '(', ')', '[', ']', '{', '}', '|', '\\':
        return true
    }
    return false
}

// Compile the tree to instructions.
fun emit(prog: *list[Inst], n: &Node) {
    switch x in n {
    case Lit:
        prog.push({op: Char, c: x.c})
    case Dot:
        prog.push({op: Any})
    case Cls:
        prog.push({op: Set, x: x.id})
    case Mark:
        prog.push({op: x.op})
    case Seq:
        for it in &x.items {
            emit(*prog, it)
        }
    case Alt:
        // Try a first and jump to the end on success. Otherwise try b and the remaining alternatives.
        jumps: list[int]
        for i in 0..x.items.len {
            if i + 1 < x.items.len {
                sp := prog.len
                prog.push({op: Split, x: sp + 1})
                emit(*prog, x.items[i])
                jumps.push(prog.len)
                prog.push({op: Jump})
                prog[sp].y = prog.len
            } else {
                emit(*prog, x.items[i])
            }
        }
        for j in &jumps {
            prog[j].x = prog.len
        }
    case Grp:
        if x.idx >= 0 {
            prog.push({op: Save, x: 2 * x.idx})
        }
        emit(*prog, x.x)
        if x.idx >= 0 {
            prog.push({op: Save, x: 2 * x.idx + 1})
        }
    case Rep:
        for i in 0..x.min {
            emit(*prog, x.x)
        }
        if x.max < 0 {
            // Split between another iteration and the exit, then jump back after x.
            l := prog.len
            prog.push({op: Split})
            emit(*prog, x.x)
            prog.push({op: Jump, x: l})
            out := prog.len
            prog[l].x = x.greedy ? l + 1 : out
            prog[l].y = x.greedy ? out : l + 1
        } else {
            // Allow at most max - min further iterations, each with a choice to stop.
            outs: list[int]
            for i in x.min..x.max {
                l := prog.len
                prog.push({op: Split})
                outs.push(l)
                emit(*prog, x.x)
            }
            end := prog.len
            for l in &outs {
                prog[l].x = x.greedy ? l + 1 : end
                prog[l].y = x.greedy ? end : l + 1
            }
        }
    }
}

@safe extern fun k_str_next_rune(s: &string, at: *int) -> rune

// Decode a UTF-8 code point at byte i in place and return its width in bytes.
// Treat invalid input as a single byte. Past the end, return 0 and width 1.
fun rune_at(s: &string, i: int) -> rune, int {
    if i < 0 || i >= s.len {
        return 0, 1
    }
    at := i
    ch := k_str_next_rune(s, *at)
    return rune(ch), at - i
}

// Code point immediately before byte i.
fun rune_before(s: &string, i: int) -> rune {
    j := i - 1
    for j > 0 && i - j < 4 && (s[j] & 0xC0) == 0x80 {
        j -= 1
    }
    c, n := rune_at(s, j)
    return j + n == i ? c : rune(s[i - 1])
}

struct Thread {
    pc: int
    a: int                              // Byte offsets of the whole match. A missing offset is -1.
    b: int
    caps: list[int]                     // Offsets for groups 1 and up. Leave this empty when there are no captures.
}

// Reuse thread lists and visited marks across searches. find_all and replace
// allocate this state once per input string.
struct Vm {
    cur: list[Thread]
    next: list[Thread]
    mark: list[int]
    gen: int
    found: list[int]                    // Slots 0 and 1 bound the entire match. Subsequent pairs bound captures. A missing offset is -1.
}

fun ascii_atom(n: &Node, classes: &list[Class]) -> Span? {
    part switch atom in n {
    case Lit:
        if atom.c >= 0 && atom.c < 128 {
            return Span{lo: atom.c, hi: atom.c}
        }
    case Cls:
        cl := &classes[atom.id]
        if !cl.neg && cl.spans.len == 1 && cl.spans[0].lo >= 0 && cl.spans[0].hi < 128 {
            return cl.spans[0]
        }
    }
    return none
}

fun search(r: &Regex, s: &string, from: int, vm: *Vm) -> bool {
    span := r.ascii_repeat or return run(r, r.prog, s, from, *vm)
    // ASCII bytes cannot occur inside a multibyte rune. Malformed UTF-8
    // consumes one byte at a time, so the same scan works for arbitrary data.
    start := from
    for start < s.len {
        c := rune(s[start])
        if c >= span.lo && c <= span.hi {
            end := start + 1
            for end < s.len {
                next := rune(s[end])
                if next < span.lo || next > span.hi {
                    break
                }
                end += 1
            }
            vm.found.clear()
            vm.found.push(start)
            vm.found.push(end)
            return true
        }
        start += 1
    }
    return false
}

// The Pike VM advances all paths one code point at a time. Earlier threads have priority.
// When a thread reaches Done, record it in vm.found and discard lower-priority paths.
fun run(r: &Regex, prog: &list[Inst], s: &string, from: int, vm: *Vm) -> bool {
    ncap := 2 * r.groups
    if vm.mark.len != prog.len {
        vm.mark.clear()
        for i in 0..prog.len {
            vm.mark.push(-1)
        }
    }
    vm.cur.clear()
    vm.next.clear()
    vm.gen += 2                         // The previous search may have marked gen + 1 too.
    found := false
    i := from
    // When a pattern starts with a literal or character class and no threads are active,
    // skip impossible starting positions without creating threads.
    first := prog.len > 1 && prog[0].op == Save && (prog[1].op == Char || prog[1].op == Set) ? 1 : -1
    for {
        if !found && vm.cur.len == 0 && first > 0 {
            for i < s.len {
                c, n := rune_at(s, i)
                if step_ok(r, prog[first], c) {
                    break
                }
                i += n
            }
        }
        if !found {
            // If nothing has matched, consider this position as a lower-priority starting point.
            caps: list[int]
            for k in 0..ncap {
                caps.push(-1)
            }
            add(r, prog, *vm.cur, *vm.mark, vm.gen, 0, -1, -1, caps, i, s)
        }
        if vm.cur.len == 0 && (found || i >= s.len) {
            break
        }
        c, n := rune_at(s, i)
        for th in &vm.cur {
            inst := prog[th.pc]
            if inst.op == Done {
                vm.found.clear()
                vm.found.push(th.a)
                vm.found.push(th.b)
                for x in &th.caps {
                    vm.found.push(x)
                }
                found = true
                break
            }
            if i < s.len && step_ok(r, inst, c) {
                add(r, prog, *vm.next, *vm.mark, vm.gen + 1, th.pc + 1, th.a, th.b, th.caps.clone(), i + n, s)
            }
        }
        if i >= s.len {
            break
        }
        vm.gen += 1
        vm.cur.clear()
        spare := vm.cur.take()
        vm.cur = vm.next.take()
        vm.next = spare                 // Reuse the previous step's storage.
        i += n
    }
    return found
}

// Start at pc and follow transitions that consume no input (split, jump, save, ^, $, \b).
fun add(r: &Regex, prog: &list[Inst], l: *list[Thread], mark: *list[int], gen: int, pc: int, a: int, b: int, caps: list[int], i: int, s: &string) {
    if mark[pc] == gen {
        return
    }
    mark[pc] = gen
    inst := prog[pc]
    switch inst.op {
    case Jump:
        add(r, prog, *l, *mark, gen, inst.x, a, b, caps, i, s)
    case Split:
        add(r, prog, *l, *mark, gen, inst.x, a, b, caps.clone(), i, s)
        add(r, prog, *l, *mark, gen, inst.y, a, b, caps, i, s)
    case Save:
        if inst.x == 0 {
            add(r, prog, *l, *mark, gen, pc + 1, i, b, caps, i, s)
        } else if inst.x == 1 {
            add(r, prog, *l, *mark, gen, pc + 1, a, i, caps, i, s)
        } else {
            caps[inst.x - 2] = i
            add(r, prog, *l, *mark, gen, pc + 1, a, b, caps, i, s)
        }
    case Begin:
        if i == 0 {
            add(r, prog, *l, *mark, gen, pc + 1, a, b, caps, i, s)
        }
    case End:
        if i == s.len {
            add(r, prog, *l, *mark, gen, pc + 1, a, b, caps, i, s)
        }
    case Word, NotWord:
        before := i > 0 && is_word(rune_before(s, i))
        c, _ := rune_at(s, i)
        after := i < s.len && is_word(c)
        if (before != after) == (inst.op == Word) {
            add(r, prog, *l, *mark, gen, pc + 1, a, b, caps, i, s)
        }
    default:
        l.push({pc: pc, a: a, b: b, caps: caps})
    }
}

fun step_ok(r: &Regex, inst: &Inst, c: &rune) -> bool {
    part switch inst.op {
    case Any:
        return c != '\n'
    case Char:
        return inst.c == c || (r.icase && inst.c == strings.lower_rune(c))
    case Set:
        return in_class(r.classes[inst.x], c, r.icase)
    }
    return false
}

fun in_class(cl: &Class, c: rune, icase: bool) -> bool {
    // Negate the union of both cases, never each spelling separately.
    other := c
    if icase {
        lower := strings.lower_rune(c)
        other = lower == c ? strings.upper_rune(c) : lower
    }
    for sp in &cl.spans {
        if (c >= sp.lo && c <= sp.hi) || (icase && other >= sp.lo && other <= sp.hi) {
            return !cl.neg
        }
    }
    return cl.neg
}

fun is_word(c: &rune) -> bool {
    return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || (c >= 'А' && c <= 'я') || c == 'Ё' || c == 'ё'
}

fun match_of(r: &Regex, caps: &list[int], s: &string) -> Match {
    m: Match = {start: caps[0], end: caps[1]}
    m.text = (s[m.start..m.end]).clone()
    if r.groups == 0 {
        m.groups = {m.text.clone()}
        return m
    }
    m.groups.reserve(r.groups + 1)
    for g in 0..r.groups + 1 {
        a := caps[2 * g]
        b := caps[2 * g + 1]
        if a < 0 || b < 0 {
            m.groups.push("")
        } else {
            m.groups.push((s[a..b]).clone())
        }
    }
    return m
}
