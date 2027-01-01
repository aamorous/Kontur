package tiled

import "std:json"
import "std:os"
import "std:crypto"
import "std:zip"
import "std:math"
import "std:strings"
import "sprite"
import "assets"

const MaxCells = 16777216
const MaxFile = 67108864

struct LoadBudget {
    layers, decoded: int
}

pub fun decode(data: &string, file_name: &string = "", read: &(fun(&string) -> string or string)? = none) -> Map or string {
    if data.len == 0 || data.len > MaxFile {
        return fail "tiled: размер JSON от 1 байта до 64 МиБ"
    }
    source: JMap
    json.decode(data, *source)?
    if source.width < 0 || source.height < 0 || source.width > MaxCells || source.height > MaxCells || source.tilewidth < 0 || source.tileheight < 0 || source.tilewidth > 16384 || source.tileheight > 16384 {
        return fail "tiled: неверные размеры карты или клетки"
    }
    map: Map = {file_name: file_name.clone(), width: source.width, height: source.height, tile_w: math.max(source.tilewidth, 1), tile_h: math.max(source.tileheight, 1), infinite: source.infinite,
        class_name: source.class.clone(), background: parse_color(source.backgroundcolor), parallax_origin: {source.parallaxoriginx, source.parallaxoriginy}}
    switch source.orientation {
    case "", "orthogonal":
        map.orientation = Orientation.Orthogonal
    case "isometric":
        map.orientation = Orientation.Isometric
    case "staggered":
        map.orientation = Orientation.Staggered
    case "hexagonal":
        map.orientation = Orientation.Hexagonal
    default:
        return fail "tiled: неизвестная ориентация {source.orientation}"
    }
    map.props = read_props(source.properties)?
    if source.tilesets.len > 4096 {
        return fail "tiled: больше 4096 tilesets"
    }
    for definition in &source.tilesets {
        first := definition.firstgid > 0 ? definition.firstgid : 1
        if first > int(Gid) {
            return fail "tiled: firstgid вне диапазона"
        }
        set: Tileset
        if definition.source != "" {
            reader := read or return fail "tiled: внешний TSJ требует read"
            path := relative(file_name, definition.source)
            bytes := reader(&path)?
            if bytes.len > MaxFile {
                return fail "tiled: внешний TSJ больше 64 МиБ"
            }
            external: JTileset
            json.decode(bytes, *external)?
            set = read_tileset(*map, &external, &path, first)?
        } else {
            set = read_tileset(*map, definition, file_name, first)?
        }
        for existing in &map.tilesets {
            if existing.first_gid == first {
                return fail "tiled: повторный firstgid"
            }
        }
        map.tilesets.push(set.take())
    }
    budget: LoadBudget
    read_layers(*map, source.layers, file_name, {}, {1, 1, 1, 1}, {1, 1}, true, 0, *budget)?
    for set_index, set in &map.tilesets {
        for tile_index, tile in &set.tiles {
            if tile.frames.len > 0 {
                map.animated.push({tileset: set_index, tile: tile_index})
            }
        }
    }
    refresh_bounds(*map)
    return ok map
}

pub fun load(file_name: &string, store: *sprite.Store) -> Map or string {
    data := assets.read(file_name)?
    map := decode(&data, file_name, assets.read_file)?
    bind_images(*map, *store)?
    return ok map
}

pub fun bind_images(map: *Map, store: *sprite.Store) -> void or string {
    // Assets stay in the caller's cache and are released with that sprite.Store.
    for picture in *map.images {
        picture.image = sprite.load(*store, picture.path)?
    }
    refresh_bounds(*map)
    return ok
}

fun relative(file_name, image: &string) -> string {
    return os.path_join(os.path_dir(file_name), image)
}

fun remember_image(map: *Map, file_name, image: &string) -> int or string {
    if image == "" {
        return ok 0
    }
    path := relative(file_name, image)
    if existing := map.image_of.get(path) {
        return ok existing
    }
    if map.images.len >= 4096 {
        return fail "tiled: больше 4096 изображений"
    }
    result := map.images.len + 1
    map.image_of[path] = result
    map.images.push({path: path.take()})
    return ok result
}

fun read_props(properties: &list[JProperty]) -> list[Property] or string {
    result: list[Property]
    result.reserve(properties.len)
    for property in &properties {
        value: string
        if property.value.text.starts("\"") {
            json.decode(property.value.text, *value)?
        }
        else {
            value = property.value.text.clone()
        }
        result.push({name: property.name.clone(), value: value.take()})
    }
    return ok result
}

