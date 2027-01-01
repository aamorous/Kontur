package fuzzy

@test fun unicode_subsequence_and_prefix_priority() {
    assert(score("Блокнот", "бкн") > -1000000)
    assert(score("Visual Studio Code", "vsc") > score("Vast Search Catalog", "vsc"))
    assert(score("Éditeur", "editeur") == 10000)
    assert(score("Приложение", "пжя") == -1000000)
}
