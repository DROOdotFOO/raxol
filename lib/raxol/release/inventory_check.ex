defmodule Raxol.Release.InventoryCheck do
  @moduledoc false

  @path "docs/core/cryptography-inventory.md"
  @heading "# Cryptography, trust and retention inventory v1"
  @header "| ID | Purpose | Public ID or format | Protection | Reader, verifier or custodian | Records and retention | Implementation | Deployment evidence | Sources |"
  @separator "| --- | --- | --- | --- | --- | --- | --- | --- | --- |"
  @required ~w(ssh https stdio acp-attach runtime-crypto broker-credential lumo
               wallet-signer payment-auth stealth stealth-spend deposit-attestation zksar pxe
               release-signing journal-integrity mandate-store payment-checkpoints
               receipts payment-ledger event-stream intent-read-token route-stash peer-mapping conversation thread-log session-history agent-spend-journal)
  @implementation [
    "Available",
    "Opt-in",
    "Experimental",
    "Externally managed",
    "Production configuration",
    "Production workflow"
  ]
  @source ~r"\A\[[^\[\]]+\]\(https://github\.com/DROOdotFOO/raxol(?:-agent)?/blob/[0-9a-f]{40}/(?:[A-Za-z0-9_.-]+/)*[A-Za-z0-9_.-]+#L([1-9][0-9]*)-L([1-9][0-9]*)\)\z"

  def check do
    case File.read(@path) do
      {:ok, manifest} ->
        validate(manifest)

      {:error, reason} ->
        {:error, "cannot read #{@path}: #{:file.format_error(reason)}"}
    end
  end

  def validate(manifest) do
    with [@heading | lines] <-
           manifest |> String.trim_trailing() |> String.split(~r/\r?\n/),
         {:ok, rows} <- table_rows(lines),
         {:ok, ids} <- validate_rows(rows),
         :ok <- required_entries(ids) do
      :ok
    else
      {:error, _} = error -> error
      _ -> {:error, "unsupported inventory heading or version"}
    end
  end

  defp required_entries(ids) do
    case @required -- ids do
      [] -> :ok
      missing -> {:error, "missing entries: #{Enum.join(missing, ", ")}"}
    end
  end

  defp table_rows(lines) do
    {preamble, table} = Enum.split_while(lines, &(&1 != @header))

    # Version 1 has plain introductory paragraphs followed by one final,
    # top-level table. Preserve blank lines so a split table cannot pass.
    with true <- List.last(preamble) == "",
         true <- Enum.all?(preamble, &plain_intro_line?/1),
         [@header, @separator | rows] <- table,
         true <- Enum.all?(rows, &String.starts_with?(&1, "|")) do
      {:ok, rows}
    else
      _ ->
        {:error,
         "expected one contiguous inventory table after the introduction"}
    end
  end

  defp plain_intro_line?(""), do: true

  defp plain_intro_line?(line) do
    Regex.match?(~r/\A[A-Za-z]/, line) and
      not String.contains?(line, ["|", "<"])
  end

  defp validate_rows(rows) do
    Enum.reduce_while(rows, {:ok, []}, fn row, {:ok, ids} ->
      with {:ok, id} <- validate_row(row),
           :ok <- unique_id(id, ids) do
        {:cont, {:ok, [id | ids]}}
      else
        {:error, _} = error -> {:halt, error}
      end
    end)
  end

  defp unique_id(id, ids) do
    if id in ids, do: {:error, "duplicate inventory entry: #{id}"}, else: :ok
  end

  # Version 1 uses only literal cell separators.
  defp validate_row(row) do
    if String.contains?(row, "\\|") do
      {:error, "escaped pipes are unsupported in inventory rows"}
    else
      validate_cells(row |> String.split("|") |> Enum.map(&String.trim/1))
    end
  end

  defp validate_cells([
         "",
         id,
         purpose,
         wire,
         protection,
         trust,
         records,
         implementation,
         deployment,
         sources,
         ""
       ]) do
    cond do
      not Regex.match?(~r/\A[a-z][a-z0-9-]*\z/, id) ->
        {:error, "invalid inventory ID: #{id}"}

      "" in [purpose, wire, protection, trust, records] ->
        {:error, "#{id}: missing inventory field"}

      implementation not in @implementation ->
        {:error, "#{id}: invalid implementation status"}

      true ->
        validate_evidence(id, deployment, sources)
    end
  end

  defp validate_cells(_), do: {:error, "malformed inventory row"}

  defp validate_evidence(id, deployment, sources) do
    cond do
      not Regex.match?(
        ~r/\A(?:Unknown|Unverified|Configured)\. .+\z/,
        deployment
      ) ->
        {:error, "#{id}: invalid deployment evidence status"}

      not Enum.all?(String.split(sources, ~r/, (?=\[)/), &pinned_source?/1) ->
        {:error, "#{id}: expected pinned source links with ordered line ranges"}

      true ->
        {:ok, id}
    end
  end

  defp pinned_source?(link) do
    case Regex.run(@source, link, capture: :all_but_first) do
      [first, last] -> String.to_integer(first) <= String.to_integer(last)
      nil -> false
    end
  end
end
