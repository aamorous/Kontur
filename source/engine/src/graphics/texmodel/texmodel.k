// Optional 3D adapter. Importing model alone does not link the asset loader.
package texmodel

import "model"
import "texstream"
import "stream"
import "engine:internal/gfx"

// Call after model.begin and pass the result directly into model.draw.
// Density can account for UV scale or a magnified view. Offscreen shadow
// casters may reuse a resident texture without keeping it alive.
pub fun texture(s: *texstream.Service, id: &texstream.Texture, scene: &model.Renderer, mesh: &model.Mesh,
    transform: &model.Transform, priority: int = 0, density: f32 = 1,
    fallback: &gfx.Texture = gfx.empty_texture()) -> gfx.Texture or string {
    pixels := model.projected_mesh_size(scene, mesh, transform) * density
    if pixels > 0 {
        if t := texstream.sample(*s, id, pixels, priority) {
            return stream.borrow_texture(t)
        }
    } else if t := texstream.peek(s, id) {
        return stream.borrow_texture(t)
    }
    return ok fallback
}
