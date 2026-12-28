when build.os != "web" {
    // Only the project driver and its private inputs go into this stage.
    // Renderer and game assets stay in the archive until a project uses them.
    fun self_project_input(name: &string) -> bool {
        if sh_starts(name, "engine/tools/builder/") {
            return !path_suffix(name, "_test.k") && (path_suffix(name, ".k") || path_suffix(name, ".c") || path_suffix(name, ".h"))
        }
        return name == "engine/tools/project_cli.k" || name == "engine/src/internal/palette/palette.k" ||
        sh_starts(name, "engine/vendor/stb/") || sh_starts(name, "engine/src/ui/font/native.") ||
        name == "engine/src/graphics/image/stb_alloc.h"
    }

    fun self_project_sources(work: int, source: &string) -> bool {
        marker := "\n//@engine-archive\n"
        stop := "\n//@end\n"
        at := text_find(source, &marker, 0)
        if at < 0 {
            return false
        }
        at += marker.len
        for kf_prefix(source, at, "//@file engine/") {
            at += 8
            nl := text_find(source, "\n", at)
            if nl < 0 {
                return false
            }
            name := &source[at..nl]
            end := text_find(source, &stop, nl)
            if end < 0 || kb_contains(name, "..") || kb_contains(name, "\\") || kb_contains(name, ":") {
                return false
            }
            if self_project_input(name) {
                file := package_child(work, name)
                kc_sh_fs(8, kc_path_parent(file), 0)
                if !cli_save(file, source[nl + 1..end + 1]) {
                    return false
                }
            }
            at = end + stop.len
        }
        return kf_prefix(source, at, "//@engine-end\n") && kc_path_kind(package_child(work, "engine/tools/project_cli.k")) == 1
    }

    // Keep generated C in native process buffers. Capturing two generations
    // through string interpolation would copy both large translation units.
    fun self_capture(command: int) -> int {
        result := kc_cli_capture(command, 0)
        kc_cli_release(command)
        errors := kc_cli_result(result, 2)
        if errors != 0 {
            kc_cli_write(errors, true)
        }
        if kc_cli_result(result, 0) != 0 {
            return 0
        }
        return kc_cli_result(result, 1)
    }

    fun self_project_c(compiler, work: int) -> int {
        command := kc_cli_args()
        kc_cli_push(command, compiler)
        cli_word(command, "self")
        cli_word(command, "project-c")
        kc_cli_push(command, package_child(work, "engine/tools/project_cli.k"))
        code := self_capture(command)
        if code != 0 {
            unsafe {
                if text_find(string(ptr[u8](code)), "int main(int argc, char **argv)", 0) >= 0 {
                    return code
                }
            }
        }
        return 0
    }
}
