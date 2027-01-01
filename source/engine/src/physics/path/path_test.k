package path

fun passable(cells: &list[bool], x, y: int) -> bool = cells[y * 3 + x]

@test fun search_rollover_flushes_old_routes_and_walls() -> void or string {
    s := open(3, 2)?
    route: list[Pos]
    cells: list[bool] = {true, false, true, true, true, true}
    assert(find(*s, {}, {2, 0}, passable, &cells, *route) == 4)
    cells[1] = true
    s.stamp = 4294967295
    assert(find(*s, {}, {2, 0}, passable, &cells, *route) == 2)
    assert(s.stamp == 1 && route[0] == Pos{1, 0})
    return ok
}
