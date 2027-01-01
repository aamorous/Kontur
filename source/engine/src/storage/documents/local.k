package documents

import "std:build"

when build.os == "linux" {
    import native "./local.h"

    pub struct LocalItem {
        pub directory, writable: bool
        pub size, modified: i64
    }

    // A symbolic link or special file is absent from this regular file/tree view.
    pub fun local_stat(path: &string) -> LocalItem or Error {
        unsafe {
            data: native.ke_local_metadata
            result := native.ke_local_stat(path, addr(data))
            if result == 0 {
                return fail Error.Missing
            }
            if result < 0 {
                return fail Error.Denied
            }
            return ok LocalItem{directory: data.kind == 2, writable: data.writable != 0,
                size: data.size, modified: data.modified}
        }
    }

    pub fun local_real(path: &string) -> string or Error {
        unsafe {
            data: u8[8192]
            if native.ke_local_real(path, addr(data[0]), data.len) == 0 {
                return fail Error.Missing
            }
            return ok string(data).clone()
        }
    }

    pub fun local_mkdir(path: &string) -> void or Error {
        unsafe {
            result := native.ke_local_mkdir(path)
            if result <= 0 {
                return fail result == 0 ? Error.Busy : Error.Denied
            }
        }
        return ok
    }
}
