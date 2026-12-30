when build.os != "web" {
    // Build next to the requested output. A missing tool, failed signature
    // check or interrupted compression must leave the previous APK intact.
    fun self_lab(root, requested: int) -> bool {
        project := kc_path_full(lab_directory(root))
        input := package_child(project, "dev/assemble.k")
        if kc_path_kind(input) != 1 {
            cli_fatal((kc_english() ? "Kontur Lab: missing {tr_text(input)}" : "Kontur Lab: нет {tr_text(input)}"))
        }
        target := requested == 0 ? package_child(project, ".build/android/kontur-lab.apk") : requested
        path := tr_text(target)
        format := path_suffix(&path, ".apk.xz") ? "apk.xz" : "apk"
        if format == "apk" && !path_suffix(&path, ".apk") {
            cli_fatal("kontur self lab [output.apk|output.apk.xz]")
        }
        out := kc_path_full(target)
        folder := kc_path_parent(out)
        kc_sh_fs(8, folder, 0)
        work := kc_cli_workdir(folder)
        if work == 0 {
            cli_fatal((kc_english() ? "Kontur Lab: cannot create a working directory next to {path}" : "Kontur Lab: нет рабочей папки рядом с {path}"))
        }
        defer kc_cli_remove_tree(work)
        exe := kc_sh_fs(6, 0, 0)
        command := kc_cli_args()
        defer kc_cli_release(command)
        kc_cli_push(command, exe)
        cli_word(command, "run")
        kc_cli_push(command, input)
        cli_word(command, "--")
        kc_cli_push(command, exe)
        kc_cli_push(command, project)
        kc_cli_push(command, root)
        kc_cli_push(command, development_path(root, "bench"))
        kc_cli_push(command, work)
        cli_word(command, info_on_path("javac") ? "javac" : "java")
        cli_word(command, &format)
        if kc_cli_here(command) != 0 {
            return false
        }
        signed := package_child(work, "kontur-lab.{format}")
        size := kc_info_size(signed)
        if size <= 0 || !kc_sh_replace(signed, out) {
            cli_write((kc_english() ? "Kontur Lab: cannot write {path}\n" : "Kontur Lab: не удалось записать {path}\n"), true)
            return false
        }
        cli_write((kc_english() ? "{path}: {size / 1024} KB\n" : "{path}: {size / 1024} КБ\n"))
        return true
    }
}
