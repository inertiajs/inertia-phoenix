defmodule Inertia.Live do
  @moduledoc """
  Helpers for the payloads that drive live props (see
  `Inertia.Controller.inertia_live/2`).

  An event pushed on a channel a live prop listens to makes the client reload
  that prop. The payload can also carry the new value, which spares the
  reload, and the id of the connection that caused the change, which that
  connection then ignores. Both go under the `"__inertia"` key, which these
  functions build:

      payload =
        %{"id" => order.id}
        |> Map.merge(Inertia.Live.broadcast_props(%{status: order.status}))
        |> Inertia.Live.to_others(Inertia.Live.socket_id(conn))

      MyAppWeb.Endpoint.broadcast("store:\#{store.id}", "order_updated", payload)

  The payload uses string keys, so that `"__inertia"` is one key whichever of
  these functions put it there.
  """

  @envelope "__inertia"

  @doc """
  Builds the part of a payload that delivers props by value. A client that
  listens for the event with any of these props applies the value instead of
  reloading it. Props it does not listen for are ignored.

  Keys are literal. Use the exact path from `liveProps` or the client will
  reload that prop instead. With `camelize_props`, supply camelized paths and
  nested keys yourself. The client takes a matching value as-is.

  Pass JSON-ready values or zero-arity functions, not controller prop wrappers.
  Functions in maps and lists are called recursively.

      iex> Inertia.Live.broadcast_props(%{"order.lineItems" => [%{unitPrice: 125}]})
      %{"__inertia" => %{"props" => %{"order.lineItems" => [%{unitPrice: 125}]}}}

      iex> Inertia.Live.broadcast_props(%{status: "paid", total: fn -> 125 end})
      %{"__inertia" => %{"props" => %{status: "paid", total: 125}}}
  """
  @doc since: "3.4.0"
  @spec broadcast_props(map()) :: map()
  def broadcast_props(props) when is_map(props) do
    %{@envelope => %{"props" => resolve(props)}}
  end

  @doc """
  Marks the payload as caused by the connection `socket_id`, which ignores
  it: it already shows the change. Returns the payload unchanged for a `nil`
  id, such as a change made outside a request.

      iex> Inertia.Live.to_others(%{"id" => 1}, "abc")
      %{"id" => 1, "__inertia" => %{"socketId" => "abc"}}

      iex> Inertia.Live.to_others(%{"id" => 1}, nil)
      %{"id" => 1}
  """
  @doc since: "3.4.0"
  @spec to_others(map(), String.t() | nil) :: map()
  def to_others(payload, nil) when is_map(payload), do: payload

  def to_others(payload, socket_id) when is_map(payload) and is_binary(socket_id) do
    Map.update(
      payload,
      @envelope,
      %{"socketId" => socket_id},
      &Map.put(&1, "socketId", socket_id)
    )
  end

  @doc """
  The id the client sent in the `X-Socket-Id` header: the connection its
  transport reports through `socketId`. `nil` when there is none.
  """
  @doc since: "3.4.0"
  @spec socket_id(Plug.Conn.t()) :: String.t() | nil
  def socket_id(%Plug.Conn{} = conn) do
    case Plug.Conn.get_req_header(conn, "x-socket-id") do
      [id | _] when id != "" -> id
      _ -> nil
    end
  end

  defp resolve(fun) when is_function(fun, 0), do: resolve(fun.())

  defp resolve(map) when is_map(map) and not is_struct(map),
    do: Map.new(map, fn {key, value} -> {key, resolve(value)} end)

  defp resolve(list) when is_list(list), do: Enum.map(list, &resolve/1)
  defp resolve(value), do: value
end
