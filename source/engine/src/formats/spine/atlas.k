package spine

import "std:strings"
import "std:os"

file fun numbers(s: &string) -> list[f32] {
    out: list[f32]
    for part in &strings.split(s, ",") {
        switch result_value in strings.parse_float(strings.trim(part)) {
        case fail:
            e := result_value

        case ok:
            n := result_value

            out.push(f32(n))
        }
    }
    return out
}

fun read_atlas(d: *Data, text, file_name: &string) -> void or string {
    new_page := true
    region := -1
    for raw in &strings.split(text, "\n") {
        line := strings.trim(raw)
        if line == "" {
            new_page = true
            continue
        }
        colon := -1
        for i, b in &line {
            if b == 58 {
                colon = i
                break
            }
        }
        if colon < 0 {
            if new_page {
                d.pages.push({path: os.path_join(os.path_dir(file_name), line)})
                new_page = false
                region = -1
            }
            else {
                if d.pages.len == 0 {
                    return fail "spine: region до страницы атласа"
                }
                d.regions.push({name: line.clone(), page: d.pages.len - 1})
                region = d.regions.len - 1
            }
            continue
        }
        key := strings.trim(line[0..colon])
        value := strings.trim(line[colon + 1..])
        vs := numbers(value)
        if region < 0 {
            if key == "size" && vs.len >= 2 && d.pages.len > 0 {
                d.pages[d.pages.len - 1].image.size = {vs[0], vs[1]}
            }
            if key == "pma" && value == "true" {
                d.warnings.push("spine: atlas pma не поддержан; экспортируйте straight alpha")
            }
            continue
        }
        switch key {
        case "rotate":
            d.regions[region].rotate = value == "true" || value == "90"
        case "xy":
            if vs.len >= 2 {
                d.regions[region].x = vs[0]
                d.regions[region].y = vs[1]
            }
        case "size":
            if vs.len >= 2 {
                d.regions[region].w = vs[0]
                d.regions[region].h = vs[1]
            }
        case "orig":
            if vs.len >= 2 {
                d.regions[region].orig_w = vs[0]
                d.regions[region].orig_h = vs[1]
            }
        case "offset":
            if vs.len >= 2 {
                d.regions[region].off_x = vs[0]
                d.regions[region].off_y = vs[1]
            }
        case "bounds":
            if vs.len >= 4 {
                d.regions[region].x = vs[0]
                d.regions[region].y = vs[1]
                d.regions[region].w = vs[2]
                d.regions[region].h = vs[3]
            }
        case "offsets":
            if vs.len >= 4 {
                d.regions[region].off_x = vs[0]
                d.regions[region].off_y = vs[1]
                d.regions[region].orig_w = vs[2]
                d.regions[region].orig_h = vs[3]
            }
        }
    }
    for i in 0..d.regions.len {
        if d.regions[i].orig_w == 0 {
            d.regions[i].orig_w = d.regions[i].w
            d.regions[i].orig_h = d.regions[i].h
        }
        if !(d.regions[i].w >= 0 && d.regions[i].h >= 0 && d.regions[i].orig_w > 0 && d.regions[i].orig_h > 0) {
            return fail "spine: неверный размер region"
        }
    }
    if d.pages.len == 0 {
        return fail "spine: пустой атлас"
    }
    return ok
}
