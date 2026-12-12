defmodule Idavoll.CatalogueRedactionHardeningTest do
  # Bead idavoll-2be.29: more fields, field limits, keyed fingerprint.
  use Idavoll.DataCase, async: false

  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue
  alias Idavoll.Catalogue.Changes.RedactSecret

  @secret "sensitive-value"

  setup do
    owner = user_fixture()
    %{scope: scope_for(owner)}
  end

  defp register(scope, attrs) do
    {:ok, asset} =
      Catalogue.register_asset(
        scope,
        Map.merge(
          %{
            title: "Sales sheet connector",
            summary: "Reads the shared sales sheet",
            asset_type: :script,
            registered_via: :snippet,
            source_kind: :inline_text,
            content: "safe content",
            access_methods: [%{kind: :copy_content, label: "Copy"}],
            confirm_secret_risk: true
          },
          attrs
        )
      )

    asset
  end

  defp fresh(scope, asset) do
    {:ok, asset} = Catalogue.get_asset(scope, asset.id)
    asset
  end

  test "summary, connector address, data statement and tags are cleaned too", %{scope: scope} do
    asset =
      register(scope, %{
        asset_type: :mcp_server,
        registered_via: :web_form,
        source_kind: :none,
        content: nil,
        access_methods: [],
        summary: "Uses #{@secret} to read",
        endpoint_url: "https://tools.example.org/mcp?key=#{@secret}",
        auth_method: :token,
        data_touched: "Reads with #{@secret}",
        tags: ["finance", "Sensitive Value", "#{@secret}-copy"]
      })

    assert {:ok, %{replacements: counts}} = Catalogue.redact(scope, asset.id, @secret)
    assert %{"summary" => 1, "endpoint_url" => 1, "data_touched" => 1, "tags" => 2} = counts

    asset = fresh(scope, asset)
    refute asset.summary =~ @secret
    refute asset.endpoint_url =~ @secret
    assert String.starts_with?(asset.endpoint_url, "https://tools.example.org/mcp?key=[redacted:")
    refute asset.data_touched =~ @secret
    assert asset.tags == ["finance"]
  end

  test "a marker that would make the name too long changes nothing", %{scope: scope} do
    # 120 characters with a 6-character secret; the marker is 19 characters.
    secret = "abc123"
    title = String.duplicate("x", 114 - 1) <> " " <> secret
    assert String.length(title) == 120
    asset = register(scope, %{title: title, content: "has #{secret} too"})

    assert {:error, %Ash.Changeset{errors: [error]}} = Catalogue.redact(scope, asset.id, secret)
    assert error.message =~ "name (120 characters) would become too long"

    asset = fresh(scope, asset)
    assert asset.title == title
    assert [%{content: "has abc123 too"}] = asset.revisions
  end

  test "a marker that would push a revision past 64 KiB changes nothing", %{scope: scope} do
    secret = "abc123"
    content = String.duplicate(secret, div(65_536, 6))
    assert byte_size(content) <= 65_536
    asset = register(scope, %{content: content})

    assert {:error, %Ash.Changeset{errors: [error]}} = Catalogue.redact(scope, asset.id, secret)
    assert error.message =~ "text of a revision (64 KiB)"
    assert [%{content: ^content}] = fresh(scope, asset).revisions
  end

  test "the stored fingerprint is keyed, so a guess cannot be checked from the record", %{
    scope: scope
  } do
    asset = register(scope, %{content: "before #{@secret} after"})
    assert {:ok, _} = Catalogue.redact(scope, asset.id, @secret)
    assert {:ok, [record]} = Catalogue.list_redactions(scope, fresh(scope, asset))

    plain = :crypto.hash(:sha256, @secret) |> Base.encode16(case: :lower)
    refute record.secret_sha256 == plain
    assert record.secret_sha256 == RedactSecret.fingerprint(@secret)
    refute RedactSecret.fingerprint(@secret, String.duplicate("o", 64)) == record.secret_sha256
  end
end
