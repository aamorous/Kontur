import java.util.concurrent.ArrayBlockingQueue;

public final class Tasks {
    static final int N = 100_000;

    static int fanout() throws InterruptedException {
        var out = new ArrayBlockingQueue<Integer>(N);
        for (int i = 0; i < N; i++) {
            final int index = i;
            Thread.startVirtualThread(() -> out.add(index % 7));
        }
        int sum = 0;
        for (int i = 0; i < N; i++) sum += out.take();
        return sum;
    }

    static int pingpong() throws InterruptedException {
        var result = new ArrayBlockingQueue<Integer>(1);
        Thread.startVirtualThread(() -> {
            var request = new ArrayBlockingQueue<Integer>(1);
            var reply = new ArrayBlockingQueue<Integer>(1);
            Thread.startVirtualThread(() -> {
                try {
                    for (int i = 0; i < N; i++) reply.put(request.take() + 1);
                } catch (InterruptedException e) {
                    throw new IllegalStateException(e);
                }
            });
            try {
                int value = 0;
                for (int i = 0; i < N; i++) {
                    request.put(value);
                    value = reply.take();
                }
                result.put(value);
            } catch (InterruptedException e) {
                throw new IllegalStateException(e);
            }
        });
        return result.take();
    }

    public static void main(String[] args) throws InterruptedException {
        for (int round = 0; round < 5; round++) {
            long start = System.nanoTime();
            int sum = fanout();
            long elapsed = System.nanoTime() - start;
            if (sum != 299995) throw new AssertionError(sum);
            System.out.printf("fanout %d %d %d%n", round, elapsed, sum);

            start = System.nanoTime();
            int value = pingpong();
            elapsed = System.nanoTime() - start;
            if (value != N) throw new AssertionError(value);
            System.out.printf("pingpong %d %d %d%n", round, elapsed, value);
        }
    }
}
