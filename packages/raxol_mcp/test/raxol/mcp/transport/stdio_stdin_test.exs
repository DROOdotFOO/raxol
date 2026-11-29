defmodule Raxol.MCP.Transport.StdioStdinTest do
  # The stdio transport on its real input path: a VM whose stdin is a pipe,
  # read through a `{:fd, 0, 1}` port, with the input guard standing in for
  # `user`. See `Raxol.MCP.TestSupport.StdinChild` for why that is a second VM.
  # One child VM at a time.
  use ExUnit.Case, async: false

  alias Raxol.MCP.TestSupport.StdinChild

  @moduletag timeout: 120_000

  # A `ping` request padded with a `"pad"` field to exactly `bytes` bytes.
  defp ping_line(id, bytes) do
    head = ~s({"jsonrpc":"2.0","id":#{id},"method":"ping","pad":")
    tail = ~s("})
    head <> String.duplicate("x", bytes - byte_size(head) - byte_size(tail)) <> tail
  end

  defp request_line(id, method, params \\ %{}) do
    Jason.encode!(%{jsonrpc: "2.0", id: id, method: method, params: params})
  end

  defp ids(frames), do: frames |> Enum.map(& &1["id"]) |> Enum.sort_by(&(&1 || 0))

  defp too_large?(frame) do
    match?(
      %{"id" => nil, "error" => %{"code" => -32_600, "message" => "Request line too large"}},
      frame
    )
  end

  describe "the line limit, through a pipe" do
    test "a line under or at the limit is served; one over it gets one error, and the next line is served" do
      input =
        Enum.map_join(
          [ping_line(1, 999), ping_line(2, 1000), ping_line(3, 1001), ping_line(4, 50)],
          &(&1 <> "\n")
        )

      result = StdinChild.run(input, [{"STDIN_CHILD_MAX_LINE", "1000"}])

      assert result.status == 0
      assert result.reports.transport_down == :normal
      assert ids(result.frames) == [nil, 1, 2, 4]
      assert result.frames |> Enum.filter(& &1["error"]) |> Enum.all?(&too_large?/1)
      assert Enum.count(result.other, &(&1 =~ "Refused a line over 1000 bytes")) == 1
    end

    test "the default limit is the SSE transport's: 8_000_000 bytes" do
      max = Raxol.MCP.Protocol.max_message_bytes()
      assert max == 8_000_000

      input =
        Enum.map_join([ping_line(1, max), ping_line(2, max + 1), ping_line(3, 50)], &(&1 <> "\n"))

      result = StdinChild.run(input)

      assert ids(result.frames) == [nil, 1, 3]
      assert Enum.count(result.frames, &too_large?/1) == 1
    end

    test "a line far over the limit is refused as it streams in, and is never held whole" do
      # 50 MB against a 1000-byte limit: the error goes out while the line is
      # still arriving, and the next line is answered once it ends.
      big = ping_line(1, 50_000_000)

      result =
        StdinChild.run([big, "\n", ping_line(2, 50), "\n"], [{"STDIN_CHILD_MAX_LINE", "1000"}])

      assert ids(result.frames) == [nil, 2]
      assert Enum.count(result.frames, &too_large?/1) == 1
    end

    test "CRLF line ends and a last line with no terminator are read as before; stopping puts user back" do
      input = ping_line(1, 60) <> "\r\n" <> ping_line(2, 60)
      result = StdinChild.run(input)

      assert ids(result.frames) == [1, 2]
      assert result.reports.user_restored == true
      assert result.reports.dangling_group_leaders == 0
    end

    test "the `user` process passed as a pid, as mix mcp.server does, is read through the port" do
      input = ping_line(1, 1001) <> "\n" <> ping_line(2, 50) <> "\n"

      result =
        StdinChild.run(input, [{"STDIN_CHILD_IO", "user_pid"}, {"STDIN_CHILD_MAX_LINE", "1000"}])

      assert result.reports.input == :stdin
      assert result.reports.guarded == true
      assert ids(result.frames) == [nil, 2]
    end

    test "on the default device the transport reads stdin and guards it, once" do
      result = StdinChild.run(ping_line(1, 50) <> "\n")

      assert result.reports.input == :stdin
      assert result.reports.guarded == true
      assert result.reports.second_install == {:error, :already_guarded}
      assert ids(result.frames) == [1]
    end
  end

  describe "a session on the real path" do
    test "initialize, tools/list and tools/call are answered as on any device" do
      port = StdinChild.open()

      StdinChild.send_line(port, request_line(1, "initialize", %{protocolVersion: "2024-11-05"}))
      StdinChild.send_line(port, request_line(2, "tools/list"))

      StdinChild.send_line(
        port,
        request_line(3, "tools/call", %{name: "echo", arguments: %{text: "héllo \u{1F600}"}})
      )

      result = StdinChild.await(port, &(length(&1.frames) == 3))
      Port.close(port)

      by_id = Map.new(result.frames, &{&1["id"], &1})
      assert by_id[1]["result"]["serverInfo"]["name"] == "raxol"
      assert [%{"name" => "echo"}] = by_id[2]["result"]["tools"]
      assert [%{"text" => "héllo \u{1F600}"}] = by_id[3]["result"]["content"]
    end
  end

  describe "stray reads of stdin" do
    # The child reads stdin by each route below once the transport is up, then
    # serves the lines sent after it reported: had any read reached `user`, its
    # tty reader would have taken fd 0 from the port and those lines would
    # never arrive.
    #
    # The guard logs each refusal from a process of its own, so its warnings
    # can land before or after the frames: the wait ends once both the frames
    # and `warnings` of them are in.
    defp strays_then_serve(mode, warnings) do
      port = StdinChild.open([{"STDIN_CHILD_MODE", mode}])
      reported = StdinChild.await(port, &Map.has_key?(&1.reports, :strays))

      StdinChild.send_line(port, ping_line(1, 60))
      StdinChild.send_line(port, ping_line(2, 60))

      served =
        StdinChild.await(port, fn parsed ->
          length(parsed.frames) == 2 and refusals(reported.other ++ parsed.other) >= warnings
        end)

      Port.close(port)

      assert ids(served.frames) == [1, 2]
      {reported.reports.strays, refusals(reported.other ++ served.other)}
    end

    defp refusals(lines),
      do: Enum.count(lines, &(&1 =~ "standard input belongs to the MCP stdio transport"))

    test "every route is answered {:error, :enotsup} and logged, and stdin stays the transport's" do
      {strays, refused} = strays_then_serve("strays", 6)

      for route <- [:io_gets, :binread_stdio, :get_line_user, :get_chars_stdio, :supervisor_child],
          do: assert(strays[route] == {:error, :enotsup}, "#{route}: #{inspect(strays[route])}")

      # An application started once the guard is in place: its master relays
      # to the guard, and its processes still know their application.
      assert strays.app_started_after == {{:error, :enotsup}, {:ok, :child_app_after}}

      assert refused == 6
    end

    test "under raxol mcp's layout, an app relaying to standard_error is left as it was" do
      {strays, refused} = strays_then_serve("strays_binary", 5)

      for route <- [:io_gets, :binread_stdio, :get_line_user, :get_chars_stdio, :supervisor_child],
          do: assert(strays[route] == {:error, :enotsup}, "#{route}: #{inspect(strays[route])}")

      # The five routes above are the guard's; the two apps' reads are not.
      assert refused == 5

      # standard_error refuses the read itself, and the guard did not move the
      # app's processes, so they still know their application.
      for {key, app} <- [
            app_started_before: :child_app_before,
            app_started_after: :child_app_after
          ] do
        assert {{:error, {:request, {:get_line, _, _}}}, {:ok, ^app}} = strays[key]
      end
    end
  end
end
