defmodule RaxolPlayground.ReleaseManifestCacheTest do
  use ExUnit.Case, async: false

  alias RaxolPlayground.ReleaseManifestCache
  @fixture Path.expand("../fixtures/release_manifest.json", __DIR__)

  setup do
    ReleaseManifestCache.reset()
    on_exit(fn -> ReleaseManifestCache.reset() end)
    :ok
  end

  test "revalidates upstream and serves a bounded stale manifest on failure" do
    body = File.read!(@fixture)

    assert {:ok, %{body: ^body, etag: ~s("fixture"), stale?: false}} =
             ReleaseManifestCache.get(
               fresh_ms: 0,
               req_options: [plug: response_plug(200, body, ~s("fixture"))]
             )

    assert {:ok, %{body: ^body, etag: ~s("fixture"), stale?: true}} =
             ReleaseManifestCache.get(
               fresh_ms: 0,
               req_options: [plug: response_plug(503, "", nil)]
             )

    assert {:error, {:http_status, 503}} =
             ReleaseManifestCache.get(
               fresh_ms: 0,
               stale_ms: -1,
               req_options: [plug: response_plug(503, "", nil)]
             )
  end

  test "follows https redirects to the manifest and validates it" do
    body = File.read!(@fixture)

    assert {:ok, %{body: ^body, stale?: false}} =
             ReleaseManifestCache.get(
               req_options: [
                 plug: redirect_plug("https://assets.example.test/manifest.json", body)
               ]
             )
  end

  test "refuses a redirect off https" do
    body = File.read!(@fixture)

    assert {:error, %RuntimeError{message: "refusing non-https manifest URL " <> _}} =
             ReleaseManifestCache.get(
               req_options: [
                 plug: redirect_plug("http://assets.example.test/manifest.json", body)
               ]
             )
  end

  defp redirect_plug(location, body) do
    fn
      %Plug.Conn{host: "github.com"} = conn ->
        conn
        |> Plug.Conn.put_resp_header("location", location)
        |> Plug.Conn.send_resp(302, "")

      conn ->
        conn
        |> Plug.Conn.put_resp_content_type("application/json")
        |> Plug.Conn.send_resp(200, body)
    end
  end

  defp response_plug(status, body, etag) do
    fn conn ->
      conn = if etag, do: Plug.Conn.put_resp_header(conn, "etag", etag), else: conn

      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(status, body)
    end
  end
end
