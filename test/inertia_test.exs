defmodule InertiaTest do
  use MyAppWeb.ConnCase
  use Phoenix.Component

  import Plug.Conn
  import ExUnit.CaptureLog

  @current_version "db137d38dc4b6ee57d5eedcf0182de8a"

  setup do
    # Disable SSR by default, selectively enable it when testing
    Application.put_env(:inertia, :ssr, false)
    # Reset history config that may be leaked by install tests
    Application.delete_env(:inertia, :history)
    :ok
  end

  test "checking if a response is Inertia-rendered", %{conn: conn} do
    conn = get(conn, "/")
    assert Inertia.Controller.inertia_response?(conn)

    conn = conn |> recycle() |> get("/non_inertia")
    refute Inertia.Controller.inertia_response?(conn)
  end

  test "reading the rendered component", %{conn: conn} do
    conn = get(conn, "/")
    assert Inertia.Controller.inertia_component(conn) == "Home"

    conn = conn |> recycle() |> get("/non_inertia")
    assert Inertia.Controller.inertia_component(conn) == nil
  end

  test "checking if a request is a partial reload", %{conn: conn} do
    conn = get(conn, "/")
    refute Inertia.Controller.inertia_partial_reload?(conn)
    refute Inertia.Controller.inertia_partial_reload?(conn, "Home")

    conn =
      conn
      |> recycle()
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-partial-component", "Home")
      |> put_req_header("x-inertia-partial-data", "b")
      |> get(~p"/always")

    assert Inertia.Controller.inertia_partial_reload?(conn)
    assert Inertia.Controller.inertia_partial_reload?(conn, "Home")
    refute Inertia.Controller.inertia_partial_reload?(conn, "Users/Index")
  end

  test "checking if a request is a prefetch", %{conn: conn} do
    conn = get(conn, "/")
    refute Inertia.Controller.inertia_prefetch?(conn)

    conn =
      conn
      |> recycle()
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("purpose", "prefetch")
      |> get(~p"/")

    assert Inertia.Controller.inertia_prefetch?(conn)
  end

  test "renders JSON response with x-inertia header", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/")

    assert %{
             "component" => "Home",
             "props" => %{"text" => "Hello World", "errors" => %{}},
             "flash" => %{},
             "url" => "/",
             "version" => @current_version
           } = json_response(conn, 200)

    assert get_resp_header(conn, "x-inertia") == ["true"]
  end

  test "merges shared data", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/shared")

    assert %{
             "component" => "Home",
             "props" => %{
               "text" => "Hello World",
               "foo" => "bar",
               "errors" => %{}
             },
             "flash" => %{},
             "url" => "/shared",
             "version" => @current_version
           } = json_response(conn, 200)
  end

  test "renders HTML without x-inertia", %{conn: conn} do
    conn =
      conn
      |> get(~p"/")

    body = html_response(conn, 200)

    assert body =~ ~s("component":"Home")
    assert body =~ ~s("version":"db137d38dc4b6ee57d5eedcf0182de8a")
  end

  test "tags the <title> tag with inertia", %{conn: conn} do
    conn =
      conn
      |> get(~p"/")

    body = html_response(conn, 200)

    assert body =~ "<title data-inertia>"
  end

  test "sets the nonce on the page script tag when configured", %{conn: conn} do
    Application.put_env(:inertia, :csp_nonce_assign_key, :csp_nonce)
    on_exit(fn -> Application.delete_env(:inertia, :csp_nonce_assign_key) end)

    conn =
      conn
      |> Plug.Conn.assign(:csp_nonce, "abc123")
      |> get(~p"/")

    body = html_response(conn, 200)

    assert body =~ ~s(<script data-page="app" type="application/json" nonce="abc123">)
  end

  test "escapes < in the page data so props cannot end the script tag", %{conn: conn} do
    conn = get(conn, ~p"/script_breakout_props")
    body = html_response(conn, 200)

    refute body =~ "</script><script>alert(1)"
    refute body =~ "<!--"
    assert body =~ ~S|"name":"\u003c/script>\u003cscript>alert(1)\u003c/script>\u003c!--"|

    [json] =
      Regex.run(~r/<script data-page="app"[^>]*>(.*?)<\/script>/s, body, capture: :all_but_first)

    assert %{"props" => %{"name" => "</script><script>alert(1)</script><!--"}} =
             Jason.decode!(json)
  end

  test "omits the nonce when no assign key is configured", %{conn: conn} do
    conn =
      conn
      |> Plug.Conn.assign(:csp_nonce, "abc123")
      |> get(~p"/")

    body = html_response(conn, 200)

    refute body =~ "nonce="
  end

  test "renders ssr response", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path})

    Application.put_env(:inertia, :ssr, true)

    conn =
      conn
      |> get(~p"/")

    body = html_response(conn, 200)

    assert body =~ ~r/<title data-inertia>(\s*)New title(\s*)<\/title>/
    assert body =~ ~s(<meta name="description" content="Head stuff" />)
    assert body =~ ~s(<div id="ssr"></div>)

    # No nonce is injected when no assign key is configured
    refute body =~ "nonce="

    # The SSR-rendered title must be absorbed into the layout's <title> tag,
    # not injected as a second <title> via the head elements
    assert length(Regex.scan(~r/<title/, body)) == 1
  end

  test "injects the nonce into the SSR page script tag when configured", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path})

    Application.put_env(:inertia, :ssr, true)
    Application.put_env(:inertia, :csp_nonce_assign_key, :csp_nonce)
    on_exit(fn -> Application.delete_env(:inertia, :csp_nonce_assign_key) end)

    conn =
      conn
      |> Plug.Conn.assign(:csp_nonce, "abc123")
      |> get(~p"/")

    body = html_response(conn, 200)

    assert body =~ ~s(<script nonce="abc123" data-page="ssr" type="application/json">)

    # The nonce is only injected into the page data script tag
    assert length(Regex.scan(~r/nonce="/, body)) == 1
  end

  test "HTML-escapes the nonce injected into the SSR page script tag", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path})

    Application.put_env(:inertia, :ssr, true)
    Application.put_env(:inertia, :csp_nonce_assign_key, :csp_nonce)
    on_exit(fn -> Application.delete_env(:inertia, :csp_nonce_assign_key) end)

    conn =
      conn
      |> Plug.Conn.assign(:csp_nonce, ~s(abc"><script>))
      |> get(~p"/")

    body = html_response(conn, 200)

    assert body =~
             ~s(<script nonce="abc&quot;&gt;&lt;script&gt;" data-page="ssr" type="application/json">)
  end

  test "leaves the SSR page script tag untouched when it already carries the configured nonce",
       %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path})

    Application.put_env(:inertia, :csp_nonce_assign_key, :csp_nonce)
    on_exit(fn -> Application.delete_env(:inertia, :csp_nonce_assign_key) end)

    conn =
      conn
      |> Plug.Conn.assign(:csp_nonce, "upstream456")
      |> get(~p"/ssr_script_nonce")

    body = html_response(conn, 200)

    # The tag emitted by the (simulated) client-side adapter is preserved
    # as-is, including its original attribute order
    assert body =~ ~s(<script data-page="ssr" type="application/json" nonce="upstream456">)
    assert length(Regex.scan(~r/nonce="/, body)) == 1
  end

  test "replaces a mismatched nonce on the SSR page script tag with the configured one",
       %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path})

    Application.put_env(:inertia, :csp_nonce_assign_key, :csp_nonce)
    on_exit(fn -> Application.delete_env(:inertia, :csp_nonce_assign_key) end)

    conn =
      conn
      |> Plug.Conn.assign(:csp_nonce, "abc123")
      |> get(~p"/ssr_script_nonce")

    body = html_response(conn, 200)

    # The configured nonce is authoritative — it is the value the app's CSP
    # header is built from, so a differing nonce would leave the script blocked
    assert body =~ ~s(<script nonce="abc123" data-page="ssr" type="application/json">)
    refute body =~ ~s(nonce="upstream456")
    assert length(Regex.scan(~r/nonce="/, body)) == 1
  end

  test "unescapes the SSR title before placing it in the page_title assign", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path})

    Application.put_env(:inertia, :ssr, true)

    conn =
      conn
      |> get(~p"/escaped_title")

    body = html_response(conn, 200)

    # The client-side adapter HTML-escapes the title during SSR, so the
    # extracted value must be unescaped before it lands in the page_title
    # assign (where HEEx escapes it again on render)
    assert body =~
             ~r/<title data-inertia>(\s*)Fish &amp; Chips &lt;&quot;Deluxe&quot;&gt;(\s*)<\/title>/

    assert length(Regex.scan(~r/<title/, body)) == 1
  end

  test "renders ssr response for ESM module", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js/esm")

    start_supervised({Inertia.SSR, path: path, esm: true})

    Application.put_env(:inertia, :ssr, true)

    conn =
      conn
      |> get(~p"/")

    body = html_response(conn, 200)

    assert body =~ ~r/<title data-inertia>(\s*)New title from ESM(\s*)<\/title>/
    assert body =~ ~s(<meta name="description" content="Head stuff" />)
    assert body =~ ~s(<div id="ssr"></div>)
  end

  test "preserves explicit .js extension on :module when esm: true", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js/esm")

    start_supervised({Inertia.SSR, path: path, module: "ssr.js", esm: true})

    Application.put_env(:inertia, :ssr, true)

    body = conn |> get(~p"/") |> html_response(200)

    assert body =~ ~r/<title data-inertia>(\s*)New title from ESM(\s*)<\/title>/
  end

  test "auto-detects ESM from a .mjs module extension", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js/mjs")

    start_supervised({Inertia.SSR, path: path, module: "ssr.mjs"})

    Application.put_env(:inertia, :ssr, true)

    body = conn |> get(~p"/") |> html_response(200)

    assert body =~ ~r/<title data-inertia>(\s*)New title from MJS(\s*)<\/title>/
  end

  describe "ssr_adapter option" do
    test "raises when the adapter module cannot be loaded" do
      assert_raise ArgumentError, ~r/could not be loaded/, fn ->
        Inertia.SSR.init(path: "/tmp", ssr_adapter: Nonexistent.Adapter)
      end
    end

    test "raises when the adapter module does not implement the behaviour" do
      assert_raise ArgumentError, ~r/does not implement the Inertia.SSR.Adapter behaviour/, fn ->
        Inertia.SSR.init(path: "/tmp", ssr_adapter: String)
      end
    end

    test "raises when the option is not a module atom" do
      assert_raise ArgumentError, ~r/expected a module/, fn ->
        Inertia.SSR.init(path: "/tmp", ssr_adapter: "not-a-module")
      end
    end
  end

  test "renders ssr response when locally specified", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path})

    Application.put_env(:inertia, :ssr, false)

    conn =
      conn
      |> get(~p"/local_ssr")

    body = html_response(conn, 200)

    assert body =~ ~r/<title data-inertia>(\s*)New title(\s*)<\/title>/
    assert body =~ ~s(<meta name="description" content="Head stuff" />)
    assert body =~ ~s(<div id="ssr"></div>)
  end

  test "skips ssr when locally disabled and enabled globally", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path})

    Application.put_env(:inertia, :ssr, true)

    conn =
      conn
      |> get(~p"/local_ssr_disabled")

    body = html_response(conn, 200)

    refute body =~ ~s(<div id="ssr"></div>)
    assert body =~ ~s(<script data-page="app" type="application/json">)
  end

  describe "big integers" do
    setup do
      on_exit(fn -> Application.delete_env(:inertia, :preserve_big_integers) end)
    end

    defp get_big_integer_page(conn, path) do
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(path)
      |> json_response(200)
    end

    test "wraps integers outside the safe range when enabled for the response", %{conn: conn} do
      page = get_big_integer_page(conn, "/big_integer_props?preserve=true")

      assert page["preserveBigIntegers"] == true

      assert %{
               "id" => %{"$bigint" => "1234567890123456789"},
               "negative" => %{"$bigint" => "-9007199254740992"},
               "max_safe" => 9_007_199_254_740_991,
               "nested" => %{
                 "ids" => [%{"$bigint" => "9007199254740992"}, 1],
                 "date" => "2026-10-12"
               }
             } = page["props"]

      assert page["flash"] == %{"info" => %{"$bigint" => "9007199254740992"}}
    end

    test "sends plain integers by default", %{conn: conn} do
      page = get_big_integer_page(conn, "/big_integer_props")

      refute Map.has_key?(page, "preserveBigIntegers")
      assert page["props"]["id"] == 1_234_567_890_123_456_789
      assert page["flash"] == %{"info" => 9_007_199_254_740_992}
    end

    test "honors the global config and lets a response opt out", %{conn: conn} do
      Application.put_env(:inertia, :preserve_big_integers, true)

      page = get_big_integer_page(conn, "/big_integer_props")
      assert page["preserveBigIntegers"] == true
      assert page["props"]["id"] == %{"$bigint" => "1234567890123456789"}

      page = conn |> recycle() |> get_big_integer_page("/big_integer_props?preserve=false")
      refute Map.has_key?(page, "preserveBigIntegers")
      assert page["props"]["id"] == 1_234_567_890_123_456_789
    end

    test "wraps integers in the page data of html responses", %{conn: conn} do
      body = conn |> get("/big_integer_props?preserve=true") |> html_response(200)

      assert body =~ ~s("preserveBigIntegers":true)
      assert body =~ ~s("id":{"$bigint":"1234567890123456789"})
    end

    test "testing helpers return the original integers", %{conn: conn} do
      conn = get(conn, "/big_integer_props?preserve=true")

      assert Inertia.Testing.inertia_props(conn).id == 1_234_567_890_123_456_789
      assert Inertia.Testing.inertia_flash(conn) == %{"info" => 9_007_199_254_740_992}
    end
  end

  test "escapes < in the ssr page data so props cannot open a comment", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path})

    Application.put_env(:inertia, :ssr, true)

    conn = get(conn, ~p"/ssr_script_breakout_props")
    body = html_response(conn, 200)

    refute body =~ "<!--"
    assert body =~ ~S|"name":"\u003c!--\u003cscript>"|
    assert body =~ ~s(<div id="ssr"></div>)

    [json] =
      Regex.run(~r/<script data-page="ssr"[^>]*>(.*?)<\/script>/s, body, capture: :all_but_first)

    assert %{"props" => %{"name" => "<!--<script>"}} = Jason.decode!(json)
  end

  test "escapes the ssr page data and applies the nonce together", %{conn: conn} do
    Application.put_env(:inertia, :csp_nonce_assign_key, :csp_nonce)
    on_exit(fn -> Application.delete_env(:inertia, :csp_nonce_assign_key) end)

    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path})

    Application.put_env(:inertia, :ssr, true)

    conn =
      conn
      |> Plug.Conn.assign(:csp_nonce, "abc123")
      |> get(~p"/ssr_script_breakout_props")

    body = html_response(conn, 200)

    assert body =~ ~s(<script nonce="abc123" data-page="ssr" type="application/json">)
    refute body =~ "<!--"
  end

  test "falls back to the global ssr setting when the local option is nil", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path})

    Application.put_env(:inertia, :ssr, true)

    conn =
      conn
      |> get(~p"/local_ssr_nil")

    body = html_response(conn, 200)

    assert body =~ ~s(<div id="ssr"></div>)
  end

  test "supports binary", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path})

    Application.put_env(:inertia, :ssr, true)

    conn =
      conn
      |> get(~p"/binary_props")

    body = html_response(conn, 200)

    assert body =~ ~r/<title data-inertia>(\s*)New title(\s*)<\/title>/
    assert body =~ ~s(<meta name="description" content="Head stuff" />)
    assert body =~ ~s(<div id="ssr">’</div>)
  end

  @tag :capture_log
  test "falls back to CSR if SSR fails and failure mode set to csr", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path, module: "ssr-failure"})

    Application.put_env(:inertia, :ssr, true)
    Application.put_env(:inertia, :raise_on_ssr_failure, false)

    conn =
      conn
      |> get(~p"/")

    body = html_response(conn, 200)
    assert body =~ ~s("component":"Home")
  end

  @tag :capture_log
  test "falls back to CSR if SSR worker crashes with non-string error", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path, module: "ssr-crash"})

    Application.put_env(:inertia, :ssr, true)
    Application.put_env(:inertia, :raise_on_ssr_failure, false)

    conn =
      conn
      |> get(~p"/")

    body = html_response(conn, 200)
    assert body =~ ~s("component":"Home")
  end

  test "raises on SSR failure when failure mode is set to raise", %{conn: conn} do
    path =
      __ENV__.file
      |> Path.dirname()
      |> Path.join("js")

    start_supervised({Inertia.SSR, path: path, module: "ssr-failure"})

    Application.put_env(:inertia, :ssr, true)
    Application.put_env(:inertia, :raise_on_ssr_failure, true)

    assert_raise(Inertia.SSR.RenderError, fn ->
      conn
      |> get(~p"/")
    end)
  end

  test "converts PUT redirects to 303", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put(~p"/")

    assert response(conn, 303)
  end

  test "converts PATCH redirects to 303", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> patch(~p"/")

    assert response(conn, 303)
  end

  test "converts DELETE redirects to 303", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> delete(~p"/")

    assert response(conn, 303)
  end

  test "redirects with conflict if mismatching version", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", "different")
      |> get(~p"/")

    assert html_response(conn, 409)
    refute get_resp_header(conn, "x-inertia") == ["true"]
    assert get_resp_header(conn, "x-inertia-location") == ["http://www.example.com/"]
    assert get_resp_header(conn, "x-inertia-version") == [@current_version]
  end

  test "treats a non-string default version as a string", %{conn: conn} do
    static_paths = Application.get_env(:inertia, :static_paths)
    default_version = Application.get_env(:inertia, :default_version)

    on_exit(fn ->
      Application.put_env(:inertia, :static_paths, static_paths)
      Application.put_env(:inertia, :default_version, default_version)
    end)

    Application.put_env(:inertia, :static_paths, [])
    Application.put_env(:inertia, :default_version, 2)

    matching_conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", "2")
      |> get(~p"/")

    assert %{"version" => "2"} = json_response(matching_conn, 200)

    mismatched_conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", "1")
      |> get(~p"/")

    assert html_response(mismatched_conn, 409)
    assert get_resp_header(mismatched_conn, "x-inertia-version") == ["2"]
  end

  test "evaluates optional props", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      # Allows us to make sure the "unwrapping" in `resolve_merge_props` doesn't affect optional props.
      |> put_req_header("x-inertia-reset", "a")
      |> get(~p"/lazy")

    assert %{
             "component" => "Home",
             "props" => %{
               "lazy_1" => "lazy_1",
               "lazy_3" => "lazy_3",
               "nested" => %{"lazy_2" => "lazy_2"},
               "errors" => %{}
             },
             "flash" => %{},
             "url" => "/lazy",
             "version" => @current_version
           } = json_response(conn, 200)
  end

  test "partial 'only' reloads", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-partial-component", "Home")
      |> put_req_header("x-inertia-partial-data", "b")
      |> get(~p"/always")

    assert json_response(conn, 200) == %{
             "component" => "Home",
             "props" => %{"errors" => %{}, "b" => "b", "important" => "stuff"},
             "flash" => %{},
             "url" => "/always",
             "version" => @current_version
           }
  end

  test "partial 'except' reloads", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-partial-component", "Home")
      |> put_req_header("x-inertia-partial-except", "b")
      |> get(~p"/always")

    assert json_response(conn, 200) == %{
             "component" => "Home",
             "props" => %{"a" => "a", "errors" => %{}, "important" => "stuff"},
             "flash" => %{},
             "url" => "/always",
             "version" => @current_version
           }
  end

  test "includes 'always' props in partial reloads", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-partial-component", "Home")
      |> put_req_header("x-inertia-partial-data", "a")
      |> get(~p"/always")

    assert json_response(conn, 200) == %{
             "component" => "Home",
             "props" => %{"a" => "a", "important" => "stuff", "errors" => %{}},
             "flash" => %{},
             "url" => "/always",
             "version" => @current_version
           }
  end

  test "ignores partial reload when component doesn't match", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-partial-component", "NonMatchingComponent")
      |> put_req_header("x-inertia-partial-data", "a")
      |> get(~p"/always")

    assert json_response(conn, 200) == %{
             "component" => "Home",
             "props" => %{
               "a" => "a",
               "errors" => %{},
               "b" => "b",
               "important" => "stuff"
             },
             "flash" => %{},
             "url" => "/always",
             "version" => @current_version
           }
  end

  # A closure prop is computed only when the response includes it. The fixture's
  # closures message the test process when they are called.
  describe "lazy closures in partial reloads" do
    test "partial reload never calls a closure prop it skips", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "regular")
        |> get(~p"/lazy_closures")

      body = json_response(conn, 200)

      assert body["props"] == %{"regular" => "value", "errors" => %{}}
      refute_received {:resolved, :expensive}
      refute_received {:resolved, :auth}
    end

    test "partial reload never calls a closure prop it excepts", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-except", "expensive")
        |> get(~p"/lazy_closures")

      body = json_response(conn, 200)

      refute Map.has_key?(body["props"], "expensive")
      refute_received {:resolved, :expensive}
      assert_received {:resolved, :auth}
    end

    test "partial reload calls only the closure props it requests", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "expensive")
        |> get(~p"/lazy_closures")

      body = json_response(conn, 200)

      assert body["props"]["expensive"] == "computed"
      assert_received {:resolved, :expensive}
      refute_received {:resolved, :auth}
    end

    test "full load calls every closure prop and reports the once props inside them", %{
      conn: conn
    } do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> get(~p"/lazy_closures")

      body = json_response(conn, 200)

      assert body["props"]["auth"] == %{"user" => "Alice", "plans" => ["basic", "pro"]}
      assert_received {:resolved, :expensive}
      assert_received {:resolved, :auth}

      assert body["onceProps"] == %{
               "auth.plans" => %{"prop" => "auth.plans", "expiresAt" => nil},
               "settings.plans" => %{"prop" => "settings.plans", "expiresAt" => nil}
             }
    end

    # Metadata that can be read without running anything is still reported
    # for a skipped prop: a once prop in a plain map, or at the top level.
    test "partial reload still reports once props it can see without calling anything", %{
      conn: conn
    } do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "regular")
        |> get(~p"/lazy_closures")

      body = json_response(conn, 200)

      refute Map.has_key?(body["props"], "settings")

      assert body["onceProps"] == %{
               "settings.plans" => %{"prop" => "settings.plans", "expiresAt" => nil}
             }
    end

    test "partial reload still reports a skipped top-level once prop", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "regular")
        |> get(~p"/once_props")

      body = json_response(conn, 200)

      refute Map.has_key?(body["props"], "plans")
      assert body["onceProps"] == %{"plans" => %{"prop" => "plans", "expiresAt" => nil}}
    end
  end

  test "ignores tagged lazy props on initial page loads", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/tagged_lazy")

    assert json_response(conn, 200) == %{
             "component" => "Home",
             "props" => %{"b" => "b", "errors" => %{}},
             "flash" => %{},
             "url" => "/tagged_lazy",
             "version" => @current_version
           }
  end

  test "includes lazy props when explicitly requested", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-partial-component", "Home")
      |> put_req_header("x-inertia-partial-data", "a")
      |> get(~p"/tagged_lazy")

    assert json_response(conn, 200) == %{
             "component" => "Home",
             "props" => %{"a" => "a", "errors" => %{}},
             "flash" => %{},
             "url" => "/tagged_lazy",
             "version" => @current_version
           }
  end

  test "includes changeset-driven errors", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/changeset_errors")

    assert json_response(conn, 200) == %{
             "component" => "Home",
             "props" => %{
               "errors" => %{"settings.theme" => "can't be blank", "name" => "can't be blank"}
             },
             "flash" => %{},
             "url" => "/changeset_errors",
             "version" => @current_version
           }
  end

  test "does not wrap empty errors in bag", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-error-bag", "task")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/")

    assert %{"props" => %{"errors" => errors}} = json_response(conn, 200)
    assert errors == %{}
  end

  test "wraps errors in bag", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-error-bag", "groceries")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/changeset_errors")

    assert json_response(conn, 200) == %{
             "component" => "Home",
             "props" => %{
               "errors" => %{
                 "groceries" => %{
                   "settings.theme" => "can't be blank",
                   "name" => "can't be blank"
                 }
               }
             },
             "flash" => %{},
             "url" => "/changeset_errors",
             "version" => @current_version
           }
  end

  test "does not wrap carried-over errors in the bag again", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-error-bag", "groceries")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/redirect_on_error")

    assert redirected_to(conn) == ~p"/"

    # The client resends the error bag header when following the redirect
    conn =
      conn
      |> recycle()
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-error-bag", "groceries")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/")

    assert %{"props" => %{"errors" => errors}} = json_response(conn, 200)

    assert errors == %{
             "groceries" => %{
               "settings.theme" => "can't be blank",
               "name" => "can't be blank"
             }
           }
  end

  test "carries errors over when full-page redirecting", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-error-bag", "groceries")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/redirect_on_error")

    assert redirected_to(conn) == ~p"/"

    # The next request should have the errors carried over
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ ~s("errors":{"groceries")

    # Subsequent requests should now have the errors
    conn = get(conn, ~p"/")
    assert html_response(conn, 200) =~ ~s("errors":{})
  end

  test "validates error maps", %{conn: conn} do
    assert_raise ArgumentError, ~s(expected string value for name, got ["is required"]), fn ->
      get(conn, ~p"/bad_error_map")
    end
  end

  test "converts external redirects from GET to 409", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/external_redirect")

    assert html_response(conn, 409)
    refute get_resp_header(conn, "x-inertia") == ["true"]
    assert get_resp_header(conn, "x-inertia-location") == ["http://www.example.com/"]
  end

  test "converts external redirects from PUT to 409", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put(~p"/external_redirect")

    assert html_response(conn, 409)
    refute get_resp_header(conn, "x-inertia") == ["true"]
    assert get_resp_header(conn, "x-inertia-location") == ["http://www.example.com/"]
  end

  test "converts external redirects from PATCH to 409", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> patch(~p"/external_redirect")

    assert html_response(conn, 409)
    refute get_resp_header(conn, "x-inertia") == ["true"]
    assert get_resp_header(conn, "x-inertia-location") == ["http://www.example.com/"]
  end

  test "converts external redirects from DELETE to 409", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> delete(~p"/external_redirect")

    assert html_response(conn, 409)
    refute get_resp_header(conn, "x-inertia") == ["true"]
    assert get_resp_header(conn, "x-inertia-location") == ["http://www.example.com/"]
  end

  test "automatically includes flash in props", %{conn: conn} do
    conn =
      conn
      |> patch(~p"/")

    assert html_response(conn, 302)

    conn =
      conn
      |> recycle()
      |> get("/")

    assert html_response(conn, 200) =~ ~s("flash":{"info":"Patched")
  end

  test "does not clobber the flash prop if manually set", %{conn: conn} do
    conn =
      conn
      |> get(~p"/overridden_flash")

    assert html_response(conn, 200) =~ ~s("flash":{"foo":"bar")
  end

  test "forwards flash across forced refreshes", %{conn: conn} do
    conn =
      conn
      |> patch(~p"/")

    assert html_response(conn, 302)

    # The next redirect hop triggers a forced refresh...
    conn =
      conn
      |> recycle()
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", "different")
      |> get("/")

    assert html_response(conn, 409)
    assert get_resp_header(conn, "x-inertia-location") == ["http://www.example.com/"]

    # After the hop, flash should be present in the props
    conn =
      conn
      |> recycle()
      |> get("/")

    assert html_response(conn, 200) =~ ~s("flash":{"info":"Patched")
  end

  test "includes XSRF-TOKEN cookie", %{conn: conn} do
    conn =
      conn
      |> get(~p"/")

    assert html_response(conn, 200)
    assert %{"XSRF-TOKEN" => %{value: "" <> _, http_only: false}} = conn.resp_cookies
  end

  test "preserves nested empty prop objects", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/nested")

    assert %{"props" => %{"a" => %{"b" => %{"e" => %{"h" => %{}}}}}} = json_response(conn, 200)
  end

  test "handles prop values that are serializable structs", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/struct_props")

    assert %{"props" => %{"now" => "2024-07-04T00:00:00Z"}} = json_response(conn, 200)
  end

  test "gathers merge prop keys", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/merge_props")

    assert %{
             "component" => "Home",
             "props" => %{"errors" => %{}, "a" => "a", "b" => "b", "c" => "c"},
             "flash" => %{},
             "url" => "/merge_props",
             "mergeProps" => merge_props,
             "version" => @current_version
           } = json_response(conn, 200)

    # We need to assert prop keys separately because `Map` won't guarantee the expected order
    assert ["a", "b"] = Enum.sort(merge_props)
  end

  test "excludes reset props from merge props", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-reset", "a")
      |> get(~p"/merge_props")

    assert %{
             "component" => "Home",
             "props" => %{"errors" => %{}, "a" => "a", "b" => "b", "c" => "c"},
             "flash" => %{},
             "url" => "/merge_props",
             # Excludes "a", since it was passed in the x-inertia-reset header
             "mergeProps" => ["b"],
             "version" => @current_version
           } = json_response(conn, 200)
  end

  test "gathers deep merge prop keys", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/deep_merge_props")

    assert %{
             "component" => "Home",
             "props" => %{
               "errors" => %{},
               "a" => %{"a" => %{"b" => %{"c" => 1}}},
               "b" => ["a", "b"],
               "c" => "c",
               "d" => "d"
             },
             "flash" => %{},
             "url" => "/deep_merge_props",
             "mergeProps" => ["c"],
             "deepMergeProps" => deep_merge_props,
             "version" => @current_version
           } = json_response(conn, 200)

    # We need to assert prop keys separately because `Map` won't guarantee the expected order
    assert ["a", "b"] = Enum.sort(deep_merge_props)
  end

  test "excludes reset props from deep merge props", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-reset", "a")
      |> get(~p"/deep_merge_props")

    assert %{
             "component" => "Home",
             "props" => %{
               "errors" => %{},
               "a" => %{"a" => %{"b" => %{"c" => 1}}},
               "b" => ["a", "b"],
               "c" => "c",
               "d" => "d"
             },
             "flash" => %{},
             "url" => "/deep_merge_props",
             # Excludes "a", since it was passed in the x-inertia-reset header
             "deepMergeProps" => ["b"],
             "mergeProps" => ["c"],
             "version" => @current_version
           } = json_response(conn, 200)
  end

  test "processes deferred props on initial page load", %{conn: conn} do
    conn =
      conn
      |> get(~p"/deferred_props")

    body = html_response(conn, 200)
    props = extract_page_data_from_html(body)

    assert props["deferredProps"]["default"]
           |> MapSet.new()
           |> MapSet.equal?(MapSet.new(["a", "c"]))

    conn =
      conn
      |> recycle()
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      # Allows us to make sure the "unwrapping" in `resolve_merge_props` doesn't affect deferred props.
      |> put_req_header("x-inertia-reset", "a")
      |> get(~p"/deferred_props")

    body = json_response(conn, 200)

    assert %{
             "component" => "Home",
             "props" => %{"errors" => %{}, "d" => "d"},
             "flash" => %{},
             "url" => "/deferred_props",
             "mergeProps" => ["c"],
             "version" => @current_version
           } = body

    assert body["deferredProps"]["default"]
           |> MapSet.new()
           |> MapSet.equal?(MapSet.new(["a", "c"]))
  end

  test "loads deferred props on partial request", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-partial-component", "Home")
      |> put_req_header("x-inertia-partial-data", "a,b,c")
      |> get(~p"/deferred_props")

    body = json_response(conn, 200)

    assert %{
             "component" => "Home",
             "props" => %{"errors" => %{}, "a" => "a", "b" => "b", "c" => "c"},
             "flash" => %{},
             "url" => "/deferred_props",
             "mergeProps" => ["c"],
             "version" => @current_version
           } = body

    # The deferred props list should not be returned on partial requests
    refute "deferredProps" in Map.keys(body)
  end

  # Rescued deferred props (on_error: :ignore)

  test "rescuable deferred props behave like normal deferred props on initial load", %{conn: conn} do
    conn = get(conn, ~p"/rescued_deferred_props")

    body = html_response(conn, 200)
    props = extract_page_data_from_html(body)

    # Deferred — excluded from props, listed in deferredProps by group
    refute Map.has_key?(props["props"], "ok")
    refute Map.has_key?(props["props"], "boom")

    assert props["deferredProps"]["default"]
           |> MapSet.new()
           |> MapSet.equal?(MapSet.new(["ok", "boom", "auth.permissions"]))

    assert props["deferredProps"]["other"] == ["thrown"]

    # Nothing has been resolved yet, so nothing is rescued
    refute Map.has_key?(props, "rescuedProps")
  end

  test "rescues a failing deferred prop on partial reload, omitting it and reporting the path",
       %{conn: conn} do
    {conn, log} =
      with_log(fn ->
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "ok,boom")
        |> get(~p"/rescued_deferred_props")
      end)

    body = json_response(conn, 200)

    # The healthy prop resolves; the failing one is omitted
    assert body["props"]["ok"] == "ok"
    refute Map.has_key?(body["props"], "boom")

    # The failing prop's path is reported in rescuedProps
    assert body["rescuedProps"] == ["boom"]

    # The failure is logged, not silently dropped
    assert log =~ "Inertia rescued deferred prop \"boom\""
    assert log =~ "kaboom"
  end

  test "rescues thrown values (not just raised exceptions)", %{conn: conn} do
    {conn, _log} =
      with_log(fn ->
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "thrown")
        |> get(~p"/rescued_deferred_props")
      end)

    body = json_response(conn, 200)

    refute Map.has_key?(body["props"], "thrown")
    assert body["rescuedProps"] == ["thrown"]
  end

  test "emits a telemetry event when a deferred prop is rescued", %{conn: conn} do
    ref = make_ref()
    parent = self()
    handler_id = {:rescue_test, ref}

    :telemetry.attach(
      handler_id,
      [:inertia, :deferred_prop, :rescue],
      fn event, measurements, metadata, _config ->
        send(parent, {ref, event, measurements, metadata})
      end,
      nil
    )

    on_exit(fn -> :telemetry.detach(handler_id) end)

    with_log(fn ->
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-partial-component", "Home")
      |> put_req_header("x-inertia-partial-data", "boom")
      |> get(~p"/rescued_deferred_props")
    end)

    assert_received {^ref, [:inertia, :deferred_prop, :rescue], %{}, metadata}
    assert metadata.prop == "boom"
    assert metadata.kind == :error
    assert %RuntimeError{message: "kaboom"} = metadata.reason
    assert is_list(metadata.stacktrace)
  end

  test "a deferred prop without on_error: :ignore still raises", %{conn: conn} do
    assert_raise RuntimeError, "kaboom", fn ->
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-partial-component", "Home")
      |> put_req_header("x-inertia-partial-data", "boom")
      |> get(~p"/unrescued_deferred_props")
    end
  end

  test "rescues a failing nested deferred prop using its dot-path", %{conn: conn} do
    {conn, _log} =
      with_log(fn ->
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "auth.permissions")
        |> get(~p"/rescued_deferred_props")
      end)

    body = json_response(conn, 200)

    refute Map.has_key?(body["props"]["auth"], "permissions")
    assert body["rescuedProps"] == ["auth.permissions"]
  end

  test "a failing nested rescuable child is reported under its own path and healthy siblings survive",
       %{conn: conn} do
    {conn, _log} =
      with_log(fn ->
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "stats")
        |> get(~p"/nested_rescue_deferred_props")
      end)

    body = json_response(conn, 200)

    # The parent resolver succeeded, so its healthy data survives...
    assert body["props"]["stats"]["healthy"] == "ok"
    refute Map.has_key?(body["props"]["stats"], "broken")

    # ...and only the failing child is reported, under its own dot-path
    # (not the rescuable parent's path).
    assert body["rescuedProps"] == ["stats.broken"]
  end

  test "an unrescuable failure nested inside a rescuable prop degrades gracefully under the parent",
       %{conn: conn} do
    {conn, _log} =
      with_log(fn ->
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "stats")
        |> get(~p"/nested_unrescuable_failure_deferred_props")
      end)

    # The nested lazy value has no rescue of its own, so the whole rescuable
    # parent is omitted and reported under the parent path (a 200, not a 500).
    body = json_response(conn, 200)

    refute Map.has_key?(body["props"], "stats")
    assert body["rescuedProps"] == ["stats"]
  end

  test "inertia_rescued_props/1 returns the rescued prop paths", %{conn: conn} do
    {conn, _log} =
      with_log(fn ->
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "ok,boom")
        |> get(~p"/rescued_deferred_props")
      end)

    assert Inertia.Testing.inertia_rescued_props(conn) == ["boom"]
  end

  test "instructs the client-side to encrypt history", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/encrypted_history")

    assert %{
             "component" => "Home",
             "props" => %{"errors" => %{}},
             "flash" => %{},
             "url" => "/encrypted_history",
             "version" => @current_version,
             "encryptHistory" => true
           } = json_response(conn, 200)
  end

  test "instructs the client-side to clear history", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/cleared_history")

    assert %{
             "component" => "Home",
             "props" => %{"errors" => %{}},
             "flash" => %{},
             "url" => "/cleared_history",
             "version" => @current_version,
             "clearHistory" => true
           } = json_response(conn, 200)
  end

  test "camelizes props", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/camelized_props")

    assert %{
             "component" => "Home",
             "props" => %{
               "errors" => %{},
               "firstName" => "Bob",
               "items" => [%{"itemName" => "Foo"}]
             },
             "flash" => %{},
             "url" => "/camelized_props",
             "version" => @current_version
           } = json_response(conn, 200)
  end

  test "camelizes deferred props", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-partial-data", "deferredItems")
      |> put_req_header("x-inertia-partial-component", "Home")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/camelized_deferred_props")

    assert %{
             "component" => "Home",
             "props" => %{
               "errors" => %{},
               "deferredItems" => [%{"itemName" => "Foo"}]
             },
             "flash" => %{},
             "url" => "/camelized_deferred_props",
             "version" => @current_version
           } = json_response(conn, 200)
  end

  test "camelizes keys in deferredProps metadata on initial page load", %{conn: conn} do
    conn =
      conn
      |> get(~p"/camelized_deferred_props")

    body = html_response(conn, 200)
    props = extract_page_data_from_html(body)

    assert props["deferredProps"]["default"] == ["deferredItems"]
  end

  test "preserves tagged props from camelization", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/preserved_case_props")

    assert %{
             "component" => "Home",
             "props" => %{
               "errors" => %{},
               "first_name" => "Bob",
               "lastName" => "Jones",
               "profile" => %{"birth_year" => "Foo"}
             },
             "flash" => %{},
             "url" => "/preserved_case_props",
             "version" => @current_version
           } = json_response(conn, 200)
  end

  test "converts force redirects to 409", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/force_redirect")

    assert html_response(conn, 409)
    refute get_resp_header(conn, "x-inertia") == ["true"]
    assert get_resp_header(conn, "x-inertia-location") == ["/"]
  end

  # Live Props Tests

  @user_channel %{"name" => "user:1", "type" => "public"}

  test "reports live props' listeners, including props not sent yet", %{conn: conn} do
    conn = get(conn, ~p"/live_props")
    page = extract_page_data_from_html(html_response(conn, 200))

    assert page["props"]["tasks"] == ["Plan"]
    assert page["props"]["counts"] == %{"open" => 1}
    assert page["props"]["plans"] == ["basic"]
    refute Map.has_key?(page["props"], "stats")
    refute Map.has_key?(page["props"], "extra")
    assert page["deferredProps"] == %{"default" => ["stats"]}

    assert page["liveProps"] == %{
             "tasks" => %{
               "listeners" => [%{"channel" => @user_channel, "events" => ["tasks_changed"]}]
             },
             "counts" => %{
               "listeners" => [
                 %{
                   "channel" => @user_channel,
                   "events" => ["tasks_changed", "projects_changed"]
                 }
               ],
               "throttle" => 500
             },
             "stats" => %{
               "listeners" => [
                 %{
                   "channel" => %{"name" => "stats", "type" => "public"},
                   "events" => ["stats_changed"]
                 }
               ]
             },
             "plans" => %{
               "listeners" => [
                 %{
                   "channel" => %{"name" => "plans", "type" => "public"},
                   "events" => ["plans_changed"]
                 }
               ]
             },
             "extra" => %{
               "listeners" => [%{"channel" => @user_channel, "events" => ["extra_changed"]}]
             }
           }
  end

  test "a partial reload reports the listeners of the props it asked for", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-partial-component", "Home")
      |> put_req_header("x-inertia-partial-data", "stats,extra")
      |> get(~p"/live_props")

    body = json_response(conn, 200)

    assert Map.delete(body["props"], "errors") == %{"stats" => %{"total" => 2}, "extra" => "more"}
    assert Map.keys(body["liveProps"]) |> Enum.sort() == ["extra", "stats"]
  end

  test "an always-live prop survives an unrelated partial reload", %{conn: conn} do
    import Inertia.Controller

    body =
      conn
      |> put_req_header("x-inertia-partial-component", "Home")
      |> put_req_header("x-inertia-partial-data", "tasks")
      |> inertia_request()
      |> assign_prop(:tasks, [])
      |> assign_prop(:count, inertia_live(inertia_always(0), on: "changed", channel: "user:1"))
      |> render_inertia("Home")
      |> json_response(200)

    assert body["props"]["count"] == 0
    assert %{"count" => %{"listeners" => [%{"events" => ["changed"]}]}} = body["liveProps"]
  end

  test "nested live listeners use the camelized prop path", %{conn: conn} do
    import Inertia.Controller

    body =
      conn
      |> inertia_request()
      |> camelize_props()
      |> assign_prop(:current_order, %{
        line_items: inertia_live([], on: "changed", channel: "orders")
      })
      |> render_inertia("Home")
      |> json_response(200)

    assert body["props"]["currentOrder"]["lineItems"] == []
    assert Map.keys(body["liveProps"]) == ["currentOrder.lineItems"]
  end

  test "a live deferred callback runs only when requested", %{conn: conn} do
    import Inertia.Controller

    tasks =
      inertia_defer(fn ->
        send(self(), :loaded_tasks)
        ["Plan"]
      end)
      |> inertia_live(on: "changed", channel: "user:1")

    body =
      conn
      |> inertia_request()
      |> assign_prop(:tasks, tasks)
      |> render_inertia("Home")
      |> json_response(200)

    assert Map.has_key?(body["liveProps"], "tasks")
    refute_received :loaded_tasks
    assert json_response(render_partial_prop(conn, tasks), 200)["props"]["tasks"] == ["Plan"]
    assert_received :loaded_tasks
    refute_received :loaded_tasks
  end

  test "a once prop the client has keeps its listeners", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-except-once-props", "plans")
      |> get(~p"/live_props")

    body = json_response(conn, 200)

    refute Map.has_key?(body["props"], "plans")
    assert Map.has_key?(body["liveProps"], "plans")
  end

  test "each declaration's events listen on its own channels", %{conn: conn} do
    conn = get(conn, ~p"/live_props_declared_twice")

    assert %{tasks: ["Plan"]} = Inertia.Testing.inertia_props(conn)

    assert Inertia.Testing.inertia_live_props(conn) == %{
             "tasks" => %{
               "listeners" => [
                 %{
                   "channel" => @user_channel,
                   "events" => ["assigned", "tasks_changed", "tags_changed"]
                 },
                 %{
                   "channel" => %{"name" => "team:2", "type" => "public"},
                   "events" => ["tasks_changed", "tags_changed"]
                 }
               ]
             }
           }
  end

  test "a function may return a live prop", %{conn: conn} do
    conn = get(conn, ~p"/live_props_from_function")

    assert %{tasks: ["Plan"]} = Inertia.Testing.inertia_props(conn)

    assert %{"tasks" => %{"listeners" => [%{"events" => ["tasks_changed"]}]}} =
             Inertia.Testing.inertia_live_props(conn)
  end

  test "a page without live props has no liveProps key", %{conn: conn} do
    conn = get(conn, ~p"/once_props")
    page = extract_page_data_from_html(html_response(conn, 200))

    refute Map.has_key?(page, "liveProps")
  end

  test "inertia_live/2 refuses what cannot be live" do
    import Inertia.Controller

    assert_raise ArgumentError, ~r/:on/, fn -> inertia_live(1, channel: "user:1") end
    assert_raise ArgumentError, ~r/:channel/, fn -> inertia_live(1, on: "changed") end
    assert_raise ArgumentError, ~r/:on/, fn -> inertia_live(1, on: [], channel: "user:1") end

    assert_raise ArgumentError, ~r/throttle/, fn ->
      inertia_live(1, on: "changed", channel: "user:1", throttle: -1)
    end

    assert_raise ArgumentError, ~r/merge/, fn ->
      inertia_live(inertia_merge([1]), on: "changed", channel: "user:1")
    end

    for prop <- [
          inertia_merge([1]),
          inertia_prepend([1], match_on: "id"),
          inertia_deep_merge(%{})
        ] do
      assert_raise ArgumentError, ~r/merge/, fn ->
        inertia_live(inertia_once(prop), on: "changed", channel: "user:1")
      end
    end

    assert_raise ArgumentError, ~r/scroll/, fn ->
      inertia_live(inertia_scroll(%{data: [], meta: %{}}), on: "changed", channel: "user:1")
    end
  end

  test "live callbacks cannot return merge or scroll props", %{conn: conn} do
    import Inertia.Controller

    for {fun, error} <- [
          {fn -> inertia_merge([1]) end, ~r/merge/},
          {inertia_defer(fn -> inertia_prepend([1]) end), ~r/merge/},
          {fn -> inertia_scroll(%{data: [], meta: %{}}) end, ~r/scroll/}
        ] do
      prop = inertia_live(fun, on: "changed", channel: "user:1")
      assert_raise ArgumentError, error, fn -> render_partial_prop(conn, prop) end
    end
  end

  test "misplaced live wrappers explain how to declare listeners", %{conn: conn} do
    import Inertia.Controller

    live = inertia_live(1, on: "changed", channel: "user:1")

    for prop <- [
          inertia_always(live),
          inertia_defer(fn -> live end),
          inertia_optional(fn -> live end)
        ] do
      assert_raise ArgumentError, ~r/inertia_live\/2 last/, fn ->
        render_partial_prop(conn, prop)
      end
    end
  end

  defp render_partial_prop(conn, prop) do
    conn
    |> put_req_header("x-inertia-partial-component", "Home")
    |> put_req_header("x-inertia-partial-data", "tasks")
    |> inertia_request()
    |> Inertia.Controller.assign_prop(:tasks, prop)
    |> Inertia.Controller.render_inertia("Home")
  end

  defp inertia_request(conn) do
    conn
    |> put_req_header("x-inertia", "true")
    |> put_req_header("x-inertia-version", @current_version)
    |> bypass_through(MyAppWeb.Router, [:browser])
    |> get("/")
  end

  test "Inertia.Live reads the client's socket id", %{conn: conn} do
    assert Inertia.Live.socket_id(conn) == nil
    assert conn |> put_req_header("x-socket-id", "abc") |> Inertia.Live.socket_id() == "abc"
  end

  test "Inertia.Live builds one envelope from props and the socket id" do
    payload =
      %{"id" => 1}
      |> Map.merge(Inertia.Live.broadcast_props(%{status: "paid"}))
      |> Inertia.Live.to_others("abc")

    assert payload == %{
             "id" => 1,
             "__inertia" => %{"props" => %{status: "paid"}, "socketId" => "abc"}
           }
  end

  # Once Props Tests

  test "functions returning cached once props omit the value but keep metadata", %{conn: conn} do
    import Inertia.Controller

    cached = fn -> inertia_once(fn -> flunk("cached prop was evaluated") end) end

    body =
      conn
      |> put_req_header("x-inertia-except-once-props", "plans,tasks")
      |> inertia_request()
      |> assign_prop(:plans, cached)
      |> assign_prop(:tasks, fn -> inertia_live(cached.(), on: "changed", channel: "user:1") end)
      |> assign_prop(:empty, fn -> inertia_once(fn -> nil end) end)
      |> render_inertia("Home")
      |> json_response(200)

    refute Map.has_key?(body["props"], "plans")
    refute Map.has_key?(body["props"], "tasks")
    assert %{"empty" => nil} = body["props"]
    assert %{"plans" => %{"prop" => "plans"}, "tasks" => %{"prop" => "tasks"}} = body["onceProps"]
    assert Map.has_key?(body["liveProps"], "tasks")
  end

  test "includes once props on initial page load", %{conn: conn} do
    conn =
      conn
      |> get(~p"/once_props")

    body = html_response(conn, 200)
    props = extract_page_data_from_html(body)

    assert props["props"]["plans"] == ["basic", "pro"]
    assert props["props"]["regular"] == "value"

    assert props["onceProps"] == %{
             "plans" => %{"prop" => "plans", "expiresAt" => nil}
           }
  end

  test "includes once props on Inertia request without except header", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/once_props")

    body = json_response(conn, 200)

    assert body["props"]["plans"] == ["basic", "pro"]
    assert body["props"]["regular"] == "value"

    assert body["onceProps"] == %{
             "plans" => %{"prop" => "plans", "expiresAt" => nil}
           }
  end

  test "excludes once props when key is in X-Inertia-Except-Once-Props header", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-except-once-props", "plans")
      |> get(~p"/once_props")

    body = json_response(conn, 200)

    # plans should be excluded from props but metadata should still be present
    refute Map.has_key?(body["props"], "plans")
    assert body["props"]["regular"] == "value"

    assert body["onceProps"] == %{
             "plans" => %{"prop" => "plans", "expiresAt" => nil}
           }
  end

  test "includes once props when fresh: true is set", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-except-once-props", "plans")
      |> get(~p"/once_props_fresh")

    body = json_response(conn, 200)

    # plans should be included despite being in except header because fresh: true
    assert body["props"]["plans"] == ["basic", "pro"]

    assert body["onceProps"] == %{
             "plans" => %{"prop" => "plans", "expiresAt" => nil}
           }
  end

  test "includes once props when explicitly requested in partial reload", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-partial-component", "Home")
      |> put_req_header("x-inertia-partial-data", "plans")
      |> put_req_header("x-inertia-except-once-props", "plans")
      |> get(~p"/once_props")

    body = json_response(conn, 200)

    # plans should be included because it's explicitly requested
    assert body["props"]["plans"] == ["basic", "pro"]
  end

  test "includes expiration timestamp in onceProps", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/once_props_with_expiration")

    body = json_response(conn, 200)

    assert body["props"]["rates"] == [1.0, 1.5]

    # expiresAt should be a timestamp in milliseconds (approximately 1 hour from now)
    expires_at = body["onceProps"]["rates"]["expiresAt"]
    assert is_integer(expires_at)

    now_ms = DateTime.utc_now() |> DateTime.to_unix(:millisecond)
    one_hour_ms = 3600 * 1000

    # Allow 10 seconds of tolerance
    assert expires_at > now_ms + one_hour_ms - 10_000
    assert expires_at < now_ms + one_hour_ms + 10_000
  end

  test "uses custom key from as: option", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/once_props_with_custom_key")

    body = json_response(conn, 200)

    assert body["props"]["member_roles"] == ["admin", "user"]

    # The key in onceProps should be "roles" (the custom key)
    # but the prop name should still be "member_roles"
    assert body["onceProps"] == %{
             "roles" => %{"prop" => "member_roles", "expiresAt" => nil}
           }
  end

  test "excludes once prop when custom key is in except header", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-except-once-props", "roles")
      |> get(~p"/once_props_with_custom_key")

    body = json_response(conn, 200)

    # member_roles should be excluded because "roles" (the custom key) is in except header
    refute Map.has_key?(body["props"], "member_roles")

    assert body["onceProps"] == %{
             "roles" => %{"prop" => "member_roles", "expiresAt" => nil}
           }
  end

  test "camelizes keys in onceProps metadata", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/once_props_camelized")

    body = json_response(conn, 200)

    assert body["props"]["userPlans"] == ["basic", "pro"]

    assert body["onceProps"] == %{
             "userPlans" => %{"prop" => "userPlans", "expiresAt" => nil}
           }
  end

  test "handles once prop combined with deferred", %{conn: conn} do
    conn =
      conn
      |> get(~p"/once_props_with_deferred")

    body = html_response(conn, 200)
    props = extract_page_data_from_html(body)

    # Deferred props are not included on initial load
    refute Map.has_key?(props["props"], "permissions")

    # But onceProps metadata should be present
    assert props["onceProps"] == %{
             "permissions" => %{"prop" => "permissions", "expiresAt" => nil}
           }

    # And deferredProps should list it
    assert props["deferredProps"]["default"] == ["permissions"]
  end

  test "resolves deferred once prop when requested in partial reload", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-partial-component", "Home")
      |> put_req_header("x-inertia-partial-data", "permissions")
      |> get(~p"/once_props_with_deferred")

    body = json_response(conn, 200)

    assert body["props"]["permissions"] == ["read", "write"]
  end

  # Scroll props tests

  describe "scroll props" do
    test "includes scroll props in initial page load", %{conn: conn} do
      conn = get(conn, ~p"/scroll_props")
      html = html_response(conn, 200)
      props = extract_page_data_from_html(html)

      # Props should include the paginated data under the wrapper key. The meta is
      # surfaced via scrollProps (below), not echoed in the prop value.
      assert props["props"]["users"] == %{
               "data" => [%{"id" => 1, "name" => "Alice"}, %{"id" => 2, "name" => "Bob"}]
             }

      # Regular props should also be included
      assert props["props"]["regular"] == "value"

      # mergeProps should include the data path
      assert "users.data" in props["mergeProps"]

      # scrollProps should include pagination metadata
      assert props["scrollProps"] == %{
               "users" => %{
                 "pageName" => "page",
                 "currentPage" => 1,
                 "previousPage" => nil,
                 "nextPage" => 2
               }
             }
    end

    test "includes scroll props in XHR request", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> get(~p"/scroll_props")

      body = json_response(conn, 200)

      assert body["props"]["users"]["data"] == [
               %{"id" => 1, "name" => "Alice"},
               %{"id" => 2, "name" => "Bob"}
             ]

      assert "users.data" in body["mergeProps"]
      assert body["scrollProps"]["users"]["currentPage"] == 1
    end

    test "supports custom wrapper key", %{conn: conn} do
      conn = get(conn, ~p"/scroll_props_with_custom_wrapper")
      html = html_response(conn, 200)
      props = extract_page_data_from_html(html)

      # mergeProps should use the custom wrapper key
      assert "users.items" in props["mergeProps"]
    end

    test "supports custom page_name option", %{conn: conn} do
      conn = get(conn, ~p"/scroll_props_with_custom_page_name")
      html = html_response(conn, 200)
      props = extract_page_data_from_html(html)

      assert props["scrollProps"]["users"]["pageName"] == "users_page"
    end

    test "supports lazy evaluation with functions", %{conn: conn} do
      conn = get(conn, ~p"/scroll_props_lazy")
      html = html_response(conn, 200)
      props = extract_page_data_from_html(html)

      assert props["props"]["users"]["data"] == [%{"id" => 1}]
      assert "users.data" in props["mergeProps"]
      assert props["scrollProps"]["users"]["currentPage"] == 1
    end

    test "camelizes scroll prop keys when camelize_props is enabled", %{conn: conn} do
      conn = get(conn, ~p"/scroll_props_camelized")
      html = html_response(conn, 200)
      props = extract_page_data_from_html(html)

      # Prop key should be camelized
      assert Map.has_key?(props["props"], "userList")
      refute Map.has_key?(props["props"], "user_list")

      # mergeProps should use camelized key
      assert "userList.data" in props["mergeProps"]

      # scrollProps should use camelized key
      assert Map.has_key?(props["scrollProps"], "userList")
    end

    test "supports custom metadata function", %{conn: conn} do
      conn = get(conn, ~p"/scroll_props_with_custom_metadata")
      html = html_response(conn, 200)
      props = extract_page_data_from_html(html)

      assert props["scrollProps"]["users"] == %{
               "pageName" => "p",
               "currentPage" => 5,
               "previousPage" => 4,
               "nextPage" => 6
             }

      # Custom wrapper should be used
      assert "users.entries" in props["mergeProps"]
    end

    test "supports Scrivener.Page via the Inertia.Paginated protocol", %{conn: conn} do
      conn = get(conn, ~p"/scroll_props_scrivener")
      html = html_response(conn, 200)
      props = extract_page_data_from_html(html)

      # Entries are placed under the uniform "data" wrapper
      assert props["props"]["users"] == %{
               "data" => [%{"id" => 1, "name" => "Alice"}, %{"id" => 2, "name" => "Bob"}]
             }

      assert "users.data" in props["mergeProps"]

      assert props["scrollProps"]["users"] == %{
               "pageName" => "page",
               "currentPage" => 2,
               "previousPage" => 1,
               "nextPage" => 3
             }
    end

    test "supports a Flop {records, meta} tuple", %{conn: conn} do
      conn = get(conn, ~p"/scroll_props_flop")
      html = html_response(conn, 200)
      props = extract_page_data_from_html(html)

      assert props["props"]["users"] == %{
               "data" => [%{"id" => 1, "name" => "Alice"}, %{"id" => 2, "name" => "Bob"}]
             }

      assert "users.data" in props["mergeProps"]

      assert props["scrollProps"]["users"] == %{
               "pageName" => "page",
               "currentPage" => 2,
               "previousPage" => 1,
               "nextPage" => 3
             }
    end

    test "applies a :transform function to each entry", %{conn: conn} do
      conn = get(conn, ~p"/scroll_props_with_transform")
      html = html_response(conn, 200)
      props = extract_page_data_from_html(html)

      assert props["props"]["users"] == %{"data" => [%{"id" => 1}, %{"id" => 2}]}
      assert props["scrollProps"]["users"]["currentPage"] == 1
    end

    test "includes opt-in :meta alongside the entries under the parent key", %{conn: conn} do
      conn = get(conn, ~p"/scroll_props_with_meta")
      html = html_response(conn, 200)
      props = extract_page_data_from_html(html)

      assert props["props"]["users"] == %{
               "data" => [%{"id" => 1, "name" => "Alice"}, %{"id" => 2, "name" => "Bob"}],
               "meta" => %{"total" => 6, "pages" => 3}
             }

      # scrollProps still drives the component independently of the prop meta.
      assert props["scrollProps"]["users"]["currentPage"] == 1
      assert props["scrollProps"]["users"]["nextPage"] == 2
    end

    test "camelizes a multi-word wrapper key consistently in the prop and merge path",
         %{conn: conn} do
      conn = get(conn, ~p"/scroll_props_camelized_wrapper")
      html = html_response(conn, 200)
      props = extract_page_data_from_html(html)

      # The wrapper key is camelized in both the prop value and the merge path.
      assert props["props"]["userList"] == %{"dataItems" => [%{"id" => 1}]}
      assert "userList.dataItems" in props["mergeProps"]
    end

    test "applies a :transform function on the legacy map shape", %{conn: conn} do
      conn = get(conn, ~p"/scroll_props_legacy_transform")
      html = html_response(conn, 200)
      props = extract_page_data_from_html(html)

      # transform drops the :secret field; meta is not echoed in the prop
      assert props["props"]["users"] == %{"data" => [%{"id" => 1}, %{"id" => 2}]}
      assert props["scrollProps"]["users"]["currentPage"] == 1
    end

    test "a custom :metadata function handles cursor-based Flop without raising", %{conn: conn} do
      conn = get(conn, ~p"/scroll_props_flop_cursor_custom_metadata")
      html = html_response(conn, 200)
      props = extract_page_data_from_html(html)

      assert props["props"]["users"] == %{"data" => [%{"id" => 1, "name" => "Alice"}]}

      assert props["scrollProps"]["users"] == %{
               "pageName" => "after",
               "currentPage" => "xyz",
               "previousPage" => nil,
               "nextPage" => "def"
             }
    end

    test "raises a helpful error when the :meta function returns a non-map", %{conn: conn} do
      assert_raise ArgumentError, ~r/:meta function must return a map/, fn ->
        get(conn, ~p"/scroll_props_invalid_meta")
      end
    end

    test "raises a helpful error for a {entries, meta} tuple whose meta is unsupported",
         %{conn: conn} do
      assert_raise ArgumentError, ~r/does not implement the Inertia.Paginated protocol/, fn ->
        get(conn, ~p"/scroll_props_invalid_tuple")
      end
    end
  end

  # Shared Props Tests

  describe "shared props" do
    test "assign_shared_prop tags props and they appear in sharedProps JSON response", %{
      conn: conn
    } do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> get(~p"/shared_props_via_assign")

      body = json_response(conn, 200)

      assert body["props"]["current_user"] == %{"id" => 1, "name" => "Alice"}
      assert body["props"]["other"] == "value"
      assert body["sharedProps"] == ["current_user"]
    end

    test "inertia_share in inline prop maps", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> get(~p"/shared_props_via_inline")

      body = json_response(conn, 200)

      assert body["props"]["current_user"] == %{"id" => 1}
      assert body["props"]["other"] == "value"
      assert body["sharedProps"] == ["current_user"]
    end

    test "sharedProps appears in HTML (CSR) page data", %{conn: conn} do
      conn = get(conn, ~p"/shared_props_via_assign")
      body = html_response(conn, 200)
      props = extract_page_data_from_html(body)

      assert props["props"]["current_user"] == %{"id" => 1, "name" => "Alice"}
      assert props["sharedProps"] == ["current_user"]
    end

    test "composability with inertia_merge", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> get(~p"/shared_props_with_merge")

      body = json_response(conn, 200)

      assert body["props"]["items"] == ["a", "b"]
      assert body["sharedProps"] == ["items"]
      assert body["mergeProps"] == ["items"]
    end

    test "composability with inertia_defer", %{conn: conn} do
      conn = get(conn, ~p"/shared_props_with_defer")
      body = html_response(conn, 200)
      props = extract_page_data_from_html(body)

      assert props["sharedProps"] == ["items"]
      assert props["deferredProps"]["default"] == ["items"]
    end

    test "sharedProps respects camelization of keys", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> get(~p"/shared_props_camelized")

      body = json_response(conn, 200)

      assert body["props"]["currentUser"] == %{"id" => 1}
      assert body["props"]["otherThing"] == "value"
      assert body["sharedProps"] == ["currentUser"]
    end

    test "sharedProps is omitted from response when empty", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> get(~p"/shared_props_empty")

      body = json_response(conn, 200)

      refute Map.has_key?(body, "sharedProps")
    end

    test "inertia_shared_props/1 test helper", %{conn: conn} do
      conn = get(conn, ~p"/shared_props_via_assign")

      assert Inertia.Testing.inertia_shared_props(conn) == ["current_user"]
    end

    test "inertia_shared_props/1 returns empty list when no shared props", %{conn: conn} do
      conn = get(conn, ~p"/shared_props_empty")

      assert Inertia.Testing.inertia_shared_props(conn) == []
    end
  end

  # Preserve Fragment Tests

  test "includes preserveFragment in JSON response when preserve_fragment is called", %{
    conn: conn
  } do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/preserved_fragment")

    body = json_response(conn, 200)
    assert body["preserveFragment"] == true
  end

  test "does not include preserveFragment by default", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/")

    body = json_response(conn, 200)
    refute Map.has_key?(body, "preserveFragment")
  end

  test "preserveFragment survives redirect and is consumed after one use", %{conn: conn} do
    # First, trigger a redirect with preserve_fragment
    conn =
      conn
      |> get(~p"/redirect_with_preserved_fragment")

    assert redirected_to(conn) == ~p"/"

    # After the redirect, the session flag should carry over
    conn =
      conn
      |> recycle()
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/")

    body = json_response(conn, 200)
    assert body["preserveFragment"] == true

    # On the next request, the flag should be consumed (one-shot)
    conn =
      conn
      |> recycle()
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/")

    body = json_response(conn, 200)
    refute Map.has_key?(body, "preserveFragment")
  end

  test "includes preserveFragment in HTML response when preserve_fragment is called", %{
    conn: conn
  } do
    conn = get(conn, ~p"/preserved_fragment")
    body = html_response(conn, 200)
    props = extract_page_data_from_html(body)

    assert props["preserveFragment"] == true
  end

  # Nested Prop Tests

  describe "nested prop types" do
    test "nested optional inside closure is excluded on initial load", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> get(~p"/nested_optional")

      body = json_response(conn, 200)

      # User should be included, but nested optional token should be excluded
      assert body["props"]["auth"]["user"] == "Alice"
      refute Map.has_key?(body["props"]["auth"], "token")
    end

    test "nested optional is included when explicitly requested in partial reload", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "auth.token")
        |> get(~p"/nested_optional")

      body = json_response(conn, 200)

      assert body["props"]["auth"]["token"] == "secret-token"
      refute Map.has_key?(body["props"]["auth"], "user")
    end

    test "nested defer inside closure generates deferredProps with dot-path", %{conn: conn} do
      conn = get(conn, ~p"/nested_defer")
      body = html_response(conn, 200)
      props = extract_page_data_from_html(body)

      # User should be present, permissions should be deferred
      assert props["props"]["auth"]["user"] == "Alice"
      refute Map.has_key?(props["props"]["auth"], "permissions")
      assert props["deferredProps"]["default"] == ["auth.permissions"]
    end

    test "nested defer is resolved on partial reload", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "auth.permissions")
        |> get(~p"/nested_defer")

      body = json_response(conn, 200)

      assert body["props"]["auth"]["permissions"] == ["read", "write"]
      refute Map.has_key?(body["props"]["auth"], "user")
    end

    test "nested merge inside closure generates mergeProps with dot-path", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> get(~p"/nested_merge")

      body = json_response(conn, 200)

      assert body["props"]["feed"]["posts"] == ["post1", "post2"]
      assert body["props"]["feed"]["meta"] == "info"
      assert body["mergeProps"] == ["feed.posts"]
    end

    test "nested deep_merge inside closure generates deepMergeProps with dot-path", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> get(~p"/nested_deep_merge")

      body = json_response(conn, 200)

      assert body["props"]["feed"]["posts"] == %{"items" => [1, 2]}
      assert body["props"]["feed"]["meta"] == "info"
      assert body["deepMergeProps"] == ["feed.posts"]
    end

    test "nested always prop is included when requesting specific sibling in partial", %{
      conn: conn
    } do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "auth.user")
        |> get(~p"/nested_always")

      body = json_response(conn, 200)

      # The requested child
      assert body["props"]["auth"]["user"] == "Alice"
      # The always prop should be included even though only auth.user was requested
      assert body["props"]["auth"]["role"] == "admin"
      refute Map.has_key?(body["props"], "other")
    end

    test "dot-path partial filtering returns only the requested nested key", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "auth.permissions")
        |> get(~p"/nested_partial_dot_path")

      body = json_response(conn, 200)

      assert body["props"]["auth"]["permissions"] == ["read", "write"]
      refute Map.has_key?(body["props"]["auth"], "user")
      refute Map.has_key?(body["props"]["auth"], "token")
    end

    test "requesting parent key returns full map including all children", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "auth")
        |> get(~p"/nested_partial_dot_path")

      body = json_response(conn, 200)

      assert body["props"]["auth"] == %{
               "user" => "Alice",
               "permissions" => ["read", "write"],
               "token" => "secret"
             }

      refute Map.has_key?(body["props"], "other")
    end

    test "parent_was_resolved: closure returns all children without individual listing", %{
      conn: conn
    } do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "auth")
        |> get(~p"/nested_parent_resolved")

      body = json_response(conn, 200)

      # Since auth is a closure, requesting "auth" should return ALL children
      assert body["props"]["auth"] == %{"user" => "Alice", "token" => "secret"}
      refute Map.has_key?(body["props"], "other")
    end

    test "two-level unwrapping generates both deferred and merge metadata", %{conn: conn} do
      conn = get(conn, ~p"/nested_two_level_unwrap")
      body = html_response(conn, 200)
      props = extract_page_data_from_html(body)

      assert props["deferredProps"]["default"] == ["stats"]
      assert "stats" in props["mergeProps"]
    end

    test "nested once prop generates onceProps with dot-path", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> get(~p"/nested_once")

      body = json_response(conn, 200)

      assert body["props"]["auth"]["user"] == "Alice"
      assert body["props"]["auth"]["plans"] == ["basic", "pro"]

      assert body["onceProps"] == %{
               "auth.plans" => %{"prop" => "auth.plans", "expiresAt" => nil}
             }
    end

    test "camelization with nested prop types uses camelized dot-paths", %{conn: conn} do
      conn = get(conn, ~p"/nested_camelized")
      body = html_response(conn, 200)
      props = extract_page_data_from_html(body)

      assert props["props"]["userProfile"]["fullName"] == "Alice"
      refute Map.has_key?(props["props"]["userProfile"], "accessLevel")
      assert props["deferredProps"]["default"] == ["userProfile.accessLevel"]
    end

    test "nested scroll prop generates correct dot-path merge paths", %{conn: conn} do
      conn = get(conn, ~p"/nested_scroll")
      body = html_response(conn, 200)
      props = extract_page_data_from_html(body)

      assert props["props"]["feed"]["posts"]["data"] == [%{"id" => 1}]
      assert props["props"]["feed"]["title"] == "My Feed"
      assert "feed.posts.data" in props["mergeProps"]

      assert props["scrollProps"] == %{
               "feed.posts" => %{
                 "pageName" => "page",
                 "currentPage" => 1,
                 "previousPage" => nil,
                 "nextPage" => 2
               }
             }
    end

    test "plain nested map does NOT set parent_was_resolved", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "auth.user")
        |> get(~p"/nested_plain_map_partial")

      body = json_response(conn, 200)

      # Only the specifically requested nested key should be present
      assert body["props"]["auth"]["user"] == "Alice"
      refute Map.has_key?(body["props"]["auth"], "token")
    end

    test "nested except filtering with dot-paths excludes only the specified key", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-except", "auth.token")
        |> get(~p"/nested_partial_dot_path")

      body = json_response(conn, 200)

      assert body["props"]["auth"]["user"] == "Alice"
      assert body["props"]["auth"]["permissions"] == ["read", "write"]
      refute Map.has_key?(body["props"]["auth"], "token")
    end

    test "reset with nested merge props excludes path from mergeProps", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-reset", "feed.posts")
        |> get(~p"/nested_merge")

      body = json_response(conn, 200)

      assert body["props"]["feed"]["posts"] == ["post1", "post2"]
      refute body["mergeProps"]
    end

    test "nested once with except-once-props dot-path excludes value but keeps metadata", %{
      conn: conn
    } do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-except-once-props", "auth.plans")
        |> get(~p"/nested_once")

      body = json_response(conn, 200)

      assert body["props"]["auth"]["user"] == "Alice"
      refute Map.has_key?(body["props"]["auth"], "plans")

      assert body["onceProps"] == %{
               "auth.plans" => %{"prop" => "auth.plans", "expiresAt" => nil}
             }
    end

    # The closure is not called to look for once props inside it: that would
    # run whatever the reload skipped it to avoid. The client keeps the
    # once metadata the full response gave it, merging a partial response's
    # `onceProps` into its own.
    test "partial reload excluding nested once parent does not resolve the parent", %{
      conn: conn
    } do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "regular")
        |> get(~p"/nested_once")

      body = json_response(conn, 200)

      assert body["props"]["regular"] == "value"
      refute Map.has_key?(body["props"], "auth")
      refute body["onceProps"]
    end

    test "except-once-props bypassed when parent path is in partial data", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "auth")
        |> put_req_header("x-inertia-except-once-props", "auth.plans")
        |> get(~p"/nested_once")

      body = json_response(conn, 200)

      assert body["props"]["auth"]["user"] == "Alice"
      assert body["props"]["auth"]["plans"] == ["basic", "pro"]
    end

    test "except-once-props bypassed when exact path is in partial data", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "auth.plans")
        |> put_req_header("x-inertia-except-once-props", "auth.plans")
        |> get(~p"/nested_once")

      body = json_response(conn, 200)

      assert body["props"]["auth"]["plans"] == ["basic", "pro"]
    end

    test "two-level unwrap resolves deferred value on partial reload", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-inertia", "true")
        |> put_req_header("x-inertia-version", @current_version)
        |> put_req_header("x-inertia-partial-component", "Home")
        |> put_req_header("x-inertia-partial-data", "stats")
        |> get(~p"/nested_two_level_unwrap")

      body = json_response(conn, 200)

      assert body["props"]["stats"] == "data"
    end
  end

  # Vary header tests

  test "sets Vary: X-Inertia header on all responses", %{conn: conn} do
    # Non-Inertia HTML response
    conn = get(conn, ~p"/")
    assert "X-Inertia" in get_resp_header(conn, "vary")
  end

  test "sets Vary: X-Inertia on Inertia JSON responses", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/")

    assert "X-Inertia" in get_resp_header(conn, "vary")
  end

  test "sets Vary: X-Inertia on non-Inertia responses", %{conn: conn} do
    conn = get(conn, ~p"/non_inertia")
    assert "X-Inertia" in get_resp_header(conn, "vary")
  end

  # clearHistory session persistence tests

  test "clearHistory survives redirect and is consumed after one use", %{conn: conn} do
    conn = get(conn, ~p"/redirect_with_clear_history")
    assert redirected_to(conn) == ~p"/"

    # After the redirect, clearHistory should carry over
    conn =
      conn
      |> recycle()
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/")

    body = json_response(conn, 200)
    assert body["clearHistory"] == true

    # On the next request, the flag should be consumed (one-shot)
    conn =
      conn
      |> recycle()
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/")

    body = json_response(conn, 200)
    refute Map.has_key?(body, "clearHistory")
  end

  # Flash as top-level key tests

  test "flash appears at top level of JSON response", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/")

    body = json_response(conn, 200)
    assert body["flash"] == %{}
    refute Map.has_key?(body["props"], "flash")
  end

  test "flash appears at top level of HTML response", %{conn: conn} do
    conn = get(conn, ~p"/")
    body = html_response(conn, 200)
    props = extract_page_data_from_html(body)

    assert props["flash"] == %{}
    refute Map.has_key?(props["props"], "flash")
  end

  test "overridden flash prop is extracted to top level", %{conn: conn} do
    conn = get(conn, ~p"/overridden_flash")
    body = html_response(conn, 200)
    props = extract_page_data_from_html(body)

    assert props["flash"] == %{"foo" => "bar"}
    refute Map.has_key?(props["props"], "flash")
  end

  test "inertia_flash/1 testing helper", %{conn: conn} do
    conn = get(conn, ~p"/")
    assert Inertia.Testing.inertia_flash(conn) == %{}
  end

  # Hash fragment redirect tests

  test "redirects with fragment return 409 with X-Inertia-Redirect header", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/redirect_with_fragment")

    assert response(conn, 409)
    assert get_resp_header(conn, "x-inertia-redirect") == ["/page#section"]
  end

  test "fragment redirect skipped for prefetch requests", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("purpose", "prefetch")
      |> get(~p"/redirect_with_fragment")

    assert response(conn, 302)
    assert get_resp_header(conn, "location") == ["/page#section"]
    assert get_resp_header(conn, "x-inertia-redirect") == []
  end

  # Empty response handling tests

  test "empty Inertia response redirects back to referer path", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("referer", "http://localhost/previous")
      |> get(~p"/empty_response")

    assert response(conn, 303)
    assert get_resp_header(conn, "location") == ["/previous"]
  end

  test "empty Inertia response redirects to / when no referer", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/empty_response")

    assert response(conn, 303)
    assert get_resp_header(conn, "location") == ["/"]
  end

  test "non-Inertia empty response is not redirected", %{conn: conn} do
    conn = get(conn, ~p"/empty_response")
    assert response(conn, 200)
  end

  # Prepend merge support tests

  test "prepend props appear in both mergeProps and prependProps", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/prepend_props")

    body = json_response(conn, 200)

    assert body["props"]["a"] == "a"
    assert body["props"]["b"] == "b"
    assert body["props"]["c"] == "c"

    merge_props = body["mergeProps"]
    assert "a" in merge_props
    assert "b" in merge_props

    assert body["prependProps"] == ["a"]
  end

  # matchPropsOn tests

  test "matchPropsOn includes match keys for merge/prepend/deep_merge props", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/match_props_on")

    body = json_response(conn, 200)

    assert body["props"]["users"] == [%{"id" => 1}]
    assert body["props"]["items"] == [%{"id" => 2}]
    assert body["props"]["data"] == %{"a" => 1}

    assert Enum.sort(body["matchPropsOn"]) == [
             "data.key",
             "items.id",
             "posts.id",
             "posts.slug",
             "users.id"
           ]
  end

  # Scroll prop reset field tests

  test "scroll props include reset: true when data path is in reset header", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-reset", "users.data")
      |> get(~p"/scroll_props_with_reset")

    body = json_response(conn, 200)

    # Reset should be present in scroll metadata
    assert body["scrollProps"]["users"]["reset"] == true

    # mergeProps should NOT include the reset path
    refute body["mergeProps"]
  end

  test "scroll props do not include reset when data path is not in reset header", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> get(~p"/scroll_props_with_reset")

    body = json_response(conn, 200)

    refute Map.has_key?(body["scrollProps"]["users"], "reset")
    assert "users.data" in body["mergeProps"]
  end

  # SSR path exclusion tests

  test "excludes paths from SSR based on string prefix config", %{conn: conn} do
    Application.put_env(:inertia, :ssr_exclude_paths, ["/ssr_excluded"])

    on_exit(fn -> Application.delete_env(:inertia, :ssr_exclude_paths) end)

    # Since SSR server isn't running, this verifies that SSR detection is disabled
    # for excluded paths (no SSR error raised)
    conn = get(conn, ~p"/ssr_excluded")
    assert html_response(conn, 200)
  end

  test "excludes paths from SSR based on regex pattern config", %{conn: conn} do
    Application.put_env(:inertia, :ssr_exclude_paths, [~r/^\/ssr_/])

    on_exit(fn -> Application.delete_env(:inertia, :ssr_exclude_paths) end)

    conn = get(conn, ~p"/ssr_excluded")
    assert html_response(conn, 200)
  end

  # Scroll props with prepend merge intent

  test "scroll props use prependProps when merge intent is prepend", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-infinite-scroll-merge-intent", "prepend")
      |> get(~p"/scroll_props_prepend")

    body = json_response(conn, 200)

    assert "users.data" in body["mergeProps"]
    assert "users.data" in body["prependProps"]
  end

  test "scroll props do not use prependProps when merge intent is append", %{conn: conn} do
    conn =
      conn
      |> put_req_header("x-inertia", "true")
      |> put_req_header("x-inertia-version", @current_version)
      |> put_req_header("x-inertia-infinite-scroll-merge-intent", "append")
      |> get(~p"/scroll_props_prepend")

    body = json_response(conn, 200)

    assert "users.data" in body["mergeProps"]
    refute body["prependProps"]
  end

  # Testing utilities tests

  test "inertia_page/1 returns the full page object", %{conn: conn} do
    conn = get(conn, ~p"/")
    page = Inertia.Testing.inertia_page(conn)

    assert page[:component] == "Home"
    assert is_map(page[:props])
    assert page[:flash] == %{}
  end

  test "inertia_deferred_props/1 returns deferred prop groups", %{conn: conn} do
    conn = get(conn, ~p"/deferred_props")
    deferred = Inertia.Testing.inertia_deferred_props(conn)

    assert Map.has_key?(deferred, "default")
  end

  test "inertia_merge_props/1 returns merge prop keys", %{conn: conn} do
    conn = get(conn, ~p"/merge_props")
    merge = Inertia.Testing.inertia_merge_props(conn)

    assert "a" in merge
    assert "b" in merge
  end

  test "inertia_scroll_props/1 returns scroll metadata", %{conn: conn} do
    conn = get(conn, ~p"/scroll_props")
    scroll = Inertia.Testing.inertia_scroll_props(conn)

    assert Map.has_key?(scroll, "users")
    assert scroll["users"]["currentPage"] == 1
  end

  test "inertia_once_props/1 returns once prop metadata", %{conn: conn} do
    conn = get(conn, ~p"/once_props")
    once = Inertia.Testing.inertia_once_props(conn)

    assert Map.has_key?(once, "plans")
    assert once["plans"]["prop"] == "plans"
  end

  defp extract_page_data_from_html(raw_html) do
    {:ok, html} = Floki.parse_document(raw_html)

    json_data =
      html
      |> Floki.find("script[data-page=app]")
      |> Floki.text(js: true)

    Jason.decode!(json_data)
  end
end
