defmodule Idavoll.CatalogueNoNetworkTest do
  # Changes Req's global defaults, so it cannot run concurrently.
  use Idavoll.DataCase, async: false

  import Idavoll.AccountsFixtures

  # Threat model S14: registering a URL never makes Idavoll fetch it (no SSRF surface).
  test "registering an external link makes no HTTP request" do
    previous = Req.default_options()
    Req.default_options(plug: fn _conn -> flunk("registration made an HTTP request") end)
    on_exit(fn -> Req.default_options(previous) end)

    assert {:ok, _} =
             Idavoll.Catalogue.register_asset(scope_for(user_fixture()), %{
               title: "Internal metadata service",
               summary: "Looks like an internal address",
               asset_type: :internal_api,
               registered_via: :external_reference,
               source_kind: :external_url,
               external_url: "http://169.254.169.254/latest/meta-data",
               access_methods: [%{kind: :connect, url: "http://169.254.169.254/latest/meta-data"}]
             })
  end
end
