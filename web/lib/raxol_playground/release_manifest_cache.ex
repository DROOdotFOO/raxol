defmodule RaxolPlayground.ReleaseManifestCache do
  @moduledoc false

  require Logger

  alias RaxolPlayground.ReleaseManifest

  @table __MODULE__
  # GitHub's Latest raxol-cli-v* release, through its immutable manifest asset.
  # The URL redirects twice (to the tagged asset, then to asset storage); every
  # hop must stay on HTTPS.
  @url "https://github.com/DROOdotFOO/raxol-agent/releases/latest/download/raxol-cli-manifest.json"
  @fresh_ms :timer.seconds(60)
  @stale_ms :timer.minutes(5)

  @type entry :: %{body: binary(), etag: binary(), stale?: boolean()}

  @spec get(keyword()) :: {:ok, entry()} | {:error, term()}
  def get(opts \\ []) do
    fresh_ms = Keyword.get(opts, :fresh_ms, @fresh_ms)
    stale_ms = Keyword.get(opts, :stale_ms, @stale_ms)
    now = System.monotonic_time(:millisecond)

    case lookup() do
      {:ok, entry, fetched_at} when now - fetched_at < fresh_ms ->
        {:ok, Map.put(entry, :stale?, false)}

      stale ->
        refresh(opts, stale, now, fresh_ms + stale_ms)
    end
  end

  @spec reset() :: :ok
  def reset do
    ensure_table()
    :ets.delete(@table, :manifest)
    :ok
  end

  defp refresh(opts, stale, now, stale_limit_ms) do
    opts
    |> request_options(stale)
    |> Req.new()
    |> Req.Request.prepend_request_steps(require_https: &require_https/1)
    |> Req.get()
    |> handle_response(stale, now, stale_limit_ms)
  end

  defp request_options(opts, stale) do
    base = [
      url: @url,
      headers: conditional_headers(stale),
      retry: false,
      # The asset storage hop carries a signed, expiring URL; keep it out of logs.
      redirect_log_level: false,
      decode_body: false,
      receive_timeout: 5_000,
      connect_options: [timeout: 3_000]
    ]

    Keyword.merge(base, Keyword.get(opts, :req_options, []))
  end

  # Request steps run again on every redirect hop, so this refuses a
  # redirect to any scheme but https before it is fetched.
  defp require_https(%Req.Request{url: %URI{scheme: "https"}} = request), do: request

  defp require_https(%Req.Request{url: url} = request),
    do: {request, %RuntimeError{message: "refusing non-https manifest URL #{URI.to_string(url)}"}}

  defp conditional_headers({:ok, %{etag: etag}, _fetched_at}),
    do: [{"if-none-match", etag}]

  defp conditional_headers(:miss), do: []

  defp handle_response({:ok, %Req.Response{status: 304}}, stale, now, _stale_limit_ms) do
    refresh_stale(stale, now)
  end

  defp handle_response(
         {:ok, %Req.Response{status: 200, body: body} = response},
         stale,
         now,
         stale_limit_ms
       )
       when is_binary(body) do
    case ReleaseManifest.validate(body) do
      :ok -> store_response(response, body, now)
      {:error, reason} -> stale_or_error(stale, now, stale_limit_ms, reason)
    end
  end

  defp handle_response(
         {:ok, %Req.Response{status: status}},
         stale,
         now,
         stale_limit_ms
       ) do
    stale_or_error(stale, now, stale_limit_ms, {:http_status, status})
  end

  defp handle_response({:error, reason}, stale, now, stale_limit_ms) do
    stale_or_error(stale, now, stale_limit_ms, reason)
  end

  defp store_response(response, body, now) do
    etag = response.headers |> Map.get("etag", []) |> List.first() || etag(body)
    entry = %{body: body, etag: etag}
    store(entry, now)
    {:ok, Map.put(entry, :stale?, false)}
  end

  defp refresh_stale({:ok, entry, _fetched_at}, now) do
    store(entry, now)
    {:ok, Map.put(entry, :stale?, false)}
  end

  defp refresh_stale(:miss, _now), do: {:error, :unexpected_not_modified}

  defp stale_or_error({:ok, entry, fetched_at}, now, stale_limit_ms, reason)
       when now - fetched_at < stale_limit_ms do
    Logger.warning("Serving stale CLI release manifest: #{inspect(reason)}")
    {:ok, Map.put(entry, :stale?, true)}
  end

  defp stale_or_error(_stale, _now, _stale_limit_ms, reason), do: {:error, reason}

  defp lookup do
    ensure_table()

    case :ets.lookup(@table, :manifest) do
      [{:manifest, entry, fetched_at}] -> {:ok, entry, fetched_at}
      [] -> :miss
    end
  end

  defp store(entry, fetched_at) do
    ensure_table()
    :ets.insert(@table, {:manifest, entry, fetched_at})
    :ok
  end

  defp ensure_table do
    case :ets.whereis(@table) do
      :undefined ->
        try do
          :ets.new(@table, [:set, :public, :named_table, read_concurrency: true])
        rescue
          ArgumentError -> @table
        end

      _ref ->
        @table
    end
  end

  defp etag(body) do
    digest = :crypto.hash(:sha256, body) |> Base.encode16(case: :lower)
    ~s("#{digest}")
  end
end
