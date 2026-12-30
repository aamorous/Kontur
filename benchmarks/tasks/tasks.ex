defmodule Tasks do
  @n 100_000

  defp send_all(@n, _out), do: :ok

  defp send_all(i, out) do
    spawn(fn -> send(out, rem(i, 7)) end)
    send_all(i + 1, out)
  end

  defp collect(0, sum), do: sum

  defp collect(n, sum) do
    receive do
      value -> collect(n - 1, sum + value)
    end
  end

  defp fanout do
    send_all(0, self())
    collect(@n, 0)
  end

  defp pong(0, _reply), do: :ok

  defp pong(n, reply) do
    receive do
      value ->
        send(reply, value + 1)
        pong(n - 1, reply)
    end
  end

  defp ping(0, _request, value), do: value

  defp ping(n, request, value) do
    send(request, value)

    receive do
      next -> ping(n - 1, request, next)
    end
  end

  defp pingpong do
    parent = self()

    spawn(fn ->
      reply = self()
      request = spawn(fn -> pong(@n, reply) end)
      send(parent, ping(@n, request, 0))
    end)

    receive do
      result -> result
    end
  end

  def main do
    for round <- 0..4 do
      start = System.monotonic_time(:nanosecond)
      sum = fanout()
      elapsed = System.monotonic_time(:nanosecond) - start
      299_995 = sum
      IO.puts("fanout #{round} #{elapsed} #{sum}")

      start = System.monotonic_time(:nanosecond)
      value = pingpong()
      elapsed = System.monotonic_time(:nanosecond) - start
      @n = value
      IO.puts("pingpong #{round} #{elapsed} #{value}")
    end
  end
end
