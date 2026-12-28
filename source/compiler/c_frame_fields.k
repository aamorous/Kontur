// A task step keeps only declarations that have to survive suspension.
// A local declared in an uninterrupted part stays local to the step.
cg_frame_fields: map[string, bool]
cg_frame_temps: map[int, bool]

fun cg_temp(id: int) -> string {
    frame := cg.frame
    plain := cg.frame_plain != 0
    if kc_task_temp_record(frame, plain) {
        cg_frame_temps[id] = true
    }
    if kc_task_temp_persistent(frame, plain, frame && plain && cg_frame_temps.has(id)) {
        return "fr->_t{id}"
    }
    return "_t{id}"
}

fun cg_frame_name(ch: u8) -> bool = sh_alpha(ch) || digit(ch) || ch == '_'

fun cg_frame_space(s: &string, start: int) -> int {
    i := start
    for i < s.len && s[i] == ' ' {
        i += 1
    }
    return i
}

// Find the next top-level separator, skipping strings and aggregate literals.
fun cg_initializer_end(s: &string, start: int) -> int {
    i := start
    depth := 0
    for i < s.len {
        ch := s[i]
        if depth == 0 && (ch == ',' || ch == ';') {
            return i
        }
        if ch == '(' || ch == '{' || ch == '[' {
            depth += 1
        } else if ch == ')' || ch == '}' || ch == ']' {
            depth -= 1
        } else if ch == 34 || ch == 39 {
            i += 1
            for i < s.len && s[i] != ch {
                if s[i] == 92 && i + 1 < s.len {
                    i += 1
                }
                i += 1
            }
        }
        if i < s.len {
            i += 1
        }
    }
    return i
}

fun cg_frame_type(s: &string, start: int) -> int {
    i := start
    letter := false
    for i < s.len {
        if s[i] == 'f' && kf_prefix(s, i, "fr->") {
            if !letter || i == start || (s[i - 1] != ' ' && s[i - 1] != '*') {
                return 0
            }
            return i
        }
        if sh_alpha(s[i]) {
            letter = true
        } else if s[i] != ' ' && s[i] != '*' && s[i] != '_' && !digit(s[i]) {
            return 0
        }
        i += 1
    }
    return 0
}

fun cg_frame_decl(s: &string) -> string {
    start := 0
    for start < s.len && (s[start] == 9 || s[start] == ' ') {
        start += 1
    }
    counted := kf_prefix(s, start, "for (")
    type_start := counted ? start + 5 : start
    i := cg_frame_type(s, type_start)
    if i == 0 {
        return s.clone()
    }
    last := i
    for last > type_start && s[last - 1] == ' ' {
        last -= 1
    }
    t := &s[type_start..last]
    for word in & {"return", "else", "case", "goto", "do", "sizeof"} {
        if t == word || (t.len > word.len && t[word.len] == ' ' && kf_prefix(t, 0, word)) {
            return s.clone()
        }
    }
    gap := t[t.len - 1] == '*' ? "" : " "
    locals, assignments: string
    for {
        member := kf_prefix(s, i, "fr->")
        if member {
            i += 4
        }
        begin := i
        for i < s.len && cg_frame_name(s[i]) {
            i += 1
        }
        name := &s[begin..i]
        begin = i
        if i < s.len && s[i] == '[' {
            for i < s.len && s[i] != ']' {
                i += 1
            }
            if i < s.len {
                i += 1
            }
        }
        dims := &s[begin..i]
        if !member {
            locals.push("{t}{gap}{name}{dims};\n")
            for _ in 0..cg.indent {
                locals.push("\t")
            }
        } else if !cg_frame_fields.has(name) {
            cg_frame_fields[name] = true
            cp_put(cg.fields, "\t{t}{gap}{name}{dims};\n")
        }
        i = cg_frame_space(s, i)
        if i < s.len && s[i] == '=' {
            begin = cg_frame_space(s, i + 1)
            i = cg_initializer_end(s, begin)
            value := &s[begin..i]
            if assignments.len != 0 {
                assignments.push(", ")
            }
            if !member {
                assignments.push("{name} = {value}")
            } else if value == "{{0}}" && dims.len > 0 {
                assignments.push("memset(fr->{name}, 0, sizeof fr->{name})")
            } else if value == "{{0}}" {
                assignments.push("fr->{name} = ({t}){{0}}")
            } else {
                assignments.push("fr->{name} = {value}")
            }
        }
        i = cg_frame_space(s, i)
        if !kf_prefix(s, i, ", fr->") && !(counted && kf_prefix(s, i, ", ") && i + 2 < s.len && (sh_alpha(s[i + 2]) || s[i + 2] == '_')) {
            break
        }
        i += 2
    }
    if i < s.len && s[i] == ';' && assignments.len == 0 && !counted {
        return ""
    }
    return "{s[..start]}{locals}{s[start..type_start]}{assignments}{s[i..]}"
}

