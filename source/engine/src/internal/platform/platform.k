// Physical window dimensions. system owns the window and its event loop.
package platform

when build.os == "linux" {
    @c("lib", "X11", "Xi", "dl", "pthread")
    @c("flag", "-D_POSIX_C_SOURCE=200809L")
}

// Android loads the activity and JNI callbacks by name. JNIEXPORT and
// Kontur exports stay public. Other native helpers can be dead-stripped.
when build.os == "android" && !build.debug {
    @c("flag", "-fvisibility=hidden")
}

when build.os == "android" {
    @c("lib", "dl")
    import android "../../../platform/android/jni.h"
    import "std:xz"
    import "viewport"
}
import text_backend "../../input/textinput/native.h"
import wnd "../../../platform/window/window.h"

pub fun width() -> int {
    unsafe {
        return int(wnd.width())
    }
}

pub fun height() -> int {
    unsafe {
        return int(wnd.height())
    }
}

import host "./bootstrap.h"
import "std:temp"

when build.os == "android" {
    // Metadata only. The first operation still checks the loaded library's ABI.
    pub fun has_packed_library(name: &string) -> bool {
        unsafe {
            return host.ke_has_packed_library(temp.cstr(name)) != 0
        }
    }

    // Android installs executable PIEs carried as native libraries here.
    pub fun native_library_dir() -> string {
        unsafe {
            return string(host.ke_native_library_dir()).clone()
        }
    }

    // Opt in before starting the Android window to receive Back on the engine thread.
    pub fun enable_android_back() {
        unsafe {
            host.ke_enable_android_back()
        }
    }

    pub fun take_android_back() -> bool {
        unsafe {
            return host.ke_take_android_back() != 0
        }
    }

    pub fun copy_android_keyboard_report() -> bool {
        unsafe {
            return host.ke_copy_android_keyboard_report() != 0
        }
    }

    pub fun android_window_palette(background, navigation: u32) {
        unsafe {
            host.ke_android_window_palette(background, navigation)
        }
    }

    // Dark icons over a light app surface. System bar visibility and layout stay unchanged.
    pub fun android_system_bar_icons(status_dark, navigation_dark: bool) {
        unsafe {
            android.engine_android_system_bar_icons(wnd.android_get_native_activity(), status_dark ? 1 : 0, navigation_dark ? 1 : 0)
        }
    }

    pub struct AndroidAccessibilityNode {
        pub id: int
        pub label: string
        pub bounds: viewport.Rect
        pub enabled, selected: bool
    }

    pub struct AndroidAccessibilityClick {
        pub id, context: int
    }

    // Publish only visible command controls. Use system.screen().scale, stable
    // positive ids, and a new context when a screen or panel reuses those ids.
    // An empty snapshot removes the controls. Order is traversal order.
    pub fun publish_android_accessibility(nodes: &list[AndroidAccessibilityNode], scale: f32, context: int) {
        w, h := width(), height()
        data: list[i32]
        labels := "".clone()
        if scale > 0 && scale <= 32 && w > 0 && h > 0 {
            screen := viewport.View{pixels_w: w, pixels_h: h, scale: scale}
            for node in &nodes {
                if data.len == 256 * 8 {
                    break
                }
                b := &node.bounds
                if node.id <= 0 || node.id > 2147483647 || node.label.len == 0 || node.label.len > 256 ||
                !(b.x >= -1048576 && b.y >= -1048576 && b.x <= 1048576 && b.y <= 1048576 &&
                    b.w > 0 && b.h > 0 && b.w <= 1048576 && b.h <= 1048576) {
                    continue
                }
                rect := viewport.scissor(screen, b)
                if rect[2] == 0 || rect[3] == 0 {
                    continue
                }
                flags := (node.enabled ? 1 : 0) | (node.selected ? 2 : 0)
                for field in &i32[8] {
                    i32(node.id), i32(rect[0]), i32(rect[1]), i32(rect[0] + rect[2]),
                    i32(rect[1] + rect[3]), i32(flags), i32(labels.len), i32(node.label.len)
                } {
                    data.push(field)
                }
                labels.push(node.label)
            }
        }
        unsafe {
            records: ptr[i32]
            if data.len > 0 {
                records = addr(data[0])
            }
            android.engine_android_publish_accessibility(wnd.android_get_native_activity(), context as i32, i32(w), i32(h),
                records, i32(data.len / 8), ptr[u8](labels), i32(labels.len))
        }
    }

    pub fun take_android_accessibility_click() -> AndroidAccessibilityClick? {
        id, context: i32
        unsafe {
            if android.engine_android_take_accessibility_click(addr(id), addr(context)) != 0 {
                return AndroidAccessibilityClick{id: int(id), context: int(context)}
            }
        }
        return none
    }

    // Request a rate for the current native surface. Zero clears the request.
    pub fun android_set_frame_rate(hz: f32) -> int {
        unsafe {
            return int(wnd.android_set_frame_rate(hz))
        }
    }

    pub struct AndroidResources {
        pub cores, available_mib, total_mib: int
    }

    // A foreground snapshot. Available memory belongs to the whole system.
    pub fun android_resources() -> AndroidResources {
        unsafe {
            memory: i64[2]
            cores := android.engine_android_resource_info(wnd.android_get_native_activity(), addr(memory[0]))
            return {cores: int(cores), available_mib: int(memory[0] / 1048576), total_mib: int(memory[1] / 1048576)}
        }
    }

    // ActivityManager.MemoryInfo.lowMemory remains available on Android 15
    // where the legacy onLowMemory callback is no longer delivered.
    pub fun android_low_memory() -> bool {
        unsafe {
            return android.engine_android_low_memory(wnd.android_get_native_activity()) != 0
        }
    }

    pub fun android_open_downloads() -> bool {
        unsafe {
            return android.engine_android_open_downloads(wnd.android_get_native_activity()) != 0
        }
    }

    pub fun android_launch_package(name: &string) -> bool {
        unsafe {
            return android.engine_android_launch_package(wnd.android_get_native_activity(), temp.cstr(name)) != 0
        }
    }

    pub fun android_download_directory() -> string {
        unsafe {
            path: u8[4096]
            if android.engine_android_download_directory(wnd.android_get_native_activity(), addr(path[0]), i32(path.len)) != 0 {
                return string(addr(path[0])).clone()
            }
        }
        return ""
    }

    pub fun android_download(url, filename: &string) -> i64 {
        unsafe {
            return android.engine_android_download(wnd.android_get_native_activity(), temp.cstr(url), temp.cstr(filename))
        }
    }

    // 0 means pending, 1 complete, and -1 failed or unavailable.
    pub fun android_download_status(id: i64) -> int {
        unsafe {
            return int(android.engine_android_download_status(wnd.android_get_native_activity(), id))
        }
    }
}

