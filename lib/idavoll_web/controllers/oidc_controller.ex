defmodule IdavollWeb.OidcController do
  @moduledoc "OpenID Connect authorisation code flow with PKCE (ADR 0003, threat model T7)."
  use IdavollWeb, :controller

  require Logger

  alias Idavoll.Accounts
  alias Idavoll.Accounts.OidcClient
  alias IdavollWeb.UserAuth

  def login(conn, _params) do
    case OidcClient.build_authorization_request(redirect_uri(), req_opts()) do
      {:ok, request} ->
        conn
        |> put_session(:oidc_state, request.state)
        |> put_session(:oidc_nonce, request.nonce)
        |> put_session(:oidc_verifier, request.code_verifier)
        |> redirect(external: request.url)

      {:error, reason} ->
        fail(conn, reason)
    end
  end

  def callback(conn, %{"state" => state, "code" => code})
      when is_binary(state) and is_binary(code) do
    expected_state = get_session(conn, :oidc_state)
    nonce = get_session(conn, :oidc_nonce)
    verifier = get_session(conn, :oidc_verifier)

    conn =
      conn
      |> delete_session(:oidc_state)
      |> delete_session(:oidc_nonce)
      |> delete_session(:oidc_verifier)

    with true <-
           (is_binary(expected_state) and Plug.Crypto.secure_compare(state, expected_state)) ||
             {:error, :state_mismatch},
         {:ok, claims} <-
           OidcClient.exchange_code(code, redirect_uri(), verifier, nonce, req_opts()),
         {:ok, user} <- Accounts.authenticate_oidc_claims(claims, OidcClient.config()) do
      UserAuth.log_in_user(conn, user)
    else
      {:error, reason} -> fail(conn, reason)
    end
  end

  def callback(conn, params), do: fail(conn, {:provider_error, params["error"]})

  defp fail(conn, reason) do
    # Reasons are atoms or small tuples; tokens and codes are never logged (threat model T23).
    Logger.warning("OIDC sign-in failed: #{inspect(reason)}")

    conn
    |> put_flash(:error, "Sign-in failed. Try again or contact your administrator.")
    |> redirect(to: ~p"/sign-in")
  end

  defp redirect_uri, do: url(~p"/auth/oidc/callback")

  # Test hook for Req stubs. Never set in dev or prod configuration.
  defp req_opts, do: [req_options: Application.get_env(:idavoll, :oidc_req_options, [])]
end
