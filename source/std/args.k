// Schema-driven argv parsing. Pass argv without the program name. This parser
// never invokes a shell, expands environment variables, or reads response files.
package args

import "std:strings"

pub enum Kind {
    Bool,
    String,
    Int
}

pub struct Spec {
    pub name: string
    pub kind: Kind
    pub positional: bool
    pub required: bool
    pub repeated: bool
    pub help: string
}

pub struct Value {
    pub name: string
    pub kind: Kind
    pub text: string
    pub boolean: bool
    pub integer: int
}

pub struct Parsed {
    pub values: list[Value]
}

pub fun option(name: &string, kind: Kind = Kind.String, required: bool = false,
    repeated: bool = false, help: &string = "") -> Spec {
    return {
        name: name.clone(), kind: kind, required: required, repeated: repeated, help: help.clone()
    }
}

pub fun positional(name: &string, kind: Kind = Kind.String, required: bool = true,
    repeated: bool = false, help: &string = "") -> Spec {
    return {
        name: name.clone(), kind: kind, positional: true, required: required, repeated: repeated, help: help.clone()
    }
}

fun valid_name(name: &string) -> bool {
    if name.len == 0 {
        return false
    }
    for i in 0..name.len {
        b := name[i]
        letter := (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z')
        if !letter && (i == 0 || !((b >= '0' && b <= '9') || b == '_' || b == '-')) {
            return false
        }
    }
    return true
}

fun validate(specs: &list[Spec]) -> void or string {
    if specs.len > 256 {
        return fail "args: schema limit exceeded (256)"
    }
    optional := false
    repeated := false
    for i, spec in &specs {
        if !valid_name(spec.name) {
            return fail "args: invalid schema name '{spec.name}'"
        }
        for j in 0..i {
            if specs[j].name == spec.name {
                return fail "args: duplicate schema name '{spec.name}'"
            }
        }
        if spec.positional {
            if spec.kind == Kind.Bool {
                return fail "args: positional '{spec.name}' cannot be boolean"
            }
            if repeated {
                return fail "args: repeated positional must be last"
            }
            if optional && spec.required {
                return fail "args: required positional after optional positional"
            }
            if !spec.required {
                optional = true
            }
            if spec.repeated {
                repeated = true
            }
        }
    }
    return ok
}

fun make_value(spec: &Spec, text: &string) -> Value or string {
    value: Value = {name: spec.name.clone(), kind: spec.kind, text: text.clone()}
    if spec.kind == Kind.Bool {
        if text != "true" && text != "false" {
            return fail "args: --{spec.name} expects true or false"
        }
        value.boolean = text == "true"
    } else if spec.kind == Kind.Int {
        switch result_value in strings.parse_int(text) {
        case ok:
            number := result_value
            value.integer = number
        case fail:
            reason := result_value
            return fail "args: '{spec.name}' expects an integer: {reason}"
        }
    }
    return ok value
}

// Long options accept --name=value or --name value. Bool accepts --name and
// --name=true/false and never consumes the next argument. '--' ends option
// parsing; '-' is positional. Unknown options, unexpected positionals and
// duplicate non-repeated values are errors. A value starting '--' uses '='.
// Negative integer positionals are accepted before '--'; other dash-prefixed
// positional text requires '--'.
pub fun parse(argv: &list[string], specs: &list[Spec], max_args: int = 4096,
    max_bytes: int = 1048576) -> Parsed or string {
    validate(specs)?
    if max_args <= 0 || max_bytes <= 0 {
        return fail "args: limits must be positive"
    }
    if argv.len > max_args {
        return fail "args: argument count limit exceeded"
    }
    total := 0
    for arg in &argv {
        if arg.len > max_bytes - total {
            return fail "args: argument byte limit exceeded"
        }
        total += arg.len
        for i in 0..arg.len {
            if arg[i] == 0 {
                return fail "args: NUL in argument"
            }
        }
    }
    counts: list[int]
    for spec in &specs {
        counts.push(0)
    }
    out: Parsed
    at := 0
    positional_at := 0
    options := true
    for at < argv.len {
        arg := &argv[at]
        if options && arg == "--" {
            options = false
            at += 1
            continue
        }
        for positional_at < specs.len && !specs[positional_at].positional {
            positional_at += 1
        }
        negative_positional := arg.len > 1 && arg[0] == '-' && arg[1] >= '0' && arg[1] <= '9' &&
        positional_at < specs.len && specs[positional_at].kind == Kind.Int
        index := -1
        text: string
        if options && arg.len > 1 && arg[0] == '-' && !negative_positional {
            if arg.len < 3 || arg[1] != '-' {
                return fail "args: unknown option '{arg}'"
            }
            end := 2
            for end < arg.len && arg[end] != '=' {
                end += 1
            }
            // Delimiters are ASCII; slicing arbitrary byte arguments is intentional.
            name: string
            unsafe {
                name = (string(arg[2..end])).clone()
            }
            for i, spec in &specs {
                if !spec.positional && spec.name == name {
                    index = i
                    break
                }
            }
            if index < 0 {
                return fail "args: unknown option '--{name}'"
            }
            if end < arg.len {
                unsafe {
                    text = (string(arg[end + 1..arg.len])).clone()
                }
            } else if specs[index].kind == Kind.Bool {
                text = "true"
            } else {
                if at + 1 >= argv.len {
                    return fail "args: missing value for '--{name}'"
                }
                next := &argv[at + 1]
                if next.len >= 2 && next[0] == '-' && next[1] == '-' {
                    return fail "args: missing value for '--{name}' (use '=' for a value starting '--')"
                }
                at += 1
                text = argv[at].clone()
            }
        } else {
            if positional_at >= specs.len {
                return fail "args: unexpected positional '{arg}'"
            }
            index = positional_at
            if !specs[index].repeated {
                positional_at += 1
            }
            text = arg.clone()
        }
        if counts[index] > 0 && !specs[index].repeated {
            return fail "args: duplicate argument '{specs[index].name}'"
        }
        out.values.push(make_value(specs[index], &text)?)
        counts[index] += 1
        at += 1
    }
    for i, spec in &specs {
        if spec.required && counts[i] == 0 {
            return fail "args: missing required argument '{spec.name}'"
        }
    }
    return ok out
}

pub fun has(parsed: &Parsed, name: &string) -> bool {
    for value in &parsed.values {
        if value.name == name {
            return true
        }
    }
    return false
}

// Typed accessors return none for an absent name or a different schema kind.
// For repeated arguments these return the first value; get_all keeps order.
pub fun get_bool(parsed: &Parsed, name: &string) -> bool? {
    for value in &parsed.values {
        if value.name == name && value.kind == Kind.Bool {
            return value.boolean
        }
    }
    return none
}

pub fun get_int(parsed: &Parsed, name: &string) -> int? {
    for value in &parsed.values {
        if value.name == name && value.kind == Kind.Int {
            return value.integer
        }
    }
    return none
}

pub fun get_string(parsed: &Parsed, name: &string) -> string? {
    for value in &parsed.values {
        if value.name == name && value.kind == Kind.String {
            return value.text.clone()
        }
    }
    return none
}

pub fun get_all(parsed: &Parsed, name: &string) -> list[string] {
    out: list[string]
    for value in &parsed.values {
        if value.name == name {
            out.push(value.text.clone())
        }
    }
    return out
}

pub fun usage(program: &string, specs: &list[Spec]) -> string or string {
    validate(specs)?
    out := "Usage: {program}"
    for spec in &specs {
        out.push(" ")
        if !spec.required {
            out.push("[")
        }
        if !spec.positional {
            out.push("--")
        }
        out.push(spec.name)
        if !spec.positional && spec.kind != Kind.Bool {
            out.push(spec.kind == Kind.Int ? " <int>" : " <string>")
        }
        if spec.repeated {
            out.push("...")
        }
        if !spec.required {
            out.push("]")
        }
    }
    out.push("\n")
    for spec in &specs {
        out.push("  ")
        if !spec.positional {
            out.push("--")
        }
        out.push(spec.name)
        if spec.help.len > 0 {
            out.push("\t")
            out.push(spec.help)
        }
        out.push("\n")
    }
    return ok out
}
