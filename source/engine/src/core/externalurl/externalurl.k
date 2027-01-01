// Application-owned browser adapter. No document is downloaded by the app.
package externalurl

import "std:strings"
import "std:temp"
import host "./native.h"

pub fun valid(url: &string) -> bool {
    if url.len < 9 || url.len > 8192 || !url.starts("https://") {
        return false
    }
    for byte in &url {
        if byte <= 32 || byte == 127 {
            return false
        }
    }
    end := url.len
    for i in 8..url.len {
        if url[i] == '/' || url[i] == '?' || url[i] == '#' {
            end = i
            break
        }
    }
    if end <= 8 {
        return false
    }
    authority := url[8..end]
    if authority.contains("@") || authority.contains("\\") {
        return false
    }
    for ch in &authority {
        if !((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') || ch == '.' || ch == '-' || ch == ':') {
            return false
        }
    }
    return true
}

pub fun open(url: &string) -> bool {
    if !valid(url) {
        return false
    }
    unsafe {
        return host.kontur_open_https(temp.cstr(url)) != 0
    }
}

pub fun poll() {
    unsafe {
        host.kontur_url_poll()
    }
}
