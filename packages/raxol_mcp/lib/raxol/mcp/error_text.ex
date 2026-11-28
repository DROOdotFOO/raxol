defprotocol Raxol.MCP.ErrorText do
  @moduledoc """
  The text of a tool's error result, supplied by the error itself.

  `Raxol.MCP.Server` answers a tool callback's `{:error, reason}` with an
  `isError: true` result whose text is `"Error: " <> inspect(reason)`. A
  struct that implements this protocol supplies that text instead, exactly as
  `text/1` returns it, with no prefix:

      defmodule MyTool.Error do
        defstruct [:code, :detail]

        defimpl Raxol.MCP.ErrorText do
          def text(error), do: Jason.encode!(%{code: error.code})
        end
      end

      # A callback returning {:error, %MyTool.Error{code: "not_found"}}
      # answers: %{content: [%{type: "text", text: ~s({"code":"not_found"})}],
      #           isError: true}

  The reason itself is unchanged: `Raxol.MCP.Registry` still hands the struct
  to the tool's `:fault?` classifier, so the classifier and the text are
  decided from the same value.

  ## What is consulted

  Only a struct is asked. Plain terms (atoms, tuples, binaries, maps) always
  render as `"Error: " <> inspect(reason)`, so an implementation for a
  built-in type changes nothing. That keeps the reasons the registry and the
  server answer themselves (`{:callback_raised, module}`, `:circuit_open`,
  `:callback_timeout`) on their fixed text: a raised exception's message is
  never rendered, whatever implements this protocol.

  ## Whose text it is

  The text reaches the model verbatim. Text an implementation returns is the
  tool's own responsibility, as anything it puts in an `{:ok, result}` is; do
  not interpolate upstream bytes into it.

  ## When an implementation fails

  `text/1` must return a valid UTF-8 binary. One that raises, exits, throws,
  or returns anything else is logged and the result falls back to
  `"Error: " <> inspect(reason)`. The call runs in the tool call's worker,
  under the same `:callback_timeout_ms` as the callback.
  """

  @doc "The exact text of the error result this reason answers."
  @spec text(t()) :: String.t()
  def text(reason)
end
