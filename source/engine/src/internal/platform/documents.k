package platform

import "std:os"
import "std:strings"

when build.os == "android" {
    import android "../../../platform/android/jni.h"
    import wnd "../../../platform/window/window.h"
}

// Only a private staging file directly in storage_path() is accepted.
// The selected document's display name is UI text, never a path component.
fun staging_file(root, path: &string) -> bool {
    if root.len < 2 || root[0] != '/' || !strings.starts(path, "{root}/") || path.len > 510 {
        return false
    }
    name := &path[root.len + 1..]
    return name.len > 0 && name.len <= 180 && name != "." && name != ".." &&
    !name.contains("/") && !name.contains("\\") && !name.contains("\0") && !name.ends(".done")
}

pub fun pick_document(path, title: &string, save: bool, max_bytes: int = 64 * 1024 * 1024) -> bool {
    when build.os == "android" {
        if !staging_file(storage_path(), path) || title.len > 510 || title.contains("\0") ||
        max_bytes < 1 || max_bytes > 1024 * 1024 * 1024 || (save && (title.len == 0 || !os.exists(path))) {
            return false
        }
        marker := "{path}.done"
        _ = os.remove(&marker)
        if os.exists(&marker) {
            return false
        }
        unsafe {
            return android.engine_android_pick(wnd.android_get_native_activity(), save ? 1 : 0, ptr[u8](path), i32(path.len),
                ptr[u8](title), i32(title.len), i32(max_bytes)) != 0
        }
    } else {
        return false
    }
}

pub fun take_document_result(path: &string) -> string? {
    when build.os == "android" {
        if !staging_file(storage_path(), path) {
            return none
        }
        marker := "{path}.done"
        if !os.exists(&marker) {
            return none
        }
        answer := os.read_file(&marker, 4096) or "error Не удалось прочитать результат"
        _ = os.remove(&marker)
        return answer
    } else {
        return none
    }
}
