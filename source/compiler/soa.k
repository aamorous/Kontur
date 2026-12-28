fun sp_soa_uses() {
    checked: map[int, bool]
    for i in 0..kc_sr_soa(-1, 0) {
        t := kc_sr_soa(i, 0)
        if checked.has(t) {
            continue
        }
        checked[t] = true
        element := kc_tc_type(t, 1)
        name := tc_name(element)
        if tc_kind(element) != TcTypeKind.Struct || kc_tc_type(element, 31) != 0 {
            sp_error(kc_sr_soa(i, 1), "soa list[{name}]: элемент — структура (по массиву на поле), а здесь {name}")
        } else if kc_tc_type(element, 12) != 0 {
            sp_error(kc_sr_soa(i, 1), "soa list[{name}]: поля структуры — без своей памяти (числа, bool, vec, перечисления, массивы); у {name} есть строка или список — обычный list[{name}]")
        } else if kc_tc_type(element, 23) == 0 {
            sp_error(kc_sr_soa(i, 1), "soa list[{name}]: у структуры нет полей")
        }
    }
}
