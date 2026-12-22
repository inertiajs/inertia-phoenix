defmodule ReactWeb.CounterChannel do
  use ReactWeb, :channel

  alias React.Counters

  # These counters are public. Authorize joins here before sharing private data.
  @impl true
  def join("counters", _params, socket), do: {:ok, socket}

  @impl true
  def handle_in("increment", %{"counter" => "reloads"}, socket) do
    Counters.increment("reloads", fn _count ->
      broadcast!(socket, "reloads_changed", %{})
    end)

    {:reply, :ok, socket}
  end

  def handle_in("increment", %{"counter" => "values"}, socket) do
    Counters.increment("values", fn count ->
      broadcast!(socket, "values_changed", Inertia.Live.broadcast_props(%{values: count}))
    end)

    {:reply, :ok, socket}
  end

  def handle_in("increment", _unknown, socket), do: {:reply, :error, socket}
end
