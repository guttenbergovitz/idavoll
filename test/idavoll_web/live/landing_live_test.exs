defmodule IdavollWeb.LandingLiveTest do
  use IdavollWeb.ConnCase

  import Phoenix.LiveViewTest

  test "renders the public landing page", %{conn: conn} do
    {:ok, view, html} = live(conn, ~p"/")

    for id <- ~w(landing-hero landing-problems landing-audience landing-name landing-not) do
      assert has_element?(view, "##{id}")
    end

    refute html =~ "Phoenix Framework"
    refute has_element?(view, "#detail-modal")
  end

  test "cards open and close a detail dialog", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/")

    for id <- ~w(create share govern) do
      view |> element("#card-#{id}") |> render_click()
      assert has_element?(view, "#detail-modal [role=dialog]")
      view |> element("#detail-close") |> render_click()
      refute has_element?(view, "#detail-modal")
    end
  end
end
