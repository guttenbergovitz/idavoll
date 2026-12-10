defmodule IdavollWeb.PageController do
  use IdavollWeb, :controller

  def home(conn, _params) do
    conn
    |> assign(:page_title, "Create. Share. Govern.")
    |> render(:home)
  end
end
