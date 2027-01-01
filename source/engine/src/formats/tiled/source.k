package tiled

import "std:json"

struct JProperty {
    name, type: string
    value: json.Raw
}

struct JPoint {
    x, y: f32
}

struct JText {
    text: string
}

struct JObject {
    id: int
    name, class, type: string
    x, y, width, height, rotation: f32
    gid: u32
    visible: bool?
    ellipse, point: bool
    polygon, polyline: list[JPoint]
    text: JText?
    properties: list[JProperty]
}

struct JFrame {
    tileid: int
    duration: f32?
}

struct JObjectGroup {
    objects: list[JObject]
}

struct JTile {
    id: int
    class, type, image: string
    imagewidth, imageheight: f32
    properties: list[JProperty]
    animation: list[JFrame]
    objectgroup: JObjectGroup
}

struct JTileset {
    firstgid: int
    source, name, class, image: string
    tilecount, columns, tilewidth, tileheight, spacing, margin: int
    tileoffset: JPoint
    properties: list[JProperty]
    tiles: list[JTile]
}

struct JChunk {
    x, y, width, height: int
    data: json.Raw
}

struct JLayer {
    name, class, type: string
    visible: bool?
    opacity: f32?
    tintcolor: string
    offsetx, offsety: f32
    parallaxx, parallaxy: f32?
    properties: list[JProperty]
    x, y, startx, starty, width, height: int
    data: json.Raw
    chunks: list[JChunk]
    encoding, compression, image: string
    repeatx, repeaty: bool
    objects: list[JObject]
    layers: list[JLayer]
}

struct JMap {
    orientation, class, backgroundcolor: string
    width, height, tilewidth, tileheight: int
    infinite: bool
    parallaxoriginx, parallaxoriginy: f32
    properties: list[JProperty]
    tilesets: list[JTileset]
    layers: list[JLayer]
}
