defmodule Raxol.Core.Metrics.TableNamesTest do
  @moduledoc """
  The core metrics collector and the terminal's metrics server each keep
  tables of their own in one node, whichever starts first.
  """
  use ExUnit.Case, async: false

  alias Raxol.Core.Metrics.MetricsCollector
  alias Raxol.Terminal.Metrics.MetricsServer

  test "the terminal and the core collector keep separate tables of their own types" do
    MetricsServer.init()
    start_supervised!({MetricsCollector, name: MetricsCollector})

    assert :ets.info(:raxol_terminal_metrics, :type) == :set
    assert :ets.info(:raxol_terminal_histograms, :type) == :bag
    assert :ets.info(:raxol_terminal_metric_errors, :type) == :ordered_set
    assert :ets.info(:raxol_metrics, :type) == :ordered_set

    name = :"table_names_#{System.unique_integer([:positive])}"

    MetricsServer.increment(name, %{})
    MetricsCollector.record_metric(name, :performance, 3)

    assert MetricsServer.get_counter(name, %{}) == 1
    assert [%{value: 3}] = MetricsCollector.get_metric(name, :performance)
  end
end
