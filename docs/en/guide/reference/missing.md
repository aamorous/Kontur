## Current limitations

[Open in the interactive book](https://aamorous.github.io/Kontur/en.html#missing) · [All chapters](../../doc.md)

- Forced preemption of arbitrary C code. Kontur loops already contain points where other tasks can run.
- Custom operators for user-defined types.
- A standalone native machine-code generator that works without an external C compiler. The frontend, MIR and C emitter are written in Kontur. See [self-hosting](https://aamorous.github.io/Kontur/en/toolchain/SELF_HOSTING.html) for the role of the bootstrap C file.
