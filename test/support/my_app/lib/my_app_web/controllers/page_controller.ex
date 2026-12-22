defmodule MyAppWeb.PageController do
  use MyAppWeb, :controller

  def index(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> render_inertia("Home", %{text: "Hello World"})
  end

  def devtools(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:assigned, "assigned")
    |> assign_prop(:important, inertia_always("stuff"))
    |> render_inertia("Home", %{
      inline: "inline",
      password: "hunter2"
    })
  end

  def devtools_secrets(conn, _params) do
    conn
    |> camelize_props()
    |> assign_prop(:api_key, "key")
    |> assign_prop(:new_password, "hunter2")
    |> assign_prop(:auth, %{user: "Alice", token: inertia_always("secret")})
    |> render_inertia("Home")
  end

  def devtools_large(conn, _params) do
    text(conn, String.duplicate("a", 300_000))
  end

  def non_inertia(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> render(:non_inertia)
  end

  def shared(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:foo, "bar")
    |> assign_prop(:text, "I should be overriden")
    |> render_inertia("Home", %{text: "Hello World"})
  end

  def lazy(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:lazy_1, fn -> "lazy_1" end)
    |> assign_prop(:nested, %{lazy_2: fn -> "lazy_2" end})
    |> render_inertia("Home", %{lazy_3: &lazy_3/0})
  end

  # Each closure tells the test process when it is called. Phoenix.ConnTest
  # runs the request in the test's own process, so `self()` is the test.
  def lazy_closures(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:expensive, fn ->
      send(self(), {:resolved, :expensive})
      "computed"
    end)
    |> assign_prop(:auth, fn ->
      send(self(), {:resolved, :auth})
      %{user: "Alice", plans: inertia_once(fn -> ["basic", "pro"] end)}
    end)
    |> assign_prop(:settings, %{theme: "dark", plans: inertia_once(fn -> ["basic"] end)})
    |> assign_prop(:regular, "value")
    |> render_inertia("Home")
  end

  def nested(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:a, %{b: %{c: "c", d: "d", e: %{f: "f", g: "g", h: %{}}}})
    |> render_inertia("Home")
  end

  def always(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:a, "a")
    |> assign_prop(:b, "b")
    |> assign_prop(:important, inertia_always("stuff"))
    |> render_inertia("Home")
  end

  def tagged_lazy(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:a, inertia_optional(fn -> "a" end))
    |> assign_prop(:b, "b")
    |> render_inertia("Home")
  end

  def changeset_errors(conn, _params) do
    changeset = MyApp.User.changeset(%MyApp.User{}, %{settings: %{}})

    conn
    |> assign(:page_title, "Home")
    |> assign_errors(changeset)
    |> render_inertia("Home")
  end

  def redirect_on_error(conn, _params) do
    changeset = MyApp.User.changeset(%MyApp.User{}, %{settings: %{}})

    conn
    |> assign_errors(changeset)
    |> redirect(to: ~p"/")
  end

  def bad_error_map(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_errors(%{user: %{name: ["is required"]}})
    |> render_inertia("Home")
  end

  def external_redirect(conn, _params) do
    redirect(conn, external: "http://www.example.com/")
  end

  def overridden_flash(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:flash, %{foo: "bar"})
    |> render_inertia("Home")
  end

  def struct_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:now, ~U[2024-07-04 00:00:00Z])
    |> render_inertia("Home")
  end

  def binary_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:content, "’")
    |> render_inertia("Home")
  end

  def merge_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:a, inertia_merge("a"))
    |> assign_prop(:b, inertia_merge("b"))
    |> assign_prop(:c, "c")
    |> render_inertia("Home")
  end

  def deep_merge_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:a, inertia_deep_merge(%{a: %{b: %{c: 1}}}))
    |> assign_prop(:b, inertia_deep_merge([:a, :b]))
    |> assign_prop(:c, inertia_merge("c"))
    |> assign_prop(:d, "d")
    |> render_inertia("Home")
  end

  def deferred_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:a, inertia_defer(fn -> "a" end))
    |> assign_prop(:b, inertia_defer(fn -> "b" end, "dashboard"))
    |> assign_prop(:c, inertia_defer(fn -> "c" end) |> inertia_merge())
    |> assign_prop(:d, "d")
    |> render_inertia("Home")
  end

  def rescued_deferred_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:ok, inertia_defer(fn -> "ok" end, on_error: :ignore))
    |> assign_prop(:boom, inertia_defer(fn -> raise "kaboom" end, on_error: :ignore))
    |> assign_prop(:thrown, inertia_defer(fn -> throw(:nope) end, "other", on_error: :ignore))
    |> assign_prop(:auth, %{
      user: "Alice",
      permissions: inertia_defer(fn -> raise "no perms" end, on_error: :ignore)
    })
    |> render_inertia("Home")
  end

  def nested_rescue_deferred_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :stats,
      inertia_defer(
        fn ->
          %{
            healthy: "ok",
            broken: inertia_defer(fn -> raise "child boom" end, on_error: :ignore)
          }
        end,
        on_error: :ignore
      )
    )
    |> render_inertia("Home")
  end

  def nested_unrescuable_failure_deferred_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :stats,
      inertia_defer(
        fn -> %{healthy: "ok", broken: fn -> raise "lazy boom" end} end,
        on_error: :ignore
      )
    )
    |> render_inertia("Home")
  end

  def unrescued_deferred_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:boom, inertia_defer(fn -> raise "kaboom" end))
    |> render_inertia("Home")
  end

  def encrypted_history(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> encrypt_history()
    |> render_inertia("Home")
  end

  def cleared_history(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> clear_history()
    |> render_inertia("Home")
  end

  def camelized_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:first_name, "Bob")
    |> assign_prop(:items, [%{item_name: "Foo"}])
    |> camelize_props()
    |> render_inertia("Home")
  end

  def camelized_deferred_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:first_name, "Bob")
    |> assign_prop(:deferred_items, inertia_defer(fn -> [%{item_name: "Foo"}] end))
    |> camelize_props()
    |> render_inertia("Home")
  end

  def preserved_case_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(preserve_case(:first_name), "Bob")
    |> assign_prop(:last_name, "Jones")
    |> assign_prop(:profile, %{preserve_case(:birth_year) => "Foo"})
    |> camelize_props()
    |> render_inertia("Home")
  end

  def force_redirect(conn, _params) do
    conn
    |> force_inertia_redirect()
    |> redirect(to: "/")
  end

  def local_ssr(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> render_inertia("Home", ssr: true)
  end

  def local_ssr_disabled(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> render_inertia("Home", ssr: false)
  end

  def local_ssr_nil(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> render_inertia("Home", ssr: nil)
  end

  def big_integer_props(conn, params) do
    preserve =
      case params["preserve"] do
        "true" -> true
        "false" -> false
        _ -> nil
      end

    conn
    |> assign(:page_title, "Home")
    |> put_flash(:info, 9_007_199_254_740_992)
    |> assign_prop(:id, 1_234_567_890_123_456_789)
    |> assign_prop(:negative, -9_007_199_254_740_992)
    |> assign_prop(:max_safe, 9_007_199_254_740_991)
    |> assign_prop(:nested, %{ids: [9_007_199_254_740_992, 1], date: ~D[2026-10-12]})
    |> render_inertia("Home", preserve_big_integers: preserve)
  end

  def script_breakout_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:name, "</script><script>alert(1)</script><!--")
    |> render_inertia("Home")
  end

  def ssr_script_breakout_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:name, "<!--<script>")
    |> render_inertia("Home", ssr: true)
  end

  def ssr_script_nonce(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:ssr_script_nonce, "upstream456")
    |> render_inertia("Home", ssr: true)
  end

  def escaped_title(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:title, ~s(Fish & Chips <"Deluxe">))
    |> render_inertia("Home")
  end

  def update(conn, _params) do
    conn
    |> put_flash(:info, "Updated")
    |> redirect(to: "/")
  end

  def patch(conn, _params) do
    conn
    |> put_flash(:info, "Patched")
    |> redirect(to: "/")
  end

  def delete(conn, _params) do
    conn
    |> put_flash(:info, "Deleted")
    |> redirect(to: "/")
  end

  def once_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:plans, inertia_once(fn -> ["basic", "pro"] end))
    |> assign_prop(:regular, "value")
    |> render_inertia("Home")
  end

  def once_props_fresh(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:plans, inertia_once(fn -> ["basic", "pro"] end, fresh: true))
    |> render_inertia("Home")
  end

  def once_props_with_expiration(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:rates, inertia_once(fn -> [1.0, 1.5] end, until: 3600))
    |> render_inertia("Home")
  end

  def live_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:tasks, inertia_live(fn -> ["Plan"] end, on: "tasks_changed", channel: "user:1"))
    |> assign_prop(
      :counts,
      inertia_live(%{open: 1},
        on: ["tasks_changed", "projects_changed"],
        channel: "user:1",
        throttle: 500
      )
    )
    |> assign_prop(
      :stats,
      inertia_live(inertia_defer(fn -> %{total: 2} end), on: "stats_changed", channel: "stats")
    )
    |> assign_prop(
      :plans,
      inertia_live(inertia_once(fn -> ["basic"] end), on: "plans_changed", channel: "plans")
    )
    |> assign_prop(
      :extra,
      inertia_live(inertia_optional(fn -> "more" end), on: "extra_changed", channel: "user:1")
    )
    |> assign_prop(:regular, "value")
    |> render_inertia("Home")
  end

  def live_props_declared_twice(conn, _params) do
    tasks =
      ["Plan"]
      |> inertia_live(on: ["assigned", "tasks_changed"], channel: "user:1")
      |> inertia_live(on: ["tasks_changed", "tags_changed"], channel: ["user:1", "team:2"])

    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:tasks, tasks)
    |> render_inertia("Home")
  end

  def live_props_from_function(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:tasks, fn -> inertia_live(["Plan"], on: "tasks_changed", channel: "user:1") end)
    |> render_inertia("Home")
  end

  def once_props_with_custom_key(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:member_roles, inertia_once(fn -> ["admin", "user"] end, as: "roles"))
    |> render_inertia("Home")
  end

  def once_props_camelized(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:user_plans, inertia_once(fn -> ["basic", "pro"] end))
    |> camelize_props()
    |> render_inertia("Home")
  end

  def once_props_with_deferred(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:permissions, inertia_once(inertia_defer(fn -> ["read", "write"] end)))
    |> render_inertia("Home")
  end

  def scroll_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :users,
      inertia_scroll(%{
        data: [%{id: 1, name: "Alice"}, %{id: 2, name: "Bob"}],
        meta: %{current_page: 1, next_page: 2, previous_page: nil, page_name: "page"}
      })
    )
    |> assign_prop(:regular, "value")
    |> render_inertia("Home")
  end

  def scroll_props_with_custom_wrapper(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :users,
      inertia_scroll(
        %{
          items: [%{id: 1, name: "Alice"}],
          meta: %{current_page: 1, next_page: 2, previous_page: nil}
        },
        wrapper: "items"
      )
    )
    |> render_inertia("Home")
  end

  def scroll_props_with_custom_page_name(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :users,
      inertia_scroll(
        %{
          data: [%{id: 1}],
          meta: %{current_page: 1}
        },
        page_name: "users_page"
      )
    )
    |> render_inertia("Home")
  end

  def scroll_props_lazy(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :users,
      inertia_scroll(fn ->
        %{
          data: [%{id: 1}],
          meta: %{current_page: 1, next_page: nil, previous_page: nil, page_name: "page"}
        }
      end)
    )
    |> render_inertia("Home")
  end

  def scroll_props_camelized(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :user_list,
      inertia_scroll(%{
        data: [%{id: 1}],
        meta: %{current_page: 1, next_page: 2, previous_page: nil}
      })
    )
    |> camelize_props()
    |> render_inertia("Home")
  end

  def scroll_props_with_custom_metadata(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :users,
      inertia_scroll(
        %{
          entries: [%{id: 1}]
        },
        wrapper: "entries",
        scroll_metadata: fn _data ->
          %{page_name: "p", current_page: 5, next_page: 6, previous_page: 4}
        end
      )
    )
    |> render_inertia("Home")
  end

  def scroll_props_scrivener(conn, _params) do
    page = %Scrivener.Page{
      entries: [%{id: 1, name: "Alice"}, %{id: 2, name: "Bob"}],
      page_number: 2,
      page_size: 2,
      total_entries: 6,
      total_pages: 3
    }

    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:users, inertia_scroll(page))
    |> render_inertia("Home")
  end

  def scroll_props_flop(conn, _params) do
    records = [%{id: 1, name: "Alice"}, %{id: 2, name: "Bob"}]

    meta = %Flop.Meta{
      current_page: 2,
      next_page: 3,
      previous_page: 1,
      page_size: 2,
      total_count: 6,
      total_pages: 3
    }

    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:users, inertia_scroll({records, meta}))
    |> render_inertia("Home")
  end

  def scroll_props_with_transform(conn, _params) do
    records = [%{id: 1, name: "Alice", secret: "x"}, %{id: 2, name: "Bob", secret: "y"}]
    meta = %Flop.Meta{current_page: 1, next_page: 2, previous_page: nil}

    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :users,
      inertia_scroll({records, meta}, transform: fn user -> %{id: user.id} end)
    )
    |> render_inertia("Home")
  end

  def scroll_props_with_meta(conn, _params) do
    records = [%{id: 1, name: "Alice"}, %{id: 2, name: "Bob"}]

    meta = %Flop.Meta{
      current_page: 1,
      next_page: 2,
      previous_page: nil,
      total_count: 6,
      total_pages: 3
    }

    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :users,
      inertia_scroll({records, meta},
        meta: fn {_records, m} -> %{total: m.total_count, pages: m.total_pages} end
      )
    )
    |> render_inertia("Home")
  end

  def scroll_props_invalid_meta(conn, _params) do
    records = [%{id: 1}]
    meta = %Flop.Meta{current_page: 1, next_page: 2, previous_page: nil}

    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:users, inertia_scroll({records, meta}, meta: fn _ -> [total: 6] end))
    |> render_inertia("Home")
  end

  def scroll_props_camelized_wrapper(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :user_list,
      inertia_scroll(
        %{data_items: [%{id: 1}], meta: %{current_page: 1}},
        wrapper: "data_items"
      )
    )
    |> camelize_props()
    |> render_inertia("Home")
  end

  def scroll_props_legacy_transform(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :users,
      inertia_scroll(
        %{
          data: [%{id: 1, secret: "x"}, %{id: 2, secret: "y"}],
          meta: %{current_page: 1, next_page: 2, previous_page: nil}
        },
        transform: fn user -> %{id: user.id} end
      )
    )
    |> render_inertia("Home")
  end

  def scroll_props_flop_cursor_custom_metadata(conn, _params) do
    records = [%{id: 1, name: "Alice"}]
    meta = %Flop.Meta{current_page: nil, start_cursor: "abc", end_cursor: "xyz"}

    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :users,
      inertia_scroll({records, meta},
        scroll_metadata: fn _ -> %{page_name: "after", current_page: "xyz", next_page: "def"} end
      )
    )
    |> render_inertia("Home")
  end

  def scroll_props_invalid_tuple(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:users, inertia_scroll({[%{id: 1}], %{some: "non-paginator"}}))
    |> render_inertia("Home")
  end

  def preserved_fragment(conn, _params) do
    conn |> assign(:page_title, "Home") |> preserve_fragment() |> render_inertia("Home")
  end

  def redirect_with_preserved_fragment(conn, _params) do
    conn |> preserve_fragment() |> redirect(to: ~p"/")
  end

  def shared_props_via_assign(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_shared_prop(:current_user, %{id: 1, name: "Alice"})
    |> assign_prop(:other, "value")
    |> render_inertia("Home")
  end

  def shared_props_via_inline(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> render_inertia("Home", %{current_user: inertia_share(%{id: 1}), other: "value"})
  end

  def shared_props_with_merge(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_shared_prop(:items, inertia_merge(["a", "b"]))
    |> assign_prop(:other, "value")
    |> render_inertia("Home")
  end

  def shared_props_with_defer(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_shared_prop(:items, inertia_defer(fn -> ["a", "b"] end))
    |> assign_prop(:other, "value")
    |> render_inertia("Home")
  end

  def shared_props_camelized(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_shared_prop(:current_user, %{id: 1})
    |> assign_prop(:other_thing, "value")
    |> camelize_props()
    |> render_inertia("Home")
  end

  def shared_props_empty(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:other, "value")
    |> render_inertia("Home")
  end

  # Nested prop test actions

  def nested_optional(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:auth, fn ->
      %{
        user: "Alice",
        token: inertia_optional(fn -> "secret-token" end)
      }
    end)
    |> render_inertia("Home")
  end

  def nested_defer(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:auth, fn ->
      %{
        user: "Alice",
        permissions: inertia_defer(fn -> ["read", "write"] end)
      }
    end)
    |> render_inertia("Home")
  end

  def nested_merge(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:feed, fn ->
      %{
        posts: inertia_merge(["post1", "post2"]),
        meta: "info"
      }
    end)
    |> render_inertia("Home")
  end

  def nested_deep_merge(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:feed, fn ->
      %{
        posts: inertia_deep_merge(%{items: [1, 2]}),
        meta: "info"
      }
    end)
    |> render_inertia("Home")
  end

  def nested_always(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:auth, fn ->
      %{
        user: "Alice",
        role: inertia_always("admin")
      }
    end)
    |> assign_prop(:other, "value")
    |> render_inertia("Home")
  end

  def nested_partial_dot_path(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:auth, fn ->
      %{
        user: "Alice",
        permissions: ["read", "write"],
        token: "secret"
      }
    end)
    |> assign_prop(:other, "value")
    |> render_inertia("Home")
  end

  def nested_parent_resolved(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:auth, fn ->
      %{
        user: "Alice",
        token: "secret"
      }
    end)
    |> assign_prop(:other, "value")
    |> render_inertia("Home")
  end

  def nested_two_level_unwrap(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:stats, fn -> inertia_defer(fn -> "data" end) |> inertia_merge() end)
    |> render_inertia("Home")
  end

  def nested_once(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:auth, fn ->
      %{
        user: "Alice",
        plans: inertia_once(fn -> ["basic", "pro"] end)
      }
    end)
    |> assign_prop(:regular, "value")
    |> render_inertia("Home")
  end

  def nested_camelized(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:user_profile, fn ->
      %{
        full_name: "Alice",
        access_level: inertia_defer(fn -> "admin" end)
      }
    end)
    |> camelize_props()
    |> render_inertia("Home")
  end

  def nested_scroll(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:feed, fn ->
      %{
        posts:
          inertia_scroll(%{
            data: [%{id: 1}],
            meta: %{current_page: 1, next_page: 2, previous_page: nil, page_name: "page"}
          }),
        title: "My Feed"
      }
    end)
    |> render_inertia("Home")
  end

  def nested_plain_map_partial(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:auth, %{user: "Alice", token: "secret"})
    |> assign_prop(:other, "value")
    |> render_inertia("Home")
  end

  # clearHistory across redirect
  def redirect_with_clear_history(conn, _params) do
    conn |> clear_history() |> redirect(to: ~p"/")
  end

  # Hash fragment redirect
  def redirect_with_fragment(conn, _params) do
    redirect(conn, to: "/page#section")
  end

  # Empty response
  def empty_response(conn, _params) do
    send_resp(conn, 200, "")
  end

  # Prepend merge
  def prepend_props(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:a, inertia_prepend("a"))
    |> assign_prop(:b, inertia_merge("b"))
    |> assign_prop(:c, "c")
    |> render_inertia("Home")
  end

  # matchPropsOn
  def match_props_on(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(:users, inertia_merge([%{id: 1}], match_on: "id"))
    |> assign_prop(:items, inertia_prepend([%{id: 2}], match_on: "id"))
    |> assign_prop(:data, inertia_deep_merge(%{a: 1}, match_on: "key"))
    |> assign_prop(:posts, inertia_merge([%{id: 1}], match_on: ["id", "slug"]))
    |> render_inertia("Home")
  end

  # Scroll prop with reset
  def scroll_props_with_reset(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :users,
      inertia_scroll(%{
        data: [%{id: 1}],
        meta: %{current_page: 1, next_page: 2, previous_page: nil, page_name: "page"}
      })
    )
    |> render_inertia("Home")
  end

  # SSR path exclusion test
  def ssr_excluded(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> render_inertia("Home", ssr: true)
  end

  # Scroll props with prepend merge intent
  def scroll_props_prepend(conn, _params) do
    conn
    |> assign(:page_title, "Home")
    |> assign_prop(
      :users,
      inertia_scroll(%{
        data: [%{id: 1}],
        meta: %{current_page: 1, next_page: 2, previous_page: nil, page_name: "page"}
      })
    )
    |> render_inertia("Home")
  end

  defp lazy_3 do
    "lazy_3"
  end
end
