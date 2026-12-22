defmodule React.Counters do
  @moduledoc "Shared, in-memory counts for the live props demo."
  use Agent

  def start_link(_opts) do
    Agent.start_link(fn -> %{"reloads" => 0, "values" => 0} end, name: __MODULE__)
  end

  def get(key), do: Agent.get(__MODULE__, &Map.fetch!(&1, key))

  # Publish from the same process so simultaneous clicks can't broadcast stale counts last.
  def increment(key, publish) do
    Agent.update(__MODULE__, fn counts ->
      next = Map.fetch!(counts, key) + 1
      publish.(next)
      Map.put(counts, key, next)
    end)
  end
end
