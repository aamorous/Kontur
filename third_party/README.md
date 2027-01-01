# Third-party notices

`kontur.c` retains notices from embedded third-party source files.
Redistribution of each component is subject to its original license.

| Component | License notice |
| --- | --- |
| XZ Embedded | [0BSD](XZ-Embedded-COPYING) |
| TinyCC, only in builds with `--with-tcc` | [LGPL 2.1 and per-file notices](https://github.com/TinyCC/tinycc/tree/f830a1697e159056b75de40a60464bc43ee670a3) |
| Vulkan-Headers | [Apache 2.0](Vulkan-Apache-2.0.txt) or [MIT](Vulkan-MIT.txt) |
| Monocypher | [BSD-2-Clause or CC0](Monocypher-LICENCE.md) |
| XCC, used by Kontur Web | [MIT](XCC-LICENSE) |
| Embedded fonts | [SIL Open Font License](fonts/) |

The Sokol, stb, NanoSVG and other source notices remain with their embedded
implementation files in `kontur.c`. The Apache license at the root of
this repository applies to the original Kontur work.

The optional Linux Mini build statically links libtcc. When redistributing
that executable, include the [TinyCC license](https://github.com/TinyCC/tinycc/blob/f830a1697e159056b75de40a60464bc43ee670a3/COPYING),
the matching TinyCC sources, notices and the material needed to rebuild and
relink Kontur with a modified library. See [building Mini](../docs/install.md#kontur-mini-with-tinycc-on-linux-x86-64).
