defmodule Raxol.MCP.Transport.Stdio do
  @moduledoc """
  Stdio transport for MCP.

  Reads JSON-RPC messages line-by-line from stdin, routes them to the
  MCP Server, and writes responses to stdout. This is the transport used
  by Claude Code and other CLI MCP clients.

  ## Bytes

  The wire is bytes, read and written unchanged. A device left in its own
  encoding re-encodes them: under a non-UTF-8 locale standard input and
  output are latin1, so non-ASCII text would arrive and leave corrupted, and
  one invalid byte from the peer switches a UTF-8 device to latin1. The
  transport therefore sets both devices to latin1, in which a byte is a
  character, and reads and writes binaries.

  ## Line limit

  A line longer than `:max_line_bytes` (default 8_000_000, the SSE
  transport's `:max_body_bytes`; the terminator is not counted) is refused
  as it arrives: it is answered with one JSON-RPC error, id `null`, code
  `-32600`, "Request line too large", and one warning is logged. The rest of
  the line is discarded as it streams in, and the next line is read as usual.
  A line of exactly the limit is served.

  On the VM's standard input (`:io_device` `:stdio`, the default, while
  this process's group leader is `user` or an application master;
  `:standard_io`, likewise; `:user`; or the `user` process itself, as
  `mix mcp.server` passes it), the transport reads fd 0 through a
  `{:fd, 0, 1}` port opened `:in`, in pieces of at most 64 KiB, so it never
  holds more than the limit plus one piece, however long the line. Reading
  through `user` instead would not bound anything: under `-noshell`, `user`
  collects a whole line as a charlist before handing it over (about 60 bytes
  of memory per byte of input). If the port cannot be opened, the transport
  logs one warning and reads `user` as before; the limit then still decides
  what is refused, but not how much memory a line takes. Any other device (a
  test's) is read with `IO.binread/2`, with the same rule and the same caveat.
  stdout is written as before, through `user`, by this process alone.

  On macOS, opening the port logs one `[error]` from the runtime ("...
  stealing control of fd=0 from resource prim_tty:tty"): `user`'s tty reader
  had fd 0 registered, and the port takes it over. It is expected, and it goes
  wherever Logger writes, which must be stderr (see "Important").

  Closing the port leaves fds 0 and 1 open, so a transport restarted by its
  supervisor opens a new port and reads on from where the last one stopped.

  ## Stray reads

  While the port reads stdin, any read that reaches `user` would take fd 0
  back: `user`'s tty reader registers fd 0 again, and from then on stdin goes
  to `user`, not to the transport, for good. So before the port opens, the
  transport puts an io server in place of `user` that passes output through
  unchanged and answers every read (`get_line`, `get_chars`, `get_until`,
  `get_password`) with `{:error, :enotsup}`, logging one warning per reading
  process. It takes the name `user`; becomes the group leader of every process
  whose group leader was `user`, or an application master that relays io to
  `user`; and, when `application_controller`'s group leader is `user`, takes
  that place too, so masters started later relay to it. An application whose
  master relays elsewhere is left alone: `raxol mcp` points
  `application_controller` at `standard_error`, which refuses reads itself.
  Which master relays where is told by how it answers a request no io server
  knows, compared with how `user` and `standard_error` answer it directly; if
  those two answers ever coincide, no master's processes are moved and one
  warning says so. When the transport stops, everything is put back. A
  second transport on standard input finds the guard in place, logs a
  warning, and installs none of its own. The guard's warnings, like the
  transport's, go through Logger, so to stderr on both `raxol mcp` and
  `mix mcp.server`.

  Known limits:

    * An application master keeps the device it relays to in its own state,
      so it cannot be moved, only its processes. A process that later makes
      such a master its group leader itself (`Process.group_leader/2`) reads
      `user` directly, and takes stdin from the transport.
    * `:application.get_application/0` (and `/1` with a pid) finds an
      application through the group leader, so in a process moved off a
      master it returns `:undefined` while the transport runs, and so do the
      calls that use it: `:application.get_env/1`, `get_key/1`,
      `get_all_env/0` and `get_all_key/0`. This applies only to applications
      whose master relays to `user` (under `mix` or `elixir`, not in the
      `raxol mcp` release). `Application.get_env/2,3`,
      `:application.get_application/1` with a module, and per-application log
      levels are unaffected.

  ## Ordering and cancellation

  The reader never waits for the server: each line goes out in read order
  through `Raxol.MCP.Server.request/3`, so a slow `tools/call` does not hold
  up the `tools/list` behind it, and methods the server handles inline keep
  their order. Replies arrive in this process's mailbox and only this process
  writes stdout. Requests run concurrently, up to the server's
  `:max_in_flight_per_connection` share of `:max_in_flight` (half, by default),
  so a stdio client's excess calls are answered `server_busy` while other
  connections keep the rest.

  `notifications/cancelled` cancels the named in-flight request, which kills
  its callback worker. That holds for a `tools/call` waiting on an elicitation
  answer too: it stays in flight until it is answered, so a cancel drops it
  unanswered, or kills its tool once the answer approved it. A request that
  reuses the id of one still in flight is answered `-32600` and not run. At
  end of input every reply already produced is still written (methods the
  server answers inline, such as `initialize` and `ping`, and worker-run
  requests that finished first); every request still running in a callback
  worker (`tools/*`, `resources/*`, `prompts/*`, `completion/complete`,
  `logging/setLevel`) or waiting on an elicitation answer is cancelled and
  gets no reply. The transport stops `:normal` once nothing is outstanding;
  halting the VM is the caller's job.

  If the transport dies any other way (killed, a crash), the server cancels its
  outstanding requests, since it monitors every `Raxol.MCP.Server.request/3`
  caller, and the linked reader exits with it rather than go on consuming
  input.

  The transport monitors the server it subscribed to and stops with
  `{:server_down, reason}` when that server goes down, whether or not a request
  is pending, and with `{:server_down, :noproc}` at start if no server is
  running. A restarted server (`Raxol.MCP.Supervisor` restarts it under the
  same name) knows nothing of this transport's subscription, so carrying on
  would leave it unable to receive notifications or be asked for an
  elicitation; stopping lets the client restart the whole server process.

  The transport traps exits (to see its reader's), and keeps ordinary link
  semantics otherwise: when the process that started it exits, it stops with
  the same reason, as any OTP process that traps exits does, and an abnormal
  exit of any other linked process stops it with that reason (a `:normal` one
  is ignored, as an untrapped link would ignore it).

  ## Notifications

  Subscribes to the MCP Server for push notifications (e.g. `notifications/tools/list_changed`).
  Notifications are written to stdout as unsolicited JSON-RPC messages.

  ## Important

  When using this transport, configure Logger to write to stderr to avoid
  corrupting the JSON-RPC stream on stdout (the transport itself logs a
  refused line, a refused stray read and, on macOS, the runtime's message
  when the port opens):

      config :logger, :default_handler, %{config: %{type: :standard_error}}

  Or at runtime:

      Logger.configure_backend(:console, device: :standard_error)
  """

  use Raxol.Core.Behaviours.BaseManager

  require Logger

  alias Raxol.MCP.{Protocol, Server}
  alias Raxol.MCP.Transport.Stdio.{InputGuard, LineFramer}

  # The port's line buffer. A longer line arrives as a run of `:noeol` pieces
  # of this size, so the reader holds at most `:max_line_bytes` plus one piece.
  @port_piece_bytes 65_536

  defstruct [
    :server,
    :reader,
    :input,
    :guard,
    :output_device,
    :server_monitor,
    :requests,
    :max_line_bytes,
    in_flight: %{},
    closing: false
  ]

  @type input :: {:stdin, user :: pid()} | {:device, IO.device()}

  @type t :: %__MODULE__{
          server: GenServer.server(),
          reader: pid() | nil,
          input: input(),
          guard: pid() | nil,
          server_monitor: reference() | nil,
          output_device: IO.device(),
          max_line_bytes: pos_integer(),
          requests: :gen_server.request_id_collection(),
          in_flight: %{optional(term()) => reference()},
          closing: boolean()
        }

  # -- Client API ---------------------------------------------------------------

  @doc """
  Start the stdio transport.

  ## Options

  - `:server` -- MCP Server pid or name (default: `Raxol.MCP.Server`)
  - `:name` -- GenServer name (optional)
  - `:io_device` -- input device (default: `:stdio`). `:stdio`, `:standard_io`,
    `:user` and the `user` process mean the VM's standard input, read through
    a port (see "Line limit"); any other device, such as a test's, is read with `IO.binread/2`
  - `:output_device` -- output device (default: `:stdio`), useful for testing
  - `:max_line_bytes` -- the longest line accepted, terminator not counted
    (default: `Raxol.MCP.Protocol.max_message_bytes/0`, 8_000_000, the SSE
    transport's `:max_body_bytes` default)
  """
  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts \\ []) do
    gen_opts = if name = Keyword.get(opts, :name), do: [name: name], else: []
    GenServer.start_link(__MODULE__, opts, gen_opts)
  end

  # -- GenServer Callbacks -------------------------------------------------------

  @impl Raxol.Core.Behaviours.BaseManager
  def init_manager(opts) do
    # The reader is linked so that it cannot outlive this process; trapping its
    # exit keeps a reader crash a clean close rather than a crash here.
    Process.flag(:trap_exit, true)
    server = Keyword.get(opts, :server, Server)
    max_line_bytes = Keyword.get(opts, :max_line_bytes, Protocol.max_message_bytes())

    unless is_integer(max_line_bytes) and max_line_bytes > 0,
      do: raise(ArgumentError, ":max_line_bytes must be a positive integer")

    # Resolved now, to pids, because once the input guard is in place `:user`
    # names the guard and this process's group leader may be the guard too.
    state = %__MODULE__{
      server: server,
      input: resolve_input(Keyword.get(opts, :io_device, :stdio)),
      output_device: resolve_output(Keyword.get(opts, :output_device, :stdio)),
      max_line_bytes: max_line_bytes,
      requests: :gen_server.reqids_new()
    }

    {:ok, state, {:continue, :start_reader}}
  end

  @impl GenServer
  def handle_continue(:start_reader, state) do
    case GenServer.whereis(state.server) do
      nil ->
        Logger.error("[MCP.Stdio] MCP server not running: #{inspect(state.server)}")

        {:stop, {:server_down, :noproc}, state}

      server ->
        # Monitor and subscribe the same process, so a restart between the two
        # cannot leave this transport subscribed to a server it is not watching.
        server_monitor = Process.monitor(server)
        Server.subscribe(server, self())

        Enum.each([input_device(state.input), state.output_device], &byte_transparent/1)
        # Before the port opens: a read that reached `user` first would take
        # fd 0 back from the port.
        guard = guard_input(state.input)
        parent = self()
        input = state.input
        max = state.max_line_bytes
        reader = spawn_link(fn -> read(input, parent, max) end)

        {:noreply, %{state | reader: reader, guard: guard, server_monitor: server_monitor}}
    end
  end

  # A `:normal` stop does not take the linked reader down (it is not trapping,
  # so it ignores a normal exit), and a reader left blocked in `IO.binread/2`
  # would go on consuming input meant for whatever runs next.
  # The guard goes after the reader, so stdin is never left to `user` while
  # the port still reads it.
  @impl GenServer
  def terminate(_reason, state) do
    if is_pid(state.reader), do: Process.exit(state.reader, :kill)
    if is_pid(state.guard), do: InputGuard.uninstall(state.guard)
    :ok
  end

  @impl Raxol.Core.Behaviours.BaseManager
  def handle_manager_info({:stdio_line, line}, state) do
    case Protocol.decode(line) do
      {:ok, %{method: "notifications/cancelled"} = message}
      when not is_map_key(message, :id) ->
        {:noreply, cancel_request(state, message)}

      {:ok, message} ->
        {:noreply, send_request(state, message)}

      {:error, _reason} ->
        Logger.debug("[MCP.Stdio] Ignoring non-JSON line: #{String.slice(line, 0, 100)}")

        {:noreply, state}
    end
  end

  def handle_manager_info(:stdio_line_too_long, state) do
    Logger.warning(
      "[MCP.Stdio] Refused a line over #{state.max_line_bytes} bytes; " <>
        "discarding the rest of it"
    )

    error =
      Protocol.error_response(nil, Protocol.invalid_request(), "Request line too large")

    write_response(state.output_device, error)
    {:noreply, state}
  end

  def handle_manager_info({:stdio_port_unavailable, reason}, state) do
    Logger.warning(
      "[MCP.Stdio] Could not read stdin through a port (#{inspect(reason)}); " <>
        "reading the user device instead, which holds each line whole"
    )

    {:noreply, state}
  end

  def handle_manager_info({:mcp_notification, notification}, state) do
    write_response(state.output_device, notification)
    {:noreply, state}
  end

  def handle_manager_info({:stdio_eof, _reason}, state) do
    Logger.info("[MCP.Stdio] Input stream closed, stopping")
    close(state)
  end

  # The reader exits after reporting end of input; that exit is expected.
  def handle_manager_info(
        {:EXIT, pid, _reason},
        %{reader: pid, closing: true} = state
      ),
      do: {:noreply, state}

  def handle_manager_info({:EXIT, pid, reason}, %{reader: pid} = state) do
    Logger.info("[MCP.Stdio] Reader process exited: #{inspect(reason)}")
    close(state)
  end

  def handle_manager_info(
        {:DOWN, ref, :process, _server, reason},
        %{server_monitor: ref} = state
      ) do
    Logger.error("[MCP.Stdio] MCP server down: #{inspect(reason)}")
    {:stop, {:server_down, reason}, state}
  end

  # Trapping exits must not swallow a linked process's crash. The parent's exit
  # never gets here: `gen_server` handles it before any callback.
  def handle_manager_info({:EXIT, _pid, :normal}, state), do: {:noreply, state}

  def handle_manager_info({:EXIT, _pid, reason}, state),
    do: {:stop, reason, state}

  def handle_manager_info(msg, state) do
    case :gen_server.check_response(msg, state.requests, true) do
      {{:reply, {:reply, response}}, {id, request_ref}, requests} ->
        if response, do: write_reply(state.output_device, id, response)

        maybe_stop(%{
          state
          | requests: requests,
            in_flight: forget(state.in_flight, id, request_ref)
        })

      {{:error, {reason, _server}}, _label, requests} ->
        Logger.error("[MCP.Stdio] MCP server down: #{inspect(reason)}")
        {:stop, {:server_down, reason}, %{state | requests: requests}}

      no_match when no_match in [:no_reply, :no_request] ->
        {:noreply, state}
    end
  end

  # -- Private -----------------------------------------------------------------

  # Ids are how a cancel and a reply find their request, so two in flight under
  # one id would leave the first unreachable. The second is refused, not run.
  defp send_request(state, %{id: id, method: _method})
       when is_map_key(state.in_flight, id) do
    error =
      Protocol.error_response(
        id,
        Protocol.invalid_request(),
        "duplicate request id in flight"
      )

    write_reply(state.output_device, id, error)
    state
  end

  defp send_request(state, message) do
    {req_id, request_ref} = Server.request(state.server, message)
    id = Map.get(message, :id)
    requests = :gen_server.reqids_add(req_id, {id, request_ref}, state.requests)

    in_flight =
      if id != nil and Protocol.request?(message),
        do: Map.put(state.in_flight, id, request_ref),
        else: state.in_flight

    %{state | requests: requests, in_flight: in_flight}
  end

  defp cancel_request(state, message) do
    id =
      case Map.get(message, :params) do
        %{"requestId" => id} -> id
        _ -> nil
      end

    case Map.pop(state.in_flight, id) do
      {nil, _in_flight} ->
        state

      {request_ref, in_flight} ->
        Server.cancel(state.server, request_ref)
        %{state | in_flight: in_flight}
    end
  end

  # The server answers every request exactly once, a cancelled one with
  # `{:reply, nil}` (one parked for an elicitation answer included), so
  # draining the collection ends.
  defp close(state) do
    cancel_all(state)
    maybe_stop(%{state | closing: true})
  end

  defp maybe_stop(%{closing: true} = state) do
    if :gen_server.reqids_size(state.requests) == 0,
      do: {:stop, :normal, state},
      else: {:noreply, state}
  end

  defp maybe_stop(state), do: {:noreply, state}

  defp cancel_all(state) do
    for {_req_id, {_id, request_ref}} <-
          :gen_server.reqids_to_list(state.requests) do
      Server.cancel(state.server, request_ref)
    end

    :ok
  end

  # A JSON-RPC id may be reused once its request completed, so only drop the
  # mapping that still points at this request.
  defp forget(in_flight, id, request_ref) do
    case in_flight do
      %{^id => ^request_ref} -> Map.delete(in_flight, id)
      _ -> in_flight
    end
  end

  defp write_reply(device, id, response) do
    write_response(device, response)
  rescue
    e ->
      Logger.error("[MCP.Stdio] Error writing response: #{Exception.message(e)}")

      if id do
        error =
          Protocol.error_response(
            id,
            Protocol.internal_error(),
            "Internal server error"
          )

        write_response(device, error)
      end
  end

  # See "Bytes" in the moduledoc. A device that takes no options is one a
  # test supplied, which passes bytes through already.
  defp byte_transparent(device) do
    _ = :io.setopts(erlang_device(device), encoding: :latin1)
    :ok
  end

  defp erlang_device(:stdio), do: :standard_io
  defp erlang_device(device), do: device

  defp resolve_input(device) when device in [:stdio, :standard_io, :user] do
    user = Process.whereis(:user)

    if user != nil and (device == :user or stdin_leader?()),
      do: {:stdin, user},
      else: {:device, device}
  end

  # `mix mcp.server` passes the `user` process itself.
  defp resolve_input(device) when is_pid(device) do
    if device == Process.whereis(:user), do: {:stdin, device}, else: {:device, device}
  end

  defp resolve_input(device), do: {:device, device}

  # `:stdio` is standard input when this process's group leader is `user`, or
  # an application master, which relays to it.
  defp stdin_leader? do
    Process.group_leader() == Process.whereis(:user) or
      match?({:ok, _app}, :application.get_application(self()))
  end

  defp resolve_output(device) when device in [:stdio, :standard_io], do: Process.group_leader()
  defp resolve_output(:user), do: Process.whereis(:user) || :user
  defp resolve_output(device), do: device

  defp input_device({:stdin, user}), do: user
  defp input_device({:device, device}), do: device

  defp guard_input({:stdin, _user}) do
    case InputGuard.install(self()) do
      {:ok, guard} ->
        guard

      {:error, :already_guarded} ->
        Logger.warning(
          "[MCP.Stdio] Another transport already guards stdin; two transports " <>
            "reading one stdin will split its lines between them"
        )

        nil

      {:error, reason} ->
        Logger.warning("[MCP.Stdio] Stray reads of stdin are not refused: #{inspect(reason)}")
        nil
    end
  end

  defp guard_input({:device, _device}), do: nil

  # The reader: stdin through a port when it can be opened, else the device.
  defp read({:stdin, user}, parent, max) do
    case open_stdin() do
      {:ok, port} ->
        read_port(port, parent, LineFramer.new(max))

      {:error, reason} ->
        send(parent, {:stdio_port_unavailable, reason})
        read_device(user, parent, LineFramer.new(max))
    end
  end

  defp read({:device, device}, parent, max), do: read_device(device, parent, LineFramer.new(max))

  defp open_stdin do
    {:ok, Port.open({:fd, 0, 1}, [:in, :binary, :eof, {:line, @port_piece_bytes}])}
  rescue
    e in ArgumentError -> {:error, Exception.message(e)}
  end

  defp read_port(port, parent, framer) do
    receive do
      {^port, {:data, {tag, piece}}} ->
        {events, framer} = LineFramer.feed(framer, tag, piece)
        Enum.each(events, &report(&1, parent))
        read_port(port, parent, framer)

      {^port, :eof} ->
        framer |> LineFramer.finish() |> Enum.each(&report(&1, parent))
        send(parent, {:stdio_eof, :eof})
    end
  end

  # A device holds each line whole before handing it over, so here the limit
  # decides what is refused but cannot bound memory.
  defp read_device(device, parent, framer) do
    case IO.binread(device, :line) do
      :eof ->
        send(parent, {:stdio_eof, :eof})

      {:error, reason} ->
        send(parent, {:stdio_eof, reason})

      line when is_binary(line) ->
        {events, framer} = LineFramer.feed(framer, :eol, String.trim_trailing(line, "\n"))
        Enum.each(events, &report(&1, parent))
        read_device(device, parent, framer)
    end
  end

  defp report({:line, line}, parent) do
    trimmed = line |> String.trim_trailing("\n") |> String.trim_trailing("\r")
    if trimmed != "", do: send(parent, {:stdio_line, trimmed})
  end

  defp report(:too_long, parent), do: send(parent, :stdio_line_too_long)

  defp write_response(device, response) do
    data = Protocol.encode!(response)
    IO.binwrite(device, data)
  end
end
