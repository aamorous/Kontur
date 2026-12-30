// Declarations. A procedure has its own ID before the first parameter is
// parsed. Anonymous functions inside defaults or a body cannot reuse it.
enum DeclKind {
    Function
    Structure
    Enum
    Union
    Value
    Import
    Alias
}

@safe extern fun kc_declaration(kind, token: int)

@safe extern fun kc_declare_function(id: int)

@safe extern fun kc_function(token: int, anonymous, constant, foreign, exported: bool) -> int

@safe extern fun kc_generic(owner, token: int, constant: bool)

@safe extern fun kc_requirement(owner, token: int)

fun syntax_parameter_name(token: int) {
    if kc_token_field(token, 1) != 0 {
        syntax_error(token, (kc_english() ? "file applies to package declarations only" : "file допустим у объявления пакета, а не параметра"))
    } else if kc_token_field(token, 0) != 0 {
        syntax_error(token, (kc_english() ? "pub applies to package declarations and struct fields" : "pub допустим у объявления пакета или поля структуры"))
    }
}

fun syntax_constant_parameter(token, type_id: int) {
    node := kc_parsed_type(type_id)
    if tr_text(kc_tr_node(node, 2, 0)) != "" || tr_text(kc_tr_node(node, 1, 0)) != "int" || kc_tr_node(node, 3, 0) != 0 {
        syntax_report(SyntaxSite.Type, type_id, (kc_english() ? "a const generic parameter must have type int, as in const {token_spelling(token)}: int" : "const-параметр обобщения имеет тип int: const {token_spelling(token)}: int"))
    }
}

@safe extern fun kc_parameter(owner, token, mode, type_id, initial: int, variadic, uniform: bool)

@safe extern fun kc_function_results(owner, signature: int)

@safe extern fun kc_expression_body(id, body, result: int)

@safe extern fun kc_parsed_procedure(id: int) -> int

@safe extern fun kc_start_body(value: bool)

@safe extern fun kc_finish_body(id, body: int)

@safe extern fun kc_declare_value(type_id, value: int, constant: bool)

@safe extern fun kc_declare_alias(type_id: int, alias: bool)

fun type_parameters(owner: int) {
    if !consume(LexKind.LBracket) {
        return
    }
    names: map[string, bool]
    for peek() != LexKind.RBracket && peek() != LexKind.EOF {
        token := expect(LexKind.Ident, (kc_english() ? "a type name (T)" : "имя типа (T)"))
        constant := consume(LexKind.KwConst)
        generic_name := token_spelling(token)
        if names.has(generic_name) {
            syntax_error(token, (kc_english() ? "generic parameter {generic_name} was already declared" : "параметр обобщения {generic_name} уже объявлен"))
        }
        names[generic_name] = true
        kc_generic(owner, token, constant)
        if constant {
            _ = expect(LexKind.Colon, (kc_english() ? "': int' after the const parameter" : "«: int» после const-параметра"))
            syntax_constant_parameter(token, parse_type())
        } else if consume(LexKind.Colon) {
            for {
                if peek() != LexKind.Ident || !word_is(kc_cursor(), "has") {
                    name := token_spelling(token)
                    syntax_error(kc_cursor(), (kc_english() ? "specify the requirement after '{name}:', as in [{name}: has area] for a field or a function area(x: {name}). The body is checked for each type" : "после «{name}:» — что у него должно быть: [{name}: has area] (поле или процедура area(x: {name})); inter нет — тело проверяется для каждого типа"))
                    _ = parse_type()
                    break
                }
                _ = kc_advance()
                kc_requirement(owner, expect(LexKind.Ident, (kc_english() ? "a name, as in has area" : "имя: has area")))
                if peek() != LexKind.Comma || peek(1) != LexKind.Ident || !word_is(kc_cursor() + 1, "has") {
                    break
                }
                _ = kc_advance()
            }
        }
        if !consume(LexKind.Comma) {
            break
        }
    }
    _ = expect(LexKind.RBracket, "«]»")
}

fun parameters(owner: int, shader: bool) {
    _ = expect(LexKind.LParen, "«(»")
    kc_skip_lines()
    names: list[int]
    count := 0
    for peek() != LexKind.RParen && peek() != LexKind.EOF {
        names.clear()
        names.push(expect(LexKind.Ident, (kc_english() ? "a parameter name" : "имя параметра")))
        for consume(LexKind.Comma) {
            names.push(expect(LexKind.Ident, (kc_english() ? "a parameter name" : "имя параметра")))
        }
        for token in &names {
            syntax_parameter_name(token)
        }
        if !consume(LexKind.Colon) {
            name := token_spelling(names[names.len - 1])
            syntax_error(kc_cursor(), (kc_english() ? "put the parameter name first, as in {name}: type" : "у параметра сначала имя, потом тип: {name}: тип"))
            for peek() != LexKind.Comma && peek() != LexKind.RParen && peek() != LexKind.EOF {
                _ = kc_advance()
            }
            if !consume(LexKind.Comma) {
                break
            }
            continue
        }
        uniform := uniform_prefix()
        if uniform {
            at := kc_advance()
            if !shader || count != 1 || names.len != 1 {
                syntax_error(at, (kc_english() ? "uniform is only valid on the second parameter of @vertex, @fragment or @compute" : "uniform допустим только вторым параметром @vertex, @fragment или @compute"))
            }
        }
        count += names.len
        mode := uniform ? ParameterMode.Read : parameter_mode()
        variadic := consume(LexKind.DotDot)
        if variadic {
            mode = ParameterMode.Read
        }
        type_id := parse_type()
        initial := consume(LexKind.Assign) ? parse_expression() : 0
        for token in &names {
            kc_parameter(owner, token, int(mode), type_id, initial, variadic, uniform)
        }
        kc_skip_lines()
        if !consume(LexKind.Comma) {
            break
        }
        kc_skip_lines()
    }
    _ = expect(LexKind.RParen, "«)»")
    signature := make_type(TypeForm.Procedure, kc_cursor())
    parse_results(signature)
    kc_function_results(owner, signature)
}

