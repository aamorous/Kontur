package documents

import "std:build"

pub const directory_mime = "vnd.android.document/directory"

pub enum Error {
    Unavailable
    Denied
    Missing
    NoActivity
    Unsupported
    DifferentProvider
    Invalid
    Changed
    Busy
    Limit
    Failed
}

// The same document can have different permission-bearing URIs under overlapping
// trees. Key identifies the provider/document while uri retains the specific grant.
pub struct Item {
    pub uri, key, name, mime, grant: string
    pub size, modified: i64
    pub can_create, can_rename, can_delete, can_move, virtual_file: bool
    pub available, writable: bool
}

pub struct Batch {
    pub rows: list[Item]
    pub partial: bool
}

pub struct Selection {
    pub finished: bool
    pub grant: string
}

pub struct Digest {
    pub size: i64
    pub digest: string
}

when build.os == "android" {
    import "std:crypto"
    import "std:json"
    import bridge "./android.h"

    struct Request {
        op, uri, parent, target, name, mime: string
        limit, modified: i64
        edge: int
    }

    struct Reply {
        status, uri, digest, thumbnail: string
        size: i64
        partial: bool
        item: Item
        rows: list[Item]
    }

    fun status_error(status: &string) -> Error {
        switch status {
        case "denied":
            return Error.Denied
        case "missing":
            return Error.Missing
        case "no_activity":
            return Error.NoActivity
        case "unsupported":
            return Error.Unsupported
        case "different_provider":
            return Error.DifferentProvider
        case "invalid":
            return Error.Invalid
        case "changed":
            return Error.Changed
        case "busy":
            return Error.Busy
        case "limit":
            return Error.Limit
        }
        return Error.Failed
    }

    fun raw_request(request: &Request) -> Reply or Error {
        data := json.encode(request)
        answer: Reply
        unsafe {
            length: i32
            payload := bridge.ke_documents_request(ptr[u8](data), data.len, addr(length))
            if payload == {} {
                return fail Error.Unavailable
            }
            defer bridge.ke_documents_free(payload)
            text: string
            text.reserve(int(length))
            for i in 0..int(length) {
                text.push(payload[i])
            }
            switch json.decode(text, *answer) {
            case ok:
            case fail:
                return fail Error.Invalid
            }
        }
        return ok answer
    }

    fun call(request: &Request) -> Reply or Error {
        answer := raw_request(request)?
        if answer.status != "ok" {
            return fail status_error(answer.status)
        }
        return ok answer
    }

    // Call pick once, then poll_choice until finished. An empty grant means the
    // person dismissed the Android picker.
    pub fun pick(initial_grant: &string = "") -> void or Error {
        _ = call({op: "pick", uri: initial_grant.clone()})?
        return ok
    }

    pub fun poll_choice() -> Selection or Error {
        answer := raw_request({op: "poll"})?
        switch answer.status {
        case "pending":
            return ok Selection{}
        case "canceled":
            return ok Selection{finished: true}
        case "ok":
            return ok Selection{finished: true, grant: answer.uri.take()}
        }
        return fail status_error(answer.status)
    }

    pub fun roots() -> list[Item] or Error {
        answer := call({op: "roots"})?
        return ok answer.rows.take()
    }

    pub fun release(grant: &string) -> void or Error {
        _ = call({op: "release", uri: grant.clone()})?
        return ok
    }

    pub fun stat(uri: &string) -> Item or Error {
        answer := call({op: "stat", uri: uri.clone()})?
        return ok answer.item.take()
    }

    pub fun children(uri: &string) -> Batch or Error {
        answer := call({op: "children", uri: uri.clone()})?
        return ok Batch{rows: answer.rows.take(), partial: answer.partial}
    }

    pub fun create(directory, mime, name: &string) -> string or Error {
        answer := call({op: "create", uri: directory.clone(), mime: mime.clone(), name: name.clone()})?
        return ok answer.uri.take()
    }

    pub fun rename(uri, name: &string) -> string or Error {
        answer := call({op: "rename", uri: uri.clone(), name: name.clone()})?
        return ok answer.uri.take()
    }

    pub fun move(uri, parent, target: &string) -> string or Error {
        answer := call({op: "move", uri: uri.clone(), parent: parent.clone(), target: target.clone()})?
        return ok answer.uri.take()
    }

    pub fun remove(uri: &string) -> void or Error {
        _ = call({op: "delete", uri: uri.clone()})?
        return ok
    }

    // A newly created destination must still be empty and match its first metadata.
    pub fun copy_bytes(source: &string, target: &Item, limit: i64 = 0) -> Digest or Error {
        answer := call({op: "copy_bytes", uri: source.clone(), target: target.uri.clone(),
            name: target.name.clone(), modified: target.modified, limit: limit})?
        return ok Digest{size: answer.size, digest: answer.digest.take()}
    }

    pub fun hash(uri: &string, limit: i64 = 0) -> Digest or Error {
        answer := call({op: "hash", uri: uri.clone(), limit: limit})?
        return ok Digest{size: answer.size, digest: answer.digest.take()}
    }

    pub fun thumbnail_png(uri: &string, edge: int = 144) -> string or Error {
        answer := call({op: "thumbnail", uri: uri.clone(), edge: edge})?
        return read_png(answer.thumbnail)
    }

    pub fun preview_png(uri: &string) -> string or Error {
        answer := call({op: "preview", uri: uri.clone()})?
        return read_png(answer.thumbnail)
    }

    fun read_png(value: &string) -> string or Error {
        switch png in crypto.unbase64(value) {
        case ok:
            return ok png.clone()
        case fail:
            return fail Error.Invalid
        }
    }

    pub fun open(uri: &string) -> void or Error {
        _ = call({op: "open", uri: uri.clone()})?
        return ok
    }

    pub fun share(uri: &string) -> void or Error {
        _ = call({op: "share", uri: uri.clone()})?
        return ok
    }
}
