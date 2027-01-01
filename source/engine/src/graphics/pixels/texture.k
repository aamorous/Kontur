package pixels

import "engine:internal/render"
import "system"

// Script state owns this store; scene final/drop frees all remembered textures.
pub struct Store {
    textures: list[render.Texture]
    limit: int
}

@drop
file fun release(store: *Store) {
    close(*store)
}

pub fun open(capacity: int = 128) -> Store or string {
    if capacity < 1 || capacity > 4096 {
        return fail "pixels.open: вместимость от 1 до 4096"
    }
    store: Store = {limit: capacity}
    store.textures.reserve(capacity)
    return ok store
}

pub fun texture(store: *Store, image: &Image, linear: bool = true, mipmaps: bool = false) -> render.Texture or string {
    if !valid(image) || store.textures.len >= store.limit {
        return fail "pixels.texture: неверное изображение или заполнено хранилище"
    }
    result := system.texture(image.w, image.h, image.pixels, linear, mipmaps)?
    store.textures.push(result)
    return ok result
}

pub fun update(store: *Store, texture: &render.Texture, image: &Image, linear: bool = true, mipmaps: bool = false) -> void or string {
    if !valid(image) {
        return fail "pixels.update: неверное изображение"
    }
    for item in &store.textures {
        if item == texture {
            return system.texture_update(texture, image.w, image.h, image.pixels, linear, mipmaps)
        }
    }
    return fail "pixels.update: текстура другого хранилища или уже освобождена"
}

pub fun free(store: *Store, texture: &render.Texture) -> void or string {
    at := -1
    for i, item in &store.textures {
        if item == texture {
            at = i
            break
        }
    }
    if at < 0 {
        return fail "pixels.free: текстура другого хранилища или уже освобождена"
    }
    system.texture_free(texture)?
    _ = store.textures.swap_remove(at)
    return ok
}

pub fun close(store: *Store) {
    for texture in &store.textures {
        _ = system.texture_free(texture)
    }
    store.textures = {}
    store.limit = 0
}
