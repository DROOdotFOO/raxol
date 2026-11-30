# Run by `Raxol.MCP.TestSupport.StdinChild` in a VM of its own, whose stdin is
# a pipe: the stdio transport on its real input path, the `{:fd, 0, 1}` port.
#
# STDIN_CHILD_MODE:
#
#   * "serve" -- serve until end of input, then halt.
#   * "strays" -- once the transport is up, read stdin by every route a stray
#     reader could take, report the results on stderr, then serve until end of
#     input.
#   * "strays_binary" -- the same, after first pointing application_controller's
#     group leader at standard_error, as `raxol mcp`'s runtime config does.
#
# Reports are single stderr lines, `CHILD <tag> <base64 of term_to_binary>`.
# STDIN_CHILD_MAX_LINE, when set, is the transport's :max_line_bytes.

defmodule StdinChild.LateApp do
  # An application whose top process answers "read stdin" and "which app am I".
  def start(_type, _args) do
    Task.start_link(fn -> serve() end)
  end

  defp serve do
    receive do
      {:read, from} ->
        send(from, {:late_app, IO.gets(""), :application.get_application()})
        serve()
    end
  end
end

defmodule StdinChild do
  alias Raxol.MCP.{Registry, Server}
  alias Raxol.MCP.Transport.Stdio

  def main do
    {:ok, _} = Application.ensure_all_started(:raxol_mcp)
    mode = System.get_env("STDIN_CHILD_MODE", "serve")
    user = Process.whereis(:user)
    report(:otp, :erlang.system_info(:otp_release))

    before = if mode == "strays_binary", do: binary_layout()

    {:ok, _} = Registry.start_link(name: :child_registry)
    {:ok, _} = Server.start_link(name: :child_server, registry: :child_registry)
    Registry.register_tools(:child_registry, [echo_tool()])

    opts = [server: :child_server] ++ max_line_opt() ++ io_opt()
    {:ok, transport} = Stdio.start_link(opts)
    ref = Process.monitor(transport)
    # handle_continue (guard, reader) has run once the transport answers.
    state = :sys.get_state(transport)
    report(:input, elem(state.input, 0))
    report(:guarded, is_pid(state.guard))
    report(:second_install, Raxol.MCP.Transport.Stdio.InputGuard.install(self()))

    if mode in ["strays", "strays_binary"], do: report(:strays, strays(before))

    receive do
      {:DOWN, ^ref, :process, ^transport, reason} -> report(:transport_down, reason)
    end

    report(:user_restored, Process.whereis(:user) == user)
    report(:dangling_group_leaders, dangling_group_leaders())
    # The handler writes asynchronously; halting first would drop its last lines.
    :ok = :logger_std_h.filesync(:default)
    System.halt(0)
  end

  # STDIN_CHILD_IO=user_pid: the `user` process itself, as `mix mcp.server`
  # passes it.
  defp io_opt do
    if System.get_env("STDIN_CHILD_IO") == "user_pid",
      do: [io_device: Process.whereis(:user), output_device: Process.whereis(:user)],
      else: []
  end

  # Processes left with a group leader that no longer exists: what a guard that
  # did not put things back would leave behind.
  defp dangling_group_leaders do
    Enum.count(Process.list(), fn pid ->
      case Process.info(pid, :group_leader) do
        {:group_leader, leader} -> not Process.alive?(leader)
        nil -> false
      end
    end)
  end

  defp max_line_opt do
    case System.get_env("STDIN_CHILD_MAX_LINE") do
      nil -> []
      value -> [max_line_bytes: String.to_integer(value)]
    end
  end

  defp echo_tool do
    %{
      name: "echo",
      description: "Echoes its text",
      inputSchema: %{type: "object"},
      callback: fn args -> {:ok, Map.get(args, "text", "")} end
    }
  end

  # `raxol mcp`: application_controller's group leader is standard_error, so a
  # master started from then on relays io there, and standard_error refuses
  # reads. Returns the app started that way.
  defp binary_layout do
    Process.group_leader(
      Process.whereis(:application_controller),
      Process.whereis(:standard_error)
    )

    start_late_app(:child_app_before)
  end

  defp start_late_app(name) do
    :ok =
      :application.load(
        {:application, name,
         [
           vsn: ~c"1",
           modules: [],
           registered: [],
           applications: [:kernel, :stdlib],
           mod: {StdinChild.LateApp, []}
         ]}
      )

    :ok = :application.start(name)
    name
  end

  defp strays(before) do
    parent = self()
    after_app = start_late_app(:child_app_after)

    plain =
      fn read ->
        spawn(fn -> send(parent, {:result, read.()}) end)

        receive do
          {:result, result} -> result
        after
          5_000 -> :no_reply
        end
      end

    supervised =
      fn ->
        spec = %{
          id: :stray,
          restart: :temporary,
          start: {Task, :start_link, [fn -> send(parent, {:result, IO.gets("")}) end]}
        }

        {:ok, _} = Supervisor.start_child(:kernel_safe_sup, spec)

        receive do
          {:result, result} -> result
        after
          5_000 -> :no_reply
        end
      end

    late_app =
      fn app ->
        {top, _module} =
          app |> :application_controller.get_master() |> :application_master.get_child()

        send(top, {:read, parent})

        receive do
          {:late_app, read, which} -> {read, which}
        after
          5_000 -> :no_reply
        end
      end

    %{
      io_gets: plain.(fn -> IO.gets("") end),
      binread_stdio: plain.(fn -> IO.binread(:stdio, :line) end),
      get_line_user: plain.(fn -> :io.get_line(:user, ~c"") end),
      get_chars_stdio: plain.(fn -> IO.binread(:stdio, 10) end),
      supervisor_child: supervised.(),
      app_started_after: late_app.(after_app),
      app_started_before: if(before, do: late_app.(before))
    }
  end

  defp report(tag, term) do
    IO.puts(:stderr, "CHILD #{tag} " <> Base.encode64(:erlang.term_to_binary(term)))
  end
end

StdinChild.main()
