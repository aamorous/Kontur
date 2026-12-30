# Examples

[Русский](README.ru.md) · [Install](../docs/install.md) · [Interactive examples](https://aamorous.github.io/Kontur/en.html#examples)

Run these commands from the repository root. Each file is a complete program with its own `main`.

| Program | Command | What to try |
| --- | --- | --- |
| [Hello](hello.k) | `./lang/kontur run examples/hello.k` | Change the greeting. |
| [Arguments](args.k) | `./lang/kontur run examples/args.k -- Ada` | Remove the name to see the default. |
| [Loops](loops.k) | `./lang/kontur run examples/loops.k` | Sum the even numbers from 1 to 10. |
| [Results](results.k) | `./lang/kontur run examples/results.k` | Handle both outcomes of integer division. |
| [Two tasks](tasks.k) | `./lang/kontur run examples/tasks.k` | Wait for 9 and 16, then print their sum. |
| [Keyboard](keyboard.k) | Paste the file into the [browser editor](https://aamorous.github.io/Kontur/en.html#web-maze). | Press W and S to change the position. |

In the browser, `main` prints the starting position. Each subsequent key invokes `kontur_on_key` on the same program instance. See [Kontur Web](../lang/web/) for the callback contract.

## Longer examples

- [Tiny Town](https://aamorous.github.io/Kontur/en.html#town) combines battles, quests, inventory management and JSON saves.
- [Run an RPC client and server](https://aamorous.github.io/Kontur/en/reference/NETWORKING.html) using a shared [protocol](../lang/docs/examples/rpc/protocol/).
- Try a [leaderboard](../lang/docs/examples/database/main.k) with `./lang/kontur run lang/docs/examples/database`. The [database guide](https://aamorous.github.io/Kontur/en/reference/DATABASE.html) shows how to save scores on disk.
