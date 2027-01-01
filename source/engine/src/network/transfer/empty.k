package transfer

// Closed values own no request or buffer; observations report Invalid/empty data.
pub fun closed_request() -> Request {
    return {}
}

pub fun closed_buffer() -> Buffer {
    return {}
}
