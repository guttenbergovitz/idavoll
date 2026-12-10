defmodule Idavoll.CatalogueTest do
  use Idavoll.DataCase, async: true

  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue
  alias Idavoll.Catalogue.Asset

  defp snippet_params(extra \\ %{}) do
    Map.merge(
      %{
        title: "Weekly report script",
        summary: "Builds the Monday numbers from the shared sheet",
        asset_type: :script,
        registered_via: :snippet,
        source_kind: :inline_text,
        content: "print('hello')\n",
        execution_environment: :user_machine,
        access_methods: [%{kind: :copy_content, label: "Copy the script", position: 0}],
        prerequisites: [%{kind: :software, description: "Python 3.11"}]
      },
      extra
    )
  end

  defp link_params(extra \\ %{}) do
    Map.merge(
      %{
        title: "Expense checker",
        summary: "Checks receipts against the travel policy",
        asset_type: :web_app,
        registered_via: :external_reference,
        source_kind: :external_url,
        external_url: "https://expenses.example.com",
        execution_environment: :external_web,
        access_methods: [%{kind: :open_link, url: "https://expenses.example.com", position: 0}]
      },
      extra
    )
  end

  describe "registration" do
    test "a pasted snippet becomes revision 1 with its hash, owned by the actor" do
      user = user_fixture()
      assert {:ok, asset} = Catalogue.register_asset(scope_for(user), snippet_params())

      assert asset.owner_id == user.id
      assert asset.source_kind == :inline_text
      assert asset.visibility == :private and asset.lifecycle == :experimental

      {:ok, asset} = Catalogue.get_asset(scope_for(user), asset.id)
      assert [%{number: 1, content: "print('hello')\n", content_sha256: sha}] = asset.revisions
      assert sha == :crypto.hash(:sha256, "print('hello')\n") |> Base.encode16(case: :lower)
      assert [%{kind: :copy_content}] = asset.access_methods
      assert [%{kind: :software, description: "Python 3.11"}] = asset.prerequisites
    end

    test "an external link needs a URL; a described asset needs nothing" do
      scope = scope_for(user_fixture())
      assert {:ok, %{source_kind: :external_url}} = Catalogue.register_asset(scope, link_params())

      assert {:error, %Ash.Error.Invalid{}} =
               Catalogue.register_asset(scope, link_params(%{external_url: nil}))

      described = %{
        title: "Onboarding bot",
        summary: "Answers new-joiner questions",
        asset_type: :bot,
        registered_via: :web_form,
        source_kind: :none
      }

      assert {:ok, %{source_kind: :none}} = Catalogue.register_asset(scope, described)
    end

    test "a snippet needs content" do
      assert {:error, %Ash.Error.Invalid{}} =
               Catalogue.register_asset(
                 scope_for(user_fixture()),
                 snippet_params(%{content: "  "})
               )
    end

    test "the owner cannot be chosen by the caller" do
      user = user_fixture()
      other = user_fixture()

      assert {:error, %Ash.Error.Invalid{}} =
               Catalogue.register_asset(scope_for(user), snippet_params(%{owner_id: other.id}))
    end

    test "anonymous and disabled users cannot register" do
      assert {:error, %Ash.Error.Forbidden{}} =
               Catalogue.register_asset(Idavoll.Accounts.Scope.anonymous(), snippet_params())

      disabled = user_fixture(status: :disabled)

      assert {:error, %Ash.Error.Forbidden{}} =
               Catalogue.register_asset(scope_for(disabled), snippet_params())
    end
  end

  describe "explicit source representation (ADR 0007)" do
    test "a snippet registered through MCP keeps its content and is recorded as mcp" do
      user = user_fixture()
      params = snippet_params(%{registered_via: :web_form})

      assert {:ok, asset} = Catalogue.register_asset(scope_for(user, :mcp), params)
      assert asset.registered_via == :mcp

      {:ok, asset} = Catalogue.get_asset(scope_for(user), asset.id)
      assert [%{number: 1, content: "print('hello')\n"}] = asset.revisions
    end

    test "content with a source kind other than inline_text is rejected, never dropped" do
      scope = scope_for(user_fixture())

      for kind <- [:none, :external_url] do
        assert {:error, %Ash.Error.Invalid{} = error} =
                 Catalogue.register_asset(
                   scope,
                   link_params(%{source_kind: kind, content: "secret script"})
                 )

        assert Exception.message(error) =~ "only accepted with source kind inline_text"
      end

      assert Repo.aggregate("assets", :count) == 0
    end

    test "source_kind is required and must agree with the data" do
      scope = scope_for(user_fixture())

      assert {:error, %Ash.Error.Invalid{}} =
               Catalogue.register_asset(scope, Map.delete(snippet_params(), :source_kind))

      assert {:error, %Ash.Error.Invalid{}} =
               Catalogue.register_asset(
                 scope,
                 link_params(%{external_url: nil, access_methods: []})
               )
    end

    test "inline text may carry an optional link" do
      assert {:ok, %{source_kind: :inline_text, external_url: "https://wiki.example.com/report"}} =
               Catalogue.register_asset(
                 scope_for(user_fixture()),
                 snippet_params(%{external_url: "https://wiki.example.com/report"})
               )
    end
  end

  describe "untrusted input (S11, S19, I8, I9)" do
    test "javascript:, data: and relative links are rejected on the asset and on access methods" do
      scope = scope_for(user_fixture())

      for url <- [
            "javascript:alert(1)",
            "data:text/html,x",
            "/relative",
            "https://",
            "https://ok.example/a b"
          ] do
        assert {:error, %Ash.Error.Invalid{}} =
                 Catalogue.register_asset(scope, link_params(%{external_url: url}))

        assert {:error, %Ash.Error.Invalid{}} =
                 Catalogue.register_asset(
                   scope,
                   link_params(%{access_methods: [%{kind: :open_link, url: url}]})
                 )
      end
    end

    test "content over 64 KiB is rejected by validation" do
      big = String.duplicate("a", 65_537)

      assert {:error, %Ash.Error.Invalid{}} =
               Catalogue.register_asset(
                 scope_for(user_fixture()),
                 snippet_params(%{content: big})
               )
    end

    test "the database itself rejects non-http URLs and oversized content" do
      user = user_fixture()
      {:ok, asset} = Catalogue.register_asset(scope_for(user), snippet_params())

      assert_raise Postgrex.Error, ~r/external_url_must_be_http/, fn ->
        Repo.query!("UPDATE assets SET external_url = 'javascript:alert(1)' WHERE id = $1", [
          Ecto.UUID.dump!(asset.id)
        ])
      end

      assert_raise Postgrex.Error, ~r/content_at_most_64_kib/, fn ->
        Repo.query!(
          "INSERT INTO asset_revisions (id, asset_id, number, content, content_sha256, created_by_id) VALUES (gen_random_uuid(), $1, 2, $2, 'x', $3)",
          [Ecto.UUID.dump!(asset.id), String.duplicate("a", 65_537), Ecto.UUID.dump!(user.id)]
        )
      end
    end

    test "revisions and history are immutable at the database level (I6, I7)" do
      {:ok, _asset} = Catalogue.register_asset(scope_for(user_fixture()), snippet_params())

      assert_raise Postgrex.Error, ~r/append-only/, fn ->
        Repo.query!("UPDATE asset_revisions SET content = 'changed'")
      end

      assert_raise Postgrex.Error, ~r/append-only/, fn ->
        Repo.query!("DELETE FROM assets_versions")
      end
    end
  end

  describe "visibility (S1, S3)" do
    test "another member cannot read a private asset; it is simply not found" do
      {:ok, asset} = Catalogue.register_asset(scope_for(user_fixture()), snippet_params())

      assert {:error, :not_found} = Catalogue.get_asset(scope_for(user_fixture()), asset.id)
      assert {:error, :not_found} = Catalogue.get_asset(scope_for(admin_fixture()), asset.id)

      assert {:error, :not_found} =
               Catalogue.get_asset(Idavoll.Accounts.Scope.anonymous(), asset.id)

      assert {:error, :not_found} = Catalogue.get_asset(scope_for(user_fixture()), "not-a-uuid")
    end

    test "similar assets only include assets the actor can see" do
      me = user_fixture()

      {:ok, mine} =
        Catalogue.register_asset(scope_for(me), snippet_params(%{title: "Monthly report script"}))

      {:ok, _theirs} =
        Catalogue.register_asset(
          scope_for(user_fixture()),
          snippet_params(%{title: "Secret report builder"})
        )

      assert [%Asset{id: id}] = Catalogue.similar_assets(scope_for(me), "report automation")
      assert id == mine.id
    end
  end

  describe "idempotency (I11)" do
    test "a retry with the same key returns the same asset; a changed payload is refused" do
      scope = scope_for(user_fixture())

      assert {:ok, first} =
               Catalogue.register_asset(scope, snippet_params(), idempotency_key: "k-1")

      assert {:ok, again, :replayed} =
               Catalogue.register_asset(scope, snippet_params(), idempotency_key: "k-1")

      assert again.id == first.id
      assert Repo.aggregate("assets", :count) == 1

      assert {:error, :idempotency_key_reused} =
               Catalogue.register_asset(scope, snippet_params(%{title: "Something else"}),
                 idempotency_key: "k-1"
               )
    end

    test "keys are per user" do
      assert {:ok, a} =
               Catalogue.register_asset(scope_for(user_fixture()), snippet_params(),
                 idempotency_key: "same"
               )

      assert {:ok, b} =
               Catalogue.register_asset(scope_for(user_fixture()), snippet_params(),
                 idempotency_key: "same"
               )

      refute a.id == b.id
    end
  end

  describe "history (S18)" do
    test "registration writes one version row with channel and actor; a refused registration writes none" do
      user = user_fixture()

      assert {:error, _} =
               Catalogue.register_asset(scope_for(user, :mcp), snippet_params(%{content: ""}))

      assert Repo.aggregate("assets_versions", :count) == 0

      {:ok, _} = Catalogue.register_asset(scope_for(user, :mcp), snippet_params())

      assert [%{channel: "mcp", action: "register", actor_id: actor_id}] =
               Repo.all(
                 from v in "assets_versions",
                   select: %{
                     channel: v.channel,
                     action: v.version_action_name,
                     actor_id: v.actor_id
                   }
               )

      assert Ecto.UUID.cast!(actor_id) == user.id
    end
  end
end
