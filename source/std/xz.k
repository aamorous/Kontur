// Bounded XZ decompression. Decoder code is carried by the compiler and linked
// only on import; no xz executable, liblzma or native SDK is required.
package xz

pub fun decode(data: &string, limit: int = 67108864, dictionary_limit: int = 67108864) -> string or string {
    result: string
    failure: string
    if !k_xz_decode_result(data, limit, dictionary_limit, *result, *failure) {
        return fail failure
    }
    return ok result
}

@safe extern fun k_xz_decode_result(data: &string, limit, dictionary: int, out: *string, failure: *string) -> bool
