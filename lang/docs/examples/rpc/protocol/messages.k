package protocol

pub const get_user = u8(1)
pub const delete_user = u8(2)
pub const hash_blob = u8(3)

pub struct GetUser {
    pub id: u32
}

pub struct DeleteUser {
    pub id: u32
}

pub struct User {
    pub id: u32
    pub name: string
}

pub fun rpc_code(query: &GetUser) -> u8 = get_user

pub fun rpc_code(query: &DeleteUser) -> u8 = delete_user
