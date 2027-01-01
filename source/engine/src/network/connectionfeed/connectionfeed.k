package connectionfeed

import "std:build"
import "std:crypto"
import "std:http"
import "std:os"
import "std:process"
import "std:strings"
import "connectionfile"

pub struct Lookup {
    pub pending: bool
    request: http.Request
    helper: process.Handle
    temporary: string
}

pub fun empty() -> Lookup = {request: http.empty_request()}

pub fun cancel(state: *Lookup) {
    if state.temporary != "" {
        process.close(state.helper)
        _ = os.remove(state.temporary)
        state.temporary.clear()
    } else if state.pending {
        http.cancel(*state.request)
    }
    state.pending = false
}

pub fun start(state: *Lookup, url: &string) {
    cancel(*state)
    when build.os == "linux" {
        // The native socket transport connects directly. curl honours HTTPS_PROXY and NO_PROXY.
        proxy := os.env("https_proxy") or (os.env("HTTPS_PROXY") or "")
        if proxy != "" && url.starts("https://") {
            suffix := crypto.hex(crypto.random(16))
            path := os.path_join(os.env("TMPDIR") or "/tmp", "workspace-connections-{suffix}")
            switch os.write_atomic(&path, "", replace_existing: false) {
            case ok:
                args: list[string] = {"curl", "--disable", "--silent", "--fail", "--proto", "=https", "--max-time", "8",
                    "--max-filesize", "{connectionfile.MAX_DOCUMENT}", "--output", path.clone(), "--", url.clone()}
                switch handle in process.start(&args, output_limit: connectionfile.MAX_DOCUMENT) {
                case ok:
                    state.helper = handle
                    state.temporary = path.take()
                    state.pending = true
                    return
                case fail:
                    _ = os.remove(&path)
                }
            case fail:
            }
        }
    }
    state.request = http.get(url, timeout: 8, max_bytes: connectionfile.MAX_DOCUMENT)
    state.pending = true
}

file fun decode(text, name, public_key, reader_key: &string) -> connectionfile.Entry or string {
    body := connectionfile.verified_body(text, public_key)?
    return connectionfile.read_entry(&body, name, reader_key)
}

pub fun poll_entry(state: *Lookup, name, public_key, reader_key: &string) -> connectionfile.Entry ? or string {
    if !state.pending {
        return ok none
    }
    if state.temporary != "" {
        code := process.poll(state.helper)
        if code == -1 {
            return ok none
        }
        defer cancel(*state)
        if code != 0 {
            return fail "Не удалось загрузить список адресов через HTTPS-прокси"
        }
        text := os.read_file(state.temporary, connectionfile.MAX_DOCUMENT)?
        return ok decode(&text, name, public_key, reader_key)?
    }
    if result := http.done(*state.request) {
        state.pending = false
        switch response in result {
        case fail:
            return fail response
        case ok:
            if response.status != 200 {
                return fail "Список адресов: HTTP {response.status}"
            }
            return ok decode(response.body, name, public_key, reader_key)?
        }
    }
    return ok none
}

pub fun poll(state: *Lookup, name, public_key, reader_key: &string) -> list[string] ? or string {
    result := poll_entry(*state, name, public_key, reader_key)?
    if entry := result {
        return ok entry.connection.clone()
    }
    return ok none
}
