package stream

import "engine:internal/gfx"

// Immutable shared samplers are prepared when an image is loaded. Changing a
// draw's nearest/linear filter never creates a GPU object inside the frame.
fun prepare_samplers(mipmaps: bool) -> void or string {
    for linear in 0..2 {
        index := linear + (mipmaps ? 2 : 0)
        if shared_samplers[index] == (gfx.empty_sampler()) {
            shared_samplers[index] = gfx.sampler(gpu, linear == 1, mipmaps: mipmaps)?
        }
    }
    return ok
}
