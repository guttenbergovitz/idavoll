defmodule IdavollWeb.EverydayRegistrationLiveTest do
  @moduledoc "Spec 0015, section 2: four visible fields, sharing in the same form, More details."
  use IdavollWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.{Accounts, Catalogue}

  setup %{conn: conn} do
    admin = admin_fixture()
    user = user_fixture()
    team = team_fixture(admin, "Finance")
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, user.email)

    %{conn: log_in_user(conn, user), user: user, admin: admin, team: team}
  end

  defp choose(conn, kind) do
    {:ok, view, _} = live(conn, ~p"/assets/new")
    view |> element("#kind-#{kind}") |> render_click()
    view
  end

  defp only_asset(user) do
    {:ok, [asset]} = Catalogue.list_my_assets(scope_for(user))
    {:ok, asset} = Catalogue.get_asset(scope_for(user), asset.id)
    asset
  end

  test "the optional fields sit in a closed More details section", %{conn: conn} do
    view = choose(conn, "prompt")

    assert has_element?(view, "#register-form #asset_title")
    assert has_element?(view, "#register-form #asset_summary")
    assert has_element?(view, "#register-form #asset_content")
    assert has_element?(view, "#visibility-hint")
    refute has_element?(view, "[name='share_team_ids[]'][checked]")
    assert has_element?(view, "#more-details[hidden] #asset_usage_notes")
    assert has_element?(view, "#more-details #asset_platform_id")
    refute has_element?(view, "#more-details #asset_title")
    assert has_element?(view, "#more-details-toggle[aria-expanded=false]")
  end

  test "a prompt saved with three fields is private", %{conn: conn, user: user} do
    view = choose(conn, "prompt")

    assert {:error, {:live_redirect, _}} =
             view
             |> form("#register-form",
               asset: %{title: "Meeting notes prompt", summary: "Summarises a meeting"}
             )
             |> render_submit(%{"asset" => %{"content" => "Summarise this meeting."}})

    asset = only_asset(user)
    assert asset.visibility == :private
  end

  test "ticking a team shares in the same save", %{conn: conn, user: user, team: team} do
    view = choose(conn, "prompt")

    assert {:error, {:live_redirect, _}} =
             view
             |> form("#register-form",
               asset: %{title: "Shared prompt", summary: "Summarises a meeting"}
             )
             |> render_submit(%{
               "asset" => %{"content" => "Summarise this meeting."},
               "share_team_ids" => [team.id]
             })

    asset = only_asset(user)
    assert asset.visibility == :teams
    assert Catalogue.shared_team_ids(asset) == [team.id]
  end

  test "an error inside More details opens it", %{conn: conn} do
    view = choose(conn, "prompt")

    html =
      view
      |> form("#register-form",
        asset: %{
          title: "Prompt",
          summary: "Does a thing",
          usage_notes: String.duplicate("x", 4100)
        }
      )
      |> render_submit(%{"asset" => %{"content" => "Hello"}})

    assert html =~ "4000"
    assert has_element?(view, "#more-details", "4000")
    refute has_element?(view, "#more-details[hidden]")
    assert has_element?(view, "#more-details-toggle[aria-expanded=true]")
  end

  test "the toggle opens and closes More details", %{conn: conn} do
    view = choose(conn, "prompt")
    view |> element("#more-details-toggle") |> render_click()
    refute has_element?(view, "#more-details[hidden]")
    view |> element("#more-details-toggle") |> render_click()
    assert has_element?(view, "#more-details[hidden]")
  end

  test "Something else saves without choosing a kind", %{conn: conn, user: user} do
    view = choose(conn, "other")
    view |> element("#mode-snippet") |> render_click()

    assert {:error, {:live_redirect, _}} =
             view
             |> form("#register-form", asset: %{title: "Odd thing", summary: "Hard to describe"})
             |> render_submit(%{"asset" => %{"content" => "notes"}})

    assert only_asset(user).asset_type == :other
  end

  test "someone in no team is told sharing comes later", %{conn: conn} do
    loner = user_fixture()
    conn = log_in_user(conn, loner)
    view = choose(conn, "prompt")

    assert has_element?(view, "#visibility-no-teams")
    refute has_element?(view, "[name='share_team_ids[]']")
  end

  test "the edit form groups details the same way, open from the start", %{conn: conn, user: user} do
    {:ok, asset} =
      Catalogue.register_asset(scope_for(user), %{
        "title" => "Prompt to edit",
        "summary" => "Summarises",
        "asset_type" => "prompt",
        "source_kind" => "inline_text",
        "registered_via" => "snippet",
        "execution_environment" => "chat_platform",
        "content" => "Hello"
      })

    {:ok, view, _} = live(conn, ~p"/assets/#{asset.id}/edit")
    refute has_element?(view, "#more-details[hidden]")
    assert has_element?(view, "#more-details #edit_prerequisites_text")
    view |> element("#more-details-toggle") |> render_click()
    assert has_element?(view, "#more-details[hidden]")
  end
end
