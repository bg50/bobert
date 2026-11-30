# Experiment: a March kernel in freestanding WebAssembly

An early probe, from before the OS's design was settled. It is kept as a
record of what March 0.8.0 can and cannot do on `wasm32-unknown-unknown`,
not as the start of the kernel.

**Status: does not build.** `lib/bobert.march` cannot resolve the `Hw`
module beside it (`unknown_qualified_name`), although `hw.march`
typechecks on its own and a plain module in the same directory resolves.
A five-line entry that only calls `Hw.con_write` fails the same way, so
the likely difference is that `Hw` consists of an `extern` block. Not
investigated further.

## The idea

- `boot/boot.c` is the only C. It forwards each `extern "hw"` function to a
  WebAssembly import, keeps the kernel's state and interrupt handler as
  the only GC roots, collects between interrupts, and supplies symbols the
  March runtime leaves undefined.
- `lib/hw.march` is the hardware abstraction layer: console, keyboard,
  clock, disk and power as device ports.
- `host/machine.mjs` is the "machine": it instantiates the kernel and
  raises interrupts. It holds no OS logic.
- The kernel is an interrupt-driven state machine, `state -> state`.

## What was established (with a single-file version of the same design)

- A 5 KB March module carried its state through 20,000 host-driven
  interrupts in Node, with the runtime's tracing heap collecting after
  each one.
- `extern` functions compile to plain C calls, so a C shim can turn them
  into wasm imports, and C can call a March closure (apply function at
  offset 16).
- Out of the box, all three March wasm targets fail to link: the runtime
  lacks `march_panic_user`, `march_value_to_string`, `march_string_byte_at`
  and three capability symbols. `println` is a no-op there, and `split`,
  `trim`, `repeat`, `replace` and the padding functions are silent stubs.
- Building needs a clang with a wasm backend; `build.sh` finds wasi-sdk
  under `~/.local/share` or `WASI_SDK_PATH`.
