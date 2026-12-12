defmodule IdavollWeb.RegisterLiveTest do
  use IdavollWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue

  setup %{conn: conn} do
    user = user_fixture(display_name: "Ada Lovelace")
    %{conn: log_in_user(conn, user), user: user}
  end

  defp snippet_form(view, extra \\ %{}) do
    form(view, "#register-form",
      asset:
        Map.merge(
          %{
            "title" => "Weekly report script",
            "summary" => "Builds the Monday numbers",
            "asset_type" => "script",
            "content" => "print('hi')",
            "execution_environment" => "user_machine",
            "usage_notes" => "Run it on Mondays.",
            "prerequisites_text" => "Python 3.11\nAccess to the shared drive"
          },
          extra
        )
    )
  end

  test "a snippet keeps its declared language and shows as a code block", %{
    conn: conn,
    user: user
  } do
    {:ok, view, _} = live(conn, ~p"/assets/new")
    assert has_element?(view, "#register-form select[name='asset[content_language]']")

    assert {:error, {:live_redirect, %{to: "/assets/" <> id} = to}} =
             view
             |> snippet_form(%{"content" => "def hi, do: :ok", "content_language" => "elixir"})
             |> render_submit()

    {:ok, asset} = Catalogue.get_asset(scope_for(user), id)
    assert asset.content_language == :elixir

    {:ok, show, _} = live(conn, to.to)
    assert has_element?(show, "#asset-snippet-block #asset-snippet-language", "Elixir")
    assert has_element?(show, "#asset-snippet.highlight span[class^=k]")
    assert has_element?(show, "#copy-content[data-target=asset-snippet]")
  end

  defp other_category_id(user) do
    {:ok, other} = Catalogue.get_category_by_key(scope_for(user), "other")
    other.id
  end

  test "requires sign-in" do
    assert {:error, {:redirect, %{to: "/sign-in"}}} = live(build_conn(), ~p"/assets/new")
  end

  test "pasting a snippet registers a private asset and shows it", %{conn: conn, user: user} do
    {:ok, view, _} = live(conn, ~p"/assets/new")
    assert has_element?(view, "#mode-snippet[aria-pressed=true]")
    assert has_element?(view, "#secrets-warning")

    assert {:error, {:live_redirect, %{to: "/assets/" <> id}}} =
             view |> snippet_form() |> render_submit()

    {:ok, asset} = Catalogue.get_asset(scope_for(user), id)
    assert asset.registered_via == :snippet

    assert Enum.map(asset.prerequisites, & &1.description) |> Enum.sort() == [
             "Access to the shared drive",
             "Python 3.11"
           ]

    {:ok, show, _} = live(conn, ~p"/assets/#{id}")
    assert has_element?(show, "#asset-snippet", "print('hi')")
    assert has_element?(show, "#copy-content")
    assert has_element?(show, "#asset-owner", "Ada Lovelace")
    assert has_element?(show, "#asset-not-reviewed")
    assert has_element?(show, "#asset-visibility", "Private")
  end

  test "linking registers an external reference with an open link", %{conn: conn, user: user} do
    {:ok, view, _} = live(conn, ~p"/assets/new")
    view |> element("#mode-external_reference") |> render_click()
    refute has_element?(view, "#secrets-warning")

    {:error, {:live_redirect, %{to: "/assets/" <> id}}} =
      view
      |> form("#register-form",
        asset: %{
          "title" => "Expense checker",
          "summary" => "Checks receipts",
          "asset_type" => "web_app",
          "external_url" => "https://expenses.example.com/start",
          "execution_environment" => "external_web"
        }
      )
      |> render_submit()

    {:ok, asset} = Catalogue.get_asset(scope_for(user), id)
    assert asset.source_kind == :external_url
    assert [%{kind: :open_link, url: "https://expenses.example.com/start"}] = asset.access_methods

    # S12: the destination host is visible and the link cannot reach back into Idavoll.
    {:ok, show, _} = live(conn, ~p"/assets/#{id}")
    assert has_element?(show, "#asset-link-host", "expenses.example.com")

    assert has_element?(
             show,
             ~s(#asset-link a[rel="noopener noreferrer"][href="https://expenses.example.com/start"])
           )
  end

  test "invalid input stays on the form with errors and creates nothing", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/assets/new")
    html = view |> snippet_form(%{"content" => "", "title" => "x"}) |> render_submit()

    assert html =~ "register-form"
    assert Idavoll.Repo.aggregate("assets", :count) == 0
  end

  test "a retried submission returns the asset already created by this form", %{
    conn: conn,
    user: user
  } do
    {:ok, view, _} = live(conn, ~p"/assets/new")
    key = :sys.get_state(view.pid).socket.assigns.idempotency_key

    # The first attempt reached the server, but the browser never saw the answer.
    params = %{
      "title" => "Weekly report script",
      "summary" => "Builds the Monday numbers",
      "asset_type" => "script",
      "content" => "print('hi')",
      "execution_environment" => "user_machine",
      "usage_notes" => "Run it on Mondays.",
      "content_language" => "text",
      "tags" => [],
      "category_id" => other_category_id(user),
      "registered_via" => "snippet",
      "source_kind" => "inline_text",
      "external_url" => nil,
      "access_methods" => [%{"kind" => "copy_content", "label" => "Copy", "position" => 0}],
      "prerequisites" => [
        %{"kind" => "other", "description" => "Python 3.11"},
        %{"kind" => "other", "description" => "Access to the shared drive"}
      ]
    }

    {:ok, first} = Catalogue.register_asset(scope_for(user), params, idempotency_key: key)

    assert {:error, {:live_redirect, %{to: to}}} = view |> snippet_form() |> render_submit()
    assert to == "/assets/#{first.id}"
    assert Idavoll.Repo.aggregate("assets", :count) == 1
  end

  test "owner-written HTML is shown as text, never rendered (S11)", %{conn: conn, user: user} do
    payload = ~s[<script>alert(1)</script><img src=x onerror=alert(2)>]

    {:ok, asset} =
      Catalogue.register_asset(scope_for(user), %{
        title: "Payload " <> payload,
        summary: payload,
        asset_type: :snippet,
        registered_via: :snippet,
        source_kind: :inline_text,
        content: payload,
        usage_notes: payload
      })

    {:ok, show, html} = live(conn, ~p"/assets/#{asset.id}")
    refute html =~ "<script>alert(1)</script>"
    refute html =~ "<img src=x"
    assert html =~ "&lt;script&gt;alert(1)&lt;/script&gt;"
    assert has_element?(show, "#asset-snippet", payload)
  end

  test "another member cannot open a private asset", %{user: user} do
    {:ok, asset} =
      Catalogue.register_asset(scope_for(user), %{
        title: "Private thing",
        summary: "Mine only",
        asset_type: :other,
        registered_via: :web_form,
        source_kind: :none
      })

    other = build_conn() |> log_in_user(user_fixture())
    assert {:error, {:live_redirect, %{to: "/"}}} = live(other, ~p"/assets/#{asset.id}")
  end

  test "untouched fields show no errors while typing", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/assets/new")

    # Browsers send an "_unused_" marker for every field the user has not touched yet.
    untouched = ~w(summary asset_type content external_url execution_environment usage_notes)
    markers = Map.new(untouched, &{"_unused_" <> &1, ""})
    blanks = Map.new(untouched, &{&1, ""})

    html =
      view
      |> element("#register-form")
      |> render_change(%{
        "_target" => ["asset", "title"],
        "asset" => blanks |> Map.merge(markers) |> Map.put("title", "Report")
      })

    refute html =~ "is required"
    refute html =~ "paste the snippet"
  end
end
