defmodule ReactWeb.PageControllerTest do
  use ReactWeb.ConnCase

  import Inertia.Testing

  test "GET / renders the Home page", %{conn: conn} do
    conn = get(conn, ~p"/")

    assert inertia_component(conn) == "Home"
    assert %{name: "React"} = inertia_props(conn)
  end

  test "GET /about renders the About page", %{conn: conn} do
    conn = get(conn, ~p"/about")

    assert inertia_component(conn) == "About"
    assert %{framework: "React"} = inertia_props(conn)
  end

  test "live counters subscribe to separate events on one channel", %{conn: conn} do
    conn = get(conn, ~p"/live-props")

    assert inertia_component(conn) == "LiveProps"
    assert %{reloads: reloads, values: values} = inertia_props(conn)
    assert is_integer(reloads) and is_integer(values)

    for key <- ["reloads", "values"] do
      assert inertia_live_props(conn)[key]["listeners"] == [
               %{
                 "channel" => %{"name" => "counters", "type" => "public"},
                 "events" => ["#{key}_changed"]
               }
             ]
    end
  end
end