fun parse_function(anonymous: bool, shader: bool = false) -> int {
    name := kc_cursor()
    constant := false
    foreign := false
    exported := false
    if !anonymous {
        if !consume(LexKind.KwSelect) {
            _ = expect(LexKind.Ident, (kc_english() ? "a function name" : "имя процедуры"))
        }
        constant = consume(LexKind.KwConst)
        foreign = consume(LexKind.KwExtern)
        exported = !foreign && consume(LexKind.KwExport)
    }
    id := kc_function(name, anonymous, constant, foreign, exported)
    _ = expect(LexKind.KwFun, "fun")
    generic := peek() == LexKind.LBracket
    type_parameters(id)
    parameters(id, shader && !anonymous && !generic && !foreign && !exported)
    if consume(LexKind.Assign) {
        if foreign {
            syntax_report(SyntaxSite.End, 0, (kc_english() ? "an expression body requires a function definition" : "тело «= выражение» допустимо только у определения функции"))
        }
        at := kc_cursor()
        ret := statement(Statement{kind: StmtKind.Return, token: at})
        kc_stmt_result(ret, parse_expression())
        block := statement(Statement{kind: StmtKind.Block, token: at})
        kc_append_child(block, ret)
        kc_expression_body(id, block, ret)
    } else if peek() == LexKind.ArrowFat {
        syntax_error(kc_advance(), (kc_english() ? "use '= expression' or '{{ return ... }}' for a function body" : "«=>» нет: используйте «= выражение» или «{{ return ... }}»"))
        _ = parse_expression()
    } else if at_brace() {
        kc_start_body(migrating_returns && rl_returns_value(kc_parsed_procedure(id), true))
        body := parse_block()
        kc_finish_body(id, body)
    } else if !foreign {
        label := anonymous ? "fun(...)" : token_spelling(name)
        syntax_error(kc_cursor(), (kc_english() ? "function {label} has no body. Expected '{{' or '= expression'" : "у процедуры {label} нет тела: ожидалось «{{» или «= выражение»"))
    }
    return id
}

fun declare_value(constant: bool) {
    name := kc_advance()
    kc_declaration(int(DeclKind.Value), name)
    type_id := 0
    value := 0
    if constant {
        _ = kc_advance()
        if consume(LexKind.Colon) {
            type_id = parse_type()
        }
        if consume(LexKind.Assign) {
            value = parse_expression()
        } else {
            text := token_spelling(name)
            syntax_error(name, (kc_english() ? "constant {text} has no value. Use {text} const = ..." : "у константы {text} нет значения: {text} const = ..."))
        }
    } else if consume(LexKind.Define) {
        value = parse_expression()
    } else {
        _ = expect(LexKind.Colon, "«:»")
        type_id = parse_type()
        if consume(LexKind.Assign) {
            value = parse_expression()
        }
    }
    kc_declare_value(type_id, value, constant)
}

fun declare_alias() {
    name := kc_advance()
    kc_declaration(int(DeclKind.Alias), name)
    alias := word_is(kc_advance(), "type")
    if alias {
        _ = consume(LexKind.Assign)
    }
    if !alias && !consume(LexKind.Colon) {
        text := token_spelling(name)
        syntax_error(kc_cursor(), (kc_english() ? "expected a colon after the distinct type name, as in distinct {text}: Type" : "после имени distinct нужно двоеточие: distinct {text}: Тип"))
    }
    kc_declare_alias(parse_type(), alias)
}

@safe extern fun kc_token_field(token: int, field: int) -> int

@safe extern fun kc_type_spelling(type_id: int) -> int

@safe extern fun kc_field_tags(start, name: int, present, skip, omit: bool)

fun local_name(token: int) {
    if kc_token_field(token, 1) != 0 {
        syntax_error(token, (kc_english() ? "local declarations cannot have visibility modifiers" : "у локального объявления нет модификатора видимости"))
    } else if kc_token_field(token, 0) != 0 {
        syntax_error(token, (kc_english() ? "local declarations cannot be pub" : "локальное объявление не бывает pub"))
    }
}

fun field_name(token: int, check_group: bool) {
    if check_group && kc_token_field(token, 0) != 0 {
        syntax_error(token, (kc_english() ? "put pub before all field names, as in pub {token_spelling(token)}, ...: type" : "pub — перед всеми именами полей: pub {token_spelling(token)}, ...: тип"))
    }
    if !check_group && kc_token_field(token, 1) != 0 {
        syntax_error(token, (kc_english() ? "file applies to top-level declarations only. Fields without pub are package-visible" : "file — для объявлений верхнего уровня; поля без pub видны пакету"))
    }
}

fun declaration_hint(field: bool) {
    start := kc_cursor()
    mark := kc_save_position()
    type_id := parse_type()
    name := peek() == LexKind.Ident ? token_spelling(kc_cursor()) : "x"
    kc_restore_position(mark)
    prefix := field ? (kc_english() ? "for a field, " : "у поля ") : ""
    syntax_error(start, (kc_english() ? "{prefix}put the name before the type, as in {name}: {tr_text(kc_type_spelling(type_id))}" : "{prefix}сначала имя, потом тип: {name}: {tr_text(kc_type_spelling(type_id))}"))
}

fun bad_field() {
    if kc_parser_looks_like_decl() {
        declaration_hint(true)
    } else {
        syntax_error(kc_cursor(), (kc_english() ? "expected a field declaration of the form name: type" : "ожидалось поле: имя: тип"), true)
    }
}

fun declaration_error(old_style: bool) {
    if old_style && kc_parser_looks_like_decl() {
        declaration_hint(false)
    } else {
        item := token_description(kc_cursor())
        syntax_error(kc_cursor(), (kc_english() ? "expected a declaration (fun name(...), struct Name {{...}}, const name = ... or name: type), found {item}" : "ожидалось объявление (fun имя(...), struct Имя {{...}}, const имя = ..., имя: тип), а здесь {item}"), true)
    }
}

struct FieldTags {
    name: string
    present, skip, omit: bool
}

fun field_json(tags: *FieldTags, at: int, value: &string) {
    if tags.present {
        syntax_error(at, (kc_english() ? "this field already has a json tag" : "тег json уже есть у этого поля"))
    }
    tags.present = true
    if value == "-" {
        tags.skip = true
        return
    }
    if value.len == 0 {
        syntax_error(at, (kc_english() ? "json:\"\" is empty. Omit the tag to use the field name or use json:\"-\" to skip the field" : "json:\"\" — пустое имя; без тега поле зовётся своим именем, json:\"-\" — не писать"))
        return
    }
    start := 0
    for i in 0..(value.len + 1) {
        if i < value.len && value[i] != ',' {
            continue
        }
        if start == 0 {
            if i != 0 {
                tags.name = value[..i].clone()
            }
        } else {
            option := &value[start..i]
            if option == "omitempty" {
                tags.omit = true
            } else {
                syntax_error(at, (kc_english() ? "unknown json option '{option}'. Use a name, omitempty or \"-\"" : "у тега json нет «{option}»: есть имя, omitempty и \"-\""))
            }
        }
        start = i + 1
    }
}

