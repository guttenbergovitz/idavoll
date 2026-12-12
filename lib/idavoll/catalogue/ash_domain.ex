defmodule Idavoll.Catalogue.AshDomain do
  @moduledoc "Ash domain for the asset catalogue. Use `Idavoll.Catalogue` as the facade."
  use Ash.Domain, extensions: [AshPaperTrail.Domain]

  paper_trail do
    include_versions?(true)
  end

  authorization do
    authorize(:by_default)
  end

  resources do
    resource(Idavoll.Catalogue.Platform)
    resource(Idavoll.Catalogue.Category)
    resource(Idavoll.Catalogue.Asset)
    resource(Idavoll.Catalogue.AssetRevision)
    resource(Idavoll.Catalogue.AssetRedaction)
    resource(Idavoll.Catalogue.AssetArtifact)
    resource(Idavoll.Catalogue.AccessMethod)
    resource(Idavoll.Catalogue.Prerequisite)
    resource(Idavoll.Catalogue.AssetShare)
    resource(Idavoll.Catalogue.PendingAction)
    resource(Idavoll.Catalogue.GovernanceAccess)
    resource(Idavoll.Catalogue.GovernanceAccessRevocation)
    resource(Idavoll.Catalogue.GovernanceContentRead)
  end
end