fun read_object(source: &JObject, layer_index: int) -> Object or string {
    if source.polygon.len > 65536 || source.polyline.len > 65536 {
        return fail "tiled: больше 65536 точек объекта"
    }
    result: Object = {id: source.id, name: source.name.clone(), class_name: (source.class != "" ? source.class : source.type).clone(), layer: layer_index,
        x: source.x, y: source.y, w: source.width, h: source.height, rotation: source.rotation, gid: source.gid, visible: source.visible or true}
    result.props = read_props(source.properties)?
    if source.gid != 0 {
        result.shape = Shape.Tile
    }
    else if source.ellipse {
        result.shape = Shape.Ellipse
    }
    else if source.point {
        result.shape = Shape.Point
    }
    else if source.polygon.len > 0 {
        result.shape = Shape.Polygon
    }
    else if source.polyline.len > 0 {
        result.shape = Shape.Polyline
    }
    else if text := source.text.clone() {
        result.shape = Shape.Text
        result.text = text.text.take()
    }
    if result.shape == Shape.Polygon {
        for point in &source.polygon {
            result.points.push({point.x, point.y})
        }
    }
    if result.shape == Shape.Polyline {
        for point in &source.polyline {
            result.points.push({point.x, point.y})
        }
    }
    return ok result
}

fun read_tileset(map: *Map, source: &JTileset, file_name: &string, first: int) -> Tileset or string {
    if source.tilecount < 0 || source.tilecount > MaxCells || source.columns < 0 || source.columns > MaxCells || source.tiles.len > 1000000 || source.spacing < 0 || source.margin < 0 || source.spacing > 16384 || source.margin > 16384 ||
    source.tilewidth < 0 || source.tileheight < 0 || source.tilewidth > 16384 || source.tileheight > 16384 {return fail "tiled: неверные размеры tileset"}
    result: Tileset = {name: source.name.clone(), class_name: source.class.clone(), first_gid: first, count: source.tilecount, columns: source.columns,
        tile_w: source.tilewidth, tile_h: source.tileheight, spacing: source.spacing, margin: source.margin, offset: {source.tileoffset.x, source.tileoffset.y}}
    result.props = read_props(source.properties)?
    result.image = remember_image(*map, file_name, source.image)?
    for definition in &source.tiles {
        if definition.id < 0 || definition.id >= MaxCells || result.tile_of.has(definition.id) {
            return fail "tiled: неверный или повторный tile id"
        }
        item: Tile = {id: definition.id, class_name: (definition.class != "" ? definition.class : definition.type).clone(), size: {definition.imagewidth, definition.imageheight}}
        item.props = read_props(definition.properties)?
        item.image = remember_image(*map, file_name, definition.image)?
        for frame in &definition.animation {
            duration := frame.duration or f32(100)
            if frame.tileid < 0 || frame.tileid >= MaxCells || !(duration >= 0 && duration <= 1e10) {
                return fail "tiled: неверный кадр анимации"
            }
            item.frames.push({tile: frame.tileid, duration: duration / 1000})
            item.duration += duration / 1000
        }
        if item.frames.len > 0 {
            item.current = item.frames[0].tile
        }
        for shape in &definition.objectgroup.objects {
            object := read_object(shape, -1)?
            item.shapes.push(object.take())
        }
        result.count = math.max(result.count, definition.id + 1)
        result.tile_of[definition.id] = result.tiles.len
        result.tiles.push(item.take())
    }
    if result.count > int(Gid) - first + 1 {
        return fail "tiled: tileset выходит за диапазон gid"
    }
    for item in &result.tiles {
        for frame in &item.frames {
            if frame.tile >= result.count {
                return fail "tiled: кадр анимации вне tileset"
            }
        }
    }
    return ok result
}

fun read_layers(map: *Map, sources: &list[JLayer], file_name: &string, offset: &vec2, tint: &vec4, parallax: &vec2, visible: bool, depth: int, budget: *LoadBudget) -> void or string {
    if depth > 64 {
        return fail "tiled: группы вложены глубже 64"
    }
    for source in &sources {
        budget.layers += 1
        if budget.layers > 4096 {
            return fail "tiled: больше 4096 слоёв и групп"
        }
        opacity := source.opacity or f32(1)
        own_visible := source.visible or true
        layer: Layer = {name: source.name.clone(), class_name: source.class.clone(), visible: visible && own_visible, offset: offset + vec2{source.offsetx, source.offsety},
            parallax: parallax * vec2{source.parallaxx or f32(1), source.parallaxy or f32(1)}, color: tint * parse_color(source.tintcolor, {1, 1, 1, 1})}
        layer.color.w *= math.clamp(opacity, f32(0), f32(1))
        if !(math.abs(layer.offset.x) <= 1e9 && math.abs(layer.offset.y) <= 1e9 && math.abs(layer.parallax.x) <= 1e6 && math.abs(layer.parallax.y) <= 1e6) {
            return fail "tiled: слишком большое смещение или parallax"
        }
        layer.props = read_props(source.properties)?
        layer.over = prop_bool(layer.props, "over", false)
        switch source.type {
        case "group":
            read_layers(*map, source.layers, file_name, layer.offset, layer.color, layer.parallax, layer.visible, depth + 1, *budget)?
            continue
        case "objectgroup":
            layer.kind = LayerKind.Objects
            layer.first = map.objects.len
            if source.objects.len > 100000 - map.objects.len {
                return fail "tiled: больше 100000 объектов"
            }
            for definition in &source.objects {
                object := read_object(definition, map.layers.len)?
                map.objects.push(object.take())
            }
            layer.count = map.objects.len - layer.first
        case "imagelayer":
            layer.kind = LayerKind.Image
            layer.image = remember_image(*map, file_name, source.image)?
            layer.repeat_x = source.repeatx
            layer.repeat_y = source.repeaty
        case "tilelayer":
            layer.kind = LayerKind.Tiles
            read_cells(*map, *layer, source, *budget)?
        default:
            continue
        }
        map.layers.push(layer.take())
    }
    return ok
}