// Host strings are copied before returning: polling another event or resetting
// temporary memory cannot invalidate an earlier result. none means no event;
// a present empty string is a valid edit (clear the field).
pub fun storage_path() -> string {
    unsafe {
        return string(host.ke_storage_path()).clone()
    }
}

pub fun ui_scale() -> f32 {
    unsafe {
        return host.ke_ui_scale()
    }
}

pub fun flush_storage() -> bool {
    unsafe {
        return host.ke_flush_storage() != 0
    }
}

pub fun state_storage_ready() -> bool {
    unsafe {
        return host.ke_state_storage_ready() != 0
    }
}

pub fun flush_state_storage() {
    unsafe {
        host.ke_flush_state_storage()
    }
}

// A ticket acknowledges this write and every earlier write, not an unrelated
// preferences/draft flush. Native filesystem writes are already synchronous.
pub fun flush_state_storage_ticket() -> int {
    unsafe {
        return host.ke_flush_state_storage_ticket()
    }
}

// Non-consuming durable status: 0 pending, 1 succeeded, -1 failed.
pub fun state_storage_status(ticket: int) -> int {
    unsafe {
        return host.ke_state_storage_status(ticket)
    }
}

// Asynchronous results: 0 pending, 1 succeeded, -1 failed/cancelled.
pub fun take_state_storage_result() -> int {
    unsafe {
        return host.ke_take_state_storage_result()
    }
}

