defmodule Mix.Tasks.Raxol.Release.CheckTest do
  use ExUnit.Case, async: false
  @moduletag :capture_log

  import ExUnit.CaptureIO

  alias Raxol.Release.InventoryCheck

  setup do
    Mix.Task.reenable("raxol.release.check")
    :ok
  end

  test "metadata-only package selection passes without running Hex builds" do
    output =
      capture_io(fn ->
        Mix.Tasks.Raxol.Release.Check.run([
          "--metadata-only",
          "--only",
          "raxol_core"
        ])
      end)

    assert output =~ "cryptography inventory check passed"
    assert output =~ "package release check: 1 package(s)"
    # Matched loosely on purpose: pinning the version here turns every
    # raxol_core release into an unrelated test failure.
    assert output =~ ~r/\[ok\] raxol_core \d+\.\d+\.\d+ metadata/
    assert output =~ "package release check passed"
  end

  test "rejects invalid changes to the release inventory" do
    manifest = File.read!("docs/core/cryptography-inventory.md")
    [ssh] = Regex.run(~r/^\| ssh \|.*$/m, manifest)

    for {modified, expected} <- [
          {"", "unsupported inventory heading or version"},
          {String.replace(manifest, "inventory v1", "inventory v2"),
           "unsupported inventory heading or version"},
          {String.replace(manifest, ssh <> "\n", ""), "missing entries: ssh"},
          {manifest <> ssh <> "\n", "duplicate inventory entry: ssh"},
          {String.replace(
             manifest,
             "Configured. Pinned Fly configuration",
             "Deployed. Pinned Fly configuration"
           ), "ssh: invalid deployment evidence status"},
          {String.replace(manifest, ~r"/blob/[0-9a-f]{40}/", "/blob/main/"),
           "ssh: expected pinned source links with ordered line ranges"},
          {String.replace(manifest, "#L608-L650", "#L650-L608"),
           "ssh: expected pinned source links with ordered line ranges"}
        ] do
      assert InventoryCheck.validate(modified) == {:error, expected}
    end
  end

  test "validates one rendered inventory table" do
    manifest = File.read!("docs/core/cryptography-inventory.md")
    [ssh] = Regex.run(~r/^\| ssh \|.*$/m, manifest)

    assert :ok = InventoryCheck.validate(manifest)
    assert :ok = InventoryCheck.validate(String.replace(manifest, "\n", "\r\n"))

    for modified <- [
          String.replace(manifest, ssh, "\nA paragraph.\n\n" <> ssh),
          String.replace(manifest, ssh, "\n" <> ssh),
          String.replace(manifest, ssh, "    " <> ssh),
          String.replace(manifest, "| ID |", "    | ID |"),
          String.replace(manifest, "| ID |", "```markdown\n| ID |") <> "```\n",
          String.replace(manifest, "| ID |", ssh <> "\n\n| ID |"),
          manifest <> "\n    " <> ssh <> "\n",
          manifest <> "\n" <> ssh <> "\n"
        ] do
      assert {:error,
              "expected one contiguous inventory table after the introduction"} =
               InventoryCheck.validate(modified)
    end
  end

  test "rejects an escaped cell delimiter" do
    manifest = File.read!("docs/core/cryptography-inventory.md")
    delimiter = "unverified. | [Daemon startup]"
    assert manifest =~ delimiter

    escaped =
      String.replace(manifest, delimiter, "unverified. \\| [Daemon startup]")

    assert {:error, "escaped pipes are unsupported in inventory rows"} =
             InventoryCheck.validate(escaped)
  end

  test "unknown packages fail before any build" do
    capture_io(:stderr, fn ->
      assert_raise Mix.Error, ~r/package release check failed/, fn ->
        capture_io(fn ->
          Mix.Tasks.Raxol.Release.Check.run([
            "--metadata-only",
            "--only",
            "not_a_package"
          ])
        end)
      end
    end)
  end

  test "rejects an unknown switch instead of ignoring it" do
    assert_raise Mix.Error, ~r/invalid option/, fn ->
      Mix.Tasks.Raxol.Release.Check.run(["--publish"])
    end
  end

  # The documented publish workflow is `HEX_BUILD=1 mix hex.publish`, so reaching
  # for `HEX_BUILD=1 mix raxol.release.check` is the natural mistake. Left alone
  # it takes raxol_core off the code path and dies inside Boundary.Path with an
  # error that names nothing relevant.
  test "refuses to run under an ambient HEX_BUILD" do
    previous = System.get_env("HEX_BUILD")
    System.put_env("HEX_BUILD", "1")

    on_exit(fn ->
      if previous,
        do: System.put_env("HEX_BUILD", previous),
        else: System.delete_env("HEX_BUILD")
    end)

    assert_raise Mix.Error, ~r/HEX_BUILD is set in this environment/, fn ->
      Mix.Tasks.Raxol.Release.Check.run(["--metadata-only"])
    end
  end
end
