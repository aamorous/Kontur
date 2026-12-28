// Transport helpers for applications and services. The public protocol name
// is a routing hint only. Always authorize access to private data separately.
package appclient

import "std:strings"
import "std:url"

pub fun endpoint(raw: &string) -> string {
    base := strings.trim(raw).clone()
    for base.len > 0 && base[base.len - 1] == '/' {
        base = base[0..base.len - 1].clone()
    }
    address := url.parse(&base) or return ""
    if !address.has_authority || address.host == "" || address.has_userinfo || address.has_query || address.has_fragment {
        return ""
    }
    if address.has_port {
        port := strings.parse_int(address.port) or return ""
        if port <= 0 || port > 65535 {
            return ""
        }
    }
    local := address.host == "localhost" || address.host == "127.0.0.1" || address.host == "::1"
    if address.scheme != "https" && !(local && address.scheme == "http") {
        return ""
    }
    return base
}

pub fun valid_id(id: &string) -> bool {
    if id.len == 0 || id.len > 255 || id == "true" || id == "false" {
        return false
    }
    for c in &id {
        if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '_' || c == '-' || c == '.') {
            return false
        }
    }
    return true
}

pub fun headers(id: &string, token: &string = "") -> map[string, string] {
    h: map[string, string]
    if valid_id(id) {
        h["X-Kontur-Client"] = "{id}/1"
        if token != "" {
            h["Authorization"] = "Bearer {token}"
        }
    }
    return h
}

// std:http normalizes incoming header names to lowercase.
pub fun accepts(h: &map[string, string], id: &string) -> bool {
    return valid_id(id) && (h.get("x-kontur-client") or "") == "{id}/1"
}
