defmodule Raxol.MCP.Transport.Stdio.InputGuardTest do
  # The guard itself is exercised in a VM of its own (stdio_stdin_test.exs),
  # since installing it re-points group leaders VM-wide. This is the one
  # premise that can be checked in place.
  use ExUnit.Case, async: true

  alias Raxol.MCP.Transport.Stdio.InputGuard

  test "user and standard_error answer an unknown request differently on this OTP" do
    # The guard tells a master that relays to user from one that relays to
    # standard_error by these answers. Were they equal, it would move no
    # master's processes (and warn); this test is what notices the day a new
    # OTP makes them equal.
    %{user: user, standard_error: stderr} = InputGuard.relay_answers()

    assert user not in [:timeout, :none]
    assert stderr not in [:timeout, :none]
    assert user != stderr
  end
end
