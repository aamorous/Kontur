package syntaxtree

@test fun structural_ranges_ignore_literals_and_recover_incomplete_code() -> void or string {
    cases: list[string] = {"go", "c", "cpp", "lua", "python", "rust", "javascript", "typescript", "tsx", "json"}
    sources: list[string] = {"package main\nfunc f() {{\n s := \"{{not a block}}\"\n}}\n", "void f() {{\n puts(\"}}\");\n}}", "class A {{\n void f() {{}}\n}};", "function f()\n print(\"end\")\nend", "def f():\n print('def fake():')\n", "fn f() {{\n let x = \"}}\";\n}}", "function f() {{\n let x = '}}';\n}}", "function f(): void {{\n let x: string = '}}';\n}}", "function f() {{\n return <span />;\n}}", "{{\"a\": [1,2]}}"}
    kinds: list[string] = {"function_declaration", "function_definition", "class_specifier", "function_declaration", "function_definition", "function_item", "function_declaration", "function_declaration", "function_declaration", "object"}
    for i in 0..cases.len {
        assert(supported(cases[i]))
        r := ranges(sources[i], cases[i], {kinds[i]})?
        assert(r.len == 1 && r[0].begin >= 0 && r[0].end <= sources[i].len)
    }
    broken := ranges("package main\nfunc f() {{\n if true {{\n", "go", {"block", "function_declaration"})?
    assert(broken.len > 0)
    assert(!supported("kontur"))
    return ok
}
