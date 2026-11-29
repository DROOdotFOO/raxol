defmodule Raxol.MCP.Transport.Stdio.InputGuard do
  @moduledoc false

  # An io server that stands in for `user` while the stdio transport reads
  # stdin through a port, so that no other process can read stdin. See "Stray
  # reads" in `Raxol.MCP.Transport.Stdio`.
  #
  # Every output request is passed to the real `user` unchanged; it replies to
  # the requester directly, so output order and acknowledgements are what they
  # were. Every input request is answered `{:error, :enotsup}` and logged once
  # per process.
  #
  # Why it is needed: once any read request reaches `user`, its tty reader
  # selects fd 0 again and takes it from the port, and from then on stdin goes
  # to `user`, not to the transport.
  #
  # What `install/1` points at the guard:
  #
  #   * the name `user`. Requests to `:user` go there, and so do those of every
  #     application master started with `init` as its group leader, since such
  #     a master looks the name up each time;
  #   * the group leader of every process whose group leader is the `user`
  #     process;
  #   * the group leader of every process whose application master relays io
  #     to the `user` process. A master keeps that target in its own state, so
  #     only its processes can be moved, not the master;
  #   * `application_controller`'s group leader, when it is the `user` process,
  #     so that masters started later relay to the guard.
  #
  # A master that relays elsewhere is left alone. A master relaying to
  # `standard_error` (`raxol mcp` points `application_controller` there)
  # already refuses reads.
  #
  # The guard monitors its owner. When the owner goes down, or `uninstall/1`
  # is called, it puts everything back: the name, the group leaders it moved,
  # and any process that inherited the guard since then (those go back to
  # `user`).

  require Logger

  @input_requests [:get_line, :get_chars, :get_until, :get_password]
  @ping :raxol_mcp_stdin_guard_ping
  @ping_timeout 1_000

  @doc false
  @spec install(pid()) :: {:ok, pid()} | {:error, term()}
  def install(owner) do
    case Process.whereis(:user) do
      nil ->
        {:error, :no_user}

      real ->
        # A guard standing in for `user` already: wrapping it would leave the
        # name unrestorable once the inner one stops first.
        if ping(real) == :guarded, do: {:error, :already_guarded}, else: install(owner, real)
    end
  end

  defp install(owner, real) do
    answers = relay_answers(real)
    guard = spawn(fn -> init(owner, real) end)

    if swap_name(real, guard) do
      moved = redirect(real, guard, answers)
      send(guard, {:installed, moved})
      {:ok, guard}
    else
      Process.exit(guard, :kill)
      {:error, :user_name_taken}
    end
  end

  @doc false
  # How the `user` process and `standard_error` answer a request they do not
  # know. A master is told apart by which of the two its relay answers like,
  # so the two must differ (they do on OTP 29: `{:error, :request}` and
  # `{:error, {:request, ping}}`).
  @spec relay_answers(pid()) :: %{user: term(), standard_error: term()}
  def relay_answers(user \\ Process.whereis(:user)) do
    stderr = Process.whereis(:standard_error)
    %{user: ping(user), standard_error: if(stderr, do: ping(stderr), else: :none)}
  end

  @doc false
  # Synchronous: when it returns, everything is back as it was.
  @spec uninstall(pid()) :: :ok
  def uninstall(guard) do
    ref = Process.monitor(guard)
    send(guard, :uninstall)

    receive do
      {:DOWN, ^ref, :process, ^guard, _reason} -> :ok
    end
  end

  # -- install ------------------------------------------------------------------

  defp swap_name(real, guard) do
    Process.unregister(:user)
    Process.register(guard, :user)
  rescue
    ArgumentError ->
      _ = if Process.whereis(:user) == nil, do: Process.register(real, :user)
      false
  end

  defp redirect(real, guard, answers) do
    targets = MapSet.new([real | masters_relaying_to_user(answers)])

    moved =
      for pid <- Process.list(),
          pid not in [real, guard],
          {:group_leader, leader} <- [Process.info(pid, :group_leader)],
          MapSet.member?(targets, leader),
          move(pid, guard),
          do: {pid, leader}

    controller = Process.whereis(:application_controller)

    if controller && Process.info(controller, :group_leader) == {:group_leader, real} do
      Process.group_leader(controller, guard)
      [{controller, real} | moved]
    else
      moved
    end
  end

  # Asked through each master, the ping comes back from the guard when the
  # master relays by name, and as the `user` process answers it when the
  # master relays to that process. Any other answer is some other io server,
  # which is left alone. Moving a master that relays to `standard_error` would
  # send its output to stdout, so when the two answers cannot be told apart no
  # master is moved at all.
  defp masters_relaying_to_user(%{user: user, standard_error: stderr}) do
    if user == stderr or user == :timeout do
      Logger.warning(
        "[MCP.Stdio] Cannot tell io relayed to user from io relayed to standard_error " <>
          "(both answer #{inspect(user)}); stray reads through application masters " <>
          "are not refused"
      )

      []
    else
      for {app, _description, _vsn} <- Application.started_applications(),
          master = :application_controller.get_master(app),
          is_pid(master),
          ping(master) == user,
          do: master
    end
  end

  defp ping(server) do
    ref = make_ref()
    send(server, {:io_request, self(), ref, @ping})

    receive do
      {:io_reply, ^ref, reply} -> reply
    after
      @ping_timeout -> :timeout
    end
  end

  defp move(pid, guard) do
    Process.group_leader(pid, guard)
  rescue
    ArgumentError -> false
  end

  # -- the io server -------------------------------------------------------------

  # Serves requests from the start: `install/1` pings masters that relay to
  # it by name before it sends the list of what it moved.
  defp init(owner, real) do
    owner_ref = Process.monitor(owner)
    loop(%{owner_ref: owner_ref, real: real, moved: [], warned: MapSet.new()})
  end

  defp loop(state) do
    receive do
      {:io_request, from, reply_as, request} ->
        loop(handle(request, from, reply_as, state))

      {:installed, moved} ->
        loop(%{state | moved: moved})

      :uninstall ->
        restore(state)

      {:DOWN, ref, :process, _owner, _reason} when ref == state.owner_ref ->
        restore(state)
    end
  end

  defp handle(@ping, from, reply_as, state) do
    send(from, {:io_reply, reply_as, :guarded})
    state
  end

  defp handle(request, from, reply_as, state) do
    if input?(request) do
      send(from, {:io_reply, reply_as, {:error, :enotsup}})
      warn_once(from, request, state)
    else
      send(state.real, {:io_request, from, reply_as, request})
      state
    end
  end

  defp input?({:requests, requests}) when is_list(requests), do: Enum.any?(requests, &input?/1)
  defp input?(request) when is_tuple(request), do: elem(request, 0) in @input_requests
  defp input?(_request), do: false

  # Logged from another process: the log handler may write through this very
  # guard, and must not wait on it.
  defp warn_once(from, request, state) do
    if MapSet.member?(state.warned, from) do
      state
    else
      kind = request_kind(request)

      spawn(fn ->
        Logger.warning(
          "[MCP.Stdio] Refused #{kind} from #{inspect(from)}: " <>
            "standard input belongs to the MCP stdio transport"
        )
      end)

      %{state | warned: MapSet.put(state.warned, from)}
    end
  end

  defp request_kind({:requests, requests}),
    do: requests |> Enum.find(&input?/1) |> request_kind()

  defp request_kind(request), do: elem(request, 0)

  defp restore(state) do
    if Process.whereis(:user) == self() do
      Process.unregister(:user)
      if Process.alive?(state.real), do: Process.register(state.real, :user)
    end

    previous = Map.new(state.moved)

    for pid <- Process.list(),
        Process.info(pid, :group_leader) == {:group_leader, self()} do
      move(pid, Map.get(previous, pid, state.real))
    end

    :ok
  end
end
