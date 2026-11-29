defmodule Raxol.MCP.Transport.Stdio.LineFramerTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Raxol.MCP.Transport.Stdio.LineFramer

  defp feed_all(framer, pieces) do
    Enum.flat_map_reduce(pieces, framer, fn {tag, piece}, f -> LineFramer.feed(f, tag, piece) end)
  end

  test "a line of exactly the limit is kept, one byte more is refused" do
    assert {[{:line, "12345"}], _} = LineFramer.feed(LineFramer.new(5), :eol, "12345")
    assert {[:too_long], _} = LineFramer.feed(LineFramer.new(5), :eol, "123456")
  end

  test "pieces of one line are joined" do
    assert {[{:line, "abcdef"}], _} =
             feed_all(LineFramer.new(10), noeol: "ab", noeol: "cd", eol: "ef")
  end

  test "an over-long line is refused when it goes over, its rest dropped, and the next line kept" do
    framer = LineFramer.new(4)

    assert {[:too_long], dropping} = LineFramer.feed(framer, :noeol, "12345")
    assert {[], dropping} = LineFramer.feed(dropping, :noeol, String.duplicate("x", 1000))
    assert dropping.acc == [] and dropping.mode == :drop
    assert {[], ready} = LineFramer.feed(dropping, :eol, "tail")
    assert {[{:line, "next"}], _} = LineFramer.feed(ready, :eol, "next")
  end

  test "end of input: a last line with no terminator is a line; a line being dropped is not" do
    {[], partial} = LineFramer.feed(LineFramer.new(10), :noeol, "last")
    assert LineFramer.finish(partial) == [{:line, "last"}]

    {[:too_long], dropping} = LineFramer.feed(LineFramer.new(2), :noeol, "toolong")
    assert LineFramer.finish(dropping) == []
    assert LineFramer.finish(LineFramer.new(2)) == []
  end

  property "however a line is cut into pieces, it is kept iff it fits, and no more than the limit is held" do
    check all(
            max <- integer(1..64),
            line <- binary(max_length: 200),
            cuts <- list_of(integer(1..40), max_length: 20)
          ) do
      pieces = split(line, cuts)
      last = length(pieces)

      {events, _framer, peak} =
        pieces
        |> Enum.with_index(1)
        |> Enum.reduce({[], LineFramer.new(max), 0}, fn {piece, i}, {events, f, peak} ->
          tag = if i == last, do: :eol, else: :noeol
          {new, f} = LineFramer.feed(f, tag, piece)
          {events ++ new, f, max(peak, IO.iodata_length(f.acc))}
        end)

      if byte_size(line) <= max,
        do: assert(events == [{:line, line}]),
        else: assert(events == [:too_long])

      assert peak <= max
    end
  end

  defp split(line, cuts) do
    {pieces, rest} =
      Enum.reduce(cuts, {[], line}, fn cut, {acc, rest} ->
        if byte_size(rest) > cut,
          do: {[binary_part(rest, 0, cut) | acc], binary_part(rest, cut, byte_size(rest) - cut)},
          else: {acc, rest}
      end)

    Enum.reverse([rest | pieces])
  end
end
