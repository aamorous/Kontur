// Optional collection for games with three classes. Each class has a
// default costume and two unlockable looks. Equipment is independent.
package arena

pub const STYLES = 6
pub const CHEST_COST = 60
pub const LOOK_COST = 120

pub struct Collection {
    pub coins, owned, gift, revision, equipped: int
}

pub fun reward(ranked: bool) -> int = ranked ? 45 : 30

pub fun costume(c: &Collection, hero: int) -> int = (c.equipped >> (hero * 2)) & 3

pub fun owns(c: &Collection, hero, skin: int) -> bool {
    return hero >= 0 && hero < 3 && skin >= 0 && skin <= 2 && (skin == 0 || (c.owned & (1 << (2 * hero + skin - 1))) != 0)
}

pub fun wear(c: *Collection, hero, skin: int) -> bool {
    if !owns(c, hero, skin) {
        return false
    }
    shift := 2 * hero
    c.equipped = (c.equipped & ~(3 << shift)) | (skin << shift)
    return true
}

pub fun remaining(c: &Collection) -> int {
    n := STYLES
    for i in 0..STYLES {
        n -= (c.owned >> i) & 1
    }
    return n
}

pub fun valid_collection(c: &Collection) -> bool {
    if c.owned < 0 || c.owned >= 1 << STYLES || c.coins < 0 || c.coins > 100000000 || c.revision < 0 || c.gift < 0 || c.gift > 1 || c.equipped < 0 || c.equipped >= 1 << 6 {
        return false
    }
    for hero in 0..3 {
        if !owns(c, hero, costume(c, hero)) {
            return false
        }
    }
    return true
}
