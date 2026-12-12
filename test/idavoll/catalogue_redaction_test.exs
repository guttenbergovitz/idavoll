defmodule Idavoll.CatalogueRedactionTest do
  use Idavoll.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import ExUnit.CaptureLog
  import Idavoll.AccountsFixtures

  alias Idavoll.{Catalogue, Repo}
  alias Idavoll.Catalogue.Changes.RedactSecret

  @secret "sensitive-value"

  # The marker carries the start of the keyed fingerprint (bead idavoll-2be.29).
  @key_base Application.compile_env!(:idavoll, [IdavollWeb.Endpoint, :secret_key_base])
  @marker "[redacted:#{binary_part(RedactSecret.fingerprint(@secret, @key_base), 0, 8)}]"

  setup do
    owner = user_fixture()
    admin = admin_fixture()

    {:ok, asset} =
      register_asset(scope_for(owner), "Payroll helper script", %{
        content: "first #{@secret} last",
        usage_notes: "#{@secret} and #{@secret}",
        execution_notes: "run #{@secret}",
        external_url: "https://example.test/#{@secret}",
        access_methods: [
          %{
            kind: :open_link,
            label: "Label #{@secret}",
            url: "https://example.test/#{@secret}",
            instructions: "Instructions #{@secret}"
          }
        ],
        prerequisites: [%{kind: :other, description: "Requires #{@secret}"}]
      })

    %{owner: owner, admin: admin, asset: asset}
  end

  test "asset redaction audit rows cannot be updated", %{asset: asset, owner: owner} do
    id = insert_redaction(asset, owner)

    assert_raise Postgrex.Error, ~r/append-only/, fn ->
      Repo.query!("UPDATE asset_redactions SET reason = 'edited' WHERE id = $1", [id])
    end
  end

  test "asset redaction audit rows cannot be deleted", %{asset: asset, owner: owner} do
    id = insert_redaction(asset, owner)

    assert_raise Postgrex.Error, ~r/append-only/, fn ->
      Repo.query!("DELETE FROM asset_redactions WHERE id = $1", [id])
    end
  end

  test "an owner redacts all specified locations and records counts without the secret", %{
    owner: owner,
    asset: asset
  } do
    scope = scope_for(owner)

    log =
      capture_log(fn ->
        send(self(), {:redaction_result, Catalogue.redact(scope, asset.id, @secret)})
      end)

    assert_receive {:redaction_result, {:ok, %{replacements: replacements}}}
    assert replacements["revisions"] == 1
    refute log =~ @secret

    assert replacements == %{
             "revisions" => 1,
             "usage_notes" => 2,
             "execution_notes" => 1,
             "external_url" => 1,
             "access_methods" => 3,
             "prerequisites" => 1,
             "history" => 4
           }

    assert {:ok, redacted} = Catalogue.get_asset(scope, asset.id)
    assert [%{content: "first #{@marker} last"}] = redacted.revisions
    assert redacted.usage_notes == "#{@marker} and #{@marker}"
    assert redacted.execution_notes == "run #{@marker}"
    assert redacted.external_url == "https://example.test/#{@marker}"

    assert [
             %{
               label: "Label #{@marker}",
               url: "https://example.test/#{@marker}",
               instructions: "Instructions #{@marker}"
             }
           ] = redacted.access_methods

    assert [%{description: "Requires #{@marker}"}] = redacted.prerequisites

    assert {:ok, [record]} = Catalogue.list_redactions(scope, asset)
    assert record.actor_id == owner.id
    assert record.channel == "web"
    assert record.reason == nil
    assert %DateTime{} = record.inserted_at
    assert record.replacements == replacements

    # A keyed fingerprint, not the plain SHA-256 anyone could compute from a guess.
    assert record.secret_sha256 == RedactSecret.fingerprint(@secret)
    refute record.secret_sha256 == :crypto.hash(:sha256, @secret) |> Base.encode16(case: :lower)
    assert String.length(record.secret_sha256) == 64

    refute contains_secret?(Map.from_struct(record), @secret)

    assert [[content, original_sha256, content_sha256]] =
             Repo.query!(
               "SELECT content, original_sha256, content_sha256 FROM asset_revisions WHERE asset_id = $1",
               [Ecto.UUID.dump!(asset.id)],
               log: false
             ).rows

    assert content == "first #{@marker} last"
    assert original_sha256 == "d7224820c36de508fd68108e18e6754c31b7b3cecc123cba1034fb2af3f888e2"
    assert content_sha256 == :crypto.hash(:sha256, content) |> Base.encode16(case: :lower)

    assert {:ok, %{rows: history_rows}} =
             Repo.query(
               "SELECT changes, details FROM assets_versions WHERE version_source_id = $1",
               [Ecto.UUID.dump!(asset.id)],
               log: false
             )

    assert Enum.all?(history_rows, fn [changes, details] ->
             changes_without_secret?(changes, @secret) and not contains_secret?(details, @secret)
           end)

    assert Enum.any?(history_rows, fn [_changes, details] ->
             is_map(details) and details["replacements"] == replacements
           end)

    assert Repo.aggregate("asset_redactions", :count) == 1
    refute inspect(redacted) =~ @secret
  end

  test "a quoted and escaped secret is replaced safely in version JSON", %{owner: owner} do
    secret = "a\"b\\c!雪"

    marker =
      "[redacted:#{RedactSecret.fingerprint(secret) |> binary_part(0, 8)}]"

    {:ok, asset} =
      register_asset(scope_for(owner), "Escaped secret asset", %{
        content: "before #{secret} after",
        usage_notes: "history value #{secret}"
      })

    assert {:ok, _} = Catalogue.redact(scope_for(owner), asset.id, secret)
    assert {:ok, redacted} = Catalogue.get_asset(scope_for(owner), asset.id)
    expected_content = "before #{marker} after"
    assert [%{content: ^expected_content}] = redacted.revisions
    assert redacted.usage_notes == "history value #{marker}"

    assert {:ok, %{rows: rows}} =
             Repo.query(
               "SELECT changes FROM assets_versions WHERE version_source_id = $1",
               [Ecto.UUID.dump!(asset.id)],
               log: false
             )

    assert Enum.all?(rows, fn [changes] -> changes_without_secret?(changes, secret) end)
  end

  test "serialized JSON escapes do not create false secret matches", %{owner: owner} do
    secret = "n12345"
    notes = "line\n12345, quote \" slash \\ unicode 雪"

    {:ok, asset} =
      register_asset(scope_for(owner), "JSON escape asset", %{
        content: "revision #{secret}",
        usage_notes: "actual #{secret}",
        execution_notes: notes
      })

    assert {:ok, _} = Catalogue.redact(scope_for(owner), asset.id, secret)
    assert {:ok, redacted} = Catalogue.get_asset(scope_for(owner), asset.id)
    assert redacted.execution_notes == notes

    assert redacted.usage_notes ==
             "actual [redacted:#{RedactSecret.fingerprint(secret) |> binary_part(0, 8)}]"

    assert {:ok, %{rows: rows}} =
             Repo.query(
               "SELECT changes FROM assets_versions WHERE version_source_id = $1",
               [Ecto.UUID.dump!(asset.id)],
               log: false
             )

    assert Enum.all?(rows, fn [changes] -> changes_without_secret?(changes, secret) end)
  end

  test "a secret with surrounding spaces is matched without trimming", %{owner: owner} do
    secret = "  spaced  "

    {:ok, asset} =
      register_asset(scope_for(owner), "Whitespace secret asset", %{
        content: "left#{secret}right"
      })

    assert {:ok, _} = Catalogue.redact(scope_for(owner), asset.id, secret)
    assert {:ok, redacted} = Catalogue.get_asset(scope_for(owner), asset.id)

    expected_hash =
      RedactSecret.fingerprint(secret) |> binary_part(0, 8)

    expected_content = "left[redacted:#{expected_hash}]right"
    assert [%{content: ^expected_content}] = redacted.revisions
  end

  test "redaction also removes the secret from the title (bead idavoll-2be.29)", %{owner: owner} do
    title = "Payroll #{@secret} helper"

    {:ok, asset} =
      register_asset(scope_for(owner), title, %{content: "source #{@secret} content"})

    assert {:ok, _} = Catalogue.redact(scope_for(owner), asset.id, @secret)
    assert {:ok, redacted} = Catalogue.get_asset(scope_for(owner), asset.id)
    assert redacted.title == "Payroll #{@marker} helper"
    refute redacted.title == title
    assert [%{content: "source #{@marker} content"}] = redacted.revisions

    assert {:ok, %{rows: rows}} =
             Repo.query(
               "SELECT changes FROM assets_versions WHERE version_source_id = $1",
               [Ecto.UUID.dump!(asset.id)],
               log: false
             )

    assert Enum.all?(rows, fn [changes] -> changes_without_secret?(changes, @secret) end)
  end

  test "no match changes nothing and creates no audit or history row", %{owner: owner} do
    secret = "not-present-anywhere"

    {:ok, asset} =
      register_asset(scope_for(owner), "An unrelated title", %{content: "safe content"})

    versions_before = version_count(asset.id)

    assert {:error, :no_match} = Catalogue.redact(scope_for(owner), asset.id, secret)
    assert {:ok, unchanged} = Catalogue.get_asset(scope_for(owner), asset.id)
    assert unchanged.title == asset.title
    assert [%{content: "safe content"}] = unchanged.revisions
    assert {:ok, []} = Catalogue.list_redactions(scope_for(owner), asset)
    assert version_count(asset.id) == versions_before
  end

  test "only the owner can redact unless an admin has an active grant", %{
    owner: owner,
    admin: admin,
    asset: asset
  } do
    other = user_fixture()
    assert {:error, :not_found} = Catalogue.redact(scope_for(other), asset.id, @secret)

    assert {:error, :not_found} =
             Catalogue.redact(scope_for(admin), asset.id, @secret, "Security review ticket 123")

    assert {:ok, []} = Catalogue.list_redactions(scope_for(owner), asset)

    {:ok, _grant} =
      Catalogue.open_governance_access(scope_for(admin), asset.id, "Security review ticket 123")

    assert {:error, %Ash.Error.Invalid{}} =
             Catalogue.redact(scope_for(admin), asset.id, @secret, "short")

    assert {:ok, []} = Catalogue.list_redactions(scope_for(owner), asset)

    assert {:ok, %{replacements: replacements}} =
             Catalogue.redact(scope_for(admin), asset.id, @secret, "Security review ticket 456")

    assert replacements["revisions"] == 1
    assert {:ok, [record]} = Catalogue.list_redactions(scope_for(admin), asset)
    assert record.reason == "Security review ticket 456"
    assert record.channel == "web"
  end

  test "short secrets are rejected without echoing them in errors", %{owner: owner, asset: asset} do
    secret = "Qx9!"
    assert {:error, error} = Catalogue.redact(scope_for(owner), asset.id, secret)
    refute inspect(error) =~ secret
    assert {:ok, []} = Catalogue.list_redactions(scope_for(owner), asset)
  end

  test "a reason cannot re-store the secret or reveal it in the error", %{
    owner: owner,
    asset: asset
  } do
    assert {:error, error} =
             Catalogue.redact(scope_for(owner), asset.id, @secret, "Review #{@secret}")

    refute inspect(error) =~ @secret
    assert {:ok, []} = Catalogue.list_redactions(scope_for(owner), asset)
  end

  test "an expired governance grant cannot authorise redaction", %{admin: admin, asset: asset} do
    scope = scope_for(admin)

    {:ok, grant} =
      Catalogue.open_governance_access(scope, asset.id, "Security review ticket 123")

    Repo.query!("SET LOCAL idavoll.redaction = 'on'")

    Repo.query!(
      "UPDATE governance_accesses SET expires_at = now() - interval '1 minute', inserted_at = now() - interval '20 minutes' WHERE id = $1",
      [Ecto.UUID.dump!(grant.id)]
    )

    assert {:error, :not_found} =
             Catalogue.redact(scope, asset.id, @secret, "Security review ticket 456")

    assert Repo.aggregate("asset_redactions", :count) == 0
  end

  test "redacting one asset leaves another asset with the same secret unchanged", %{
    owner: owner,
    asset: asset
  } do
    {:ok, other_asset} =
      register_asset(scope_for(owner), "Other asset", %{content: "another #{@secret} value"})

    assert {:ok, _} = Catalogue.redact(scope_for(owner), asset.id, @secret)
    assert {:ok, untouched} = Catalogue.get_asset(scope_for(owner), other_asset.id)
    assert [%{content: "another #{@secret} value"}] = untouched.revisions
    assert {:ok, []} = Catalogue.list_redactions(scope_for(owner), other_asset)
  end

  test "the redaction flag is restored before a nested caller continues", %{
    owner: owner,
    asset: asset
  } do
    scope = scope_for(owner)

    assert {:ok, _} =
             Repo.transaction(fn ->
               assert {:ok, _} = Catalogue.redact(scope, asset.id, @secret)

               [[flag]] = Repo.query!("SELECT current_setting('idavoll.redaction', true)").rows
               refute flag == "on"

               [[id]] =
                 Repo.query!(
                   "SELECT id FROM asset_redactions WHERE asset_id = $1 LIMIT 1",
                   [Ecto.UUID.dump!(asset.id)]
                 ).rows

               Repo.query!("SAVEPOINT verify_redaction_update")

               assert {:error, %Postgrex.Error{}} =
                        Repo.query(
                          "UPDATE asset_redactions SET reason = 'changed' WHERE id = $1",
                          [id]
                        )

               Repo.query!("ROLLBACK TO SAVEPOINT verify_redaction_update")
               Repo.query!("RELEASE SAVEPOINT verify_redaction_update")
               Repo.query!("SAVEPOINT verify_redaction_delete")

               assert {:error, %Postgrex.Error{}} =
                        Repo.query("DELETE FROM asset_redactions WHERE id = $1", [id])

               Repo.query!("ROLLBACK TO SAVEPOINT verify_redaction_delete")
               Repo.query!("RELEASE SAVEPOINT verify_redaction_delete")
             end)
  end

  test "a revision added after preparing the changeset is included in counts and rewrite", %{
    owner: owner
  } do
    scope = scope_for(owner)
    {:ok, asset} = register_asset(scope, "Late secret asset", %{content: "safe original"})

    assert {:ok, _} =
             Repo.transaction(fn ->
               changeset =
                 Ash.Changeset.for_update(asset, :redact, %{secret: @secret},
                   actor: owner,
                   context: %{paper_trail_metadata: %{channel: "web", request_id: "test-request"}}
                 )

               assert {:ok, _} = Catalogue.replace_content(scope, asset, "new #{@secret} content")
               assert {:ok, _} = Ash.update(changeset)

               assert {:ok, redacted} = Catalogue.get_asset(scope, asset.id)

               expected = "new #{@marker} content"

               assert [%{content: ^expected}, %{content: "safe original"}] =
                        redacted.revisions

               assert {:ok, [record]} = Catalogue.list_redactions(scope, asset)
               assert record.replacements["revisions"] == 1
             end)
  end

  test "a failure midway rolls back every rewrite and its audit", %{owner: owner, asset: asset} do
    Repo.query!(
      "ALTER TABLE access_methods ADD CONSTRAINT redaction_test_failure CHECK (position('[redacted:' in instructions) = 0)"
    )

    versions_before = version_count(asset.id)

    log =
      capture_log(fn ->
        send(self(), {:redaction_result, Catalogue.redact(scope_for(owner), asset.id, @secret)})
      end)

    assert_receive {:redaction_result, {:error, error}}
    refute inspect(error) =~ @secret
    refute log =~ @secret
    [[flag]] = Repo.query!("SELECT current_setting('idavoll.redaction', true)").rows
    refute flag == "on"
    assert {:ok, unchanged} = Catalogue.get_asset(scope_for(owner), asset.id)
    assert [%{content: "first #{@secret} last"}] = unchanged.revisions
    assert unchanged.usage_notes == "#{@secret} and #{@secret}"
    assert unchanged.execution_notes == "run #{@secret}"
    assert {:ok, []} = Catalogue.list_redactions(scope_for(owner), asset)
    assert version_count(asset.id) == versions_before
  end

  test "empty, blank and short secrets are validation errors", %{owner: owner, asset: asset} do
    versions_before = version_count(asset.id)

    for secret <- ["", "   ", "12345"] do
      assert {:error, %Ash.Error.Invalid{} = error} =
               Catalogue.redact(scope_for(owner), asset.id, secret)

      assert Enum.any?(error.errors, &(&1.field == :secret))
    end

    assert {:ok, []} = Catalogue.list_redactions(scope_for(owner), asset)
    assert version_count(asset.id) == versions_before
  end

  test "a redaction record requires a full SHA-256 digest", %{asset: asset, owner: owner} do
    assert_raise Postgrex.Error, ~r/secret_sha256_length/, fn ->
      Repo.query!(
        """
        INSERT INTO asset_redactions (asset_id, actor_id, channel, secret_sha256, replacements)
        VALUES ($1, $2, 'web', 'short', '{}'::jsonb)
        """,
        [Ecto.UUID.dump!(asset.id), Ecto.UUID.dump!(owner.id)]
      )
    end
  end

  defp register_asset(scope, title, attributes) do
    Catalogue.register_asset(
      scope,
      Map.merge(
        %{
          title: title,
          summary: "A sample asset used in redaction tests",
          asset_type: :script,
          registered_via: :snippet,
          source_kind: :inline_text,
          content: "safe content",
          access_methods: [%{kind: :copy_content, label: "Copy"}]
        },
        attributes
      )
    )
  end

  defp insert_redaction(asset, owner) do
    {:ok, result} =
      Repo.query(
        """
        INSERT INTO asset_redactions (asset_id, actor_id, channel, secret_sha256, replacements)
        VALUES ($1, $2, 'web', $3, $4::jsonb)
        RETURNING id
        """,
        [
          Ecto.UUID.dump!(asset.id),
          Ecto.UUID.dump!(owner.id),
          String.duplicate("a", 64),
          Jason.encode!(%{"revisions" => 1})
        ],
        log: false
      )

    result.rows |> hd() |> hd()
  end

  defp version_count(asset_id) do
    Repo.aggregate(
      from(v in "assets_versions", where: v.version_source_id == type(^asset_id, :binary_id)),
      :count
    )
  end

  defp changes_without_secret?(value, secret) when is_binary(value) do
    case Jason.decode(value) do
      {:ok, decoded} -> not contains_secret?(decoded, secret)
      {:error, _} -> false
    end
  end

  defp changes_without_secret?(value, secret), do: not contains_secret?(value, secret)

  defp contains_secret?(%_{} = value, secret),
    do: value |> Map.from_struct() |> contains_secret?(secret)

  defp contains_secret?(value, secret) when is_binary(value), do: String.contains?(value, secret)

  defp contains_secret?(value, secret) when is_map(value),
    do:
      Enum.any?(value, fn {key, item} ->
        contains_secret?(to_string(key), secret) or contains_secret?(item, secret)
      end)

  defp contains_secret?(value, secret) when is_list(value),
    do: Enum.any?(value, &contains_secret?(&1, secret))

  defp contains_secret?(_value, _secret), do: false
end