fun parse_field_tag(tags: *FieldTags, at: int, text: &string) {
    i := 0
    for i < text.len {
        if text[i] == ' ' || text[i] == '\t' {
            i += 1
            continue
        }
        start := i
        for i < text.len && text[i] != ':' && text[i] != ' ' && text[i] != '"' {
            i += 1
        }
        if i + 1 >= text.len || text[i] != ':' || text[i + 1] != '"' {
            syntax_error(at, (kc_english() ? "expected a key:\"value\" tag, found '{text}'. Example: json:\"name\"" : "тег — ключ:\"значение\", а здесь «{text}»: `json:\"name\"`"))
            return
        }
        key := &text[start..i]
        i += 2
        start = i
        for i < text.len && text[i] != '"' {
            i += 1
        }
        if i == text.len {
            syntax_error(at, (kc_english() ? "unterminated quote in tag {key}" : "у тега {key} не закрыта кавычка"))
            return
        }
        value := &text[start..i]
        i += 1
        if i < text.len && text[i] != ' ' && text[i] != '\t' {
            syntax_error(at, (kc_english() ? "separate tags with a space, as in json:\"a\" json:\"b\"" : "между тегами — пробел: `json:\"a\" json:\"b\"`"))
            return
        }
        if key == "json" {
            field_json(*tags, at, value)
        } else if tc_edit_distance(key, "json") <= 2 {
            syntax_error(at, (kc_english() ? "unknown tag {key}. Did you mean json?" : "нет тега {key} — может, json?"))
        } else {
            syntax_error(at, (kc_english() ? "unknown tag {key}. Supported tag: json" : "нет тега {key}: компилятор знает json"))
        }
    }
}

fun field_tags(start, end: int) {
    tags: FieldTags
    for at in start..end {
        parse_field_tag(*tags, at, token_spelling(at))
    }
    name := tags.name.len == 0 ? 0 : tc_native_text(&tags.name)
    kc_field_tags(start, name, tags.present, tags.skip, tags.omit)
}

@safe extern fun kc_field(token, type_id, arena_id, arena_pos, alignment, last: int)

@safe extern fun kc_variant(type_id: int)

@safe extern fun kc_enum_base(token: int)

fun syntax_integer(token: int, negative: bool) -> u64 {
    text := token_spelling(token)
    parsed := tc_unsigned_literal(&text)
    if !parsed.valid || (negative && parsed.value > (u64(1) << 63)) {
        syntax_error(token, (kc_english() ? "{text} does not fit in 64 bits" : "число {text} не помещается в 64 бита"))
    }
    return parsed.value
}

@safe extern fun kc_enum_member(token: int, value: u64, negative, explicit: bool)

fun field_alignment() -> int {
    if !consume(LexKind.At) {
        return 0
    }
    a := expect(LexKind.Ident, (kc_english() ? "a field attribute, @align(N)" : "атрибут поля: @align(N)"))
    if !word_is(a, "align") {
        attribute := token_spelling(a)
        syntax_error(a, (kc_english() ? "expected @align(N) on a field, found @{attribute}" : "у поля атрибут — @align(N), а здесь @{attribute}"))
        if consume(LexKind.LParen) {
            for peek() != LexKind.RParen && peek() != LexKind.Semi && peek() != LexKind.EOF {
                _ = kc_advance()
            }
        }
        _ = consume(LexKind.RParen)
        return 0
    }
    open := expect(LexKind.LParen, "«(»: @align(64)")
    if LexKind(kc_token_kind(open)) != LexKind.LParen {
        return 0
    }
    token := expect(LexKind.Int, (kc_english() ? "a number" : "число"))
    text := token_spelling(token)
    alignment := tc_int_text(&text)
    if alignment <= 0 || alignment > 4096 || (alignment & (alignment - 1)) != 0 {
        syntax_error(token, (kc_english() ? "@align(N) expects a power of two up to 4096, got {text}" : "@align(N): N — степень двойки до 4096 (1, 2, 4 ... 64 ...), а здесь {text}"))
    }
    _ = expect(LexKind.RParen, "«)»")
    return alignment < 0 ? 0 : alignment
}

fun declare_structure() {
    token := kc_advance()
    kc_declaration(int(DeclKind.Structure), token)
    _ = expect(LexKind.KwStruct, "struct")
    type_parameters(0)
    _ = open_block()
    names: list[int]
    for !end_block() {
        if consume(LexKind.Semi) {
            continue
        }
        alignment := field_alignment()
        kc_parser_recover_keywords()
        if peek() != LexKind.Ident || (peek(1) != LexKind.Colon && peek(1) != LexKind.Comma) {
            bad_field()
            for peek() != LexKind.Semi && !end_block() {
                _ = kc_advance()
            }
            continue
        }
        names.clear()
        names.push(kc_advance())
        for consume(LexKind.Comma) {
            names.push(expect(LexKind.Ident, (kc_english() ? "a field name" : "имя поля")))
        }
        _ = expect(LexKind.Colon, "«:»")
        type_id := parse_type()
        arena_id := -1
        arena_pos := kc_cursor()
        if consume(LexKind.KwIn) {
            arena_pos = kc_cursor()
            arena_id = expect(LexKind.Ident, (kc_english() ? "an arena field in this struct, as in tiles: list[Tile] in mem" : "арена: поле этой структуры (tiles: list[Tile] in mem)"))
        }
        start := kc_cursor()
        for consume(LexKind.Tag) {
            // A tag can contain multiple format-specific field keys.
        }
        field_tags(start, kc_cursor())
        for name in &names {
            field_name(name, false)
        }
        for i in 0..names.len - 1 {
            field_name(names[i], true)
        }
        last := names[names.len - 1]
        for name in &names {
            kc_field(name, type_id, arena_id, arena_pos, alignment, last)
        }
        if !consume(LexKind.Comma) && peek() != LexKind.RBrace {
            _ = expect(LexKind.Semi, (kc_english() ? "end of line" : "конец строки"))
        }
    }
    _ = expect(LexKind.RBrace, "«}}»")
}

fun more_variants() -> bool {
    at := kc_cursor()
    kc_skip_lines()
    if !consume(LexKind.Comma) && at == kc_cursor() {
        return false
    }
    kc_skip_lines()
    return true
}

fun declare_union() {
    kc_declaration(int(DeclKind.Union), kc_advance())
    _ = expect(LexKind.KwUnion, "union")
    _ = open_block()
    kc_skip_lines()
    for !end_block() {
        kc_variant(parse_type())
        if !more_variants() {
            break
        }
    }
    kc_skip_lines()
    _ = expect(LexKind.RBrace, "«}}»")
}

fun declare_enum() {
    token := kc_advance()
    kc_declaration(int(DeclKind.Enum), token)
    _ = expect(LexKind.KwEnum, "enum")
    if peek() == LexKind.Ident {
        kc_enum_base(kc_advance())
    }
    _ = open_block()
    kc_skip_lines()
    value: u64
    negative := false
    overflow := false
    for !end_block() {
        name := expect(LexKind.Ident, (kc_english() ? "a value name" : "имя значения"))
        explicit := consume(LexKind.Assign)
        if explicit {
            negative = consume(LexKind.Minus)
            magnitude := syntax_integer(expect(LexKind.Int, (kc_english() ? "a number" : "число")), negative)
            value = negative ? u64(0) -% magnitude : magnitude
            negative = negative && magnitude != 0
            overflow = false
        }
        if overflow {
            syntax_error(token, (kc_english() ? "the next enum value exceeds 64 bits. Set it explicitly" : "следующее значение enum не помещается в 64 бита; задайте его явно"))
        }
        kc_enum_member(name, value, negative, explicit)
        overflow = !negative && value == ~u64(0)
        value +%= 1
        if value == 0 {
            negative = false
        }
        if !more_variants() {
            break
        }
    }
    kc_skip_lines()
    _ = expect(LexKind.RBrace, "«}}»")
}

