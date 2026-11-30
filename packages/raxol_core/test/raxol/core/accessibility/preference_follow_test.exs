defmodule Raxol.Core.Accessibility.PreferenceFollowTest do
  @moduledoc """
  The AccessibilityServer follows accessibility changes made in its
  UserPreferences process, starts from the choices saved there, and does not
  take its own writes back as new changes.
  """
  use ExUnit.Case, async: false

  alias Raxol.Core.Accessibility
  alias Raxol.Core.Accessibility.AccessibilityServer
  alias Raxol.Core.AccessibilityTestHelper, as: Helper
  alias Raxol.Core.Events.EventManager
  alias Raxol.Core.UserPreferences

  setup do
    prefs_name = :"user_prefs_follow_#{System.unique_integer([:positive])}"
    # Nothing to restore afterwards. The helper's `Accessibility.enable/2`
    # starts the named AccessibilityServer linked to this test process, and
    # the UserPreferences under the test, so both stop when the test exits,
    # before any on_exit callback runs; the next test starts its own.
    {:ok, context} = Helper.setup_test_preferences_with_events(prefs_name)
    context
  end

  # The server dispatches `:accessibility_preference_changed` from the
  # callback that applied the change, so once the test has the event, every
  # later message to the server is handled after that change.
  defp await_server_applied(key, value) do
    assert_receive {:event, :accessibility_preference_changed, %{^key => ^value}}, 5_000
  end

  defp drain(type, key) do
    receive do
      {:event, ^type, %{^key => _} = data} -> [data | drain(type, key)]
      {:event, ^type, %{key: [:accessibility, ^key]} = data} -> [data | drain(type, key)]
    after
      0 -> []
    end
  end

  test "screen_reader set to false in UserPreferences stops focus announcements",
       %{pref_pid: pref_pid} do
    {:ok, _ref} = EventManager.subscribe([:accessibility_preference_changed])

    Accessibility.register_element_metadata("follow_button", %{label: "Follow Button"})
    Accessibility.clear_announcements()

    focus = fn ->
      Accessibility.handle_focus_change_event({:focus_change, nil, "follow_button"})
    end

    focus.()
    assert Accessibility.get_next_announcement(pref_pid) == "Follow Button"

    :ok = UserPreferences.set(Helper.pref_key(:screen_reader), false, pref_pid)
    await_server_applied(:screen_reader, false)

    focus.()
    assert Accessibility.get_next_announcement(pref_pid) == nil
  end

  test "every synced key follows UserPreferences", %{pref_pid: pref_pid} do
    {:ok, _ref} = EventManager.subscribe([:accessibility_preference_changed])
    defaults = AccessibilityServer.get_preferences()

    for key <- Accessibility.PreferenceManager.sync_keys() do
      value = not Map.fetch!(defaults, key)
      :ok = UserPreferences.set(Helper.pref_key(key), value, pref_pid)
      await_server_applied(key, value)
      assert Map.fetch!(AccessibilityServer.get_preferences(), key) == value

      :ok = UserPreferences.set(Helper.pref_key(key), not value, pref_pid)
      await_server_applied(key, not value)
    end
  end

  test "a map set at the parent path is followed key by key", %{pref_pid: pref_pid} do
    {:ok, _ref} = EventManager.subscribe([:accessibility_preference_changed])

    accessibility = UserPreferences.get([:accessibility], pref_pid)

    :ok =
      UserPreferences.set(
        [:accessibility],
        %{accessibility | screen_reader: false, high_contrast: true},
        pref_pid
      )

    await_server_applied(:screen_reader, false)
    await_server_applied(:high_contrast, true)
    refute AccessibilityServer.screen_reader?()
  end

  test "a choice saved in UserPreferences survives enable" do
    prefs = start_supervised!({UserPreferences, [test_mode?: true]}, id: :saved_prefs)
    :ok = UserPreferences.set(Helper.pref_key(:screen_reader), false, prefs)

    server =
      start_supervised!(
        {AccessibilityServer, [name: :"a11y_saved_#{System.unique_integer([:positive])}"]},
        id: :saved_server
      )

    :ok = AccessibilityServer.enable(server, [], prefs)

    refute AccessibilityServer.screen_reader?(server)
    assert UserPreferences.get(Helper.pref_key(:screen_reader), prefs) == false

    # An option passed to enable still overrides the saved choice.
    :ok = AccessibilityServer.enable(server, [screen_reader: true], prefs)
    assert AccessibilityServer.screen_reader?(server)
  end

  test "a change the server makes is announced once and not taken back as new",
       %{pref_pid: pref_pid} do
    {:ok, _ref} =
      EventManager.subscribe([:preference_changed, :accessibility_preference_changed])

    # The server writes screen_reader to UserPreferences, which announces it.
    Accessibility.set_screen_reader(false)

    # A later, different change made in UserPreferences travels the same
    # path (UserPreferences -> EventManager -> server -> EventManager -> this
    # process) behind the first one's echo, so once it is here, anything the
    # echo caused is already in this mailbox.
    :ok = UserPreferences.set(Helper.pref_key(:high_contrast), true, pref_pid)
    await_server_applied(:high_contrast, true)

    assert [_one] = drain(:accessibility_preference_changed, :screen_reader)
    assert [_one] = drain(:preference_changed, :screen_reader)
  end
end
