// Loading-time JSON helpers. Runtime state keeps decoded typed data.
package assetjson

import "std:json"
import "std:os"
import "std:sort"

pub fun object(text: &string) -> map[string, json.Raw] or string {
    out: map[string, json.Raw]
    json.decode(text, *out)?
    return ok out
}

pub fun array(text: &string) -> list[json.Raw] or string {
    out: list[json.Raw]
    json.decode(text, *out)?
    return ok out
}

pub fun text(obj: &map[string, json.Raw], key: &string, fallback: &string = "") -> string {
    if raw := (obj.get(key)).clone() {
        out: string
        switch result_status in json.decode(raw.text, *out) {
        case fail:

        case ok:

            return out
        }
    }
    return fallback.clone()
}

pub fun number(obj: &map[string, json.Raw], key: &string, fallback: f32 = 0) -> f32 {
    if raw := (obj.get(key)).clone() {
        out: f32
        switch result_status1 in json.decode(raw.text, *out) {
        case fail:

        case ok:

            return out
        }
    }
    return fallback
}

pub fun integer(obj: &map[string, json.Raw], key: &string, fallback: int = 0) -> int {
    if raw := (obj.get(key)).clone() {
        out: int
        switch result_status2 in json.decode(raw.text, *out) {
        case fail:

        case ok:

            return out
        }
    }
    return fallback
}

pub fun boolean(obj: &map[string, json.Raw], key: &string, fallback: bool = false) -> bool {
    if raw := (obj.get(key)).clone() {
        out: bool
        switch result_status3 in json.decode(raw.text, *out) {
        case fail:

        case ok:

            return out
        }
    }
    return fallback
}

pub fun child(obj: &map[string, json.Raw], key: &string) -> map[string, json.Raw] {
    if raw := (obj.get(key)).clone() {
        return object(raw.text) or {}
    }
    return {}
}

pub fun items(obj: &map[string, json.Raw], key: &string) -> list[json.Raw] {
    if raw := (obj.get(key)).clone() {
        return array(raw.text) or {}
    }
    return {}
}

pub fun keys(obj: &map[string, json.Raw]) -> list[string] {
    out: list[string]
    for k, _ in &obj {
        out.push((k).clone())
    }
    // Stable lexical order, independent of JSON/map insertion order.
    sort.asc(*out)
    return out
}

pub fun relative(file, name: &string) -> string {
    return os.path_join(os.path_dir(file), name)
}
