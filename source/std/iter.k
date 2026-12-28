package iter

pub fun sum[T](values: &list[T]) -> T {
    total: T
    for v in &values {
        total += v
    }
    return total
}

// Build a dense table for IDs in 0..count. Owning elements are independent.
pub fun filled[T](count: int, value: &T) -> list[T] {
    out: list[T]
    out.reserve(count)
    for _ in 0..count {
        out.push(value.clone())
    }
    return out
}