// File-level attributes belong to the next complete declaration. Native
// package lookup and native header binding stay in the host adapter.
struct Attribute {
    token, argument: int
}

@safe extern fun kc_package_name(name: int)

@safe extern fun kc_requirement_value(category, token: int)

@safe extern fun kc_engine_system()

enum NativeArgument {
    Parameter
    Output
    Buffer
    Given
}

// A C import belongs to a file. Store syntax with that file until all
// imports are resolved and the corresponding safe procedures can be built.
struct CwResource {
    name, qualifier, c_type, drop_owner, drop_name, position: int
}

struct CwErrors {
    qualifier, owner, method, position: int
}

struct CwArgument {
    kind: NativeArgument
    name, spelling: string
}

struct CwProcedure {
    name, qualifier, method, position: int
    arguments: list[CwArgument]
    results, failure: string
}

struct CwSafe {
    qualifier, name, position: int
}

struct CwFile {
    permissions: list[CwSafe]
    resources: list[CwResource]
    errors: list[CwErrors]
    procedures: list[CwProcedure]
}

cw_slots: map[int, int]
cw_files: list[CwFile]
cw_trusted: map[string, bool]

fun cw_trust_key(pkg, procedure: int) -> string = "{pkg}:{procedure}"

fun cw_permitted(procedure: int) -> bool = cw_trusted.len > 0 && cw_trusted.has(cw_trust_key(tc_context(12), procedure))

fun cw_file() -> int {
    file := kc_parser_state(6)
    if index := cw_slots.get(file) {
        return index
    }
    index := cw_files.len
    cw_files.push(CwFile{})
    cw_slots[file] = index
    return index
}

fun cw_reset() {
    cw_slots.clear()
    cw_files.clear()
}

// Preserve delimiters inside explicit expressions, including nested calls and lists.
fun native_mark_text(line: bool) -> string {
    out: string
    depth := 0
    for peek() != LexKind.EOF && peek() != LexKind.Semi {
        kind := peek()
        if !line && depth == 0 && (kind == LexKind.Comma || kind == LexKind.RParen) {
            break
        }
        part switch kind {
        case LexKind.LParen, LexKind.LBracket, LexKind.LBrace:
            depth += 1
        case LexKind.RParen, LexKind.RBracket, LexKind.RBrace:
            depth -= 1
        }
        if out.len > 0 {
            out.push(u8(' '))
        }
        if kind == LexKind.String {
            out.push(u8('"'))
        }
        out.push(token_spelling(kc_advance()))
        if kind == LexKind.String {
            out.push(u8('"'))
        }
    }
    return out
}

fun native_argument() -> CwArgument {
    kind := NativeArgument.Parameter
    name: string
    type_name: string
    if peek() == LexKind.Ident && word_is(kc_cursor(), "out") && peek(1) == LexKind.Ident {
        _ = kc_advance()
        kind = NativeArgument.Output
        name = token_spelling(kc_advance())
    } else if peek() == LexKind.Ident && peek(1) == LexKind.Colon {
        kind = NativeArgument.Buffer
        name = token_spelling(kc_advance())
        _ = kc_advance()
        type_name = native_mark_text(false)
    } else if peek() == LexKind.Ident && (peek(1) == LexKind.Comma || peek(1) == LexKind.RParen) {
        name = token_spelling(kc_advance())
    } else {
        kind = NativeArgument.Given
        name = native_mark_text(false)
    }
    return CwArgument{kind: kind, name: name, spelling: type_name}
}

fun native_results(token: int, procedure: *CwProcedure) {
    results := native_mark_text(true)
    for i in 0..results.len {
        if results[i] != ' ' || i + 6 > results.len || results[i..i + 6] != " fail " {
            continue
        }
        failure := sh_trim(&results[i + 6..])
        if failure != "negative" && failure != "nonzero" && failure != "zero" {
            syntax_error(token, (kc_english() ? "@wrap: expected negative, nonzero or zero after fail" : "@wrap: после fail — negative, nonzero или zero"))
        }
        procedure.results = sh_trim(&results[..i])
        procedure.failure = failure
        return
    }
    procedure.results = results
}

fun parse_native_mark(token: int) {
    index := cw_file()
    at := kc_token_field(token, 4)
    if word_is(token, "resource") {
        name := expect(LexKind.Ident, (kc_english() ? "a type name, as in @resource Window = sdl.Window, drop sdl.DestroyWindow" : "имя типа: @resource Window = sdl.Window, drop sdl.DestroyWindow"))
        _ = expect(LexKind.Assign, "«=»: @resource Window = sdl.Window, drop sdl.DestroyWindow")
        qualifier := expect(LexKind.Ident, (kc_english() ? "a C package" : "пакет C"))
        _ = expect(LexKind.Dot, "«.»")
        c_type := expect(LexKind.Ident, (kc_english() ? "a C type" : "тип C"))
        _ = expect(LexKind.Comma, "«,»: ..., drop sdl.DestroyWindow")
        d := expect(LexKind.Ident, "drop")
        if !word_is(d, "drop") {
            syntax_error(d, (kc_english() ? "@resource: expected drop and the C release function after the comma, as in drop sdl.DestroyWindow" : "@resource: после запятой — drop и функция C, которая его отпускает: drop sdl.DestroyWindow"))
        }
        owner := expect(LexKind.Ident, (kc_english() ? "a C package" : "пакет C"))
        _ = expect(LexKind.Dot, "«.»")
        method := expect(LexKind.Ident, (kc_english() ? "a C function" : "функция C"))
        cw_files[index].resources.push(CwResource{name: kc_token_field(name, 2), qualifier: kc_token_field(qualifier, 2),
            c_type: kc_token_field(c_type, 2), drop_owner: kc_token_field(owner, 2), drop_name: kc_token_field(method, 2), position: at})
        return
    }
    if word_is(token, "errors") {
        qualifier := expect(LexKind.Ident, (kc_english() ? "a C package, as in @errors sdl = sdl.GetError" : "пакет C: @errors sdl = sdl.GetError"))
        _ = expect(LexKind.Assign, "«=»: @errors sdl = sdl.GetError")
        owner := expect(LexKind.Ident, (kc_english() ? "a C package" : "пакет C"))
        _ = expect(LexKind.Dot, "«.»")
        method := expect(LexKind.Ident, (kc_english() ? "a C function returning an error message" : "функция C, которая даёт текст ошибки"))
        if consume(LexKind.LParen) {
            _ = expect(LexKind.RParen, "«)»")
        }
        cw_files[index].errors.push(CwErrors{qualifier: kc_token_field(qualifier, 2), owner: kc_token_field(owner, 2),
            method: kc_token_field(method, 2), position: at})
        return
    }
    name := expect(LexKind.Ident, (kc_english() ? "a name, as in @wrap open = sdl.CreateWindow(title, w, h, flags) Window or string" : "имя: @wrap open = sdl.CreateWindow(title, w, h, flags) Window or string"))
    _ = expect(LexKind.Assign, "«=»: @wrap open = sdl.CreateWindow(...) Window or string")
    qualifier := expect(LexKind.Ident, (kc_english() ? "a C package" : "пакет C"))
    _ = expect(LexKind.Dot, "«.»")
    method := expect(LexKind.Ident, (kc_english() ? "a C function" : "функция C"))
    procedure := CwProcedure{name: kc_token_field(name, 2), qualifier: kc_token_field(qualifier, 2),
        method: kc_token_field(method, 2), position: at}
    _ = expect(LexKind.LParen, (kc_english() ? "'(' before the arguments" : "«(»: её аргументы"))
    for peek() != LexKind.RParen && peek() != LexKind.EOF && peek() != LexKind.Semi {
        procedure.arguments.push(native_argument())
        if !consume(LexKind.Comma) {
            break
        }
    }
    _ = expect(LexKind.RParen, "«)»")
    native_results(token, *procedure)
    cw_files[index].procedures.push(procedure)
}

