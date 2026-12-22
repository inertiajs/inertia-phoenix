defmodule ReactWeb.CounterChannelTest do
  use ExUnit.Case
  import Phoenix.ChannelTest

  @endpoint ReactWeb.Endpoint

  test "increments broadcast either a reload signal or the new count" do
    {:ok, socket} = connect(ReactWeb.DemoSocket, %{})
    {:ok, _, socket} = subscribe_and_join(socket, "counters")
    reloads = React.Counters.get("reloads")
    values = React.Counters.get("values")

    push(socket, "increment", %{"counter" => "reloads"})
    assert_broadcast "reloads_changed", payload
    assert payload == %{}
    assert React.Counters.get("reloads") == reloads + 1

    push(socket, "increment", %{"counter" => "values"})
    assert_broadcast "values_changed", payload
    assert payload == %{"__inertia" => %{"props" => %{values: values + 1}}}
    assert React.Counters.get("values") == values + 1
  end
end
