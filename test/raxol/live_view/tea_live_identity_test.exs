defmodule Raxol.LiveView.TEALiveIdentityTest do
  use ExUnit.Case, async: false
  @moduletag :capture_log

  alias Raxol.LiveView.TEALive

  defmodule OperatorApp do
    use Raxol.Core.Runtime.Application

    @impl true
    def init(context), do: %{options: context.options}

    @impl true
    def update(%Raxol.Core.Events.Event{type: :key}, model) do
      send(Process.whereis(:liveview_identity_test), {:answer, model.options})
      {model, []}
    end

    @impl true
    def view(model), do: text(model.options[:authenticated_user] || "read-only")

    @impl true
    def subscribe(_model), do: []
  end

  setup do
    Process.register(self(), :liveview_identity_test)

    unless Process.whereis(Raxol.PubSub),
      do: start_supervised!({Phoenix.PubSub, name: Raxol.PubSub})

    :ok
  end

  test "only the opted-in server session names the operator, never URL params" do
    socket =
      mount(
        %{"user_id" => "mallory"},
        %{"user_id" => "alice", "token" => "private"},
        authenticated_user_key: "user_id"
      )

    TEALive.handle_event(
      "keydown",
      %{"key" => "a", "user_id" => "mallory"},
      socket
    )

    assert_receive {:answer, options}, 1_000
    assert options[:authenticated_user] == "alice"

    assert Enum.sort(Keyword.keys(options)) ==
             [
               :app_module,
               :authenticated_user,
               :environment,
               :height,
               :liveview_topic,
               :width
             ]

    stop(socket)
  end

  test "a session without explicit opt-in cannot grant an operator" do
    socket = mount(%{}, %{"user_id" => "alice"}, [])
    TEALive.handle_event("keydown", %{"key" => "a"}, socket)
    assert_receive {:answer, options}, 1_000
    refute Keyword.has_key?(options, :authenticated_user)
    stop(socket)
  end

  test "missing and malformed authenticated identities remain read-only" do
    for session <- [
          %{},
          %{"user_id" => nil},
          %{"user_id" => ""},
          %{"user_id" => 123},
          %{"user_id" => %{"id" => "alice"}},
          %{"user_id" => "alice\nadmin"},
          %{"user_id" => <<255>>},
          %{"user_id" => String.duplicate("a", 129)}
        ] do
      socket =
        mount(%{"user_id" => "alice"}, session,
          authenticated_user_key: "user_id"
        )

      TEALive.handle_event("keydown", %{"key" => "a"}, socket)
      assert_receive {:answer, options}, 1_000
      refute Keyword.has_key?(options, :authenticated_user)
      stop(socket)
    end
  end

  defp mount(params, session, opts) do
    socket = %Phoenix.LiveView.Socket{
      transport_pid: self(),
      assigns: %{__changed__: %{}}
    }

    {:ok, socket} =
      TEALive.mount(
        params,
        session,
        socket,
        Keyword.put(opts, :app_module, OperatorApp)
      )

    socket
  end

  defp stop(socket), do: GenServer.stop(socket.assigns.lifecycle_pid)
end