@safe extern fun kc_attribute(token, argument: int)

@safe extern fun kc_decl_info(field: int) -> int

@safe extern fun kc_publish(group: bool)

fun publish_declaration(attrs: &list[Attribute], group: bool) {
    if attrs.len > 0 {
        kind := DeclKind(kc_decl_info(0))
        at := attrs[0].token
        for attr in &attrs {
            name := token_spelling(attr.token)
            layout := name == "packed" || name == "align"
            if name == "view" && kind == DeclKind.Function {
                syntax_error(at, (kc_english() ? "use -> &T to return a borrow. The @view syntax was removed" : "для заимствованного результата укажите -> &T вместо @view"))
            }
            if name == "view" && kind == DeclKind.Structure {
                structure := tr_text(kc_decl_info(1))
                syntax_error(at, (kc_english() ? "-> &T describes a borrowed return value. A struct owns its fields. Store only the position (at: int) and pass the string separately: fun next(it: *{structure}, s: &string) -> string?, for x in next(*it, &text)" : "-> &T задаёт заимствованный результат функции, а структура хранит своё. Итератору — только где он сейчас (at: int), а строку — параметром: fun next(it: *{structure}, s: &string) -> string?, for x in next(*it, &text)"))
            } else if (layout && kind != DeclKind.Structure) || (!layout && kind != DeclKind.Function) {
                target := layout ? "struct" : "fun"
                if attr.argument >= 0 {
                    name.push(":{token_spelling(attr.argument)}")
                }
                syntax_error(at, (kc_english() ? "@{name} is only valid before {target}" : "@{name} — только перед {target}"))
            }
            kc_attribute(attr.token, attr.argument)
        }
    }
    kc_publish(group)
}

@safe extern fun kc_import_query(field, text: int) -> int

@safe extern fun kc_store_import(at, path, alias: int, group, builtin: bool)

@safe extern fun kc_end_declaration()

fun parse_native_requirement(token: int) {
    _ = expect(LexKind.LParen, "«(»: @c(\"lib\", \"X11\")")
    kc_skip_lines()
    key := expect(LexKind.String, (kc_english() ? "a C requirement kind (include, libdir, lib or flag)" : "вид требования C: include, libdir, lib или flag"))
    category := -1
    if word_is(key, "include") {
        category = 0
    } else if word_is(key, "libdir") {
        category = 1
    } else if word_is(key, "lib") {
        category = 2
    } else if word_is(key, "flag") {
        category = 3
    } else {
        spelling := token_spelling(key)
        syntax_error(key, (kc_english() ? "@c expects include, libdir, lib or flag, got {spelling}" : "@c: есть include, libdir, lib и flag, а здесь {spelling}"))
    }
    kc_skip_lines()
    count := 0
    for consume(LexKind.Comma) {
        kc_skip_lines()
        if peek() == LexKind.RParen {
            break
        }
        value := expect(LexKind.String, (kc_english() ? "a string for the C requirement" : "строковое значение требования C"))
        if word_is(value, "") {
            syntax_error(value, (kc_english() ? "@c: value cannot be empty" : "@c: значение не должно быть пустым"))
        } else if category >= 0 {
            kc_requirement_value(category, value)
        }
        count += 1
        kc_skip_lines()
    }
    _ = expect(LexKind.RParen, "«)»")
    if count == 0 {
        syntax_error(token, (kc_english() ? "@c: expected at least one string argument after the kind" : "@c: нужен хотя бы один строковый аргумент после вида требования"))
    }
}

fun parse_attribute(attrs: *list[Attribute]) {
    token := expect(LexKind.Ident, (kc_english() ? "an attribute name" : "имя атрибута"))
    name := token_spelling(token)
    if name == "c" || name == "engine_system" {
        if attrs.len > 0 {
            syntax_error(attrs[0].token, (kc_english() ? "finish the declaration attribute before @{name}" : "перед @{name} нужно завершить атрибут объявления"))
            attrs.clear()
        }
        if name == "c" {
            parse_native_requirement(token)
        } else {
            if kc_parser_state(4) != 0 {
                syntax_error(token, (kc_english() ? "@engine_system is already set in this file" : "@engine_system уже указан в этом файле"))
            }
            kc_engine_system()
        }
        return
    }
    if name == "safe" && peek() == LexKind.Ident && peek(1) == LexKind.Dot {
        if attrs.len > 0 {
            syntax_error(attrs[0].token, (kc_english() ? "expected a declaration after the attribute, found an @safe list of C functions" : "после атрибута нужно объявление, а не @safe список функций C"))
            attrs.clear()
        }
        for {
            qualifier := expect(LexKind.Ident, (kc_english() ? "a package name" : "имя пакета"))
            _ = expect(LexKind.Dot, "«.»")
            method := expect(LexKind.Ident, (kc_english() ? "a function name" : "имя функции"))
            index := cw_file()
            cw_files[index].permissions.push(CwSafe{qualifier: kc_token_field(qualifier, 2), name: kc_token_field(method, 2), position: kc_token_field(qualifier, 4)})
            if !consume(LexKind.Comma) {
                break
            }
        }
        return
    }
    if name == "resource" || name == "errors" || name == "wrap" {
        if attrs.len > 0 {
            syntax_error(attrs[0].token, (kc_english() ? "expected a declaration after the attribute, found @{name}" : "после атрибута нужно объявление, а не @{name}"))
            attrs.clear()
        }
        parse_native_mark(token)
        return
    }
    if name != "safe" && name != "align" && name != "packed" && name != "inline" && name != "drop" &&
    name != "view" && name != "test" && name != "discardable" && !sh_stage_name(&name) {
        syntax_error(token, (kc_english() ? "unknown attribute @{name}" : "неизвестный атрибут @{name}"))
    }
    for attr in &attrs {
        if word_is(attr.token, &name) {
            syntax_error(token, (kc_english() ? "duplicate attribute @{name}" : "атрибут @{name} уже указан"))
        }
    }
    argument := -1
    if consume(LexKind.LParen) {
        if name != "align" {
            syntax_error(token, (kc_english() ? "@{name} takes no arguments" : "@{name} не принимает аргументы"))
        }
        argument = expect(LexKind.Int, (kc_english() ? "a number" : "число"))
        _ = expect(LexKind.RParen, "«)»")
    } else if name == "align" {
        syntax_error(token, (kc_english() ? "@align requires a size, as in @align(16)" : "@align требует размер: @align(16)"))
    }
    attrs.push(Attribute{token: token, argument: argument})
}

