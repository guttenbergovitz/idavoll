defmodule IdavollWeb.SessionController do
  use IdavollWeb, :controller

  alias Idavoll.Accounts
  alias Idavoll.Accounts.OidcClient
  alias IdavollWeb.UserAuth

  def new(conn, _params) do
    render(conn, :new,
      page_title: "Sign in",
      oidc: OidcClient.config(),
      dev_sign_in?: Accounts.dev_sign_in_enabled?()
    )
  end

  @doc "Local sign-in for development and tests only (ADR 0003)."
  def create_dev(conn, %{"email" => email}) when is_binary(email) do
    case Accounts.dev_sign_in(email) do
      {:ok, user} ->
        UserAuth.log_in_user(conn, user)

      {:error, :dev_sign_in_disabled} ->
        conn |> put_status(:not_found) |> put_view(IdavollWeb.ErrorHTML) |> render(:"404")

      {:error, _reason} ->
        conn |> put_flash(:error, "That account cannot sign in.") |> redirect(to: ~p"/sign-in")
    end
  end

  def create_dev(conn, _params), do: redirect(conn, to: ~p"/sign-in")

  def delete(conn, _params) do
    conn
    |> put_flash(:info, "Signed out.")
    |> UserAuth.log_out_user()
  end
end
