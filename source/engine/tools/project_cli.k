// Entry used to generate the project commands embedded in kontur.c.
import "./builder"
import "std:temp"

// The loader immediately copies these temporary strings into its source arena.
export fun kb_game_module(input: ptr[u8]) -> ptr[u8] {
    unsafe {
        switch result in builder.game_module(string(input)) {
        case ok:
            return temp.cstr(result)
        case fail:
            return temp.cstr("!{result}")
        }
    }
}

export fun kb_engine_resource(input: ptr[u8]) -> ptr[u8] {
    unsafe {
        switch result in builder.source_resource(string(input)) {
        case ok:
            return temp.cstr(result)
        case fail:
            return temp.cstr("!{result}")
        }
    }
}

export fun kb_installed_shaderc() -> ptr[u8] {
    unsafe {
        switch result in builder.installed_shaderc() {
        case ok:
            return temp.cstr(result)
        case fail:
            return temp.cstr("!{result}")
        }
    }
}

export fun kb_installed_engine() -> ptr[u8] {
    unsafe {
        switch result in builder.installed_engine() {
        case ok:
            return temp.cstr(result)
        case fail:
            return temp.cstr("!{result}")
        }
    }
}

fun main(args: list[string]) {
    builder.project_entry(args)
}
