use std::time::Instant;
use tokio::runtime::Builder;
use tokio::sync::mpsc;

const N: usize = 100_000;

async fn fanout() -> usize {
    let (out, mut results) = mpsc::channel(N);
    for i in 0..N {
        let out = out.clone();
        tokio::spawn(async move {
            out.send(i % 7).await.unwrap();
        });
    }
    drop(out);

    let mut sum = 0;
    for _ in 0..N {
        sum += results.recv().await.unwrap();
    }
    sum
}

async fn pingpong() -> usize {
    let (result, mut done) = mpsc::channel(1);
    tokio::spawn(async move {
        let (request, mut incoming) = mpsc::channel::<usize>(1);
        let (reply, mut replies) = mpsc::channel(1);
        tokio::spawn(async move {
            for _ in 0..N {
                let value = incoming.recv().await.unwrap();
                reply.send(value + 1).await.unwrap();
            }
        });

        let mut value = 0;
        for _ in 0..N {
            request.send(value).await.unwrap();
            value = replies.recv().await.unwrap();
        }
        result.send(value).await.unwrap();
    });
    done.recv().await.unwrap()
}

async fn measure() {
    for round in 0..5 {
        let start = Instant::now();
        let sum = fanout().await;
        let elapsed = start.elapsed().as_nanos();
        assert_eq!(sum, 299_995);
        println!("fanout {round} {elapsed} {sum}");

        let start = Instant::now();
        let value = pingpong().await;
        let elapsed = start.elapsed().as_nanos();
        assert_eq!(value, N);
        println!("pingpong {round} {elapsed} {value}");
    }
}

fn main() {
    let runtime = Builder::new_multi_thread()
        .worker_threads(4)
        .build()
        .unwrap();
    // Launch the batch from a runtime worker, leaving the caller idle.
    runtime.block_on(runtime.spawn(measure())).unwrap();
}
