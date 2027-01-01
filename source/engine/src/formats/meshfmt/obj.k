package meshfmt

import "std:strings"

fun corner(token: &string, points, normals: &list[vec3]) -> vec3, vec3, bool {
    fields := strings.split(token, "/")
    switch result_value in strings.parse_int(fields[0]) {
    case fail:
        failure := result_value

        return {}, {}, false

    case ok:
        index := result_value

        if index < 0 {
            index += points.len + 1
        }
        if index < 1 || index > points.len {
            return {}, {}, false
        }
        normal: vec3
        if fields.len >= 3 && fields[2] != "" {
            switch result_value_1 in strings.parse_int(fields[2]) {
            case fail:
                problem := result_value_1

            case ok:
                ni := result_value_1

                if ni < 0 {
                    ni += normals.len + 1
                }
                if ni >= 1 && ni <= normals.len {
                    normal = normals[ni - 1]
                }
            }
        }
        return points[index - 1], normal, true
    }
}

pub fun read_obj(data, name: &string) -> list[Part] or string {
    points, normals: list[vec3]
    parts: list[Part]
    current := -1
    object := name.clone()
    material: string
    for line in &strings.split(data, "\n") {
        fields := strings.fields(line)
        if fields.len == 0 || fields[0].starts("#") {
            continue
        }
        switch fields[0] {
        case "v", "vn":
            if fields.len < 4 {
                continue
            }
            x := number(fields[1])?
            y := number(fields[2])?
            z := number(fields[3])?
            if fields[0] == "v" {
                points.push({x, y, z})
            } else {
                normals.push({x, y, z})
            }
        case "o", "g":
            if fields.len >= 2 {
                object = fields[0] == "o" ? strings
                    .trim(strings.trim(line)[1..])
                    .clone(): strings.join(fields[1..fields.len], " ")
                current = -1
            }
        case "usemtl":
            if fields.len >= 2 {
                material = fields[1].clone()
                current = -1
            }
        case "f":
            if fields.len < 4 {
                continue
            }
            a, an, valid := corner(fields[1], &points, &normals)
            if !valid {
                continue
            }
            for k in 2..fields.len - 1 {
                b, bn, valid_b := corner(fields[k], &points, &normals)
                c, cn, valid_c := corner(fields[k + 1], &points, &normals)
                if !valid_b || !valid_c {
                    continue
                }
                if current < 0 {
                    label := material != "" && material != object ? "{object} ({material})".clone() : object.clone()
                    parts.push({name: label, color: name_color(material != "" ? material : object)})
                    current = parts.len - 1
                }
                base := u32(parts[current].pos.len)
                parts[current].pos.push(a)
                parts[current].pos.push(b)
                parts[current].pos.push(c)
                parts[current].nrm.push(an)
                parts[current].nrm.push(bn)
                parts[current].nrm.push(cn)
                parts[current].idx.push(base)
                parts[current].idx.push(base + 1)
                parts[current].idx.push(base + 2)
            }
        default:
        }
    }
    if parts.len == 0 {
        return fail "в OBJ нет граней"
    }
    for p in *parts {
        whole := p.nrm.len == p.pos.len
        for normal in &p.nrm {
            if normal == vec3 {} {
                whole = false
                break
            }
        }
        if !whole {
            p.nrm.clear()
        }
        validate(p)?
    }
    return ok parts
}

pub fun write_obj(parts: &list[Part], turn: fun(&vec3) -> vec3) -> string or string {
    if parts.len == 0 {
        return fail "В модели нет деталей для OBJ"
    }
    out := "# Kontur OBJ: millimeters, Y-up\n".clone()
    point_offset, normal_offset := 1, 1
    for part in &parts {
        validate(part)?
        name: string
        for i in 0..part.name.len {
            c := part.name[i]
            name.push(c < 32 || c == 92 || c == 127 ? u8(32) : c)
        }
        label := strings.trim(&name)
        out.push("o {label != "" ? label : "Body"}\n")
        for point in &part.pos {
            p := turn(point)
            if !finite(p) {
                return fail "Преобразование OBJ дало неконечную координату"
            }
            out.push("v {f64(p.x)} {f64(p.y)} {f64(p.z)}\n")
        }
        for normal in &part.nrm {
            n := turn(normal)
            if !finite(n) {
                return fail "Преобразование OBJ дало неконечную нормаль"
            }
            out.push("vn {f64(n.x)} {f64(n.y)} {f64(n.z)}\n")
        }
        for t in 0..part.idx.len / 3 {
            out.push("f")
            for corner in 0..3 {
                vertex := int(part.idx[3 * t + corner])
                out.push(" {point_offset + vertex}")
                if part.nrm.len != 0 {
                    out.push("//{normal_offset + vertex}")
                }
            }
            out.push(u8(10))
        }
        point_offset += part.pos.len
        normal_offset += part.nrm.len
    }
    return ok out
}
