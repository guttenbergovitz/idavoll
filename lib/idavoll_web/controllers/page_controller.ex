defmodule IdavollWeb.PageController do
  use IdavollWeb, :controller

  def home(conn, _params) do
    render(conn, :home)
  end
end
