defmodule Raxol.MCP.Transport.Stdio.LineFramer do
  @moduledoc false

  # Assembles stdin lines from `{:eol | :noeol, chunk}` pieces (what a
  # `{:line, n}` port delivers) and keeps at most `max` bytes of any one line.
  # A line over `max` is reported once, as soon as it goes over, and the rest
  # of it is dropped piece by piece until its end, so memory is bounded by
  # `max` plus one piece however long the line is. A line of exactly `max`
  # bytes (its terminator not counted) is kept.

  @enforce_keys [:max]
  defstruct [:max, mode: :keep, acc: [], size: 0]

  @type t :: %__MODULE__{
          max: pos_integer(),
          mode: :keep | :drop,
          acc: iodata(),
          size: non_neg_integer()
        }

  @type event :: {:line, binary()} | :too_long

  @spec new(pos_integer()) :: t()
  def new(max) when is_integer(max) and max > 0, do: %__MODULE__{max: max}

  @spec feed(t(), :eol | :noeol, binary()) :: {[event()], t()}
  def feed(%__MODULE__{mode: :drop} = framer, :noeol, _chunk), do: {[], framer}
  def feed(%__MODULE__{mode: :drop} = framer, :eol, _chunk), do: {[], reset(framer)}

  def feed(%__MODULE__{mode: :keep} = framer, tag, chunk) do
    size = framer.size + byte_size(chunk)

    cond do
      size > framer.max and tag == :eol -> {[:too_long], reset(framer)}
      size > framer.max -> {[:too_long], %{reset(framer) | mode: :drop}}
      tag == :eol -> {[{:line, IO.iodata_to_binary([framer.acc | chunk])}], reset(framer)}
      true -> {[], %{framer | acc: [framer.acc | chunk], size: size}}
    end
  end

  # End of input: a last line with no terminator still counts as a line.
  @spec finish(t()) :: [event()]
  def finish(%__MODULE__{mode: :keep, size: size, acc: acc}) when size > 0,
    do: [{:line, IO.iodata_to_binary(acc)}]

  def finish(%__MODULE__{}), do: []

  defp reset(framer), do: %{framer | mode: :keep, acc: [], size: 0}
end
