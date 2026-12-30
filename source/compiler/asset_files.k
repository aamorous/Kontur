when build.os != "web" {
    // The caller owns the byte buffer. An empty file is distinct from a
    // failed read, which must not silently shorten an archive.
    fun asset_bytes(path: int) -> string {
        size := 0
        data := 0
        unsafe {
            data = kc_cli_binary(path, addr(size))
        }
        if size < 0 || (size != 0 && data == 0) {
            cli_fatal((kc_english() ? "cannot read {tr_text(path)}" : "не прочитать {tr_text(path)}"))
        }
        result: string
        if data != 0 {
            defer kc_cli_drop_binary(data)
            result.reserve(size)
            unsafe {
                for i in 0..size {
                    result.push(ptr[u8](data)[i])
                }
            }
        }
        return result
    }

    fun asset_text(path: int) -> string {
        input := cli_text(path)
        if input.error != 0 || input.nul {
            cli_fatal((kc_english() ? "cannot read {tr_text(path)}" : "не прочитать {tr_text(path)}"))
        }
        return tr_text(input.data)
    }

    fun asset_directory(root: int, relative: &string) -> int {
        path := relative.len == 0 ? root : package_child(root, relative)
        items := kc_directory(path)
        if items == 0 {
            cli_fatal((kc_english() ? "cannot read directory {tr_text(path)}" : "не прочитать каталог {tr_text(path)}"))
        }
        return items
    }

    fun asset_child(relative, name: &string) -> string {
        if relative.len == 0 {
            return name.clone()
        }
        return "{relative}/{name}"
    }

    fun asset_subdirs(paths, root: int, relative: &string, depth: int) {
        if depth > 128 {
            cli_fatal((kc_english() ? "directory nesting too deep in {tr_text(root)}" : "слишком глубокая вложенность каталогов в {tr_text(root)}"))
        }
        cli_word(paths, relative)
        items := asset_directory(root, relative)
        defer kc_directory_close(items)
        for i in 0..kc_directory_length(items) {
            if kc_directory_entry(items, i, true) != 0 {
                name := tr_text(kc_directory_entry(items, i, false))
                asset_subdirs(paths, root, asset_child(relative, &name), depth + 1)
            }
        }
    }

    // Directories in path order, followed by their files in filename order.
    // Sorting all files by the full path would put some child files before
    // the last file in their parent.
    fun asset_paths(root: int) -> list[string] {
        paths := kc_cli_args()
        defer kc_cli_release(paths)
        asset_subdirs(paths, root, "", 0)
        kc_cli_sort(paths)
        files: list[string]
        for i in 0..kc_native_word(paths, -1) {
            relative := driver_arg(paths, i)
            items := asset_directory(root, &relative)
            for j in 0..kc_directory_length(items) {
                if kc_directory_entry(items, j, true) == 0 {
                    name := tr_text(kc_directory_entry(items, j, false))
                    files.push(asset_child(&relative, &name))
                }
            }
            kc_directory_close(items)
        }
        return files
    }

    fun asset_base64(bytes: &string, out: *string) {
        abc := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        out.reserve(out.len + (bytes.len + 2) / 3 * 4)
        at := 0
        for at < bytes.len {
            v := int(bytes[at]) << 16
            if at + 1 < bytes.len {
                v |= int(bytes[at + 1]) << 8
            }
            if at + 2 < bytes.len {
                v |= int(bytes[at + 2])
            }
            out.push(abc[v >> 18])
            out.push(abc[(v >> 12) & 63])
            out.push(at + 1 < bytes.len ? abc[(v >> 6) & 63] : u8('='))
            out.push(at + 2 < bytes.len ? abc[v & 63] : u8('='))
            at += 3
        }
    }
}
