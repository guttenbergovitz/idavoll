defmodule IdavollWeb.OidcController do
  @moduledoc "OpenID Connect authorisation code flow with PKCE (ADR 0003, threat model T7)."
  use IdavollWeb, :controller

  require Logger

  alias Idavoll.Accounts
  alias Idavoll.Accounts.OidcClient
  alias Idavoll.RateLimiter
  alias IdavollWeb.UserAuth

  # Both routes are open to anonymous visitors and can cause calls to the identity provider, so
  # each address gets a small budget per minute (security review 0001, F2, threat model TM-D3).
  plug :rate_limit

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

  def callback(conn, params), do: fail(conn, {:provider_error, provider_error(params["error"])})

  # RFC 6749 4.1.2.1 and OIDC Core 3.1.2.6 error codes. Anything else is logged as :other so an
  # attacker cannot write arbitrary text to the log (security review 0001, F10).
  @provider_errors Map.new(
                     ~w(access_denied invalid_request unauthorized_client unsupported_response_type
                        invalid_scope server_error temporarily_unavailable interaction_required
                        login_required account_selection_required consent_required)a,
                     &{Atom.to_string(&1), &1}
                   )

  defp provider_error(error) when is_map_key(@provider_errors, error), do: @provider_errors[error]
  defp provider_error(nil), do: :missing
  defp provider_error(_other), do: :other

  defp fail(conn, reason) do
    # Reasons are atoms or small tuples; tokens, codes and personal data are never logged (T23).
    Logger.warning("OIDC sign-in failed: #{inspect(log_reason(reason))}")

    conn
    |> put_flash(:error, "Sign-in failed. Try again or contact your administrator.")
    |> redirect(to: ~p"/sign-in")
  end

  defp log_reason(reason) when is_atom(reason), do: reason

  defp log_reason({tag, detail}) when is_atom(tag) and (is_atom(detail) or is_integer(detail)),
    do: {tag, detail}

  defp log_reason(%{__exception__: true} = exception), do: exception.__struct__
  defp log_reason(_other), do: :unexpected

  defp rate_limit(conn, _opts) do
    case RateLimiter.hit(
           {:oidc, conn.remote_ip},
           Application.get_env(:idavoll, :oidc_rate_limit, 20)
         ) do
      :ok ->
        conn

      {:error, :rate_limited} ->
        conn
        |> put_resp_header("retry-after", "60")
        |> send_resp(429, "Too many sign-in attempts. Try again in a minute.")
        |> halt()
    end
  end

  defp redirect_uri, do: url(~p"/auth/oidc/callback")

  # Test hook for Req stubs. Never set in dev or prod configuration.
  defp req_opts, do: [req_options: Application.get_env(:idavoll, :oidc_req_options, [])]
end
