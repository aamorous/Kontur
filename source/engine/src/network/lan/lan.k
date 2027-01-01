package lan

import native "./native.h"

// Best-effort address for displaying a local multiplayer invitation.
// No outgoing connection or DNS request is involved.
pub fun private_address() -> string? {
    unsafe {
        addr := native.ke_private_ipv4()
        if addr == {} {
            return none
        }
        return string(addr).clone()
    }
}
