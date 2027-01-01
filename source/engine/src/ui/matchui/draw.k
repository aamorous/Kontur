package matchui

import hud "gamehud"
import "shape"
import "arena"
import "std:math"
import "std:build"

pub fun top(c: *shape.Canvas, client: &Client) -> void or string {
    d := &client.ui
    net := &client.link
    for k in 0..3 {
        rect := tools(d, k)
        hud.plate(*c, rect, hud.alpha(hud.INK, hud.contains(rect, d.cursor) && !d.mobile ? 0.94 : 0.69), 6)
        p := hud.center(rect)
        if k == 0 {
            hud.gear(*c, p, hud.WHITE)
        } else if k == 1 {
            hud.crown(*c, p, d.accent)
        } else {
            hud.text(*c, d, p, "?", 24, hud.WHITE, 0.5, true)?
        }
    }
    value := net.connected ? "{net.ping} мс" : "Офлайн"
    at := vec2{d.right - 241, d.top + 21}
    if d.portrait {
        at = {d.left + 5, d.top + 69}
    }
    hud.signal(*c, at, net.connected ? hud.BLUE : d.accent)
    hud.text(*c, d, at + vec2{22, 0}, value, 15, hud.WHITE)?
    return ok
}

pub fun pause_button(c: *shape.Canvas, client: &Client) {
    d := &client.ui
    r := stop(d)
    shape.circle(*c, hud.center(r), 19, hud.alpha(hud.INK, 0.55))
    for dx in &f32[2] {
        -4, 4
    } {
        shape.rounded_rect(*c, {r.x + r.w * 0.5 + dx - 2, r.y + 13, 4, 14}, 1, hud.WHITE)
    }
}

pub fun backdrop(c: *shape.Canvas, d: &hud.Display, opacity: f32 = 0.88) {
    shape.rect_gradient(*c, {0, 0, d.w, d.h}, {0.02, 0.04, 0.07, opacity}, {0.038, 0.072, 0.112, opacity}, true)
}

fun settings(c: *shape.Canvas, client: &Client) -> void or string {
    d := &client.ui
    s := &client.prefs
    backdrop(*c, d)
    hud.header(*c, d, "Настройки")?
    if client.layout.pattern.count > 0 {
        hud.button(*c, d, layout_button(d), "Раскладка", true, size: 20, display: false)?
    }
    extra := client.layout.options.len > 1
    for i in 0..(extra ? 8 : 7) {
        area := option(d, i, extra)
        label, value: string
        switch i {
        case 0:
            label = "Графика"
            value = s.quality == 0 ? "Адаптивная" : s.quality == 1 ? "Экономия" : "Высокая"
        case 1:
            label = client.link.game == 1 ? "Чувствительность" : "Чувствительность прицела"
            value = "{60+s.sensitivity*20}%"
        case 2:
            if client.link.game == 2 {
                label = "Эффекты боя"
                value = s.reduced_fx ? "Упрощённые" : "Полные"
            } else {
                label = "Движение"
                value = s.lefty ? "Справа" : "Слева"
            }
        case 3:
            label = "Звук"
            value = s.mute ? "Выкл." : "Вкл."
        case 4:
            label = "Показывать FPS"
            value = s.performance ? "Вкл." : "Выкл."
        case 5:
            if client.link.game == 2 {
                label = "Джойстик слева"
                value = s.touch_override ? "Плавающий" : "Фиксированный"
            } else {
                label = "Сенсорные кнопки"
                value = s.touch_override ? "Всегда" : "Авто"
            }
        default:
            if extra && i == 6 {
                label, value = client.layout.label.clone(), client.layout.options[preference(client.layout)].clone()
            } else {
                when build.os != "web" {
                    label, value = "Сервер", "Изменить"
                } else {
                    label, value = "Сервер", client.link.connected ? "Подключён" : client.link.incompatible ? "Разные версии" : "Нет связи"
                }
            }
        }
        shape.rect(*c, area, hud.alpha(hud.WHITE, hud.contains(area, d.cursor) && !d.mobile ? 0.14 : 0.065))
        hud.text(*c, d, {area.x + 15, area.y + 20}, &label, 18, hud.WHITE, limit: area.w * 0.59)?
        hud.text(*c, d, {area.x + area.w - 17, area.y + 20}, &value, 18, d.accent, 1, limit: area.w * 0.36)?
    }
    last := option(d, extra ? 7 : 6, extra)
    hud.text(*c, d, {last.x + last.w * 0.5, last.y + last.h + 27}, client.link.endpoint, 14, hud.MUTED, 0.5, limit: last.w)?
    return ok
}

