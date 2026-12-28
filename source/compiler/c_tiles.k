@safe extern fun kc_cg_tile_matrix(s: int, symbol: int) -> int

@safe extern fun kc_cg_independent_tile(s, procedure: int) -> bool

fun cg_tile_matrix(s: int, symbol: int) -> int = kc_cg_tile_matrix(s, symbol)

fun cg_independent_tile(s: int) -> bool = kc_cg_independent_tile(s, cg.procedure)

fun cg_list_tile(step: int, list, lo, hi: &string) {
    t := cg_type(cg_iterator(step))
    val := cg_iterator_value(step)
    i := cg_fresh("i")
    if kc_ce_type(t, 1) != 0 {
        cg_aosoa_blocks(step, list, &i, "", lo, hi)
        return
    }
    cg_line("for (k_int {i} = {lo}; {i} < {hi}; {i}++) {{")
    cg_indent(1)
    if kc_tc_type(t, 18) != 0 {
        cg_bind_columns(val, t, list, &i)
    } else {
        cg_line("{cp_type(cg_elem(t))} *{cg_name(val)} = &{list}->data[{i}];")
    }
    cg_column_body(step, "")
}

fun cg_tile_step(step: int, start, limit, round: &string) {
    it := cg_iterator(step)
    t := cg_type(it)
    list := cg_fresh("tile_list")
    length := cg_fresh("tile_len")
    blocks := cg_fresh("tile_blocks")
    width := cg_fresh("tile_width")
    lo := cg_fresh("tile_start")
    hi := cg_fresh("tile_end")
    cg_line("if ({start} < {limit}) {{")
    cg_indent(1)
    cg_line("{cp_type(t)} *{list} = &{cg_name(cg_symbol(it))};")
    cg_line("const k_int {length} = {list}->len;")
    packet := kc_ce_type(t, 1)
    if packet != 0 {
        cg_line("const k_int {blocks} = 4096 / sizeof *{list}->blocks;")
    } else {
        cg_line("const k_int {blocks} = 4096 / sizeof({cp_type(cg_elem(t))});")
    }
    lanes := packet != 0 ? packet : 1
    cg_line("const k_int {width} = ({blocks} > 0 ? {blocks} : 1) * {lanes};")
    // Keep a single built-in matrix-vector product in registers across rounds.
    begin := "0"
    if kc_tc_type(t, 18) == 0 && packet == 0 && sh_vec4(cg_elem(t)) && cg_count(cg_inner(step)) == 1 {
        matrix := cg_tile_matrix(cg_child(cg_inner(step), 0), cg_iterator_value(step))
        if matrix != 0 {
            begin = "k_mat4_tile({list}->data, {length}, {cg_expr(matrix)}, {start}, {limit})"
        }
    }
    cg_line("for (k_int {lo} = {begin}, {hi}; {lo} < {length}; {lo} = {hi}) {{")
    cg_indent(1)
    cg_line("{hi} = {lo} + ({length} - {lo} < {width} ? {length} - {lo} : {width});")
    cg_line("for (k_int {round} = {start}; {round} < {limit}; {round}++) {{")
    cg_indent(1)
    cg_list_tile(step, &list, &lo, &hi)
    cg_close()
    cg_close()
    cg_close()
}

fun cg_tiled_range(s: int, start, limit, round: &string) -> bool {
    body := cg_inner(s)
    count := cg_count(body)
    if !cg_fast_range(s) || kc_gg_checked_math() || cp_flag(CpFlag.Threads) || cp_flag(CpFlag.Tasks) ||
    cg.procedure == 0 || cg_type(cg_iterator(s)) != builtins.int_id || cg_iterator_key(s) != 0 ||
    kb_s(s, 26) != 0 || kc_sc_statement(s, 41) != 0 || cg_labeled(s) ||
    kb_s(body, 17) != 0 || kb_s(body, 18) != 0 || kb_s(body, 5) != 0 || count == 0 || tc_text(13, 0) == "web" {
        return false
    }
    if count == 1 && kb_kind(cg_child(body, 0)) == StmtKind.Expression {
        return cg_column_tiles(s, cg_transfer(cg_child(body, 0)), start, limit, round)
    }
    // Validate the whole group, including separate packet and tail loops,
    // before emitting any reordered access.
    for i in 0..count {
        step := cg_child(body, i)
        if !cg_independent_tile(step) {
            return false
        }
        for j in 0..i {
            if cg_symbol(cg_iterator(cg_child(body, j))) == cg_symbol(cg_iterator(step)) {
                return false
            }
        }
    }
    for i in 0..count {
        cg_tile_step(cg_child(body, i), start, limit, round)
    }
    return true
}
