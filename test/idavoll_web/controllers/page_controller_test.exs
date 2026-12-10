defmodule IdavollWeb.PageControllerTest do
  use IdavollWeb.ConnCase

  test "GET / renders the public landing page", %{conn: conn} do
    html = conn |> get(~p"/") |> html_response(200)

    for id <-
          ~w(landing-hero landing-problems landing-lifecycle landing-audience landing-name landing-not) do
      assert html =~ ~s(id="#{id}")
    end

    refute html =~ "Phoenix Framework"
  end
end
