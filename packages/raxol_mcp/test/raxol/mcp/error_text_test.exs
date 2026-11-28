defmodule Raxol.MCP.ErrorTextTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Raxol.MCP.{Registry, Server}

  alias Raxol.MCP.TestSupport.ErrorTextReasons.{
    Exiting,
    InvalidUtf8,
    NonBinary,
    Plain,
    Raising,
    Supplied,
    SuppliedException,
    Throwing,
    WithUpstream
  }

  setup do
    registry_name = :"registry_#{System.unique_integer([:positive])}"
    server_name = :"server_#{System.unique_integer([:positive])}"

    {:ok, registry} = Registry.start_link(name: registry_name)
    {:ok, server} = Server.start_link(name: server_name, registry: registry_name)

    %{registry: registry, server: server}
  end

  defp register(registry, callback, extra \\ %{}) do
    tool =
      Map.merge(
        %{
          name: "failing",
          description: "Fails",
          inputSchema: %{type: "object"},
          callback: callback
        },
        extra
      )

    :ok = Registry.register_tools(registry, [tool])
  end

  defp call(server) do
    msg = %{id: 7, method: "tools/call", params: %{"name" => "failing", "arguments" => %{}}}

    assert {:reply, %{id: 7, result: %{isError: true, content: [%{type: "text", text: text}]}}} =
             Server.handle_message(server, msg)

    text
  end

  describe "a reason that does not opt in" do
    test "an atom, a tuple, a map and a binary keep Error: plus inspect", %{
      server: s,
      registry: r
    } do
      for reason <- [:not_found, {:bad, "thing"}, %{code: "x"}, "plain text"] do
        register(r, fn _args -> {:error, reason} end)
        assert call(s) == "Error: " <> inspect(reason)
      end
    end

    test "a struct with no implementation keeps Error: plus inspect", %{server: s, registry: r} do
      reason = %Plain{code: "x"}
      register(r, fn _args -> {:error, reason} end)

      assert call(s) == "Error: " <> inspect(reason)
    end

    test "a built-in type's implementation is never consulted", %{server: s, registry: r} do
      reason = {:bad, "thing"}

      assert Raxol.MCP.ErrorText.text(reason) ==
               "a tuple implementation must never be consulted"

      register(r, fn _args -> {:error, reason} end)

      assert call(s) == "Error: " <> inspect(reason)
    end
  end

  describe "a reason that supplies its text" do
    test "is sent exactly, with no prefix and isError kept", %{server: s, registry: r} do
      register(r, fn _args -> {:error, %Supplied{code: "no_backend"}} end)

      assert call(s) == ~s({"code":"no_backend"})
    end

    test "reaches the tool's fault? classifier unchanged", %{server: s, registry: r} do
      test_pid = self()
      reason = %Supplied{code: "not_found"}

      classifier = fn seen ->
        send(test_pid, {:classified, seen})
        false
      end

      register(r, fn _args -> {:error, reason} end, %{fault?: classifier})

      for _ <- 1..6, do: assert(call(s) == ~s({"code":"not_found"}))

      assert_received {:classified, ^reason}
      # Six answers the classifier called not-a-fault leave the circuit
      # closed; the default threshold is five.
      assert call(s) == ~s({"code":"not_found"})
    end

    test "the circuit still opens on reasons the classifier calls faults", %{
      server: s,
      registry: r
    } do
      register(r, fn _args -> {:error, %Supplied{code: "timeout"}} end, %{
        fault?: fn _ -> true end
      })

      texts = for _ <- 1..6, do: call(s)

      assert Enum.take(texts, 5) == List.duplicate(~s({"code":"timeout"}), 5)

      assert List.last(texts) ==
               "Tool temporarily unavailable (circuit open after repeated failures)"
    end
  end

  describe "a supplier that fails answers a fixed text naming only its module" do
    test "when it raises, and its message is not rendered", %{server: s, registry: r} do
      register(r, fn _args -> {:error, %Raising{code: "x"}} end)

      log = capture_log(fn -> assert call(s) == failed_text(Raising) end)

      assert log =~ "ErrorText for #{inspect(Raising)}"
      assert log =~ "secret upstream bytes"
    end

    test "when it exits", %{server: s, registry: r} do
      register(r, fn _args -> {:error, %Exiting{code: "x"}} end)

      log = capture_log(fn -> assert call(s) == failed_text(Exiting) end)

      assert log =~ "ErrorText for #{inspect(Exiting)}"
      assert log =~ "secret_upstream_exit"
    end

    test "when it throws", %{server: s, registry: r} do
      register(r, fn _args -> {:error, %Throwing{code: "x"}} end)

      log = capture_log(fn -> assert call(s) == failed_text(Throwing) end)

      assert log =~ "ErrorText for #{inspect(Throwing)}"
      assert log =~ "secret_upstream_throw"
    end

    test "when it returns a non-binary", %{server: s, registry: r} do
      register(r, fn _args -> {:error, %NonBinary{code: "x"}} end)

      log = capture_log(fn -> assert call(s) == failed_text(NonBinary) end)

      assert log =~ "returned a non-binary"
    end

    test "when it returns a binary that is not UTF-8", %{server: s, registry: r} do
      register(r, fn _args -> {:error, %InvalidUtf8{code: "x"}} end)

      log = capture_log(fn -> assert call(s) == failed_text(InvalidUtf8) end)

      assert log =~ "not UTF-8"
    end

    test "and no field the text leaves out reaches the client", %{server: s, registry: r} do
      upstream = "body: api_key=SECRET-123"

      register(r, fn args ->
        {:error,
         %WithUpstream{code: "upstream_refused", detail: args["detail"], upstream: upstream}}
      end)

      ordinary = %{
        id: 1,
        method: "tools/call",
        params: %{"name" => "failing", "arguments" => %{"detail" => "rate limited"}}
      }

      assert {:reply, %{result: %{isError: true, content: [%{text: text}]}}} =
               Server.handle_message(s, ordinary)

      assert text == ~s({"code":"upstream_refused","detail":"rate limited"})

      odd = put_in(ordinary, [:params, "arguments", "detail"], <<255, 254>>)

      capture_log(fn ->
        assert {:reply, %{result: %{isError: true, content: [%{text: text}]}}} =
                 Server.handle_message(s, odd)

        assert text == failed_text(WithUpstream)
        refute text =~ "SECRET"
        refute text =~ "upstream_refused"
      end)
    end

    test "and the server keeps serving", %{server: s, registry: r} do
      register(r, fn _args -> {:error, %Raising{code: "x"}} end)
      capture_log(fn -> call(s) end)

      assert {:reply, %{result: %{}}} = Server.handle_message(s, %{id: 8, method: "ping"})
    end
  end

  describe "a raised exception" do
    test "keeps the registry's fixed text even when it implements the protocol", %{
      server: s,
      registry: r
    } do
      register(r, fn _args -> raise SuppliedException, message: "secret upstream bytes" end)

      text = capture_log_text(fn -> call(s) end)

      assert text == "Error: " <> inspect({:callback_raised, SuppliedException})
      refute text =~ "secret"
    end
  end

  defp failed_text(module), do: "Error: " <> inspect({:error_text_failed, module})

  defp capture_log_text(fun) do
    parent = self()
    capture_log(fn -> send(parent, {:text, fun.()}) end)
    assert_received {:text, text}
    text
  end
end