fun store_import(at: int, path, alias: &string, group, builtin: bool) {
    kc_store_import(at, tc_native_text(path), tc_native_text(alias), group, builtin)
}

fun check_import_alias(at: int, alias: &string) {
    if tc_builtin_module(alias) {
        syntax_error(at, (kc_english() ? "{alias} is a standard package name. Choose another alias" : "{alias} — имя стандартного пакета; выберите другой алиас"))
    }
}

fun standard_import(at: int, path, alias: &string, group: bool) {
    name := &path[4..]
    if alias.len > 0 && alias != name {
        check_import_alias(at, alias)
    }
    if name != "reflect" && kc_import_query(0, tc_native_text(name)) != 0 {
        if alias.len > 0 {
            store_import(at, path, alias, group, false)
        } else {
            store_import(at, path, name, group, false)
        }
        return
    }
    if !tc_builtin_module(name) {
        syntax_error(at, (kc_english() ? "no standard package {name}. Available packages: {tr_text(kc_import_query(1, 0))}" : "в std нет {name} (есть {tr_text(kc_import_query(1, 0))})"))
    }
    if name == "task" {
        syntax_error(at, (kc_english() ? "task is built in. Remove import \"std:task\"" : "task — часть языка, подключать не нужно: уберите import \"std:task\""))
    }
    if alias.len > 0 && (name == "build" || name == "thread") {
        syntax_error(at, (kc_english() ? "standard package {name} cannot be renamed" : "имя стандартного пакета {name} менять нельзя"))
    }
    store_import(at, name, alias, group, true)
}

enum ImportSource {
    Package
    Header
    CppHeader
    Native
    Cpp
}

fun path_suffix(path, suffix: &string) -> bool {
    return path.len >= suffix.len && path[path.len - suffix.len..] == suffix
}

fun import_source(path: &string) -> ImportSource {
    if path_suffix(path, ".hpp") || path_suffix(path, ".hh") || path_suffix(path, ".hxx") ||
    (tc_instance_starts(path, "cpp:") && path_suffix(path, ".h")) {return ImportSource.CppHeader}
    if path_suffix(path, ".h") {
        return ImportSource.Header
    }
    if path_suffix(path, ".cpp") || path_suffix(path, ".cc") || path_suffix(path, ".cxx") {
        return ImportSource.Cpp
    }
    if path_suffix(path, ".c") || path_suffix(path, ".m") {
        return ImportSource.Native
    }
    return ImportSource.Package
}

fun import_basename(path: &string, header: bool) -> &string {
    begin := 0
    if header {
        if tc_instance_starts(path, "cpp:") {
            begin = 4
        }
    } else {
        for i in 0..path.len {
            if path[i] == ':' {
                begin = i + 1
                break
            }
        }
    }
    file_name := path_leaf(path[begin..])
    if header {
        i := file_name.len
        for i > 0 {
            i -= 1
            if file_name[i] == '.' {
                return file_name[..i]
            }
        }
    } else if path_suffix(file_name, ".k") {
        return file_name[..file_name.len - 2]
    }
    return file_name
}

// File aliases can be reused across files. The package index must retain
// each distinct dependency even when two files chose the same local name.
export fun kc_package_alias(alias, dependency, local, shared_alias, file_id, position: int) -> int {
    if local != 0 && local != dependency {
        sp_error(position, (kc_english() ? "import name {tr_text(alias)} is already in use in this file" : "имя импорта {tr_text(alias)} уже занято в этом файле"))
        return 0
    }
    if shared_alias != 0 && shared_alias != dependency {
        return tc_native_text("#import{file_id}:{tr_text(alias)}")
    }
    return alias
}

fun header_alias(path: &string) -> string {
    stem := import_basename(path, true)
    name: string
    for i in 0..stem.len {
        ch := stem[i]
        name.push(ch < 128 && (letter(ch) || digit(ch)) ? ch : u8('_'))
    }
    return name
}

fun import_item(at: int, group: bool) {
    alias: string
    if peek() == LexKind.Ident && peek(1) == LexKind.String {
        alias = token_spelling(kc_advance())
    }
    if peek() != LexKind.String {
        name := peek() == LexKind.Ident ? token_spelling(kc_cursor()) : "fmt"
        suggested := tc_builtin_module(&name) ? "std:{name}" : name.clone()
        syntax_error(kc_cursor(), (kc_english() ? "use a quoted import path, as in import \"{suggested}\"" : "подключают строкой: import \"{suggested}\""))
        store_import(at, &name, "", group, true)
        for peek() != LexKind.Semi && peek() != LexKind.EOF {
            _ = kc_advance()
        }
        return
    }
    path := token_spelling(kc_advance())
    if !group && (peek() == LexKind.String || peek() == LexKind.Ident) {
        syntax_error(kc_cursor(), (kc_english() ? "place the alias before the path, as in import name \"{path}\"" : "алиас пишут перед путём: import имя \"{path}\""))
    }
    if tc_instance_starts(&path, "std:") {
        standard_import(at, &path, &alias, group)
        return
    }
    if tc_builtin_module(&path) {
        syntax_error(at, (kc_english() ? "use the std prefix, as in import \"std:{path}\"" : "стандартный — через std: import \"std:{path}\""))
        store_import(at, &path, "", group, true)
        return
    }
    native_path := tc_native_text(&path)
    source := import_source(&path)
    if source == ImportSource.Header || source == ImportSource.CppHeader {
        if alias.len == 0 {
            alias = header_alias(&path)
        }
        if alias.len == 0 || digit(alias[0]) {
            syntax_error(at, (kc_english() ? "header {path} needs a name, as in import api \"{path}\"" : "заголовку {path} нужно своё имя: import api \"{path}\""))
        }
        check_import_alias(at, &alias)
    } else if source == ImportSource.Native || source == ImportSource.Cpp {
        if alias.len > 0 {
            syntax_error(at, (kc_english() ? "omit the package name for a C/C++ source, as in import \"{path}\"" : "исходнику C/C++ не нужно имя пакета: import \"{path}\""))
            alias = ""
        }
    } else if alias.len == 0 {
        alias = import_basename(&path, false).clone()
    }
    kc_store_import(at, native_path, tc_native_text(&alias), group, false)
    // Only a named, high-level system.run uses the 3D driver. Keep the
    // renderer out of tools, servers and explicit system.run(cfg, ..., ...).
    if path == "engine:system" && kg_scene_use(&alias) {
        store_import(at, "engine:app3d", "#app3d", true, false)
    }
}