fun standings(c: *shape.Canvas, client: &Client) -> void or string {
    d := &client.ui
    p := &client.link.profile
    backdrop(*c, d, 0.93)
    hud.header(*c, d, "Таблица лидеров")?
    mid := d.w * 0.5
    span := math.min(f32(610), d.right - d.left - 18)
    x, y := mid - span * 0.5, d.h * 0.5 - 157
    hud.text(*c, d, {x, y}, "ИГРОК", 15, hud.MUTED)?
    hud.text(*c, d, {mid + 24, y}, "ПОБЕДЫ", 15, hud.MUTED, 0.5)?
    hud.text(*c, d, {x + span, y}, "РЕЙТИНГ", 15, hud.MUTED, 1)?
    if client.link.leaders.rows.len == 0 {
        hud.text(*c, d, {mid, d.h * 0.5}, client.link.connected ? "Первый результат появится после матча" : "Таблица доступна при подключении", 20, hud.WHITE, 0.5, limit: span)?
    }
    for i, row in &client.link.leaders.rows {
        y += 36
        col := row.id == p.id || i == 0 ? d.accent : hud.WHITE
        shape.rect(*c, {x - 8, y - 16, span + 16, 33}, hud.alpha(hud.WHITE, 0.058))
        hud.text(*c, d, {x, y}, "{i+1}     #{row.id}", 18, col)?
        hud.text(*c, d, {mid + 24, y}, "{row.wins} / {row.played}", 17, col, 0.5)?
        hud.text(*c, d, {x + span, y}, "{row.rating}", 18, col, 1)?
    }
    hud.text(*c, d, {mid, d.bottom - 34}, "Ваш профиль  #{p.id}     •     {hud.rank(p.rating)}   {p.rating}     •     {p.kills} / {p.deaths}", 18, d.accent, 0.5, limit: span)?
    return ok
}

fun queue(c: *shape.Canvas, client: &Client) -> void or string {
    d := &client.ui
    net := &client.link
    backdrop(*c, d, 0.76)
    at := vec2{d.w * 0.5, d.h * 0.5}
    shape.circle_lines(*c, at - vec2{0, 107}, 41, 2, hud.FAINT)
    start_angle := client.clock * 168
    shape.ring(*c, at - vec2{0, 107}, 37, 41, start_angle, start_angle + 115, d.accent)
    hud.text(*c, d, at - vec2{0, 107}, "{net.count}/6", 23, hud.WHITE, 0.5)?
    hud.text(*c, d, at - vec2{0, 30}, net.ranked ? "Рейтинговый матч" : "Поиск игроков", 39, hud.WHITE, 0.5, true, d.w - 46)?
    hud.text(*c, d, at + vec2{0, 18}, net.ranked ? "Без ботов   •   Ожидание {int(client.queued_time)} с" : "До заполнения мест ботами   {net.countdown} с", 18, hud.MUTED, 0.5)?
    for i in 0..6 {
        hud.plate(*c, {at.x - 105 + f32(i) * 36, at.y + 53, 30, 6}, i < net.count ? d.accent : hud.FAINT, 2)
    }
    return hud.button(*c, d, center_button(d, 2), "Отменить поиск")
}

