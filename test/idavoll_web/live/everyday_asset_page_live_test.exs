defmodule IdavollWeb.EverydayAssetPageLiveTest do
  @moduledoc "Spec 0015, section 3: what a visitor needs first, and redaction out of the way."
  use IdavollWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.{Accounts, Catalogue}

  setup do
    admin = admin_fixture()
    owner = user_fixture()
    colleague = user_fixture()
    team = team_fixture(admin)

    for u <- [owner, colleague],
        do: {:ok, _} = Accounts.add_member(scope_for(admin), team.id, u.email)

    {:ok, asset} =
      Catalogue.register_asset(scope_for(owner), %{
        "title" => "Weekly report",
        "summary" => "Builds the Monday numbers",
        "asset_type" => "script",
        "source_kind" => "inline_text",
        "registered_via" => "snippet",
        "execution_environment" => "user_machine",
        "content" => "print('hi')",
        "prerequisites" => [%{"kind" => "software", "description" => "Python 3.11"}]
      })

    {:ok, _} = Catalogue.share(scope_for(owner), asset, [team.id])
    %{owner: owner, colleague: colleague, asset: asset}
  end

  test "what you need comes before how to use it", %{
    conn: conn,
    colleague: colleague,
    asset: asset
  } do
    {:ok, view, html} = live(log_in_user(conn, colleague), ~p"/assets/#{asset.id}")

    assert has_element?(view, "#asset-prerequisites", "Python 3.11")
    {needs, _} = :binary.match(html, "id=\"asset-prerequisites\"")
    {how, _} = :binary.match(html, "id=\"how-to-use\"")
    assert needs < how
  end

  test "no empty You will need section", %{conn: conn, owner: owner} do
    {:ok, bare} =
      Catalogue.register_asset(scope_for(owner), %{
        "title" => "Bare prompt",
        "summary" => "Nothing needed",
        "asset_type" => "prompt",
        "source_kind" => "inline_text",
        "registered_via" => "snippet",
        "execution_environment" => "chat_platform",
        "content" => "Hello"
      })

    {:ok, view, _} = live(log_in_user(conn, owner), ~p"/assets/#{bare.id}")
    refute has_element?(view, "#asset-prerequisites")
  end

  test "the owner finds redaction behind Something leaked?", %{
    conn: conn,
    owner: owner,
    asset: asset
  } do
    {:ok, view, _} = live(log_in_user(conn, owner), ~p"/assets/#{asset.id}")

    assert has_element?(view, "#asset-redaction[hidden] #redact-form")
    assert has_element?(view, "#leak-toggle[aria-expanded=false]")
    view |> element("#leak-toggle") |> render_click()
    refute has_element?(view, "#asset-redaction[hidden]")
  end

  test "a visitor never sees redaction", %{conn: conn, colleague: colleague, asset: asset} do
    {:ok, view, _} = live(log_in_user(conn, colleague), ~p"/assets/#{asset.id}")
    refute has_element?(view, "#leak-toggle")
    refute has_element?(view, "#redact-form")
  end

  test "the owner's sidebar starts with who can see it", %{conn: conn, owner: owner, asset: asset} do
    {:ok, _view, html} = live(log_in_user(conn, owner), ~p"/assets/#{asset.id}")
    {share, _} = :binary.match(html, "id=\"share-form\"")
    {counts, _} = :binary.match(html, "id=\"asset-usage-counts\"")
    assert share < counts
  end
end
