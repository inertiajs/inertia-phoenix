defmodule ReactWeb.PageController do
  use ReactWeb, :controller

  def home(conn, _params) do
    conn
    |> assign_prop(:name, "React")
    |> render_inertia("Home")
  end

  def about(conn, _params) do
    conn
    |> assign_prop(:framework, "React")
    |> render_inertia("About")
  end

  def live_props(conn, _params) do
    conn
    |> assign_prop(
      :reloads,
      inertia_live(fn -> React.Counters.get("reloads") end,
        on: "reloads_changed",
        channel: "counters"
      )
    )
    |> assign_prop(
      :values,
      inertia_live(fn -> React.Counters.get("values") end,
        on: "values_changed",
        channel: "counters"
      )
    )
    |> render_inertia("LiveProps")
  end
end