pub fun results(c: *shape.Canvas, client: &Client, summary, stats: &string) -> void or string {
    d := &client.ui
    backdrop(*c, d, 0.77)
    won := client.winner == client.slot % 2
    draw := client.winner < 0
    accent := draw ? hud.WHITE : won ? d.accent : hud.RED
    mid := vec2{d.w * 0.5, d.h * 0.5}
    shape.circle_gradient(*c, mid - vec2{0, 68}, 256, hud.alpha(accent, 0.145), hud.alpha(accent, 0))
    hud.text(*c, d, mid - vec2{0, 164}, client.local ? "ТРЕНИРОВКА" : client.mode == 1 ? "РЕЙТИНГОВЫЙ МАТЧ" : "БЫСТРЫЙ МАТЧ", 16, hud.MUTED, 0.5)?
    hud.text(*c, d, mid - vec2{0, 94}, draw ? "НИЧЬЯ" : won ? "ПОБЕДА" : "ПОРАЖЕНИЕ", 65, accent, 0.5, true, d.w - 30)?
    hud.text(*c, d, mid - vec2{0, 14}, summary, 33, hud.WHITE, 0.5, true, d.w - 30)?
    hud.text(*c, d, mid + vec2{0, 39}, stats, 20, hud.WHITE, 0.5, limit: d.w - 30)?
    extra := "Тренировка не влияет на статистику".clone()
    if !client.local {
        profile := &client.link.profile
        delta := profile.rating - client.old_rating
        extra = client.mode == 1 ? "Рейтинг {profile.rating}   ({delta>0 ? "+" : ""}{delta})".clone() : "Матчей  {profile.played}     •     Побед  {profile.wins}".clone()
        if client.link.game == 2 {
            extra = "{extra}     ·     +{arena.reward(client.mode == 1)} осколков"
        }
    }
    hud.text(*c, d, mid + vec2{0, 94}, &extra, 18, hud.MUTED, 0.5, limit: d.w - 30)?
    hud.button(*c, d, result_button(d, 0), "В меню")?
    return hud.button(*c, d, result_button(d, 1), "Ещё матч", true, size: 21)
}

pub fun overlay(c: *shape.Canvas, client: &Client) -> void or string {
    d := &client.ui
    switch client.page {
    case Settings:
        if client.layout.editing {
            layout_overlay(*c, client)?
        } else {
            settings(*c, client)?
        }
    case Standings:
        standings(*c, client)?
    case Queue:
        queue(*c, client)?
    case Pause:
        backdrop(*c, d, 0.76)
        hud.text(*c, d, {d.w * 0.5, d.h * 0.5 - 113}, client.local ? "Пауза" : "Матч продолжается", 39, hud.WHITE, 0.5, true, d.w - 40)?
        hud.button(*c, d, center_button(d, 0), "Продолжить", true, size: 23)?
        hud.button(*c, d, center_button(d, 1), "Настройки")?
        hud.button(*c, d, center_button(d, 2), "Покинуть матч")?
    default:
    }
    if writing(client) {
        return editor(*c, client)
    }
    if client.warn_time > 0 || client.rejoining {
        y := d.top + 86
        w := math.min(f32(640), d.right - d.left)
        hud.plate(*c, hud.box({d.w * 0.5, y}, w, 43), {0.08, 0.09, 0.11, 0.96})
        hud.text(*c, d, {d.w * 0.5, y}, client.rejoining ? "Восстанавливаем соединение…" : client.warning, 18, d.accent, 0.5, limit: w - 26)?
    }
    if client.prefs.performance {
        label := "{client.fps} FPS    {int(client.scale * 100)}%    {client.batches} выз.    {client.triangle_count/1000}k тр."
        hud.text(*c, d, {d.w * 0.5, d.bottom + 6}, &label, 14, hud.BLUE, 0.5, limit: d.w - 36)?
    }
    return ok
}
