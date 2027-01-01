package builder

import "std:fmt"
import "std:os"
import "std:strings"
import "std:temp"
import native "./host/native.h"

fun add_path_profile(path: &string) -> void or string {
    line := "case \":$PATH:\" in *\":$HOME/.local/bin:\"*) ;; *) export PATH=\"$HOME/.local/bin:$PATH\" ;; esac"
    if kind(path) == 1 {
        text := read(path)?
        for entry in &strings.split(&text, "\n") {
            if entry == line {
                return ok
            }
        }
    }
    mkdir(os.path_dir(path))?
    return os.append_file(path, "\n{line}\n")
}

fun install_cli() -> void or string {
    binary := project_executable()
    if host_os() == "windows" {
        windows_bin := os.path_dir(&binary)
        unsafe {
            if native.kb_add_user_path(temp.cstr(windows_bin)) < 0 {
                return fail native_error("register user PATH")
            }
        }
        fmt.println("Kontur is available in new terminals from {windows_bin}")
        return ok
    }
    home := env("HOME")
    if home == "" {
        return fail "HOME is required to register kontur"
    }
    bin := "{home}/.local/bin"
    mkdir(&bin)?
    lock := cache_lock("{home}/.local/share/kontur/install.lock")?
    link := "{bin}/kontur"
    if real(&link) != real(&binary) {
        target := link.clone()
        if is_link(&link) && strings.ends(real(&link), "/lang/kontur") && kind("{os.path_dir(real(&link))}/kontur.c") == 1 {
            target = "{link}.next-{pid()}"
        } else if kind(&link) != 0 || is_link(&link) {
            return fail "{link} already exists; compiler built at {binary}"
        }
        unsafe {
            if native.kb_link(temp.cstr(binary), temp.cstr(target)) != 0 {
                return fail native_error(&target)
            }
        }
        if target != link {
            defer {
                _ = remove(&target)
            }
            rename(&target, &link)?
        }
    }
    for entry in &strings.split(env("PATH"), ":") {
        if entry == bin {
            return ok
        }
    }
    shell := os.path_base(env("SHELL"))
    if shell == "fish" {
        command: list[string] = {"fish", "-c", "fish_add_path --prepend \"$HOME/.local/bin\""}
        run(*command, false)?
    } else if shell == "zsh" {
        add_path_profile("{env("ZDOTDIR", &home)}/.zshrc")?
    } else {
        profile := "{home}/.profile"
        if shell == "bash" {
            add_path_profile("{home}/.bashrc")?
            for name in &list[string] {
                ".bash_profile", ".bash_login"
            } {
                if kind("{home}/{name}") == 1 {
                    profile = "{home}/{name}"
                    break
                }
            }
        }
        add_path_profile(&profile)?
    }
    fmt.println("Open a new terminal to use kontur from {bin}")
    return ok
}
