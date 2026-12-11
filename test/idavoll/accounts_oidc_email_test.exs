defmodule Idavoll.AccountsOidcEmailTest do
  # Changes the bootstrap administrator list in application env, so not async.
  use Idavoll.DataCase, async: false

  alias Idavoll.Accounts
  alias Idavoll.Accounts.User

  @config %{issuer: "https://idp.example", allowed_domains: [], auto_provision: true}

  defp claims(extra),
    do: Map.merge(%{"sub" => "sub-1", "email" => "jan@corp.example", "name" => "Jan"}, extra)

  test "an unverified email cannot provision, pass the allowlist or become an administrator (review F1)" do
    Application.put_env(:idavoll, :bootstrap_admins, ["jan@corp.example"])
    on_exit(fn -> Application.put_env(:idavoll, :bootstrap_admins, []) end)

    for unverified <- [
          claims(%{}),
          claims(%{"email_verified" => false}),
          claims(%{"email_verified" => "true"})
        ] do
      assert {:error, :email_not_verified} =
               Accounts.authenticate_oidc_claims(unverified, @config)

      assert {:error, :email_not_verified} =
               Accounts.authenticate_oidc_claims(unverified, %{
                 @config
                 | allowed_domains: ["corp.example"]
               })
    end

    assert Repo.aggregate(User, :count) == 0

    assert {:ok, %User{role: :governance_admin}} =
             Accounts.authenticate_oidc_claims(claims(%{"email_verified" => true}), @config)
  end
end
