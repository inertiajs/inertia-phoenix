defmodule ReactWeb.DemoSocket do
  use Phoenix.Socket

  channel "counters", ReactWeb.CounterChannel

  @impl true
  def connect(_params, socket, _connect_info), do: {:ok, socket}

  @impl true
  def id(_socket), do: nil
end
