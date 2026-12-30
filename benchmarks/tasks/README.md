# Tasks in Kontur, Rust, Go, Java, Elixir and Gleam

How much time does it take to start 100,000 tasks and collect their answers? What happens when two workers exchange messages one at a time?

On this host, Kontur collected 100,000 results in 34.19 ms, Go in 61.70 ms and Rust with Tokio in 94.60 ms. Tokio had the lowest median time for 100,000 round trips at 50.45 ms. The middle half of its timings overlapped with Kontur’s (58.42 ms median).

[Timing samples](samples.csv) · [Process measurements](processes.csv) · [Kontur source](tasks.k) · [Rust source](rust/src/main.rs) · [How to reproduce](#reproduce)

## Results

Times are medians in milliseconds, with the middle half of observations in parentheses. The last column is the median peak resident memory of a whole process, including its VM, both tests and warm-up. Lower values mean less elapsed time or less memory.

| Source | 100,000 workers, ms | 100,000 round trips, ms | Peak RSS, MiB |
| --- | ---: | ---: | ---: |
| [Kontur](tasks.k) | 34.19 (28.08–53.90) | 58.42 (50.00–76.77) | 2.47 |
| [Rust (Tokio)](rust/src/main.rs) | 94.60 (83.95–117.20) | 50.45 (44.23–65.95) | 4.50 |
| [Go](tasks.go) | 61.70 (51.16–73.77) | 68.12 (50.13–76.31) | 13.49 |
| [Java 21](Tasks.java) | 207.69 (78.25–262.07) | 347.34 (232.22–375.81) | 200.43 |
| [Elixir](tasks.ex) | 1,446.04 (1,123.11–2,003.90) | 54.38 (50.03–67.17) | 129.24 |
| [Gleam](gleam/src/kontur_tasks.gleam) | 566.04 (465.40–661.72) | 71.86 (63.64–93.78) | 121.92 |

**Mailbox settings matter.** The batch creates a long queue at one receiver. We repeated the BEAM tests with `+hmqd off_heap`, which stores queued messages outside the receiving process’s heap. Elixir’s median batch time fell from 1,446 ms to 406 ms. In Gleam, the median round-trip time rose from 72 ms to 127 ms.

| BEAM with off-heap messages | 100,000 workers, ms | 100,000 round trips, ms | Peak RSS, MiB |
| --- | ---: | ---: | ---: |
| Elixir | 405.67 (290.68–475.43) | 55.94 (42.65–68.70) | 97.99 |
| Gleam | 484.38 (426.56–636.95) | 126.75 (113.14–181.33) | 81.57 |

These are small, scheduler-sensitive workloads on one shared host. The numbers say little about request throughput, a long-running service, fault recovery or the cost of keeping 100,000 workers alive together. A peak RSS value cannot be divided by the worker count to obtain the size of a task.

## What the code does

- **Fan-out.** Start one worker per index from 0 to 99,999. Each sends `i % 7` to a single receiver. Start collecting after launching the last worker. Early workers can finish while others start. The sum must be 299,995.
- **Ping-pong.** Start two workers. One sends a value, the other increments it and replies. Wait for each reply before sending the next value. After 100,000 round trips the parent must receive 100,000.

Both timers include queue setup, launching workers and receiving the final result. Compilation, VM startup, result checks and printing are outside the timers. The CSV files also report wall time for a whole invocation, including startup and shutdown.

## What changes when you write the same program?

| Language | Starting work | Getting a result | What the programmer controls |
| --- | --- | --- | --- |
| [Kontur](https://aamorous.github.io/Kontur/en.html#task-example) | `job := task square(3)` | `job.wait()` or a typed channel | The compiler checks ownership. A shared channel can be borrowed with `&out`. The native executable uses a task scheduler and has no tracing GC. |
| [Rust with Tokio](https://tokio.rs/tokio/tutorial/spawning) | `tokio::spawn(async move { … })` | Await a `JoinHandle` or receive on a channel | The program chooses the runtime, worker count and channel bounds. Tokio schedules the tasks on four worker threads here. |
| [Go](https://go.dev/tour/concurrency/1) | `go work(i, out)` | A channel or a separate synchronization primitive | Goroutines run on a managed runtime. Channels and `select` are part of the language. |
| [Java 21](https://openjdk.org/jeps/444) | `Thread.startVirtualThread(...)` | A blocking queue here, or a future through an executor | Existing blocking APIs can be used with virtual threads. The choice of queue and boxing can affect results. |
| [Elixir](https://hexdocs.pm/elixir/processes.html) | `spawn(fn -> ... end)` | `send` and `receive` | BEAM processes have mailboxes and isolation. OTP adds supervision. This example uses raw processes. |
| [Gleam](https://hexdocs.pm/gleam_erlang/gleam/erlang/process.html) | `process.spawn_unlinked(...)` | A typed `Subject(Int)` on the Erlang target | Subjects pair a recipient with a message type. The receiving process creates its own subject. |

The programs implement the same work with different primitives. Kontur and Go use buffered channels, Rust uses Tokio’s bounded `mpsc` channels, Java uses `ArrayBlockingQueue<Integer>`, and BEAM uses asynchronous mailboxes. Channel and queue capacities are 100,000 for the batch and one for the exchange. In Rust a runtime worker runs the benchmark while the main thread waits. Each task sends its answer through a channel, so the parent can drop its join handle immediately. Gleam sends an extra setup message to share the request subject. No supervision tree or network connection is involved.

## Reproduce

The measurements used Linux 6.18.64 on an AMD EPYC 9V74 x86-64 host, four logical CPUs (1–4) and a four-CPU quota. Toolchains were [Kontur a2b2cc5](https://github.com/aamorous/Kontur/commit/a2b2cc5ba53169a63761716ac0a8e9f9802679bc) with Clang 19.1.7, Rust 1.101.0 with [Tokio 1.55.1](rust/Cargo.lock), Go 1.24.9, OpenJDK 21.0.13, Elixir 1.18.3 and Gleam 1.20.0. Elixir and Gleam used Erlang/OTP 27 with the JIT. Gleam dependencies are pinned in [manifest.toml](gleam/manifest.toml).

Build from this directory. To reproduce the recorded compiler exactly, build it from the linked revision and keep these test sources from the current revision.

```sh
mkdir -p out
../../lang/kontur build tasks.k -o out/tasks
cargo build --manifest-path rust/Cargo.toml --locked --release --target-dir out/rust
go build -o out/tasks-go tasks.go
javac -d out Tasks.java
elixirc -o out tasks.ex
cd gleam
gleam build
cd ..
```

Run one command at a time. Adjust the CPU list to match your machine. GNU time reports peak RSS in KiB, then elapsed, user and system seconds.

```sh
export GOMAXPROCS=4
export ERL_FLAGS="+S 4:4"
/usr/bin/time -f "%M %e %U %S" taskset -c 1-4 out/tasks
/usr/bin/time -f "%M %e %U %S" taskset -c 1-4 out/rust/release/kontur-tasks
/usr/bin/time -f "%M %e %U %S" taskset -c 1-4 out/tasks-go
/usr/bin/time -f "%M %e %U %S" taskset -c 1-4 java -XX:ActiveProcessorCount=4 -cp out Tasks
/usr/bin/time -f "%M %e %U %S" taskset -c 1-4 elixir -pa out -e 'Tasks.main()'
/usr/bin/time -f "%M %e %U %S" taskset -c 1-4 erl -noshell -pa gleam/build/dev/erlang/*/ebin -s kontur_tasks main -s init stop
```

For the second BEAM experiment set `ERL_FLAGS="+S 4:4 +hmqd off_heap"` and repeat the last two commands.

Each process runs both tests five times. Discard rounds 0 and 1 from the timing summary, retain rounds 2–4, and use the peak RSS of the complete process. Start five independent processes per configuration. We ran all eight configurations once per pass. The first measured pass used Java, Elixir, Gleam, Elixir off-heap, Gleam off-heap, Kontur, Rust and Go in that order. Rotate this list three places to the left after each pass. We discarded an earlier pass that overlapped compiler setup.

Each row uses 15 timings per workload and five peak RSS readings. Sort the samples and take the median. The displayed quartiles use zero-based indices `round((n - 1) × p)`, with halves rounded up.

All 400 checksums, including warm-up and both BEAM configurations, matched. See [samples.csv](samples.csv) for nanoseconds and [processes.csv](processes.csv) for the 40 process records.
