if Code.ensure_loaded?(Plug.Router) do
  defmodule Raxol.MCP.Transport.SSE do
    @moduledoc """
    HTTP/SSE transport for MCP.

    Plug-based router providing JSON-RPC over HTTP POST and server-sent events
    for notifications. No Phoenix dependency.

    ## Endpoints

    - `POST /mcp` -- receive JSON-RPC request, return response
    - `GET /mcp/sse` -- server-sent events stream for notifications
    - `GET /health` -- health check

    ## Connection identity

    Unlike stdio, this transport serves many clients at once, and each POST is
    a separate short-lived process with nothing tying it to a stream. That
    matters for elicitation: an approval prompt belongs to the client that
    triggered it, and only that client may answer it.

    `GET /mcp/sse` therefore mints a session id and emits it as the stream's
    first event:

        event: endpoint
        data: {"sessionId":"..."}

    A client echoes it on every POST via the `mcp-session-id` header. Requests
    that carry it are attributed to that connection; requests without it are
    unidentified, which is safe but limited -- an unidentified caller can make
    ordinary requests and simply cannot elicit (an ASK resolves to the
    machine-readable deny). It can never answer someone else's prompt, because
    every unidentified request is a DISTINCT anonymous connection that owns
    nothing.

    ## Request bodies

    A `POST /mcp` body is read up to `:max_body_bytes` (default
    `Raxol.MCP.Protocol.max_message_bytes/0`, 8_000_000, Plug's own default for
    both `Plug.Parsers` and `Plug.Conn.read_body/2`, and the stdio transport's
    line limit).
    A longer body is answered `413`, a read that times out `408`, a body that
    is not JSON `400`, a content type other than JSON `415`, and any other
    read failure `400`, each with a JSON-RPC error rather than a crash.

    ## Usage

    Mount in a Plug pipeline or start standalone with `Plug.Cowboy`:

        Plug.Cowboy.http(Raxol.MCP.Transport.SSE, [server: Raxol.MCP.Server], port: 4001)
    """

    use Plug.Router
    require Logger

    alias Raxol.MCP.{Deployment, Protocol, Server}

    @default_max_body_bytes Protocol.max_message_bytes()

    plug(:match)
    plug(:parse_body)
    plug(:dispatch)

    # SSE exposes tools AND reads over the network, so unlike stdio it fails
    # closed: outside dev/test it refuses to boot unless the server it fronts
    # has both seams configured. A tool authorizer alone used to be enough,
    # which left `resources/read` -- live model state -- open to anyone who
    # connected. Override with `config :raxol_mcp, require_authorization: false`.
    @doc false
    def init(opts) do
      server = Keyword.get(opts, :server, Server)

      Deployment.enforce_authorization!(
        Server.authorization_configured?(server),
        "MCP SSE transport"
      )

      Deployment.enforce_read_authorization!(
        Server.read_authorization_configured?(server),
        "MCP SSE transport"
      )

      opts
    end

    post "/mcp" do
      case request_body(conn) do
        {:ok, body, conn} -> respond(conn, body)
        {:refused, conn} -> conn
      end
    end

    defp respond(conn, body) do
      server = conn.private[:mcp_server] || Server

      if body do
        try do
          {:reply, response} = Server.handle_message(server, body, conn_id(conn))

          if response do
            json = Jason.encode!(response)

            conn
            |> put_resp_content_type("application/json")
            |> send_resp(200, json)
          else
            send_resp(conn, 204, "")
          end
        rescue
          e ->
            Logger.error("[MCP.SSE] Error handling message: #{Exception.message(e)}")

            error =
              Protocol.error_response(nil, Protocol.internal_error(), "Internal server error")

            json = Jason.encode!(error)

            conn
            |> put_resp_content_type("application/json")
            |> send_resp(500, json)
        end
      else
        error = Protocol.error_response(nil, Protocol.parse_error(), "Invalid JSON")
        json = Jason.encode!(error)

        conn
        |> put_resp_content_type("application/json")
        |> send_resp(400, json)
      end
    end

    get "/mcp/sse" do
      server = conn.private[:mcp_server] || Server
      session_id = mint_session_id()

      conn =
        conn
        |> put_resp_content_type("text/event-stream")
        |> put_resp_header("cache-control", "no-cache")
        |> put_resp_header("mcp-session-id", session_id)
        |> send_chunked(200)

      # Subscribe this process AS this connection. The same id the client is
      # about to be told is what its POSTs must carry to be recognised.
      Server.subscribe(server, self(), session_id)

      # The client needs its id before it can send anything attributable, so it
      # is the first frame -- not a keepalive.
      {:ok, conn} =
        Plug.Conn.chunk(
          conn,
          "event: endpoint\ndata: #{Jason.encode!(%{sessionId: session_id})}\n\n"
        )

      sse_loop(conn)
    end

    get "/health" do
      conn
      |> put_resp_content_type("application/json")
      |> send_resp(200, ~s({"status":"ok"}))
    end

    match _ do
      send_resp(conn, 404, "Not found")
    end

    @doc false
    def call(conn, opts) do
      server = Keyword.get(opts, :server, Server)
      max_body_bytes = Keyword.get(opts, :max_body_bytes, @default_max_body_bytes)

      conn
      |> Plug.Conn.put_private(:mcp_server, server)
      |> Plug.Conn.put_private(:mcp_max_body_bytes, max_body_bytes)
      |> super(opts)
    end

    # -- Request bodies ---------------------------------------------------------

    # Plug.Parsers with this transport's limit, which it does not take at
    # compile time. It raises on a body it cannot read; each such case gets
    # its own status here instead of reaching the adapter as a crash.
    defp parse_body(conn, _opts) do
      opts =
        Plug.Parsers.init(
          parsers: [:json],
          json_decoder: Jason,
          length: max_body_bytes(conn)
        )

      Plug.Parsers.call(conn, opts)
    rescue
      Plug.Parsers.RequestTooLargeError -> halt(refuse_body(conn, :too_large))
      Plug.TimeoutError -> halt(refuse_body(conn, :timeout))
      Plug.BadRequestError -> halt(refuse_body(conn, :bad_request))
      Plug.Parsers.ParseError -> halt(refuse_body(conn, :invalid_json))
      Plug.Parsers.UnsupportedMediaTypeError -> halt(refuse_body(conn, :unsupported_media_type))
    end

    # A JSON content type was read by `parse_body/2`; anything else is still
    # unfetched and is read here, under the same limit. `nil` is a body that
    # did not decode.
    defp request_body(%{body_params: %Plug.Conn.Unfetched{}} = conn) do
      case Plug.Conn.read_body(conn, length: max_body_bytes(conn)) do
        {:ok, raw, conn} ->
          case Protocol.decode(raw) do
            {:ok, decoded} -> {:ok, decoded, conn}
            {:error, _} -> {:ok, nil, conn}
          end

        {:more, _partial, conn} ->
          {:refused, refuse_body(conn, :too_large)}

        {:error, reason} ->
          {:refused, refuse_body(conn, reason)}
      end
    end

    defp request_body(%{body_params: params} = conn) when is_map(params),
      do: {:ok, normalize_body_params(params), conn}

    defp max_body_bytes(conn), do: conn.private[:mcp_max_body_bytes] || @default_max_body_bytes

    defp refuse_body(conn, reason) do
      {status, code, message} = body_refusal(reason)
      Logger.warning("[MCP.SSE] POST /mcp body refused: #{inspect(reason)}")

      json = Jason.encode!(Protocol.error_response(nil, code, message))

      conn
      |> put_resp_content_type("application/json")
      |> send_resp(status, json)
    end

    defp body_refusal(:too_large),
      do: {413, Protocol.invalid_request(), "Request body too large"}

    defp body_refusal(:timeout),
      do: {408, Protocol.invalid_request(), "Timed out reading the request body"}

    defp body_refusal(:invalid_json), do: {400, Protocol.parse_error(), "Invalid JSON"}

    defp body_refusal(:unsupported_media_type),
      do: {415, Protocol.invalid_request(), "Unsupported content type"}

    defp body_refusal(_reason),
      do: {400, Protocol.invalid_request(), "Could not read the request body"}

    # -- SSE loop ---------------------------------------------------------------

    defp sse_loop(conn) do
      receive do
        {:mcp_notification, notification} ->
          case Jason.encode(notification) do
            {:ok, json} ->
              event = "data: #{json}\n\n"

              case Plug.Conn.chunk(conn, event) do
                {:ok, conn} -> sse_loop(conn)
                {:error, _} -> conn
              end

            {:error, _} ->
              sse_loop(conn)
          end

        _ ->
          sse_loop(conn)
      after
        30_000 ->
          # Send keepalive every 30s
          case Plug.Conn.chunk(conn, ": keepalive\n\n") do
            {:ok, conn} -> sse_loop(conn)
            {:error, _} -> conn
          end
      end
    end

    # -- Private ----------------------------------------------------------------

    # The connection a request belongs to. Callers that present no session id
    # all share ONE key. It is safe for them to: an elicitation can only be
    # parked by a connection that has a subscriber (`elicitation_capable?/2`
    # checks that first), and this key is never subscribed -- `GET /mcp/sse` is
    # the only thing that subscribes, and it subscribes under the id it minted.
    # So no elicitation can ever be owned here, and there is nothing for one
    # unidentified caller to answer on another's behalf.
    #
    # A fresh id per request looked safer and was worse. `initialize` records
    # capabilities under whatever key it is given, and only a subscriber's
    # `:DOWN` removes one -- which a never-subscribed key does not have. The
    # server's `:max_client_capabilities` cap bounds the memory, but every
    # unidentified POST would still take a slot and push out another client's
    # entry. One shared key takes one slot.
    #
    # A client-supplied `mcp-session-id` is trusted as-is, so a client that
    # invents ids can still fill the cap; it evicts unsubscribed entries before
    # any live stream's.
    @anonymous_conn :anonymous

    defp conn_id(conn) do
      case Plug.Conn.get_req_header(conn, "mcp-session-id") do
        [id | _] when is_binary(id) and id != "" -> id
        _ -> @anonymous_conn
      end
    end

    defp mint_session_id do
      Base.url_encode64(:crypto.strong_rand_bytes(18), padding: false)
    end

    defp normalize_body_params(params) do
      # Plug.Parsers decodes JSON with string keys; normalize known fields
      params
      |> normalize_param("jsonrpc", :jsonrpc)
      |> normalize_param("id", :id)
      |> normalize_param("method", :method)
      |> normalize_param("params", :params)
      |> normalize_param("result", :result)
      |> normalize_param("error", :error)
    end

    defp normalize_param(map, string_key, atom_key) do
      case Map.pop(map, string_key) do
        {nil, map} -> map
        {value, map} -> Map.put(map, atom_key, value)
      end
    end
  end
end
