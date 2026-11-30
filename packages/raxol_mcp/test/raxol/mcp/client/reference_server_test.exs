defmodule Raxol.MCP.Client.ReferenceServerTest do
  use ExUnit.Case, async: true

  import Plug.Test
  import Plug.Conn

  alias Raxol.MCP.Client.ReferenceServer
  alias Raxol.MCP.Client.ReferenceServer.Legacy

  setup do
    unless Code.ensure_loaded?(Legacy), do: flunk("the reference servers need plug")
    %{opts: Legacy.init(ReferenceServer.state(:legacy))}
  end

  defp post(body, opts) do
    :post
    |> conn("/mcp", body)
    |> put_req_header("accept", "application/json, text/event-stream")
    |> put_req_header("mcp-protocol-version", "2025-06-18")
    |> Legacy.call(opts)
  end

  test "a body over the read limit is answered 413 and the server keeps serving", %{opts: opts} do
    initialize = Jason.encode!(%{jsonrpc: "2.0", id: 1, method: "initialize", params: %{}})
    padded = initialize <> String.duplicate(" ", 8_000_001 - byte_size(initialize))

    assert post(padded, opts).status == 413
    assert post(initialize, opts).status == 200
  end
end
