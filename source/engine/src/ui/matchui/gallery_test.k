package matchui

import hud "gamehud"

@test fun a_stationary_zoom_finger_cannot_press_gallery_back() {
    c := empty()
    c.page, c.previous = Page.Gallery, Page.Details
    c.ui.left, c.ui.top = 19, 16
    c.ui.clicked, c.ui.start, c.ui.tap = true, {34, 35}, {34, 35}
    assert(hud.tap(c.ui, hud.back_box(c.ui)))
    controls(*c, {}, true)
    assert(c.page == Page.Gallery && c.previous == Page.Details)
    // The gallery still has to consume the tap in clean photo mode.
    assert(c.ui.clicked && !c.ui.back)
}
