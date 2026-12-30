struct Order {
    price: int
}

fun price(o: &Order) -> int = o.price

fun twice(n: int) -> int = n * 2

fun own(text: &string) -> string = text.clone()

fun prices(orders: &list[Order]) -> list[int] = orders.map(price)

fun main() {
    orders: list[Order] = {{price: 10}, {price: 8}, {price: 3}}
    values := orders.map(price)
    assert(values.len == 3 && values[0] == 10 && values[1] == 8 && values[2] == 3)
    assert(orders.len == 3 && price(orders[0]) == 10 && prices(&orders) == values)
    assert(orders[1..].map(price).map(twice)[0] == 16)
    empty: list[Order]
    assert(empty.map(price).len == 0)

    text: list[string] = {"hello", "world"}
    copies := text.map(own)
    text.clear()
    assert(copies[0] == "hello" && copies[1] == "world")
}
