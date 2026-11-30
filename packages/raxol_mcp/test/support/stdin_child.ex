defmodule Raxol.MCP.TestSupport.StdinChild do
  @moduledoc """
  A VM of its own whose stdin is a pipe, running the stdio transport on its
  real input path (`test/fixtures/stdio_stdin_child.exs`).

  The transport reads the VM's standard input through a `{:fd, 0, 1}` port and
  stands a guard in for `user`, and neither can be exercised inside the test
  VM: its stdin is not the test's to give, and the guard re-points group
  leaders VM-wide. So these tests start a second VM, on the test VM's code
  path, and talk to it the way an MCP client does: lines on its stdin, frames
  on its stdout.

  Two ways in:

    * `run/2` pipes a whole input into the child (`cat FILE | erl ...`), so the
      child sees end of input, stops, and its exit is part of the result.
    * `open/1` keeps the child's stdin open, a port's pipe, for a test that
      must act while the transport is still up; `Port.close/1` is the end of
      input.

  The child writes its reports to stderr as `CHILD <tag> <base64 term>` lines,
  and its logs go to stderr too (`-logger default_handler`); stdout carries
  only frames.
  """

  @script Path.expand("../fixtures/stdio_stdin_child.exs", __DIR__)

  @type result :: %{
          frames: [map()],
          reports: %{atom() => term()},
          other: [String.t()],
          status: non_neg_integer()
        }

  @doc "Pipe `input` into a child, wait for it to exit, and parse what it wrote."
  @spec run(iodata(), [{String.t(), String.t()}]) :: result()
  def run(input, env \\ []) do
    dir = Path.join(System.tmp_dir!(), "stdin_child_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    file = Path.join(dir, "input")
    File.write!(file, input)

    try do
      command = Enum.map_join(["cat", file, "|", erl() | args()], " ", &quote_arg/1)

      {output, status} =
        System.cmd(System.find_executable("bash"), ["-c", command],
          env: env,
          stderr_to_stdout: true
        )

      output |> String.split("\n") |> parse() |> Map.put(:status, status)
    after
      File.rm_rf!(dir)
    end
  end

  @doc "Start a child whose stdin stays open until the port is closed."
  @spec open([{String.t(), String.t()}]) :: port()
  def open(env \\ []) do
    Port.open({:spawn_executable, erl()}, [
      :binary,
      :stderr_to_stdout,
      {:line, 1_048_576},
      args: args(),
      env: Enum.map(env, fn {k, v} -> {String.to_charlist(k), String.to_charlist(v)} end)
    ])
  end

  @doc """
  Collect the child's output lines until `done?` holds for the parse of what
  has arrived, and return that parse. Fails after `timeout` ms.
  """
  @spec await(port(), (result() -> boolean()), timeout()) :: result()
  def await(port, done?, timeout \\ 30_000) do
    deadline = System.monotonic_time(:millisecond) + timeout
    await(port, done?, deadline, [], "")
  end

  defp await(port, done?, deadline, lines, partial) do
    parsed = lines |> Enum.reverse() |> parse()

    if done?.(parsed) do
      parsed
    else
      remaining = max(deadline - System.monotonic_time(:millisecond), 0)

      receive do
        {^port, {:data, {:noeol, piece}}} ->
          await(port, done?, deadline, lines, partial <> piece)

        {^port, {:data, {:eol, piece}}} ->
          await(port, done?, deadline, [partial <> piece | lines], "")
      after
        remaining ->
          raise ExUnit.AssertionError,
                "the child did not get there in time; it wrote:\n" <>
                  Enum.join(Enum.reverse(lines), "\n")
      end
    end
  end

  @doc "Write one line to an `open/1` child's stdin."
  @spec send_line(port(), iodata()) :: true
  def send_line(port, line), do: Port.command(port, [line, "\n"])

  # The test VM's own code path, so the child runs the code under test.
  defp args do
    root = to_string(:code.root_dir())

    paths =
      for path <- :code.get_path(),
          path = to_string(path),
          not String.starts_with?(path, root),
          File.dir?(path),
          do: ["-pa", path]

    elixir_root = :elixir |> :code.lib_dir() |> to_string() |> Path.dirname()

    # Logs to stderr from the moment :logger starts: stdout is the wire.
    ["-noshell", "-elixir_root", elixir_root] ++
      ["-logger", "default_handler", ~S"[{config,#{type=>standard_error}}]"] ++
      List.flatten(paths) ++ ["-s", "elixir", "start_cli", "-extra", @script]
  end

  defp erl do
    exe = if match?({:win32, _}, :os.type()), do: "erl.exe", else: "erl"
    Path.join([to_string(:code.root_dir()), "bin", exe])
  end

  defp quote_arg("|"), do: "|"
  defp quote_arg(arg), do: "'" <> String.replace(arg, "'", "'\\''") <> "'"

  defp parse(lines) do
    Enum.reduce(lines, %{frames: [], reports: %{}, other: []}, fn line, acc ->
      line = String.trim_trailing(line, "\r")

      case line do
        "CHILD " <> rest ->
          [tag, encoded] = String.split(rest, " ", parts: 2)
          term = encoded |> Base.decode64!() |> :erlang.binary_to_term()
          %{acc | reports: Map.put(acc.reports, String.to_atom(tag), term)}

        "{" <> _ = json ->
          %{acc | frames: acc.frames ++ [Jason.decode!(json)]}

        "" ->
          acc

        other ->
          %{acc | other: acc.other ++ [other]}
      end
    end)
  end
end
