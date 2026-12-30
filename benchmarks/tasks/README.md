# Tasks, goroutines, virtual threads and BEAM processes

How much time does it take to start 100,000 pieces of work and collect their answers? What happens when two workers exchange messages one at a time?

On this Linux host, Kontur collected the batch in 31 ms and Go in 58 ms. The round-trip test was close. The median difference between Go and Kontur was 1.29 ms over 100,000 exchanges, well within the observed variation.

[Timing samples](samples.csv) · [Process measurements](processes.csv) · [Kontur source](tasks.k) · [How to reproduce](#reproduce)

## Results

Times are medians in milliseconds, with the middle half of observations in parentheses. The last column is the median peak resident memory of a whole process, including its VM, both tests and warm-up. Lower values mean less elapsed time or less memory.

| Source | 100,000 workers, ms | 100,000 round trips, ms | Peak RSS, MiB |
| --- | ---: | ---: | ---: |
| [Kontur](tasks.k) | 31.11 (23.39–42.29) | 48.29 (44.71–61.30) | 2.47 |
| [Go](tasks.go) | 57.80 (40.94–91.38) | 47.00 (36.88–54.46) | 15.90 |
| [Java](Tasks.java) | 247.57 (201.20–484.03) | 363.81 (273.29–498.66) | 202.60 |
| [Elixir](tasks.ex) | 4,407.24 (4,094.30–4,926.68) | 78.59 (63.67–95.58) | 128.51 |
| [Gleam](gleam/src/kontur_tasks.gleam) | 560.09 (482.51–750.40) | 84.40 (72.29–106.58) | 124.36 |

**Mailbox settings matter.** The batch creates a long queue at one receiver. To test that sensitivity, we also ran both BEAM programs with `+hmqd off_heap`. The median Elixir batch time fell by about 10×. Gleam's round trips took longer under this setting. Both results are worth seeing before choosing an approach.

| BEAM with off-heap messages | 100,000 workers, ms | 100,000 round trips, ms | Peak RSS, MiB |
| --- | ---: | ---: | ---: |
| Elixir | 427.20 (374.37–553.81) | 63.03 (51.09–81.40) | 99.50 |
| Gleam | 543.99 (494.13–637.95) | 120.06 (110.11–165.32) | 84.24 |

These are small, scheduler-sensitive workloads on one shared host. The numbers say little about request throughput, a long-running service, fault recovery or the cost of keeping 100,000 workers alive together. A peak RSS value cannot be divided by the worker count to obtain the size of a task.

## What the code does

- **Fan-out.** Start one worker per index from 0 to 99,999. Each sends `i % 7` to a single receiver. Start collecting after launching the last worker. Early workers can finish while others start. The sum must be 299,995.
- **Ping-pong.** Start two workers. One sends a value, the other increments it and replies. Wait for each reply before sending the next value. After 100,000 round trips the parent must receive 100,000.

Both timers include queue setup, launching workers and receiving the final result. Compilation, VM startup, result checks and printing are outside the timers. The CSV files also report wall time for a whole invocation, including startup and shutdown.

## What changes when you write the same program?

| Language | Starting work | Getting a result | What the programmer controls |
| --- | --- | --- | --- |
| [Kontur](https://aamorous.github.io/Kontur/#tasks) | `job := task square(3)` | `job.wait()` or a typed channel | The compiler checks ownership. A shared channel can be borrowed with `&out`. The native executable uses a task scheduler and has no tracing GC. |
| [Go](https://go.dev/tour/concurrency/1) | `go work(i, out)` | A channel or a separate synchronization primitive | Goroutines run on a managed runtime. Channels and `select` are part of the language. |
| [Java 21](https://openjdk.org/jeps/444) | `Thread.startVirtualThread(...)` | A blocking queue here, or a future through an executor | Existing blocking APIs can be used with virtual threads. The choice of queue and boxing can affect results. |
| [Elixir](https://hexdocs.pm/elixir/processes.html) | `spawn(fn -> ... end)` | `send` and `receive` | BEAM processes have mailboxes and isolation. OTP adds supervision. This example uses raw processes. |
| [Gleam](https://hexdocs.pm/gleam_erlang/gleam/erlang/process.html) | `process.spawn_unlinked(...)` | A typed `Subject(Int)` on the Erlang target | Subjects pair a recipient with a message type. The receiving process creates its own subject. |

The programs implement the same work with different primitives. Kontur and Go use buffered channels, Java uses `ArrayBlockingQueue<Integer>`, and BEAM uses asynchronous mailboxes. Channel and queue capacities are 100,000 for the batch and one for the exchange. Gleam sends an extra setup message to share the request subject. No supervision tree or network connection is involved.

## Reproduce

The measurements used Linux 6.18.64 on an AMD EPYC 9V74 x86-64 host, four logical CPUs (1–4) and a four-CPU quota. Toolchains were [Kontur bcc9768](https://github.com/aamorous/Kontur/commit/bcc976873c46f3261a74e1226b2b570e499b446c) with Clang 19.1.7, Go 1.24.9, OpenJDK 21.0.13, Elixir 1.18.3 and Gleam 1.20.0. Elixir and Gleam used Erlang/OTP 27 with the JIT. Gleam dependencies are pinned in [manifest.toml](gleam/manifest.toml).

Build from this directory. To reproduce the recorded compiler exactly, build it from the linked revision and keep these test sources from the current revision.

```sh
mkdir -p out
../../lang/kontur build tasks.k -o out/tasks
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
/usr/bin/time -f "%M %e %U %S" taskset -c 1-4 out/tasks-go
/usr/bin/time -f "%M %e %U %S" taskset -c 1-4 java -XX:ActiveProcessorCount=4 -cp out Tasks
/usr/bin/time -f "%M %e %U %S" taskset -c 1-4 elixir -pa out -e 'Tasks.main()'
/usr/bin/time -f "%M %e %U %S" taskset -c 1-4 erl -noshell -pa gleam/build/dev/erlang/*/ebin -s kontur_tasks main -s init stop
```

For the second BEAM experiment set `ERL_FLAGS="+S 4:4 +hmqd off_heap"` and repeat the last two commands.

Each process runs both tests five times. Discard rounds 0 and 1 from the timing summary, retain rounds 2–4, and use the peak RSS of the complete process. Start five independent processes per language, rotating the execution order by two positions per pass. Alternate Elixir and Gleam in the extra runs. Each row in the results uses 15 timed samples per workload and five RSS readings. Sort the samples and take the median. The displayed quartiles use zero-based indices `round((n - 1) × p)`, with halves rounded up.

All 350 recorded checksums, including warm-up and both BEAM configurations, matched. See [samples.csv](samples.csv) for nanoseconds and [processes.csv](processes.csv) for the 35 process records.
