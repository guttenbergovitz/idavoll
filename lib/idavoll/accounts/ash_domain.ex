defmodule Idavoll.Accounts.AshDomain do
  @moduledoc "Ash domain for team governance. Use `Idavoll.Accounts` as the facade."
  use Ash.Domain, extensions: [AshPaperTrail.Domain]

  paper_trail do
    include_versions?(true)
  end

  authorization do
    authorize(:by_default)
  end

  resources do
    resource(Idavoll.Accounts.Team)
    resource(Idavoll.Accounts.TeamMembership)
    resource(Idavoll.Accounts.AccessToken)
    resource(Idavoll.Accounts.OAuthUser)
    resource(Idavoll.Accounts.OAuthClient)
    resource(Idavoll.Accounts.OAuthAuthorizationCode)
    resource(Idavoll.Accounts.OAuthRefreshToken)
    resource(Idavoll.Accounts.OAuthConsent)
  end
end