fun kg_scene_option(key: &string) -> bool {
    switch key {
    case "title", "width", "height", "init", "update", "draw", "final", "settings", "event_driven", "max_fps", "capacity", "uniform_bytes", "resources", "before_reload", "before_graphics_restart", "after_reload":
        return true
    }
    return false
}

fun kg_scene_use(alias: &string) -> bool {
    start := kc_cursor()
    i := 0
    for peek(i) != LexKind.EOF {
        if peek(i) == LexKind.Ident && peek(i + 1) == LexKind.Dot && peek(i + 2) == LexKind.Ident &&
        peek(i + 3) == LexKind.LParen && peek(i + 4) == LexKind.Ident && peek(i + 5) == LexKind.Colon &&
        word_is(start + i, alias) && word_is(start + i + 2, "run") && kg_scene_option(token_spelling(start + i + 4)) {
            return true
        }
        i += 1
    }
    return false
}

fun import_group() -> bool {
    for peek() != LexKind.RParen && peek() != LexKind.EOF {
        if consume(LexKind.Semi) {
            continue
        }
        kind := peek()
        if kind == LexKind.String || (kind == LexKind.Ident && peek(1) == LexKind.String) {
            import_item(kc_cursor(), true)
            if peek() == LexKind.RParen || peek() == LexKind.EOF || consume(LexKind.Semi) || consume(LexKind.Comma) {
                continue
            }
            syntax_error(kc_cursor(), (kc_english() ? "separate packages in import (...) with a newline or a comma" : "в import (...) разделите пакеты переносом строки или запятой"))
        } else if kind == LexKind.KwImport {
            syntax_error(kc_advance(), (kc_english() ? "write only the path inside import (...) without repeating import" : "внутри import (...) пишут путь без повторного import"))
            continue
        } else {
            if kind == LexKind.KwFun || kind == LexKind.KwStruct || kind == LexKind.KwEnum || kind == LexKind.At ||
            (kind == LexKind.Ident && (peek(1) == LexKind.KwFun || peek(1) == LexKind.KwStruct)) {
                break
            }
            syntax_error(kc_cursor(), (kc_english() ? "expected a quoted path in import (...), such as \"std:fmt\" or name \"package\"" : "в import (...) нужен путь в кавычках, например \"std:fmt\" или имя \"пакет\""))
        }
        for peek() != LexKind.EOF && peek() != LexKind.RParen && peek() != LexKind.Semi && peek() != LexKind.Comma {
            _ = kc_advance()
        }
        _ = consume(LexKind.Comma)
    }
    if consume(LexKind.RParen) {
        return true
    }
    syntax_error(kc_cursor(), (kc_english() ? "expected ')' after grouped imports" : "нужна «)» в конце группы import"))
    return false
}

fun skip_declaration_body() {
    depth := 0
    for peek() != LexKind.EOF {
        kind := peek()
        _ = kc_advance()
        if kind == LexKind.LBrace {
            depth += 1
        } else if kind == LexKind.RBrace {
            depth -= 1
            if depth <= 0 {
                break
            }
        }
    }
}

fun invalid_declaration() {
    at := kc_cursor()
    if peek() == LexKind.Ident {
        if peek(1) == LexKind.Ident && word_is(at + 1, "inter") {
            syntax_error(at + 1, (kc_english() ? "inter is unsupported. Use a generic function for a body checked per type, overloads for distinct implementations or a union for alternative values" : "inter нет: обобщённая процедура принимает любой тип (тело проверяется для каждого), одно имя — для разных типов: fun area(r: Rect), fun area(c: Circle); разные типы в одном — union"))
            skip_declaration_body()
            return
        }
        if word_is(at, "link") && peek(1) == LexKind.String {
            syntax_error(at, (kc_english() ? "link is unnecessary. Use import \"x.h\" to pick up the matching x.c or library automatically, or import \"x.c\"" : "link не нужен: import \"x.h\" (рядом x.c — соберётся сам, библиотека — подключится сама) или import \"x.c\""))
            _ = kc_advance()
            _ = kc_advance()
            return
        }
        if peek(1) == LexKind.LBracket {
            k := 2
            for k < 40 && peek(k) != LexKind.RBracket && peek(k) != LexKind.EOF {
                k += 1
            }
            after := peek(k + 1)
            if after == LexKind.KwStruct || after == LexKind.KwFun {
                letters: string
                for i in 2..k {
                    letters.push(token_spelling(at + i))
                }
                form := after == LexKind.KwStruct ? "struct" : "fun"
                name := token_spelling(at)
                syntax_error(at, (kc_english() ? "generic parameters follow {form}, as in {name} {form}[{letters}] ..." : "буквы обобщения — после {form}: {name} {form}[{letters}] ..."))
                skip_to_block()
                skip_declaration_body()
                return
            }
        }
        declaration_error(true)
    } else {
        kind := peek()
        if kind == LexKind.KwFun || abi_prefix(kind) || kind == LexKind.KwStruct || kind == LexKind.KwEnum ||
        kind == LexKind.KwUnion || kind == LexKind.KwConst {
            k := abi_prefix(kind) || (kind == LexKind.KwConst && peek(2) == LexKind.Ident) ? 2 : 1
            name := peek(k) == LexKind.Ident ? token_spelling(at + k) : (kc_english() ? "a name" : "имя")
            what := token_spelling(at)
            if abi_prefix(kind) {
                what.push(" fun")
            }
            syntax_error(at, (kc_english() ? "put the name first, as in {name} {what} ..." : "сначала имя: {name} {what} ..."))
        } else {
            declaration_error(false)
        }
    }
    for peek() != LexKind.Semi && peek() != LexKind.EOF {
        _ = kc_advance()
    }
}

fun named_declaration(attrs: &list[Attribute]) -> bool {
    at := kc_cursor()
    kind := peek(1)
    if kind == LexKind.KwFun || abi_prefix(kind) || (kind == LexKind.KwConst && peek(2) == LexKind.KwFun) {
        kc_declaration(int(DeclKind.Function), at)
        shader := false
        for attr in &attrs {
            if sh_stage_name(token_spelling(attr.token)) {
                shader = true
            }
        }
        kc_declare_function(parse_function(false, shader))
    } else if kind == LexKind.KwStruct {
        declare_structure()
    } else if kind == LexKind.KwEnum {
        declare_enum()
    } else if kind == LexKind.KwUnion {
        declare_union()
    } else if kind == LexKind.KwConst || variable_prefix(kind) {
        declare_value(kind == LexKind.KwConst)
    } else if kind == LexKind.Ident && (word_is(at + 1, "distinct") || word_is(at + 1, "type")) {
        declare_alias()
    } else {
        return false
    }
    return true
}