fun count_cells(w, h: int) -> int or string {
    if w < 0 || h < 0 || w > MaxCells || h > MaxCells || (w > 0 && h > MaxCells / w) {
        return fail "tiled: неверный размер или больше 16 миллионов клеток"
    }
    return ok w * h
}

fun zero_cells(n: int) -> list[u32] {
    result: list[u32]
    result.reserve(n)
    for i in 0..n {
        result.push(0)
    }
    return result
}

fun read_data(raw: &json.Raw, encoding, compression: &string, n: int, budget: *LoadBudget) -> list[u32] or string {
    if n > MaxCells - budget.decoded {
        return fail "tiled: больше 16 миллионов декодированных клеток"
    }
    budget.decoded += n
    if raw.text == "" || raw.text == "null" {
        return ok zero_cells(n)
    }
    result: list[u32]
    result.reserve(n)
    if raw.text.starts("[") {
        if encoding != "" && encoding != "csv" {
            return fail "tiled: массив клеток с неверным encoding"
        }
        json.decode(raw.text, *result)?
        if result.len != n {
            return fail "tiled: число клеток не совпадает с размерами"
        }
        return ok result
    }
    if encoding != "" && encoding != "base64" {
        return fail "tiled: поддерживаются CSV или base64"
    }
    encoded: string
    json.decode(raw.text, *encoded)?
    bytes := crypto.unbase64(&encoded)?
    if compression == "zlib" {
        decoded := zip.unzlib(&bytes, limit: math.max(n * 4, 1))?
        bytes = decoded.take()
    }
    else if compression != "" {
        return fail "tiled: сжатие {compression} не поддерживается; выберите zlib"
    }
    if bytes.len != n * 4 {
        return fail "tiled: размер данных клеток не совпадает с размерами"
    }
    for i in 0..n {
        at := i * 4
        result.push(u32(bytes[at]) | (u32(bytes[at + 1]) << 8) | (u32(bytes[at + 2]) << 16) | (u32(bytes[at + 3]) << 24))
    }
    return ok result
}

fun read_cells(map: *Map, layer: *Layer, source: &JLayer, budget: *LoadBudget) -> void or string {
    if source.chunks.len == 0 {
        n := count_cells(source.width, source.height)?
        if n > MaxCells - map.cells {
            return fail "tiled: больше 16 миллионов клеток карты"
        }
        if source.x < -1000000000 || source.x > 1000000000 || source.y < -1000000000 || source.y > 1000000000 {
            return fail "tiled: координаты слоя вне диапазона"
        }
        layer.x = source.x
        layer.y = source.y
        layer.w = source.width
        layer.h = source.height
        layer.data = read_data(source.data, source.encoding, source.compression, n, *budget)?
        map.cells += n
        return ok
    }
    if source.chunks.len > 8192 {
        return fail "tiled: больше 8192 chunks"
    }
    left, top, right, bottom := 1000000000, 1000000000, -1000000000, -1000000000
    for chunk in &source.chunks {
        _ = count_cells(chunk.width, chunk.height)?
        if chunk.x < -1000000000 || chunk.x > 1000000000 || chunk.y < -1000000000 || chunk.y > 1000000000 {
            return fail "tiled: координаты chunk вне диапазона"
        }
        left = math.min(left, chunk.x)
        top = math.min(top, chunk.y)
        right = math.max(right, chunk.x + chunk.width)
        bottom = math.max(bottom, chunk.y + chunk.height)
    }
    n := count_cells(right - left, bottom - top)?
    if n > MaxCells - map.cells {
        return fail "tiled: больше 16 миллионов клеток карты"
    }
    layer.x = left
    layer.y = top
    layer.w = right - left
    layer.h = bottom - top
    layer.data = zero_cells(n)
    map.cells += n
    for chunk in &source.chunks {
        count := count_cells(chunk.width, chunk.height)?
        values := read_data(chunk.data, source.encoding, source.compression, count, *budget)?
        for i, value in &values {
            x, y := chunk.x - left + i % chunk.width, chunk.y - top + i / chunk.width
            layer.data[y * layer.w + x] = value
        }
    }
    return ok
}
