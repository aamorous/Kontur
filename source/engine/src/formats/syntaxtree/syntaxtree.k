// Generic native parser access; callers choose node types in Kontur.
package syntaxtree

@c("include", "engine:vendor")
@c("include", "engine:vendor/syntax-tree/core/lib/include")
@c("include", "engine:vendor/syntax-tree/core/lib/src")
@c("include", "engine:vendor/syntax-tree/typescript/tsx/src")
@c("include", "engine:vendor/syntax-tree/c/src/ksyntax_c.inc.kxz")
@c("include", "engine:vendor/syntax-tree/cpp/src/ksyntax_cpp.inc.kxz")
@c("include", "engine:vendor/syntax-tree/go/src/ksyntax_go.inc.kxz")
@c("include", "engine:vendor/syntax-tree/javascript/src/ksyntax_javascript.inc.kxz")
@c("include", "engine:vendor/syntax-tree/json/src/ksyntax_json.inc.kxz")
@c("include", "engine:vendor/syntax-tree/lua/src/ksyntax_lua.inc.kxz")
@c("include", "engine:vendor/syntax-tree/python/src/ksyntax_python.inc.kxz")
@c("include", "engine:vendor/syntax-tree/rust/src/ksyntax_rust.inc.kxz")
@c("include", "engine:vendor/syntax-tree/typescript/tsx/src/ksyntax_tsx.inc.kxz")
@c("include", "engine:vendor/syntax-tree/typescript/typescript/src/ksyntax_typescript.inc.kxz")
@c("flag", "-std=c11")
when build.os == "linux" {
    @c("flag", "-D_POSIX_C_SOURCE=200809L", "-D_DEFAULT_SOURCE")
}
import native "./native.h"
import lang_go "./go.h"
import lang_c "./c.h"
import lang_cpp "./cpp.h"
import lang_lua "./lua.h"
import lang_python "./python.h"
import lang_rust "./rust.h"
import lang_javascript "./javascript.h"
import lang_typescript "./typescript.h"
import lang_tsx "./tsx.h"
import lang_json "./json.h"

pub struct Range {
    pub begin, end, first, last: int
}

fun grammar(name: &string) -> ptr[void] {
    unsafe {
        switch name {
        case "go":
            return lang_go.ksyntax_go()
        case "c":
            return lang_c.ksyntax_c()
        case "cpp":
            return lang_cpp.ksyntax_cpp()
        case "lua":
            return lang_lua.ksyntax_lua()
        case "python":
            return lang_python.ksyntax_python()
        case "rust":
            return lang_rust.ksyntax_rust()
        case "javascript":
            return lang_javascript.ksyntax_javascript()
        case "typescript":
            return lang_typescript.ksyntax_typescript()
        case "tsx":
            return lang_tsx.ksyntax_tsx()
        case "json":
            return lang_json.ksyntax_json()
        }
        return {}
    }
}

pub fun supported(name: &string) -> bool {
    return grammar(name) != {}
}

pub fun ranges(source, language: &string, kinds: &list[string]) -> list[Range] or string {
    if source.len > 0xffffffff {
        return fail "Tree-sitter: document too large"
    }
    out: list[Range]
    unsafe {
        ctx := native.ksyntax_open(grammar(language), ptr[void](source), u32(source.len))
        if ctx == {} {
            return fail "Tree-sitter: parser unavailable"
        }
        defer native.ksyntax_close(ctx)
        node: native.ksyntax_node
        for native.ksyntax_next(ctx, addr(node)) {
            kind := &string(node.kind)
            for wanted in &kinds {
                if wanted == kind {
                    out.push({int(node.begin), int(node.end), int(node.first), int(node.last)})
                    break
                }
            }
        }
    }
    return ok out
}
