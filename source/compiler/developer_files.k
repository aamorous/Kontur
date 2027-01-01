// Tests and benchmarks live in dev/, examples under docs/. Keep the older
// layouts readable when checking a different source tree.
fun development_path(root: int, relative: &string) -> int {
    if relative == "web" && kc_path_kind(package_child(root, "source/web")) == 2 {
        return package_child(root, "source/web")
    }
    slash := text_find(relative, "/", 0)
    group := &relative[..slash < 0 ? relative.len : slash]
    base := group == "examples" ? "docs" : (group == "bench" || group == "tests") ? "dev" : ""
    if base.len != 0 && kc_path_kind(package_child(root, "{base}/{group}")) == 2 {
        return package_child(root, "{base}/{relative}")
    }
    if (group == "docs" || base.len != 0) && kc_path_kind(package_child(root, group)) != 2 {
        old := package_child(kc_path_parent(root), "{group}/lang")
        if kc_path_kind(old) == 2 {
            return slash < 0 ? old : package_child(old, relative[slash + 1..])
        }
    }
    return package_child(root, relative)
}

when build.os != "web" {
    fun developer_work() -> int {
        work := kc_cli_workdir(kc_path_full(kc_cli_tmp()))
        if work == 0 {
            cli_fatal((kc_english() ? "kontur self: no temporary directory" : "kontur self: нет временного каталога"))
        }
        return work
    }

    fun developer_programs(root: int, packages: bool) -> list[string] {
        files: list[string]
        for group in & {"tests", "examples"} {
            folder := development_path(root, group)
            entries := kc_directory(folder)
            if entries == 0 {
                continue
            }
            for i in 0..kc_directory_length(entries) {
                name := tr_text(kc_directory_entry(entries, i, false))
                if kc_directory_entry(entries, i, true) != 0 {
                    if packages && !kf_excluded(&name) {
                        files.push("{tr_text(package_child(folder, &name))}/")
                    }
                } else if path_suffix(&name, ".k") && (packages || group == "examples" || digit(name[0])) {
                    files.push(tr_text(package_child(folder, &name)))
                }
            }
            kc_directory_close(entries)
        }
        return files
    }

    fun developer_export(compiler: int, path: &string, environment: int = 0) -> CliProcess =
    cli_capture(host_args({tr_text(compiler), "c", path.clone(), "--raw"}), environment)
}
