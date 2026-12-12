defmodule IdavollWeb.TeamsLiveTest do
  use IdavollWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  test "requires sign-in", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/sign-in"}}} = live(conn, ~p"/teams")
  end

  test "an administrator creates a team and adds a maintainer", %{conn: conn} do
    admin = admin_fixture()
    colleague = user_fixture(display_name: "Grace Hopper")
    {:ok, view, _html} = conn |> log_in_user(admin) |> live(~p"/teams")

    assert has_element?(view, "#teams-empty")

    view |> form("#create-team-form", team: %{name: "Finance"}) |> render_submit()
    assert has_element?(view, "#teams article", "Finance")

    [team] = Ash.read!(Idavoll.Accounts.Team, authorize?: false)

    view
    |> form("#add-member-#{team.id}", %{"email" => colleague.email, "role" => "maintainer"})
    |> render_submit()

    assert has_element?(view, "#teams article", "Grace Hopper")
  end

  test "members see teams but no management controls", %{conn: conn} do
    team = team_fixture()
    {:ok, view, _html} = conn |> log_in_user(user_fixture()) |> live(~p"/teams")

    assert has_element?(view, "#teams article", team.name)
    refute has_element?(view, "#create-team-form")
    refute has_element?(view, "#add-member-#{team.id}")
  end

  test "a forged add-member event from a non-maintainer is refused by policy", %{conn: conn} do
    team = team_fixture()
    member = user_fixture()
    {:ok, view, _html} = conn |> log_in_user(member) |> live(~p"/teams")

    render_hook(view, "add_member", %{
      "team_id" => team.id,
      "email" => member.email,
      "role" => "maintainer"
    })

    assert render(view) =~ "You cannot manage this team."
    {:ok, team} = Idavoll.Accounts.get_team(scope_for(member), team.id)
    assert team.memberships == []
  end

  test "the header shows the signed-in user and sign-out", %{conn: conn} do
    {:ok, view, _html} =
      conn |> log_in_user(user_fixture(display_name: "Ada Lovelace")) |> live(~p"/discover")

    assert has_element?(view, "#nav-user", "Ada Lovelace")
    assert has_element?(view, "#nav-sign-out")
    refute has_element?(view, "#nav-sign-in")
  end
end
