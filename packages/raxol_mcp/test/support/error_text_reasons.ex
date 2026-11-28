defmodule Raxol.MCP.TestSupport.ErrorTextReasons do
  @moduledoc """
  Error reasons for `Raxol.MCP.ErrorText` tests, one per way an
  implementation can behave.

  They live in `test/support`, which is compiled before protocols are
  consolidated, because an implementation defined in a test file is not seen
  by a consolidated protocol.
  """

  defmodule Plain do
    @moduledoc "A struct reason with no `ErrorText` implementation."
    defstruct [:code]
  end

  defmodule Supplied do
    @moduledoc "Supplies its JSON as the error text."
    defstruct [:code]

    defimpl Raxol.MCP.ErrorText do
      def text(%{code: code}), do: Jason.encode!(%{"code" => code})
    end
  end

  defmodule Raising do
    @moduledoc "An implementation that raises."
    defstruct [:code]

    defimpl Raxol.MCP.ErrorText do
      def text(_reason), do: raise(ArgumentError, "secret upstream bytes")
    end
  end

  defmodule Exiting do
    @moduledoc "An implementation that exits."
    defstruct [:code]

    defimpl Raxol.MCP.ErrorText do
      def text(_reason), do: exit(:secret_upstream_exit)
    end
  end

  defmodule Throwing do
    @moduledoc "An implementation that throws."
    defstruct [:code]

    defimpl Raxol.MCP.ErrorText do
      def text(_reason), do: throw(:secret_upstream_throw)
    end
  end

  defmodule WithUpstream do
    @moduledoc """
    Keeps the raw upstream answer for the classifier and renders only `code`
    and `detail`, so `Jason.encode!/1` raises on a `detail` that is not UTF-8.
    """
    defstruct [:code, :detail, :upstream]

    defimpl Raxol.MCP.ErrorText do
      def text(%{code: code, detail: detail}),
        do: Jason.encode!(%{"code" => code, "detail" => detail})
    end
  end

  defmodule NonBinary do
    @moduledoc "An implementation that returns a map, not a binary."
    defstruct [:code]

    defimpl Raxol.MCP.ErrorText do
      def text(%{code: code}), do: %{code: code}
    end
  end

  defmodule InvalidUtf8 do
    @moduledoc "An implementation that returns a binary that is not UTF-8."
    defstruct [:code]

    defimpl Raxol.MCP.ErrorText do
      def text(_reason), do: <<0xFF, 0xFE>>
    end
  end

  # An implementation for a built-in type. The server asks only structs, so
  # this must change no tuple reason's text, the registry's
  # `{:callback_raised, module}` included.
  defimpl Raxol.MCP.ErrorText, for: Tuple do
    def text(_reason), do: "a tuple implementation must never be consulted"
  end

  defmodule SuppliedException do
    @moduledoc """
    An exception that supplies text. A callback that RAISES it must still
    answer the registry's fixed `{:callback_raised, module}` text.
    """
    defexception [:message]

    defimpl Raxol.MCP.ErrorText do
      def text(%{message: message}), do: message
    end
  end
end
