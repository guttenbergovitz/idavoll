defmodule Idavoll.CatalogueConcurrencyTest do
  # Real connections outside the SQL sandbox, so transactions really overlap (spec 0001, section 2).
  use ExUnit.Case, async: false

  alias Ecto.Adapters.SQL.Sandbox
  alias Idavoll.{Catalogue, Repo}
  alias Idavoll.Accounts.{Scope, User}

  @attempts 8

  setup do
    user =
      Sandbox.unboxed_run(Repo, fn ->
        %User{}
        |> User.create_changeset(%{
          email: "race#{System.unique_integer([:positive])}@example.com",
          display_name: "Race"
        })
        |> Repo.insert!()
      end)

    on_exit(fn ->
      Sandbox.unboxed_run(Repo, fn ->
        Repo.query!("DELETE FROM idempotency_keys WHERE user_id = $1", [Ecto.UUID.dump!(user.id)])

        # History and revisions are append-only; deleting their assets needs the redaction escape hatch.
        Repo.transaction(fn ->
          Repo.query!("SET LOCAL idavoll.redaction = 'on'")

          ids =
            Repo.query!("SELECT id FROM assets WHERE owner_id = $1", [Ecto.UUID.dump!(user.id)]).rows
            |> List.flatten()

          Repo.query!("DELETE FROM assets_versions WHERE version_source_id = ANY($1)", [ids])
          Repo.query!("DELETE FROM asset_revisions WHERE asset_id = ANY($1)", [ids])
          Repo.query!("DELETE FROM access_methods WHERE asset_id = ANY($1)", [ids])
          Repo.query!("DELETE FROM prerequisites WHERE asset_id = ANY($1)", [ids])
          Repo.query!("DELETE FROM assets WHERE id = ANY($1)", [ids])
          Repo.query!("DELETE FROM users WHERE id = $1", [Ecto.UUID.dump!(user.id)])
        end)
      end)
    end)

    %{user: user}
  end

  test "parallel registrations with the same key create one asset and all return it", %{
    user: user
  } do
    scope = Scope.for_user(user, :web)

    params = %{
      title: "Race condition script",
      summary: "Registered from several tabs at once",
      asset_type: :script,
      registered_via: :snippet,
      source_kind: :inline_text,
      content: "echo race"
    }

    results =
      1..@attempts
      |> Task.async_stream(
        fn _ ->
          Sandbox.unboxed_run(Repo, fn ->
            Catalogue.register_asset(scope, params, idempotency_key: "same-key")
          end)
        end,
        max_concurrency: @attempts,
        timeout: 15_000
      )
      |> Enum.map(fn {:ok, result} -> result end)

    ids =
      Enum.map(results, fn
        {:ok, asset} -> asset.id
        {:ok, asset, :replayed} -> asset.id
        other -> flunk("expected the asset, got #{inspect(other)}")
      end)

    assert length(Enum.uniq(ids)) == 1

    count =
      Sandbox.unboxed_run(Repo, fn ->
        Repo.query!("SELECT count(*) FROM assets WHERE owner_id = $1", [Ecto.UUID.dump!(user.id)]).rows
      end)

    assert count == [[1]]
  end
end
