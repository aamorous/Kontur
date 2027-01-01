// engine.js — the browser side of the platform (emcc --js-library): what
// only JavaScript can do. Declared on the Odin side in web.odin and
// net_web.odin. Strings come in as (pointer, byte length) into wasm memory.
addToLibrary({
    $engineStr: function (ptr, len) {
        return len > 0 ? UTF8ToString(ptr, len) : "";
    },

    // -------------------------------------------------------------------------
    // Saved data: localStorage (per site)
    // -------------------------------------------------------------------------
    js_save_read: function (buf, size) {
        try {
            var s = window.localStorage.getItem("engine_save");
            if (!s) return 0;
            return stringToUTF8(s, buf, size);
        } catch (e) {
            return 0;
        }
    },
    js_save_write__deps: ["$engineStr"],
    js_save_write: function (data, len) {
        try {
            window.localStorage.setItem("engine_save", engineStr(data, len));
        } catch (e) {}
    },
    js_store_read__deps: ["$engineStr"],
    js_store_read: function (name, name_len, buf, size) {
        try {
            var s = window.localStorage.getItem("engine_store_" + engineStr(name, name_len));
            if (!s) return 0;
            var bin = atob(s),
                n = Math.min(bin.length, size);
            for (var i = 0; i < n; i++) HEAPU8[buf + i] = bin.charCodeAt(i);
            return n;
        } catch (e) {
            return 0;
        }
    },
    js_store_write__deps: ["$engineStr"],
    js_store_write: function (name, name_len, data, len) {
        try {
            var bin = "",
                bytes = HEAPU8.subarray(data, data + len);
            for (var i = 0; i < len; i += 8192)
                bin += String.fromCharCode.apply(null, bytes.subarray(i, i + 8192));
            window.localStorage.setItem("engine_store_" + engineStr(name, name_len), btoa(bin));
        } catch (e) {}
    },

    // -------------------------------------------------------------------------
    // api.file_pick: open (mode 0) a file the user picks, into the page's file
    // system as `name`; save (mode 1) the page's `name` as a download called
    // `title`. Either way `name`.done says how it went ("ok <file>", "cancel").
    // -------------------------------------------------------------------------
    js_file_pick__deps: ["$engineStr", "$FS"],
    js_file_pick: function (mode, name, name_len, title, title_len) {
        var n = engineStr(name, name_len),
            t = engineStr(title, title_len);
        var done = function (s) {
            try {
                FS.writeFile(n + ".done", s);
            } catch (e) {}
        };
        // A file dialog or a download only goes when a tap itself starts it: the
        // game asks a frame later, and a phone's browser, or the page inside
        // another (an embedded demo, a sandbox with no downloads), says no. Then
        // a card with a real button asks for that tap (and offers a share and a
        // new tab for a file to save).
        var framed = false;
        try {
            framed = window.self !== window.top;
        } catch (e) {
            framed = true;
        }
        var active = !navigator.userActivation || navigator.userActivation.isActive;
        var card = function (text, buttons) {
            var back = document.createElement("div");
            back.style.cssText =
                "position:fixed;inset:0;background:rgba(0,0,0,.35);display:flex;align-items:center;justify-content:center;z-index:1000;font:16px system-ui,sans-serif";
            var box = document.createElement("div");
            box.style.cssText =
                "background:#fffaf3;color:#575279;border-radius:12px;padding:18px;max-width:320px;width:calc(100% - 48px);box-shadow:0 8px 30px rgba(0,0,0,.25)";
            var p = document.createElement("div");
            p.textContent = text;
            p.style.cssText = "margin-bottom:14px;line-height:1.35";
            box.appendChild(p);
            var close = function () {
                back.remove();
            };
            buttons.forEach(function (bt) {
                var el = document.createElement(bt.href ? "a" : "button");
                el.textContent = bt.label;
                el.style.cssText =
                    "display:block;width:100%;box-sizing:border-box;text-align:center;margin-top:8px;padding:12px;border-radius:8px;border:0;font:inherit;text-decoration:none;cursor:pointer;" +
                    (bt.main
                        ? "background:#286983;color:#fffaf3"
                        : "background:#f2e9e1;color:#575279");
                if (bt.href) {
                    el.href = bt.href;
                    if (bt.download) el.download = bt.download;
                    if (bt.blank) el.target = "_blank";
                }
                el.onclick = function (ev) {
                    if (bt.run) bt.run(ev);
                    setTimeout(close, 0);
                };
                box.appendChild(el);
            });
            back.appendChild(box);
            document.body.appendChild(back);
        };
        if (mode == 1) {
            var data;
            try {
                data = FS.readFile(n);
            } catch (e) {
                done("error " + e);
                return;
            }
            var fname = t || n;
            var blob = new Blob([data], { type: "application/octet-stream" });
            var url = URL.createObjectURL(blob);
            setTimeout(function () {
                URL.revokeObjectURL(url);
            }, 600000);
            if (active && !framed) {
                var a = document.createElement("a");
                a.href = url;
                a.download = fname;
                document.body.appendChild(a);
                a.click();
                a.remove();
                done("ok " + fname);
                return;
            }
            var buttons = [
                {
                    label: "\u0421\u043a\u0430\u0447\u0430\u0442\u044c " + fname,
                    href: url,
                    download: fname,
                    main: true,
                    run: function () {
                        done("ok " + fname);
                    },
                },
            ];
            var file = null;
            try {
                file = new File([data], fname, { type: "application/octet-stream" });
            } catch (e) {}
            if (file && navigator.canShare && navigator.canShare({ files: [file] })) {
                buttons.push({
                    label: "\u041f\u043e\u0434\u0435\u043b\u0438\u0442\u044c\u0441\u044f (Telegram, \u043f\u043e\u0447\u0442\u0430...)",
                    run: function () {
                        navigator.share({ files: [file], title: fname }).then(
                            function () {
                                done("ok " + fname);
                            },
                            function () {},
                        );
                    },
                });
            }
            buttons.push({
                label: "\u041e\u0442\u043a\u0440\u044b\u0442\u044c \u0432 \u043d\u043e\u0432\u043e\u0439 \u0432\u043a\u043b\u0430\u0434\u043a\u0435",
                href: url,
                blank: true,
                run: function () {
                    done("ok " + fname);
                },
            });
            // (a text file — a project, a DXF — onto the clipboard: where a page
            // in a sandbox may neither download nor open a tab)
            if (
                /\.(qet|kntr|dxf|txt|svg)$/i.test(fname) &&
                navigator.clipboard &&
                navigator.clipboard.writeText
            ) {
                buttons.push({
                    label: "\u0421\u043a\u043e\u043f\u0438\u0440\u043e\u0432\u0430\u0442\u044c \u0442\u0435\u043a\u0441\u0442 \u0444\u0430\u0439\u043b\u0430",
                    run: function () {
                        navigator.clipboard.writeText(new TextDecoder().decode(data)).then(
                            function () {
                                done("ok " + fname);
                            },
                            function (e) {
                                done("error " + e);
                            },
                        );
                    },
                });
            }
            buttons.push({
                label: "\u041e\u0442\u043c\u0435\u043d\u0430",
                run: function () {
                    done("cancel");
                },
            });
            card("\u0424\u0430\u0439\u043b \u0433\u043e\u0442\u043e\u0432: " + fname, buttons);
            return;
        }
        var input = document.createElement("input");
        input.type = "file";
        input.style.display = "none";
        input.onchange = function () {
            var f = input.files && input.files[0];
            input.remove();
            if (!f) {
                done("cancel");
                return;
            }
            f.arrayBuffer().then(
                function (buf) {
                    FS.writeFile(n, new Uint8Array(buf));
                    done("ok " + f.name);
                },
                function (e) {
                    done("error " + e);
                },
            );
        };
        input.oncancel = function () {
            input.remove();
            done("cancel");
        };
        document.body.appendChild(input);
        if (active) {
            input.click();
            return;
        }
        card(
            "\u041e\u0442\u043a\u0440\u044b\u0442\u044c \u0444\u0430\u0439\u043b \u0441 \u0442\u0435\u043b\u0435\u0444\u043e\u043d\u0430 \u0438\u043b\u0438 \u043a\u043e\u043c\u043f\u044c\u044e\u0442\u0435\u0440\u0430",
            [
                {
                    label: "\u0412\u044b\u0431\u0440\u0430\u0442\u044c \u0444\u0430\u0439\u043b...",
                    main: true,
                    run: function () {
                        input.click();
                    },
                },
                {
                    label: "\u041e\u0442\u043c\u0435\u043d\u0430",
                    run: function () {
                        input.remove();
                        done("cancel");
                    },
                },
            ],
        );
    },

    // -------------------------------------------------------------------------
    // Typing goes into an <input> of the page; the game never sees those keys.
    // The <input> holds the whole text being edited, and every frame the game
    // gets the difference from what it already has — "from character P, N
    // characters went and this came in; the caret is at C" — which keeps
    // Android keyboards working (they edit a word in place while it's typed)
    // and lets the caret stand anywhere (the game puts it where a tap was).
    //
    // Which <input>: phones open their keyboard reliably only when the tap
    // itself lands on one (a focus from script, even inside the tap's event,
    // isn't always enough). So on a touch screen every text field the game
    // draws gets an invisible <input> on top (js_text_fields, every frame);
    // the browser focuses it and opens the keyboard, and the game hears which
    // field was tapped (js_text_tapped). With a mouse, and for typing the game
    // starts by itself, one hidden <input> is focused from script.
    // -------------------------------------------------------------------------
    js_text_setup: function () {
        if (Module.engineText) return;
        var st = {
            el: null,
            want: false,
            sent: "",
            enter: 0,
            closed: false,
            refocus: false,
            ignore_blur: false,
            touch: navigator.maxTouchPoints > 0 || "ontouchstart" in window,
            overlays: [],
            tapped: -1,
            layout: "",
            caret: 0,
            sent_caret: 0,
            anchor: 0,
            sent_anchor: 0,
            tap_x: 0,
            held: null,
        };
        // Typing on a phone, the canvas keeps its height: where the keyboard
        // shrinks the page itself (inside an iframe; a browser that doesn't
        // take interactive-widget=resizes-visual) the game would shrink with
        // it. Held, the keyboard covers the canvas's bottom instead, and the
        // gui lifts the window with the field over it (js_keyboard_cover).
        // Let go, it waits for the page to grow back as the keyboard slides
        // away (1.5 s at most): let go at once, the canvas would follow the
        // page up step by step, the game laid out anew at each (a judder).
        st.hold = function (on) {
            var c = Module.canvas;
            if (!c) return;
            if (on && st.touch) {
                if (!st.held) {
                    st.held = { w: window.innerWidth, h: c.clientHeight };
                    c.style.height = st.held.h + "px";
                }
                st.held.until = 0; // (held again before it was let go: stays)
                document.documentElement.classList.add("typing"); // (shell.html: no "turn the phone" over it)
            } else if (!on && st.held && !st.held.until) {
                st.held.until = performance.now() + 1500;
            }
        };
        // Each frame: let go once the page is back to its height (or the time's up).
        st.hold_check = function () {
            var c = Module.canvas,
                h = st.held;
            if (!h || !h.until || !c) return;
            var back =
                (window.visualViewport ? window.visualViewport.height : window.innerHeight) >=
                h.h - 1;
            if (back || performance.now() > h.until) {
                st.held = null;
                c.style.height = "";
                document.documentElement.classList.remove("typing");
            }
        };
        // The caret in characters (what the game counts), and back to the
        // <input>'s UTF-16 units.
        st.chars = function (s, units) {
            return Array.from(s.slice(0, units)).length;
        };
        st.units = function (s, chars) {
            return Array.from(s).slice(0, chars).join("").length;
        };
        st.place = function () {
            // the <input>'s caret and selection where the game wants them
            var c = st.units(st.el.value, st.caret),
                a = st.units(st.el.value, st.anchor),
                el = st.el;
            var from = Math.min(a, c),
                to = Math.max(a, c),
                dir = c < a ? "backward" : "forward";
            // (setting it again, even unchanged, closes a phone's Copy / Paste menu)
            if (
                el.selectionStart === from &&
                el.selectionEnd === to &&
                (from === to || el.selectionDirection === dir)
            )
                return;
            try {
                el.setSelectionRange(from, to, dir);
            } catch (e) {}
        };
        Module.engineText = st;
        var stop = function (e) {
            e.stopPropagation();
        };
        var make = function (css) {
            var el = document.createElement("input");
            el.type = "text";
            el.setAttribute("autocomplete", "off");
            el.setAttribute("autocorrect", "off");
            el.setAttribute("autocapitalize", "off");
            el.setAttribute("spellcheck", "false");
            el.setAttribute("enterkeyhint", "done");
            // 16px keeps iOS from zooming the page when it focuses.
            el.style.cssText =
                "position:fixed;border:0;padding:0;margin:0;font-size:16px;box-sizing:border-box;" +
                "letter-spacing:0;font-kerning:none;font-variant-ligatures:none;" +
                css;
            el.addEventListener("keydown", function (e) {
                e.stopPropagation();
                if (e.key === "Enter" || e.keyCode === 13) {
                    st.enter++;
                    e.preventDefault();
                }
            });
            el.addEventListener("keyup", stop);
            el.addEventListener("keypress", stop);
            el.addEventListener("beforeinput", function (e) {
                if (e.inputType === "insertLineBreak") {
                    st.enter++;
                    e.preventDefault();
                }
            });
            el.addEventListener("blur", function () {
                if (el === st.el && st.want && !st.ignore_blur) st.closed = true;
            });
            document.body.appendChild(el);
            return el;
        };
        st.hidden = st.el = make("left:0;bottom:0;width:1px;height:1px;opacity:0;");
        // An <input> over a text field (st.touch): the tap is the browser's own.
        st.overlay = function (i) {
            var el = make(
                "display:none;opacity:0.01;background:transparent;color:transparent;caret-color:transparent;z-index:1;",
            );
            el.addEventListener("touchstart", function (e) {
                // Text typed so far stays with the field the game has open.
                if (st.el !== el) {
                    el.value = st.el.value;
                    st.el = el;
                }
                st.tapped = i;
                st.closed = false;
                var c = Module.canvas,
                    t = e.touches && e.touches[0];
                if (c && t) {
                    var r = c.getBoundingClientRect();
                    st.tap_x = (t.clientX - r.left) / r.width;
                }
            });
            // The browser puts the <input>'s caret by its own (invisible) letters;
            // the game's goes by the game's: it's put back after the browser's. Not
            // after a long press that selected text: that's the browser's, with its
            // Copy / Paste menu.
            el.addEventListener("touchend", function () {
                setTimeout(function () {
                    if (st.el === el && el.selectionStart === el.selectionEnd) st.place();
                }, 0);
            });
            return el;
        };
        var focus = function () {
            if (!st.want) return;
            if (document.activeElement === st.el && !st.refocus) return;
            st.refocus = false;
            if (document.activeElement === st.el) {
                // Tapped again after the keyboard was put away with Back: a blur +
                // focus brings it up again.
                st.ignore_blur = true;
                st.el.blur();
                st.ignore_blur = false;
            }
            st.el.focus({ preventScroll: true });
            st.closed = false;
            st.place();
        };
        // A tap or click on the game while it wants text (one it asked for by
        // itself) focuses the <input>; a tap on a field's own <input> doesn't need it.
        document.addEventListener(
            "touchend",
            function (e) {
                if (st.overlays.indexOf(e.target) < 0) focus();
            },
            true,
        );
        document.addEventListener("mouseup", focus, true);
        // While typing, a click on the game mustn't pull focus off the field —
        // the game decides whether that click ends typing.
        document.addEventListener(
            "mousedown",
            function (e) {
                if (st.want && e.target !== st.el) e.preventDefault();
            },
            true,
        );
    },
    js_text_set__deps: ["$engineStr"],
    js_text_set: function (on, current, current_len) {
        var st = Module.engineText;
        if (!st) return;
        st.closed = false;
        if (on) {
            if (!st.want) {
                var text = engineStr(current, current_len);
                st.el.value = text;
                st.sent = text;
                st.enter = 0;
                st.caret = st.sent_caret = st.anchor = st.sent_anchor = Array.from(text).length;
                // Already focused when a field's <input> was tapped; otherwise works
                // with a mouse, and a phone waits for the next tap (focus above).
                if (document.activeElement !== st.el) st.el.focus({ preventScroll: true });
            } else if (st.overlays.indexOf(st.el) < 0) {
                st.refocus = true; // bring the keyboard back on this tap (a field's own <input> does it itself)
            }
            st.want = true;
            st.hold(true);
        } else {
            st.want = false;
            st.hold(false);
            if (document.activeElement === st.el) {
                st.ignore_blur = true;
                st.el.blur();
                st.ignore_blur = false;
            }
        }
    },
    // A phone's keyboard covers the bottom of the page (the visual viewport
    // shrinks, the page and the game don't; where the page does, the canvas
    // is held: st.hold): how many CSS pixels of the canvas's bottom it hides
    // while a field is typed into. The game stays;
    // its gui lifts the window with the field above it (core/gui.odin).
    js_keyboard_cover: function () {
        var st = Module.engineText,
            c = Module.canvas,
            vv = window.visualViewport;
        if (!st || !st.want || !c || !vv) return 0;
        return Math.max(0, c.getBoundingClientRect().bottom - (vv.offsetTop + vv.height));
    },
    js_text_fields__deps: ["js_text_setup"],
    js_text_fields: function (rects, count) {
        if (count > 0) _js_text_setup();
        var st = Module.engineText,
            c = Module.canvas;
        if (!st || !st.touch || !c) return;
        // the canvas let go once typing is over (the keyboard closed with Back
        // too) or the phone turned; and while held, never scrolled up by the
        // page (it would, to show the focused <input>: the game moving after all)
        if (st.held && window.innerWidth !== st.held.w)
            st.held.until = 1; // (the phone turned: let go now)
        else if (st.held && !st.want) st.hold(false);
        st.hold_check();
        if (st.held) {
            var se = document.scrollingElement || document.documentElement;
            if (se.scrollTop) se.scrollTop = 0;
            if (document.body.scrollTop) document.body.scrollTop = 0;
        }
        var r = c.getBoundingClientRect(),
            f = HEAPF32.subarray(rects >> 2, (rects >> 2) + count * 7);
        var layout =
            r.left +
            "," +
            r.top +
            "," +
            r.width +
            "," +
            r.height +
            ":" +
            Array.from(f).join(",") +
            ":" +
            st.fonts_ready;
        if (layout === st.layout) return;
        st.layout = layout;
        for (var i = 0; i < Math.max(count, st.overlays.length); i++) {
            if (i >= st.overlays.length) st.overlays.push(st.overlay(i));
            var el = st.overlays[i],
                s = el.style,
                o = i * 7,
                font = st.fonts && st.fonts[f[o + 6]];
            if (i >= count) {
                s.display = "none";
                continue;
            }
            s.display = "block";
            s.left = r.left + f[o] * r.width + "px";
            s.top = r.top + f[o + 1] * r.height + "px";
            s.width = f[o + 2] * r.width + "px";
            s.height = f[o + 3] * r.height + "px";
            // its letters as wide as the game's (js_text_font), from where the game's start
            s.paddingLeft = f[o + 4] * r.width + "px";
            s.fontFamily = font && font.ready ? font.name : "sans-serif";
            s.fontSize = (font && font.ready ? f[o + 5] * r.height : 16) + "px";
        }
    },
    // A font for the fields' <input>s (js_text_fields) with no letters to see,
    // only the game font's widths: `advances` (count of them: ASCII from ' ',
    // then Cyrillic from U+0400) in heights of the font, 0 for one it lacks
    // (the game draws a box 0.6 wide). Laid out with it, the browser's own
    // invisible text is the game's to the pixel: a long press selects the
    // word under the finger and the browser's handles sit at the ends of the
    // game's letters. Made as a TrueType file here (the browser builds have
    // no .ttf: their fonts are baked pictures).
    js_text_font__deps: ["js_text_setup"],
    js_text_font: function (id, advances, count) {
        _js_text_setup();
        var st = Module.engineText;
        if (!st || typeof FontFace === "undefined") return;
        var adv = Array.from(HEAPF32.subarray(advances >> 2, (advances >> 2) + count));
        var UPM = 2048,
            ASC = 1638,
            DESC = -410,
            n = count + 1; // glyph 0: .notdef, then one per letter
        var b = [],
            u8 = function (v) {
                b.push(v & 255);
            },
            u16 = function (v) {
                u8(v >> 8);
                u8(v);
            },
            u32 = function (v) {
                u16(v >>> 16);
                u16(v & 65535);
            },
            zeros = function (k) {
                while (k--) b.push(0);
            },
            tag = function (t) {
                for (var i = 0; i < 4; i++) u8(t.charCodeAt(i));
            };
        var widths = [Math.round(0.6 * UPM)],
            widest = 0;
        for (var i = 0; i < count; i++) widths.push(Math.round((adv[i] > 0 ? adv[i] : 0.6) * UPM));
        for (var i = 0; i < n; i++) widest = Math.max(widest, widths[i]);
        var table = function (fill) {
                b = [];
                fill();
                return b;
            },
            tables = {};
        tables["head"] = table(function () {
            u32(0x10000);
            u32(0x10000);
            u32(0);
            u32(0x5f0f3cf5);
            u16(3);
            u16(UPM);
            zeros(16);
            u16(0);
            u16(DESC);
            u16(widest);
            u16(ASC);
            u16(0);
            u16(8);
            u16(2);
            u16(0);
            u16(0);
        });
        tables["hhea"] = table(function () {
            u32(0x10000);
            u16(ASC);
            u16(DESC);
            u16(0);
            u16(widest);
            u16(0);
            u16(0);
            u16(widest);
            u16(1);
            u16(0);
            u16(0);
            zeros(8);
            u16(0);
            u16(n);
        });
        tables["maxp"] = table(function () {
            u32(0x10000);
            u16(n);
            zeros(8);
            u16(2);
            zeros(16);
        });
        tables["OS/2"] = table(function () {
            u16(4);
            u16(Math.round(widest / 2));
            u16(400);
            u16(5);
            u16(0);
            zeros(20);
            u16(0);
            zeros(10);
            u32(1 | (1 << 9));
            u32(0);
            u32(0);
            u32(0);
            tag("NONE");
            u16(0x40);
            u16(32);
            u16(0x45f);
            u16(ASC);
            u16(DESC);
            u16(0);
            u16(ASC);
            u16(-DESC);
            u32(1 | (1 << 2));
            u32(0);
            u16(0);
            u16(0);
            u16(0);
            u16(32);
            u16(1);
        });
        tables["hmtx"] = table(function () {
            for (var i = 0; i < n; i++) {
                u16(widths[i]);
                u16(0);
            }
        });
        tables["cmap"] = table(function () {
            // format 4: ' '..DEL -> 1.., U+0400..U+045F -> 97.., and the closing 0xFFFF
            u16(0);
            u16(1);
            u16(3);
            u16(1);
            u32(12);
            u16(4);
            u16(40);
            u16(0);
            u16(6);
            u16(4);
            u16(1);
            u16(2);
            u16(127);
            u16(0x45f);
            u16(0xffff);
            u16(0);
            u16(32);
            u16(0x400);
            u16(0xffff);
            u16(1 - 32);
            u16(97 - 0x400);
            u16(1);
            u16(0);
            u16(0);
            u16(0);
        });
        tables["loca"] = table(function () {
            for (var i = 0; i <= n; i++) u16(0);
        }); // every glyph empty
        tables["glyf"] = [0, 0, 0, 0];
        tables["name"] = table(function () {
            var names = [
                    [1, "EngineField"],
                    [2, "Regular"],
                    [3, "EngineField" + id],
                    [4, "EngineField"],
                    [6, "EngineField" + id],
                ],
                at = 0;
            u16(0);
            u16(names.length);
            u16(6 + 12 * names.length);
            names.forEach(function (e) {
                u16(3);
                u16(1);
                u16(0x409);
                u16(e[0]);
                u16(e[1].length * 2);
                u16(at);
                at += e[1].length * 2;
            });
            names.forEach(function (e) {
                for (var i = 0; i < e[1].length; i++) u16(e[1].charCodeAt(i));
            });
        });
        tables["post"] = table(function () {
            u32(0x30000);
            u32(0);
            u16(-100);
            u16(50);
            zeros(20);
        });
        var tags = Object.keys(tables).sort(),
            sum = function (t) {
                var s = 0;
                for (var i = 0; i < t.length; i += 4)
                    s =
                        (s +
                            ((t[i] << 24) |
                                ((t[i + 1] || 0) << 16) |
                                ((t[i + 2] || 0) << 8) |
                                (t[i + 3] || 0))) >>>
                        0;
                return s;
            };
        var out = table(function () {
            u32(0x10000);
            u16(tags.length);
            u16(128);
            u16(3);
            u16(tags.length * 16 - 128);
            var at = 12 + tags.length * 16;
            tags.forEach(function (t) {
                tag(t);
                u32(sum(tables[t]));
                u32(at);
                u32(tables[t].length);
                at += (tables[t].length + 3) & ~3;
            });
            tags.forEach(function (t) {
                var d = tables[t];
                for (var i = 0; i < d.length; i++) b.push(d[i]);
                while (b.length & 3) b.push(0);
            });
        });
        var name = "engine_field_" + id,
            font = { name: name, ready: false };
        st.fonts = st.fonts || {};
        st.fonts[id] = font;
        st.fonts_ready = st.fonts_ready || 0;
        new FontFace(name, new Uint8Array(out).buffer).load().then(
            function (face) {
                document.fonts.add(face);
                font.ready = true;
                st.fonts_ready++; // (js_text_fields lays the <input>s out again)
            },
            function (e) {
                console.error("[platform] the text fields' font: " + e);
            },
        );
    },
    // Gamepads (gamepad_web.odin): per browser slot 0..count-1, 24 floats:
    // connected, "standard" mapping, 17 button values, 4 axes.
    // env(safe-area-inset-*) read off a hidden element (CSS has no other way
    // to say it). ?safe=top,right,bottom,left in the page's address fakes them,
    // to try a notch on a computer.
    js_safe_area: function (out) {
        var v = [0, 0, 0, 0];
        var fake = /[?&]safe=([\d.,]+)/.exec(location.search);
        if (fake) {
            v = fake[1].split(",").map(function (x) {
                return parseFloat(x) || 0;
            });
        } else {
            var d = document.getElementById("safe-probe");
            if (!d) {
                d = document.createElement("div");
                d.id = "safe-probe";
                d.style.cssText =
                    "position:fixed;visibility:hidden;pointer-events:none;" +
                    "padding:env(safe-area-inset-top) env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left)";
                document.body.appendChild(d);
            }
            var s = getComputedStyle(d);
            v = [
                parseFloat(s.paddingTop) || 0,
                parseFloat(s.paddingRight) || 0,
                parseFloat(s.paddingBottom) || 0,
                parseFloat(s.paddingLeft) || 0,
            ];
        }
        for (var i = 0; i < 4; i++) HEAPF32[(out >> 2) + i] = v[i] || 0;
    },

    js_gamepads: function (out, count) {
        var pads = navigator.getGamepads ? navigator.getGamepads() : [];
        var f = HEAPF32.subarray(out >> 2, (out >> 2) + count * 24);
        f.fill(0);
        for (var i = 0; i < count && i < pads.length; i++) {
            var g = pads[i];
            if (!g || !g.connected) continue;
            var o = i * 24;
            f[o] = 1;
            f[o + 1] = g.mapping == "standard" ? 1 : 0;
            for (var b = 0; b < 17 && b < g.buttons.length; b++)
                f[o + 2 + b] = g.buttons[b].value || (g.buttons[b].pressed ? 1 : 0);
            for (var a = 0; a < 4 && a < g.axes.length; a++) f[o + 19 + a] = g.axes[a];
        }
    },
    js_gamepad_name: function (index, buf, size) {
        var pads = navigator.getGamepads ? navigator.getGamepads() : [];
        stringToUTF8(pads[index] ? pads[index].id : "", buf, size);
    },
    js_text_tapped: function () {
        var st = Module.engineText;
        if (!st) return -1;
        var i = st.tapped;
        st.tapped = -1;
        return i;
    },
    js_text_take: function (buf, size, edit) {
        var st = Module.engineText,
            e = edit >> 2;
        HEAP32[e] = -1;
        HEAP32[e + 1] = 0;
        HEAP32[e + 2] = -1;
        HEAP32[e + 3] = -1;
        if (!st) {
            stringToUTF8("", buf, size);
            return 0;
        }
        var now = Array.from(st.el.value),
            had = Array.from(st.sent);
        // What's the same at the start and at the end; between them, what changed.
        var head = 0;
        while (head < now.length && head < had.length && now[head] === had[head]) head++;
        var tail = 0;
        while (
            tail < now.length - head &&
            tail < had.length - head &&
            now[now.length - 1 - tail] === had[had.length - 1 - tail]
        )
            tail++;
        var changed = head < now.length - tail || head < had.length - tail;
        stringToUTF8(changed ? now.slice(head, now.length - tail).join("") : "", buf, size);
        if (changed) {
            HEAP32[e] = head;
            HEAP32[e + 1] = had.length - tail - head;
        }
        st.sent = st.el.value;
        // The caret or the selection moved in the <input> (typing, the arrow
        // keys, Shift, Ctrl+A, the browser's own selecting): the game's follows.
        var from = st.chars(st.el.value, st.el.selectionStart || 0),
            to = st.chars(st.el.value, st.el.selectionEnd || 0);
        var back = st.el.selectionDirection === "backward";
        var caret = back ? from : to,
            anchor = back ? to : from;
        if (changed || caret !== st.sent_caret || anchor !== st.sent_anchor) {
            HEAP32[e + 2] = caret;
            HEAP32[e + 3] = anchor;
            st.sent_caret = st.caret = caret;
            st.sent_anchor = st.anchor = anchor;
        }
        if (st.closed) {
            st.closed = false;
            st.want = false;
            return -1;
        }
        var r = st.enter > 0 ? 1 : 0;
        st.enter = 0;
        return r;
    },
    js_text_caret: function (caret, anchor) {
        var st = Module.engineText;
        if (!st) return;
        st.caret = st.sent_caret = caret;
        st.anchor = st.sent_anchor = anchor;
        st.place();
    },
    js_text_tap_x: function () {
        var st = Module.engineText;
        return st ? st.tap_x : 0;
    },

    // -------------------------------------------------------------------------
    // Background download (LATE_ASSETS): a file next to index.html, written
    // into the in-memory file system at the same path when it arrives.
    // -------------------------------------------------------------------------
    $engineDownloads: {},
    js_download_start__deps: ["$engineStr", "$engineDownloads"],
    js_download_start: function (index, file, file_len) {
        var path = engineStr(file, file_len);
        var d = (engineDownloads[index] = { state: 0, loaded: 0 });
        var xhr = new XMLHttpRequest();
        xhr.open("GET", path, true);
        xhr.responseType = "arraybuffer";
        xhr.onprogress = function (e) {
            d.loaded = e.loaded;
        };
        xhr.onload = function () {
            if (xhr.status !== 200 && xhr.status !== 0) {
                d.state = -1;
                console.error(
                    "[platform] download of " + path + " failed (HTTP " + xhr.status + ")",
                );
                return;
            }
            var parts = path.split("/"),
                dir = "";
            for (var i = 0; i < parts.length - 1; i++) {
                dir += (i ? "/" : "") + parts[i];
                try {
                    FS.mkdir(dir);
                } catch (e) {}
            }
            FS.writeFile(path, new Uint8Array(xhr.response));
            d.loaded = xhr.response.byteLength;
            d.state = 1;
        };
        xhr.onerror = function () {
            d.state = -1;
            console.error("[platform] download of " + path + " failed");
        };
        xhr.send();
    },
    js_download_state__deps: ["$engineDownloads"],
    js_download_state: function (index) {
        var d = engineDownloads[index];
        return d ? d.state : -1;
    },
    js_download_loaded__deps: ["$engineDownloads"],
    js_download_loaded: function (index) {
        var d = engineDownloads[index];
        return d ? d.loaded : 0;
    },

    // -------------------------------------------------------------------------
    // HTTP (fetch) and WebSockets: results wait here until the game's next
    // frame copies them out (net_web.odin's backend_update).
    // -------------------------------------------------------------------------
    $engineNet: { http: {}, ws: {} },
    js_http_start__deps: ["$engineStr", "$engineNet"],
    js_http_start: function (
        id,
        method,
        method_len,
        url,
        url_len,
        headers,
        headers_len,
        body,
        body_len,
    ) {
        var r = (engineNet.http[id] = { result: -2, body: null, abort: new AbortController() });
        var opts = { method: engineStr(method, method_len), headers: {}, signal: r.abort.signal };
        engineStr(headers, headers_len)
            .split(/\r?\n/)
            .forEach(function (line) {
                var colon = line.indexOf(":");
                if (colon > 0)
                    opts.headers[line.slice(0, colon).trim()] = line.slice(colon + 1).trim();
            });
        if (body_len > 0) opts.body = HEAPU8.slice(body, body + body_len);
        fetch(engineStr(url, url_len), opts)
            .then(function (resp) {
                return resp.arrayBuffer().then(function (buf) {
                    r.body = new Uint8Array(buf);
                    r.result = resp.status || -1;
                });
            })
            .catch(function () {
                r.result = -1;
            });
    },
    js_http_result__deps: ["$engineNet"],
    js_http_result: function (id) {
        var r = engineNet.http[id];
        return r ? r.result : -1;
    },
    js_http_body_len__deps: ["$engineNet"],
    js_http_body_len: function (id) {
        var r = engineNet.http[id];
        return r && r.body ? r.body.length : 0;
    },
    js_http_body_copy__deps: ["$engineNet"],
    js_http_body_copy: function (id, dst) {
        var r = engineNet.http[id];
        if (r && r.body) HEAPU8.set(r.body, dst);
    },
    js_http_close__deps: ["$engineNet"],
    js_http_close: function (id) {
        var r = engineNet.http[id];
        if (!r) return;
        if (r.result === -2) r.abort.abort();
        delete engineNet.http[id];
    },

    js_ws_connect__deps: ["$engineStr", "$engineNet"],
    js_ws_connect: function (id, url, url_len) {
        var s;
        try {
            s = new WebSocket(engineStr(url, url_len));
        } catch (e) {
            return false;
        }
        s.binaryType = "arraybuffer";
        var w = (engineNet.ws[id] = { sock: s, state: 0, queue: [] }); // WS_CONNECTING
        s.onopen = function () {
            w.state = 1;
        }; // WS_OPEN
        s.onerror = function () {
            w.state = 3;
        }; // WS_ERROR
        s.onclose = function () {
            if (w.state !== 3) w.state = 2;
        }; // WS_CLOSED (an error stays an error)
        s.onmessage = function (e) {
            if (typeof e.data === "string") {
                var n = lengthBytesUTF8(e.data),
                    bytes = new Uint8Array(n + 1);
                stringToUTF8Array(e.data, bytes, 0, n + 1);
                w.queue.push({ data: bytes.subarray(0, n), binary: false });
            } else {
                w.queue.push({ data: new Uint8Array(e.data), binary: true });
            }
        };
        return true;
    },
    js_ws_state__deps: ["$engineNet"],
    js_ws_state: function (id) {
        var w = engineNet.ws[id];
        return w ? w.state : 2;
    },
    js_ws_send__deps: ["$engineNet"],
    js_ws_send: function (id, data, len, binary) {
        var w = engineNet.ws[id];
        if (!w || w.state !== 1) return false;
        var bytes = HEAPU8.slice(data, data + len);
        try {
            w.sock.send(binary ? bytes : new TextDecoder().decode(bytes));
        } catch (e) {
            return false;
        }
        return true;
    },
    js_ws_next__deps: ["$engineNet"],
    js_ws_next: function (id) {
        var w = engineNet.ws[id];
        return w && w.queue.length ? w.queue[0].data.length : -1;
    },
    js_ws_next_binary__deps: ["$engineNet"],
    js_ws_next_binary: function (id) {
        var w = engineNet.ws[id];
        return w && w.queue.length ? w.queue[0].binary : false;
    },
    js_ws_take__deps: ["$engineNet"],
    js_ws_take: function (id, dst) {
        var w = engineNet.ws[id];
        if (w && w.queue.length) HEAPU8.set(w.queue.shift().data, dst);
    },
    js_ws_close__deps: ["$engineNet"],
    js_ws_close: function (id) {
        var w = engineNet.ws[id];
        if (!w) return;
        try {
            w.sock.close(1000);
        } catch (e) {}
        delete engineNet.ws[id];
    },

    // -------------------------------------------------------------------------
    // Sound through Web Audio (audio_web.odin, AUDIO_WEB = WEBAUDIO): played on
    // the browser's audio thread, so a slow frame doesn't starve it. Sound
    // effects are AudioBuffers, each play a source through a gain per side;
    // the music arrives decoded, a piece a frame, and is looped whole. Browsers
    // start an AudioContext only on a user's tap or key: it's resumed on each
    // until it runs. (With AUDIO_WEB = MIXER the music uses audio_out's.)
    // -------------------------------------------------------------------------
    $engineAudio: {
        ctx: null,
        out: null,
        sounds: [],
        playing: 0,
        voices: {},
        uses: 0,
        chunks: null,
        frames: 0,
        channels: 2,
        rate: 44100,
        src: null,
        gain: null,
        buffer: null,
        loop: false,
        started: 0,
        offset: 0,
        paused: false,
    },
    $engineAudioCtx__deps: ["$engineAudio"],
    $engineAudioCtx: function () {
        return engineAudio.ctx || Module._aout_context || null;
    },
    js_audio_init__deps: ["$engineAudio"],
    js_audio_init: function () {
        var A = window.AudioContext || window.webkitAudioContext;
        if (!A) return 0;
        var a = engineAudio;
        try {
            a.ctx = new A({ latencyHint: "interactive" });
        } catch (e) {
            return 0;
        }
        a.out = a.ctx.destination;
        var resume = function () {
            if (a.ctx.state === "running") {
                ["pointerdown", "touchend", "keydown", "click"].forEach(function (e) {
                    document.removeEventListener(e, resume, true);
                });
                return;
            }
            a.ctx.resume().catch(function () {});
        };
        ["pointerdown", "touchend", "keydown", "click"].forEach(function (e) {
            document.addEventListener(e, resume, true);
        });
        return a.ctx.sampleRate;
    },
    js_vibrate: function (ms) {
        try {
            if (navigator.vibrate) navigator.vibrate(ms);
        } catch (e) {}
    },

    // -------------------------------------------------------------------------
    // engine:system: a phone, the network, the device, the battery
    // -------------------------------------------------------------------------
    // A phone or a tablet: Chrome says so; elsewhere the user agent, and an
    // iPad (which calls itself a Mac) by its touch screen.
    js_is_mobile: function () {
        try {
            if (navigator.userAgentData) return navigator.userAgentData.mobile;
            var ua = navigator.userAgent;
            return (
                /Android|iPhone|iPad|iPod|Mobile/.test(ua) ||
                (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1)
            );
        } catch (e) {
            return false;
        }
    },
    // A fetch to Google's 204 page, no-cors (an opaque answer is still an
    // answer): at most every 10 s, 8 s to answer; offline per the browser: no.
    $engineInternet: { state: -1, at: 0, busy: false },
    js_internet__deps: ["$engineInternet"],
    js_internet: function () {
        var s = engineInternet,
            now = Date.now();
        if (navigator.onLine === false) {
            s.state = 0;
            return 0;
        }
        if (!s.busy && (s.at === 0 || now - s.at >= 10000)) {
            s.busy = true;
            s.at = now;
            var ctl = window.AbortController ? new AbortController() : null;
            var t = setTimeout(function () {
                if (ctl) ctl.abort();
            }, 8000);
            fetch("https://www.gstatic.com/generate_204?t=" + now, {
                mode: "no-cors",
                cache: "no-store",
                signal: ctl ? ctl.signal : undefined,
            })
                .then(
                    function () {
                        s.state = 1;
                    },
                    function () {
                        s.state = 0;
                    },
                )
                .then(function () {
                    clearTimeout(t);
                    s.busy = false;
                });
        }
        return s.state;
    },
    // The processor's threads (logical cores), for the screen: the page has one.
    js_cpu_threads: function () {
        return navigator.hardwareConcurrency || 1;
    },
    js_unix_time: function () {
        return Date.now() / 1000;
    },
    js_online: function () {
        return typeof navigator.onLine === "boolean" ? (navigator.onLine ? 1 : 0) : -1;
    },
    // What the browser tells about the device: its system (Chrome: "Android",
    // "Windows"; elsewhere navigator.platform), no model: browsers hide it.
    js_device_model: function (buf, size) {
        try {
            var s =
                (navigator.userAgentData && navigator.userAgentData.platform) ||
                navigator.platform ||
                "";
            return s ? stringToUTF8(s, buf, size) : 0;
        } catch (e) {
            return 0;
        }
    },
    // navigator.getBattery (Chrome, Edge; not Firefox or Safari): asked once,
    // then its object stays up to date by itself. out: level 0..1, charging 0 / 1.
    $engineBattery: { asked: false, b: null },
    js_battery__deps: ["$engineBattery"],
    js_battery: function (out) {
        if (!engineBattery.asked) {
            engineBattery.asked = true;
            try {
                if (navigator.getBattery)
                    navigator
                        .getBattery()
                        .then(function (b) {
                            engineBattery.b = b;
                        })
                        .catch(function () {});
            } catch (e) {}
        }
        var b = engineBattery.b;
        if (!b) return 0;
        HEAPF32[out >> 2] = b.level;
        HEAPF32[(out >> 2) + 1] = b.charging ? 1 : 0;
        return 1;
    },
    // The rest of what the browser tells about the device (Engine_API.device):
    // its language into lang; out: dark (1 / 0 / -1), RAM in MB (Chrome's
    // navigator.deviceMemory, in steps, at most 8 GB; 0 unknown), the screen's
    // resolution in pixels (its size in CSS pixels times the pixel ratio).
    js_device: function (lang, lang_size, out) {
        var o = out >> 2,
            l = "";
        try {
            l = navigator.language || (navigator.languages && navigator.languages[0]) || "";
        } catch (e) {}
        stringToUTF8(l, lang, lang_size);
        var dark = -1;
        try {
            if (window.matchMedia)
                dark = window.matchMedia("(prefers-color-scheme: dark)").matches ? 1 : 0;
        } catch (e) {}
        HEAPF32[o] = dark;
        HEAPF32[o + 1] = navigator.deviceMemory ? navigator.deviceMemory * 1024 : 0;
        var ratio = window.devicePixelRatio || 1;
        HEAPF32[o + 2] = window.screen ? Math.round(screen.width * ratio) : 0;
        HEAPF32[o + 3] = window.screen ? Math.round(screen.height * ratio) : 0;
    },

    // The accelerometer and gyroscope (devicemotion), in the engine's terms
    // (Input.accel in g, Input.gyro in radians a second). Safari on an iPhone
    // asks the player first, which it allows only in a tap: the next one.
    $engineMotion: { on: false, listening: false, known: false, a: [0, 0, 0], g: [0, 0, 0] },
    js_motion__deps: ["$engineMotion"],
    js_motion: function (on) {
        var m = engineMotion;
        m.on = !!on;
        if (!on || m.listening || typeof window.DeviceMotionEvent === "undefined") return;
        var listen = function () {
            if (m.listening) return;
            m.listening = true;
            window.addEventListener("devicemotion", function (e) {
                if (!m.on) return;
                var a = e.accelerationIncludingGravity,
                    r = e.rotationRate,
                    G = 9.80665,
                    D = Math.PI / 180;
                if (a && a.x !== null) {
                    m.a = [(a.x || 0) / G, (a.y || 0) / G, (a.z || 0) / G];
                    m.known = true;
                }
                if (r && r.alpha !== null)
                    m.g = [(r.beta || 0) * D, (r.gamma || 0) * D, (r.alpha || 0) * D];
            });
        };
        if (typeof DeviceMotionEvent.requestPermission === "function") {
            var ask = function () {
                document.removeEventListener("touchend", ask, true);
                document.removeEventListener("click", ask, true);
                DeviceMotionEvent.requestPermission()
                    .then(function (r) {
                        if (r === "granted") listen();
                    })
                    .catch(function () {});
            };
            document.addEventListener("touchend", ask, true);
            document.addEventListener("click", ask, true);
        } else {
            listen();
        }
    },
    // out: accel x y z, gyro x y z; 1 once the sensors have answered.
    js_motion_read__deps: ["$engineMotion"],
    js_motion_read: function (out) {
        var m = engineMotion,
            o = out >> 2;
        if (!m.on || !m.known) return 0;
        for (var i = 0; i < 3; i++) {
            HEAPF32[o + i] = m.a[i];
            HEAPF32[o + 3 + i] = m.g[i];
        }
        return 1;
    },

    // Notifications (Engine_API.notify): shown when the time comes by the page,
    // so only while it's open (a browser can't schedule one for later on its
    // own); through the service worker where there is one (a phone's Chrome
    // shows them only that way).
    $engineNotify: { timers: {} },
    js_notify_allowed: function () {
        if (typeof Notification === "undefined") return -1;
        return Notification.permission === "granted" ? 1 : 0;
    },
    js_notify_ask: function () {
        if (typeof Notification === "undefined" || Notification.permission !== "default") return;
        // Safari (and Chrome, to show its prompt plainly) wants a tap first.
        var ask = function () {
            document.removeEventListener("touchend", ask, true);
            document.removeEventListener("click", ask, true);
            try {
                var r = Notification.requestPermission();
                if (r && r.catch) r.catch(function () {});
            } catch (e) {}
        };
        document.addEventListener("touchend", ask, true);
        document.addEventListener("click", ask, true);
    },
    js_notify__deps: ["$engineStr", "$engineNotify"],
    js_notify: function (id, title, title_len, text, text_len, seconds) {
        if (typeof Notification === "undefined" || Notification.permission !== "granted") return 0;
        var t = engineStr(title, title_len),
            b = engineStr(text, text_len),
            n = engineNotify;
        if (n.timers[id]) clearTimeout(n.timers[id]);
        n.timers[id] = setTimeout(
            function () {
                delete n.timers[id];
                var opts = { body: b, tag: "engine-" + id, icon: "icon_192.png" };
                var plain = function () {
                    try {
                        new Notification(t, opts);
                    } catch (e) {}
                };
                if (navigator.serviceWorker && navigator.serviceWorker.controller) {
                    navigator.serviceWorker.ready
                        .then(function (r) {
                            return r.showNotification(t, opts);
                        })
                        .catch(plain);
                } else {
                    plain();
                }
            },
            Math.max(0, seconds) * 1000,
        );
        return 1;
    },
    js_notify_cancel__deps: ["$engineNotify"],
    js_notify_cancel: function (id) {
        var n = engineNotify;
        if (n.timers[id]) {
            clearTimeout(n.timers[id]);
            delete n.timers[id];
        }
        try {
            if (navigator.serviceWorker)
                navigator.serviceWorker.ready
                    .then(function (r) {
                        return r.getNotifications({ tag: "engine-" + id });
                    })
                    .then(function (list) {
                        list.forEach(function (x) {
                            x.close();
                        });
                    })
                    .catch(function () {});
        } catch (e) {}
    },
    js_audio_pause__deps: ["$engineAudio"],
    js_audio_pause: function (paused) {
        [engineAudio.ctx, Module._aout_context].forEach(function (ctx) {
            if (!ctx) return;
            if (paused) {
                if (ctx.state === "running") ctx.suspend().catch(function () {});
            } else if (ctx.state === "suspended") ctx.resume().catch(function () {});
        });
    },
    js_sound_load__deps: ["$engineAudio"],
    js_sound_load: function (id, samples, frames, rate) {
        var a = engineAudio;
        if (!a.ctx || frames <= 0) return;
        var b = a.ctx.createBuffer(2, frames, rate),
            l = b.getChannelData(0),
            r = b.getChannelData(1);
        var f = HEAPF32.subarray(samples >> 2, (samples >> 2) + frames * 2);
        for (var i = 0; i < frames; i++) {
            l[i] = f[i * 2];
            r[i] = f[i * 2 + 1];
        }
        a.sounds[id] = b;
    },
    js_sound_play__deps: ["$engineAudio"],
    // A voice: a number that names this one play (the mix's are slot and use;
    // here just a count), kept while it sounds so it can be changed or stopped.
    js_sound_play: function (id, left, right, pitch, loop) {
        var a = engineAudio,
            ctx = a.ctx,
            b = a.sounds[id];
        if (!ctx || !b || ctx.state !== "running" || a.playing >= 16) return 0; // (16 at once, as in the mix)
        var src = ctx.createBufferSource(),
            split = ctx.createChannelSplitter(2),
            merge = ctx.createChannelMerger(2);
        var gl = ctx.createGain(),
            gr = ctx.createGain();
        gl.gain.value = left;
        gr.gain.value = right;
        src.buffer = b;
        src.loop = !!loop;
        src.playbackRate.value = pitch;
        src.connect(split);
        split.connect(gl, 0);
        split.connect(gr, 1);
        gl.connect(merge, 0, 0);
        gr.connect(merge, 0, 1);
        merge.connect(a.out);
        a.playing++;
        a.uses = (a.uses + 1) & 0x7fffffff || 1;
        var voice = a.uses;
        a.voices[voice] = { src: src, gl: gl, gr: gr };
        src.onended = function () {
            a.playing--;
            merge.disconnect();
            delete a.voices[voice];
        };
        src.start();
        return voice;
    },
    js_voice_set__deps: ["$engineAudio"],
    js_voice_set: function (voice, left, right, pitch) {
        var v = engineAudio.voices[voice];
        if (!v) return;
        v.gl.gain.value = left;
        v.gr.gain.value = right;
        v.src.playbackRate.value = pitch;
    },
    js_voice_stop__deps: ["$engineAudio"],
    js_voice_stop: function (voice) {
        var v = engineAudio.voices[voice];
        if (v) {
            try {
                v.src.stop();
            } catch (e) {}
        }
    },
    js_voice_playing__deps: ["$engineAudio"],
    js_voice_playing: function (voice) {
        return !!engineAudio.voices[voice];
    },
    js_music_begin__deps: ["$engineAudio", "$engineAudioCtx", "js_music_stop"],
    js_music_begin: function (channels, rate) {
        if (!engineAudioCtx()) return false;
        _js_music_stop();
        engineAudio.chunks = [];
        engineAudio.frames = 0;
        engineAudio.channels = channels;
        engineAudio.rate = rate;
        return true;
    },
    js_music_add__deps: ["$engineAudio"],
    js_music_add: function (samples, frames) {
        var m = engineAudio;
        if (!m.chunks) return;
        m.chunks.push(HEAPF32.slice(samples >> 2, (samples >> 2) + frames * m.channels));
        m.frames += frames;
    },
    js_music_start__deps: ["$engineAudio", "$engineAudioCtx", "js_music_source"],
    js_music_start: function (loop, volume) {
        var m = engineAudio,
            ctx = engineAudioCtx();
        if (!ctx || !m.chunks || m.frames === 0) return;
        var b = ctx.createBuffer(2, m.frames, m.rate),
            l = b.getChannelData(0),
            r = b.getChannelData(1);
        var ch = m.channels,
            at = 0;
        m.chunks.forEach(function (c) {
            var n = c.length / ch;
            for (var i = 0; i < n; i++) {
                l[at + i] = c[i * ch];
                r[at + i] = c[i * ch + ch - 1];
            }
            at += n;
        });
        m.chunks = null;
        if (!m.gain) {
            m.gain = ctx.createGain();
            m.gain.connect(ctx.destination);
        }
        m.gain.gain.value = volume;
        m.buffer = b;
        m.loop = !!loop;
        m.offset = 0;
        if (!m.paused) _js_music_source(0);
    },
    // The track from `offset` seconds in (a buffer source plays once: a pause
    // stops it, and the resume starts another where it was).
    js_music_source__deps: ["$engineAudio", "$engineAudioCtx"],
    js_music_source: function (offset) {
        var m = engineAudio,
            ctx = engineAudioCtx();
        if (!ctx || !m.buffer) return;
        m.src = ctx.createBufferSource();
        m.src.buffer = m.buffer;
        m.src.loop = m.loop;
        m.src.connect(m.gain);
        m.started = ctx.currentTime - offset;
        m.src.start(0, offset);
    },
    js_music_pause__deps: ["$engineAudio", "$engineAudioCtx", "js_music_source"],
    js_music_pause: function (paused) {
        var m = engineAudio,
            ctx = engineAudioCtx();
        if (!!paused === m.paused) return;
        m.paused = !!paused;
        if (!ctx || !m.buffer) return;
        if (paused) {
            if (!m.src) return;
            var t = ctx.currentTime - m.started,
                d = m.buffer.duration;
            m.offset = m.loop ? t % d : Math.min(t, d);
            try {
                m.src.stop();
            } catch (e) {}
            m.src.disconnect();
            m.src = null;
        } else if (m.offset < m.buffer.duration) {
            _js_music_source(m.offset);
        }
    },
    js_music_stop__deps: ["$engineAudio"],
    js_music_stop: function () {
        var m = engineAudio;
        m.chunks = null;
        m.buffer = null;
        m.paused = false;
        if (m.src) {
            try {
                m.src.stop();
            } catch (e) {}
            m.src.disconnect();
            m.src = null;
        }
    },
    js_music_volume__deps: ["$engineAudio"],
    js_music_volume: function (volume) {
        if (engineAudio.gain) engineAudio.gain.gain.value = volume;
    },

    // -------------------------------------------------------------------------
    // In-app purchases (engine:pay, platform/pay.odin) on a portal, through its
    // SDK (the build puts it in the page: web.odin's web_shell):
    //   YANDEX    Yandex Games (window.engineYandex = YaGames.init())
    //   FACEBOOK  Facebook's Instant Games (window.engineFacebook: FBInstant,
    //             once its initializeAsync is done)
    // Each one's calls turned into the same few (enginePayStores); what they
    // answer is queued as lines (pay.odin has their kinds) and taken a line
    // at a time.
    // -------------------------------------------------------------------------
    $enginePay: { q: [], payments: null, store: null, want: null, restore: false },
    $enginePayPush__deps: ["$enginePay"],
    $enginePayPush: function (fields) {
        enginePay.q.push(
            fields
                .map(function (f) {
                    return String(f == null ? "" : f).replace(/[\t\r\n]/g, " ");
                })
                .join("\t"),
        );
    },
    $enginePayError: function (e) {
        return (e && (e.message || e.code)) || String(e);
    },
    // Per store: connect (resolves with its payments object), its catalog
    // (rows: id, title, price, micros, currency, description), a purchase
    // (resolves with id, token, order, signature), consume, what's owned
    // (rows as a purchase's), and whether an error was the player closing
    // the window.
    $enginePayStores: {
        YANDEX: {
            missing: "not on Yandex Games (no YaGames SDK: /sdk.js)",
            connect: function () {
                if (!window.engineYandex) return null;
                return window.engineYandex.then(function (ysdk) {
                    return ysdk.getPayments({ signed: true });
                });
            },
            catalog: function (p) {
                return p.getCatalog().then(function (list) {
                    return list.map(function (x) {
                        return [
                            x.id,
                            x.title,
                            x.price,
                            Math.round(parseFloat(x.priceValue || "0") * 1e6),
                            x.priceCurrencyCode,
                            x.description,
                        ];
                    });
                });
            },
            buy: function (p, id) {
                return p.purchase({ id: id }).then(function (r) {
                    return [r.productID, r.purchaseToken, "", r.signature];
                });
            },
            consume: function (p, token) {
                return p.consumePurchase(token);
            },
            owned: function (p) {
                return p.getPurchases().then(function (list) {
                    return list.map(function (r) {
                        return [r.productID, r.purchaseToken, "", list.signature];
                    });
                });
            },
            canceled: function (e) {
                return false;
            }, // (closing the window is a failure too: Yandex doesn't tell them apart)
        },
        FACEBOOK: {
            missing: "not on Facebook Instant Games (no FBInstant SDK)",
            connect: function () {
                if (!window.engineFacebook) return null;
                return window.engineFacebook.then(function (fb) {
                    if (
                        !fb.payments ||
                        (fb.getSupportedAPIs &&
                            fb.getSupportedAPIs().indexOf("payments.purchaseAsync") < 0)
                    )
                        throw new Error("no purchases on this device (FBInstant.getSupportedAPIs)");
                    return new Promise(function (ready) {
                        fb.payments.onReady(function () {
                            ready(fb.payments);
                        });
                    });
                });
            },
            catalog: function (p) {
                return p.getCatalogAsync().then(function (list) {
                    return list.map(function (x) {
                        return [
                            x.productID,
                            x.title,
                            x.price,
                            Math.round((x.priceAmount || 0) * 1e6),
                            x.priceCurrencyCode,
                            x.description,
                        ];
                    });
                });
            },
            buy: function (p, id) {
                return p.purchaseAsync({ productID: id }).then(function (r) {
                    return [r.productID, r.purchaseToken, r.paymentID, r.signedRequest];
                });
            },
            consume: function (p, token) {
                return p.consumePurchaseAsync(token);
            },
            owned: function (p) {
                return p.getPurchasesAsync().then(function (list) {
                    return list.map(function (r) {
                        return [r.productID, r.purchaseToken, r.paymentID, r.signedRequest];
                    });
                });
            },
            canceled: function (e) {
                return !!e && e.code === "USER_INPUT";
            },
        },
    },
    $enginePayCatalog__deps: ["$enginePay", "$enginePayPush", "$enginePayError"],
    $enginePayCatalog: function (ids) {
        enginePay.store
            .catalog(enginePay.payments)
            .then(function (rows) {
                rows.forEach(function (r) {
                    if (!ids.length || ids.indexOf(r[0]) >= 0) enginePayPush(["PRODUCT"].concat(r));
                });
            })
            .catch(function (e) {
                enginePayPush(["FAILED", "", "catalog: " + enginePayError(e)]);
            });
    },
    js_pay_start__deps: [
        "$enginePay",
        "$enginePayPush",
        "$enginePayError",
        "$enginePayCatalog",
        "$enginePayStores",
        "$engineStr",
        "js_pay_restore",
    ],
    js_pay_start: function (name, len) {
        var store = enginePayStores[engineStr(name, len)],
            connecting = store && store.connect();
        if (!connecting) {
            enginePayPush(["UNAVAILABLE", store ? store.missing : "no such store in engine.js"]);
            return;
        }
        connecting
            .then(function (payments) {
                enginePay.store = store;
                enginePay.payments = payments;
                enginePayPush(["READY"]);
                if (enginePay.want) enginePayCatalog(enginePay.want);
                if (enginePay.restore) _js_pay_restore(); // (asked for at the start, before it was ready)
            })
            .catch(function (e) {
                enginePayPush(["UNAVAILABLE", enginePayError(e)]);
            });
    },
    js_pay_products__deps: ["$enginePay", "$engineStr", "$enginePayCatalog"],
    js_pay_products: function (ids, len) {
        var list = engineStr(ids, len).split("\n").filter(Boolean);
        if (enginePay.payments) enginePayCatalog(list);
        else enginePay.want = list; // (asked again once it's ready)
    },
    js_pay_buy__deps: ["$enginePay", "$engineStr", "$enginePayPush", "$enginePayError"],
    js_pay_buy: function (id, len) {
        var name = engineStr(id, len),
            store = enginePay.store;
        store
            .buy(enginePay.payments, name)
            .then(function (r) {
                enginePayPush(["BOUGHT"].concat(r));
            })
            .catch(function (e) {
                enginePayPush(
                    store.canceled(e) ? ["CANCELED", name] : ["FAILED", name, enginePayError(e)],
                );
            });
    },
    js_pay_finish__deps: ["$enginePay", "$engineStr"],
    js_pay_finish: function (token, len, consume) {
        // (what's owned for good stays unconsumed: the store lists it as owned)
        if (consume && enginePay.payments)
            enginePay.store
                .consume(enginePay.payments, engineStr(token, len))
                .catch(function () {});
    },
    js_pay_restore__deps: ["$enginePay", "$enginePayPush", "$enginePayError"],
    js_pay_restore: function () {
        enginePay.restore = !enginePay.payments;
        if (!enginePay.payments) return; // (done once it's ready)
        enginePay.store
            .owned(enginePay.payments)
            .then(function (rows) {
                rows.forEach(function (r) {
                    enginePayPush(["OWNED"].concat(r));
                });
            })
            .catch(function (e) {
                enginePayPush(["FAILED", "", "owned: " + enginePayError(e)]);
            });
    },
    js_pay_next__deps: ["$enginePay"],
    js_pay_next: function (buf, size) {
        if (!enginePay.q.length) return -1;
        return stringToUTF8(enginePay.q.shift(), buf, size);
    },
});
