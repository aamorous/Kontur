const ONE: i8 = 1
const HIGH: i8 = 127
const LOW = HIGH + ONE
const SMALL = LOW -% 127

fun main() {
    data: u8[SMALL]
    _ = data
}
// ошибка: переполнение сложения
