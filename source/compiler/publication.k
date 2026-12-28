when build.os != "web" {
    @safe extern fun kc_cli_problem() -> int

    @safe extern fun kc_cli_preserve(path, backup: int) -> int

    fun cc_replace(from, to: int) -> bool {
        if kc_sh_replace(from, to) {
            return true
        }
        problem := tr_text(kc_cli_problem())
        cli_write("kontur: cannot publish {tr_text(to)}: {problem}\n", true)
        return false
    }

    // Always replace the executable last. Until it succeeds a failed
    // publication can restore the previous C file alongside the old image.
    fun cc_publish(binary, dest: int, keep: bool) -> bool {
        if !keep {
            return cc_replace(binary, dest)
        }
        source := tc_native_text("{tr_text(binary)}.c")
        sidecar := tc_native_text("{tr_text(dest)}.c")
        backup := tc_native_text("{tr_text(binary)}.previous")
        saved := kc_cli_preserve(sidecar, backup)
        if saved < 0 {
            problem := tr_text(kc_cli_problem())
            cli_write("kontur: cannot publish {tr_text(sidecar)}: {problem}\n", true)
            return false
        }
        changed := cc_replace(source, sidecar)
        if changed && cc_replace(binary, dest) {
            if saved > 0 {
                kc_sh_fs(11, backup, 0)
            }
            return true
        }
        if saved > 0 {
            if !kc_sh_replace(backup, sidecar) {
                cli_write("kontur: failed to restore {tr_text(sidecar)}, previous file retained at {tr_text(backup)}\n", true)
            }
        } else if changed && kc_sh_fs(11, sidecar, 0) == 0 {
            cli_write("kontur: failed to remove {tr_text(sidecar)}\n", true)
        }
        return false
    }
}