pub fun take_save_result() -> int {
    unsafe {
        return host.ke_take_save_result()
    }
}

pub fun take_export_result() -> int {
    unsafe {
        return host.ke_take_export_result()
    }
}

// Android SAF directory export:0 pending,1 complete,-1 cancelled,-2 failed.
pub fun take_folder_export_result() -> int {
    unsafe {
        return host.ke_take_folder_export_result()
    }
}

pub fun export_folder(source_folder, name: &string) -> bool {
    if source_folder == "" || name == "" {
        return false
    }
    unsafe {
        return host.ke_export_folder(temp.cstr(source_folder), temp.cstr(name)) != 0
    }
}

pub fun saved_name() -> string {
    unsafe {
        return string(host.ke_saved_name()).clone()
    }
}

pub fun take_open() -> string? {
    unsafe {
        path := host.ke_take_open()
        if path == {} {
            return none
        }
        return string(path).clone()
    }
}

pub fun take_text() -> string? {
    unsafe {
        text := host.ke_take_text()
        if text == {} {
            return none
        }
        return string(text).clone()
    }
}

pub fun open_attachment() {
    unsafe {
        host.ke_open_attachment()
    }
}

pub fun open_document() {
    unsafe {
        host.ke_open_document()
    }
}

pub fun set_save_name(name: &string) {
    unsafe {
        host.ke_set_save_name(temp.cstr(name))
    }
}

pub fun save_document() {
    unsafe {
        host.ke_save_document()
    }
}

pub fun export_document(format: int) -> bool {
    // Keep the range in sync with ke_export_document.
    if format < 0 || format > 14 {
        return false
    }
    unsafe {
        return host.ke_export_document(format) != 0
    }
}

pub fun edit_text() {
    unsafe {
        host.ke_edit_text()
    }
}

pub struct EditedValue {
    pub request: int
    pub accepted: bool
    pub value: string
}

// Android prompt options. URI displays an editable address without asking
// the keyboard to suggest or learn text. Only SECRET hides the characters.
pub const EDIT_DARK = 1
pub const EDIT_NUMBER = 2
pub const EDIT_MULTILINE = 4
pub const EDIT_SECRET = 8
pub const EDIT_URI = 16

pub fun edit_value(value, caption: &string, flags, limit, request: int) {
    unsafe {
        host.ke_edit_value(temp.cstr(value), temp.cstr(caption), i32(flags), i32(limit), i32(request))
    }
}

pub fun take_edit_value() -> EditedValue? {
    id, accepted: i32 = 0, 0
    unsafe {
        text := host.ke_take_edit_value(addr(id), addr(accepted))
        if text == {} {
            return none
        }
        return EditedValue{request: int(id), accepted: accepted != 0, value: string(text).clone()}
    }
}

pub fun startup_stage(message: &string) {
    unsafe {
        host.ke_startup_stage(temp.cstr(message))
    }
}

// Browser origin only. Never include the document path, query or fragment.
pub fun page_origin() -> string {
    unsafe {
        return string(host.ke_page_origin()).clone()
    }
}

// Diagnostics only. Native allocation counter is supplied by the host runner.
pub fun allocation_probe(begin: bool) -> int {
    unsafe {
        return host.ke_allocation_probe(begin ? 1 : 0)
    }
}

pub fun report_error(message: &string) {
    unsafe {
        host.ke_report_error(temp.cstr(message))
    }
}

// Seconds since midnight in the device's current time zone.
pub fun local_day_seconds() -> int? {
    unsafe {
        seconds := int(host.ke_local_day_seconds())
        if seconds < 0 {
            return none
        }
        return seconds
    }
}