@safe extern fun kc_parse_import_name(index: int, path: bool) -> int

@safe extern fun kc_token_file(token: int) -> int

fun syntax_game_import(token: int) -> bool {
    alias := token_spelling(token)
    for index in 0..kc_parser_state(5) {
        if tr_text(kc_parse_import_name(index, true)) == "engine:config" && tr_text(kc_parse_import_name(index, false)) == alias {
            if tr_text(kc_token_file(token)) != "main.k" {
                syntax_error(token, "engine:config: game() belongs in main.k")
            }
            return true
        }
    }
    return false
}

@safe extern fun kc_game_result(id, token, name, result: int)

fun game_call() -> bool {
    return peek() == LexKind.Ident && peek(1) == LexKind.Dot && peek(2) == LexKind.Ident &&
    word_is(kc_cursor() + 2, "game") && peek(3) == LexKind.LParen
}

// A compile-time call. Give its literal the same contextual type and
// diagnostics as the original expression-bodied settings declaration.
fun declare_game(at: int) {
    kc_declaration(int(DeclKind.Function), at)
    id := kc_function(at, false, false, false, false)
    kc_game_result(id, at, tc_native_text("settings"), tc_native_text("Game"))
    kc_seek(at + 4)
    kc_skip_lines()
    if peek() != LexKind.LBrace {
        syntax_error(kc_cursor(), "engine:config: expected a literal")
    }
    ret := statement(Statement{kind: StmtKind.Return, token: at})
    kc_stmt_result(ret, parse_expression())
    kc_skip_lines()
    _ = expect(LexKind.RParen, "«)»")
    block := statement(Statement{kind: StmtKind.Block, token: at})
    kc_append_child(block, ret)
    kc_expression_body(id, block, ret)
    kc_declare_function(id)
}

// Verification directives own separate expression trees. They never become
// statements, constant-folding assumptions or hints to the code generator.
struct VerifyClause {
    input: bool
    expression: int
}

@safe extern fun kc_contract_target() -> int

@safe extern fun kc_contract_add(procedure, expression: int, input: bool)

@safe extern fun kc_contract_get(procedure: int, input: bool, index: int) -> int

fun parse_contract(clauses: *list[VerifyClause], at: int) {
    if peek() != LexKind.Ident || !word_is(kc_cursor(), "verify") {
        syntax_error(at, (kc_english() ? "unknown directive, expected #verify" : "неизвестная директива, ожидается #verify"))
        if peek() == LexKind.Ident {
            _ = kc_advance()
        }
        return
    }
    _ = kc_advance()
    kc_skip_lines()
    outputs := false
    for peek() == LexKind.KwIn || (peek() == LexKind.Ident && word_is(kc_cursor(), "out") && peek(1) == LexKind.Colon) {
        input := peek() == LexKind.KwIn
        if input && outputs {
            syntax_error(kc_cursor(), (kc_english() ? "in #verify, put in: conditions before out: conditions" : "в #verify условия in: ставят перед out:"))
        }
        _ = kc_advance()
        _ = expect(LexKind.Colon, (kc_english() ? "':' in #verify" : "«:» в #verify"))
        if peek() == LexKind.EOF || peek() == LexKind.Semi {
            syntax_error(kc_cursor(), (kc_english() ? "#verify requires a condition" : "#verify: требуется условие"))
            break
        }
        clauses.push(VerifyClause{input: input, expression: parse_expression()})
        outputs = outputs || !input
        if peek() != LexKind.EOF && !consume(LexKind.Semi) {
            syntax_error(kc_cursor(), (kc_english() ? "put each #verify condition on its own line" : "#verify: каждое условие на отдельной строке"))
            break
        }
        kc_skip_lines()
    }
    if !outputs {
        syntax_error(at, (kc_english() ? "#verify requires at least one out: condition" : "в #verify нужно хотя бы одно условие out:"))
    }
}

fun attach_contract(clauses: &list[VerifyClause], at: int) {
    procedure := kc_contract_target()
    if procedure == 0 || kc_tc_proc(procedure, 0) != 0 || kc_tc_proc(procedure, 5) != 0 || kc_tc_proc(procedure, 7) != 0 {
        syntax_error(at, (kc_english() ? "#verify applies to a regular function with a body" : "#verify применяется к обычной функции с телом"))
        return
    }
    for clause in &clauses {
        kc_contract_add(procedure, clause.expression, clause.input)
    }
}

export fun kc_file_syntax() {
    for consume(LexKind.Semi) {
    }
    if consume(LexKind.KwPackage) {
        kc_package_name(expect(LexKind.Ident, (kc_english() ? "a package name" : "имя пакета")))
    }
    attrs: list[Attribute]
    clauses: list[VerifyClause]
    verify_at := -1
    for peek() != LexKind.EOF {
        if consume(LexKind.Semi) {
            continue
        }
        kc_parser_recover_keywords()
        if peek() == LexKind.Hash {
            if verify_at >= 0 {
                syntax_error(kc_cursor(), (kc_english() ? "a function can have only one #verify" : "у функции может быть только один #verify"))
            }
            verify_at = kc_advance()
            parse_contract(*clauses, verify_at)
            continue
        }
        if consume(LexKind.At) {
            parse_attribute(*attrs)
            continue
        }
        at := kc_cursor()
        group := false
        if consume(LexKind.KwImport) {
            kc_declaration(int(DeclKind.Import), at)
            group = consume(LexKind.LParen)
            if group {
                if !import_group() {
                    attrs.clear()
                    continue
                }
            } else {
                import_item(at, false)
            }
        } else if game_call() && syntax_game_import(at) {
            declare_game(at)
        } else if peek() != LexKind.Ident || !named_declaration(&attrs) {
            invalid_declaration()
            continue
        }
        if verify_at >= 0 {
            attach_contract(&clauses, verify_at)
            clauses.clear()
            verify_at = -1
        }
        publish_declaration(&attrs, group)
        attrs.clear()
        kc_end_declaration()
        if !end_block() {
            _ = expect(LexKind.Semi, (kc_english() ? "end of line" : "конец строки"))
        }
    }
    if verify_at >= 0 {
        syntax_error(verify_at, (kc_english() ? "expected a function declaration after #verify" : "после #verify нужно объявление функции"))
    }
    if attrs.len > 0 {
        syntax_error(attrs[0].token, (kc_english() ? "expected a declaration after the attribute" : "после атрибута нужно объявление"))
    }
}
