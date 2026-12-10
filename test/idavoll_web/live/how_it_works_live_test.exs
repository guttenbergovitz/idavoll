defmodule IdavollWeb.HowItWorksLiveTest do
  use IdavollWeb.ConnCase

  import Phoenix.LiveViewTest

  test "is linked from the landing page and the navigation", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")
    assert has_element?(view, "#nav-how-it-works")
    assert has_element?(view, "#hero-how-it-works")

    {:ok, _view, html} =
      view |> element("#hero-how-it-works") |> render_click() |> follow_redirect(conn)

    assert html =~ "From one laptop"
  end

  test "diagrams respond to selection", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/how-it-works")

    for id <- ~w(how-compare how-journey how-ways how-access how-governance) do
      assert has_element?(view, "##{id}")
    end

    view |> element("#compare-after") |> render_click()
    assert has_element?(view, "#compare-after[aria-pressed=true]")

    view |> element("#journey-use") |> render_click()
    assert has_element?(view, "#journey-panel", "Request access")

    view |> element("#way-snippet") |> render_click()
    assert has_element?(view, "#way-snippet[aria-pressed=true]")
    assert has_element?(view, "#way-panel", "never runs it")

    view |> element("#kind-bot") |> render_click()
    assert has_element?(view, "#access-panel", "Join or invite")
  end

  test "ignores unknown selections", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/how-it-works")
    render_hook(view, "select", %{"group" => "journey", "id" => "nope"})
    render_hook(view, "select", %{"group" => "bogus", "id" => "x"})
    assert has_element?(view, "#journey-register[aria-pressed=true]")
  end
end
