defmodule Idavoll.CataloguePlatformsTest do
  use Idavoll.DataCase, async: true

  import Ecto.Query, only: [from: 2]
  import Idavoll.AccountsFixtures

  alias Idavoll.{Catalogue, Repo}

  # Spec 0011 sections 1 and 2, ADR 0012.

  @builtin_keys ~w(claude chatgpt gemini microsoft-copilot bolt lovable replit zapier make n8n idavoll other)

  setup do
    %{member: user_fixture(), admin: admin_fixture()}
  end

  defp platform!(scope, key) do
    {:ok, platforms} = Catalogue.list_platforms(scope)
    Enum.find(platforms, &(&1.key == key))
  end

  defp versions(platform_id) do
    Repo.all(
      from v in "platforms_versions",
        where: v.version_source_id == type(^platform_id, :binary_id),
        order_by: v.version_inserted_at,
        select: %{
          action: v.version_action_name,
          actor_id: type(v.actor_id, :binary_id),
          channel: v.channel,
          changes: v.changes
        }
    )
  end

  describe "built-in platforms" do
    test "are seeded: tolerated, and other is under review", %{member: member} do
      {:ok, platforms} = Catalogue.list_platforms(scope_for(member))

      assert platforms |> Enum.map(& &1.key) |> Enum.sort() == Enum.sort(@builtin_keys)
      assert Enum.all?(platforms, &(&1.builtin and not &1.block_registration))

      statuses = Map.new(platforms, &{&1.key, &1.status})
      assert statuses["other"] == :review
      assert Enum.all?(statuses, fn {key, status} -> key == "other" or status == :tolerated end)
    end
  end

  describe "add_platform/2" do
    test "an admin adds a platform that starts under review", %{admin: admin} do
      assert {:ok, platform} = Catalogue.add_platform(scope_for(admin), %{name: "Acme Studio"})

      assert platform.key == "acme-studio"
      assert platform.status == :review
      refute platform.builtin
      refute platform.block_registration
    end

    test "a member cannot, and nothing is saved", %{member: member} do
      assert {:error, _} = Catalogue.add_platform(scope_for(member), %{name: "Acme Studio"})
      refute platform!(scope_for(member), "acme-studio")
    end

    test "a duplicate name is rejected", %{admin: admin} do
      assert {:error, _} = Catalogue.add_platform(scope_for(admin), %{name: "Claude"})
    end
  end

  describe "set_platform_status/3 and set_platform_blocking/3" do
    test "only an admin changes the status, and the change is audited", %{
      admin: admin,
      member: member
    } do
      claude = platform!(scope_for(admin), "claude")

      assert {:error, _} = Catalogue.set_platform_status(scope_for(member), claude, :prohibited)
      assert platform!(scope_for(admin), "claude").status == :tolerated

      assert {:ok, updated} =
               Catalogue.set_platform_status(scope_for(admin, :mcp), claude, :prohibited)

      assert updated.status == :prohibited

      assert [%{action: "set_status", actor_id: actor_id, channel: "mcp"}] = versions(claude.id)
      assert actor_id == admin.id
    end

    test "an unknown status is rejected", %{admin: admin} do
      claude = platform!(scope_for(admin), "claude")
      assert {:error, _} = Catalogue.set_platform_status(scope_for(admin), claude, :banned)
    end

    test "blocking is toggled by admins only", %{admin: admin, member: member} do
      claude = platform!(scope_for(admin), "claude")

      assert {:error, _} = Catalogue.set_platform_blocking(scope_for(member), claude, true)
      assert {:ok, blocked} = Catalogue.set_platform_blocking(scope_for(admin), claude, true)
      assert blocked.block_registration
      assert [%{action: "set_blocking"}] = versions(claude.id)
    end
  end

  describe "retire_platform/2" do
    test "a retired platform leaves the selectable list but stays readable", %{admin: admin} do
      {:ok, platform} = Catalogue.add_platform(scope_for(admin), %{name: "Acme Studio"})

      assert {:ok, retired} = Catalogue.retire_platform(scope_for(admin), platform)
      assert retired.retired_at

      refute platform!(scope_for(admin), "acme-studio")

      {:ok, all} = Catalogue.list_platforms(scope_for(admin), include_retired: true)
      assert Enum.any?(all, &(&1.key == "acme-studio"))
    end

    test "other cannot be retired and members cannot retire", %{admin: admin, member: member} do
      other = platform!(scope_for(admin), "other")
      assert {:error, _} = Catalogue.retire_platform(scope_for(admin), other)

      bolt = platform!(scope_for(admin), "bolt")
      assert {:error, _} = Catalogue.retire_platform(scope_for(member), bolt)
    end
  end

  describe "the platform of an asset" do
    defp register(scope, extra \\ %{}) do
      Catalogue.register_asset(
        scope,
        Map.merge(
          %{
            title: "Weekly report prompt",
            summary: "Summarises the weekly numbers",
            asset_type: :prompt,
            registered_via: :web_form,
            source_kind: :inline_text,
            content: "Summarise the numbers"
          },
          extra
        )
      )
    end

    test "is stored when given", %{member: member} do
      claude = platform!(scope_for(member), "claude")
      assert {:ok, asset} = register(scope_for(member), %{platform_id: claude.id})
      assert asset.platform_id == claude.id
    end

    test "falls back to other when none is given", %{member: member} do
      other = platform!(scope_for(member), "other")
      assert {:ok, asset} = register(scope_for(member))
      assert asset.platform_id == other.id
    end

    test "an unknown or retired platform is rejected", %{member: member, admin: admin} do
      assert {:error, _} = register(scope_for(member), %{platform_id: Ecto.UUID.generate()})

      {:ok, platform} = Catalogue.add_platform(scope_for(admin), %{name: "Acme Studio"})
      {:ok, _} = Catalogue.retire_platform(scope_for(admin), platform)
      assert {:error, _} = register(scope_for(member), %{platform_id: platform.id})
    end

    test "the database requires a platform", %{member: member} do
      {:ok, asset} = register(scope_for(member))

      assert_raise Postgrex.Error, ~r/not_null_violation|null value/, fn ->
        Repo.query!("UPDATE assets SET platform_id = NULL WHERE id = $1", [
          Ecto.UUID.dump!(asset.id)
        ])
      end
    end
  end

  describe "prohibited and blocking platforms (spec 0011, section 2)" do
    alias Idavoll.Catalogue.Errors.{PlatformBlocked, PlatformRisk}

    defp asset_params(platform, extra \\ %{}) do
      Map.merge(
        %{
          title: "Weekly report prompt",
          summary: "Summarises the weekly numbers",
          asset_type: :prompt,
          registered_via: :web_form,
          source_kind: :inline_text,
          content: "Summarise the numbers",
          platform_id: platform.id
        },
        extra
      )
    end

    defp prohibit!(admin, key, opts \\ []) do
      platform = platform!(scope_for(admin), key)
      {:ok, platform} = Catalogue.set_platform_status(scope_for(admin), platform, :prohibited)

      if opts[:block],
        do: elem(Catalogue.set_platform_blocking(scope_for(admin), platform, true), 1),
        else: platform
    end

    defp asset_count, do: Repo.aggregate("assets", :count)

    defp details_of(asset_id) do
      Repo.all(
        from v in "assets_versions",
          where: v.version_source_id == type(^asset_id, :binary_id),
          select: v.details
      )
    end

    test "a prohibited platform needs a confirmation and saves nothing without it", %{
      member: member,
      admin: admin
    } do
      bolt = prohibit!(admin, "bolt")

      assert {:error, %Ash.Error.Invalid{errors: errors}} =
               Catalogue.register_asset(scope_for(member), asset_params(bolt))

      assert [%PlatformRisk{platform_key: "bolt", platform_name: "Bolt"}] =
               Enum.filter(errors, &match?(%PlatformRisk{}, &1))

      assert asset_count() == 0
    end

    test "the confirmation saves the asset and the paper trail holds the platform key", %{
      member: member,
      admin: admin
    } do
      bolt = prohibit!(admin, "bolt")

      assert {:ok, asset} =
               Catalogue.register_asset(
                 scope_for(member),
                 asset_params(bolt, %{confirm_platform_risk: true})
               )

      assert [%{"platform_warning_confirmed" => "bolt"}] = details_of(asset.id)
    end

    test "no confirmation is recorded for an allowed platform", %{member: member} do
      claude = platform!(scope_for(member), "claude")

      assert {:ok, asset} =
               Catalogue.register_asset(
                 scope_for(member),
                 asset_params(claude, %{confirm_platform_risk: true})
               )

      refute Enum.any?(
               details_of(asset.id),
               &(&1 && Map.has_key?(&1, "platform_warning_confirmed"))
             )
    end

    test "a blocking platform fails even with a confirmation, and nothing is saved", %{
      member: member,
      admin: admin
    } do
      bolt = prohibit!(admin, "bolt", block: true)

      assert {:error, %Ash.Error.Invalid{errors: errors}} =
               Catalogue.register_asset(
                 scope_for(member),
                 asset_params(bolt, %{confirm_platform_risk: true})
               )

      assert Enum.any?(errors, &match?(%PlatformBlocked{platform_name: "Bolt"}, &1))
      assert asset_count() == 0
    end

    test "blocking applies only to prohibited platforms", %{member: member, admin: admin} do
      claude = platform!(scope_for(admin), "claude")
      {:ok, _} = Catalogue.set_platform_blocking(scope_for(admin), claude, true)

      assert {:ok, _} = Catalogue.register_asset(scope_for(member), asset_params(claude))
    end

    test "a platform under review saves without a confirmation", %{member: member} do
      other = platform!(scope_for(member), "other")
      assert {:ok, _} = Catalogue.register_asset(scope_for(member), asset_params(other))
    end

    test "moving an asset to a prohibited platform needs the confirmation; other edits do not",
         %{member: member, admin: admin} do
      scope = scope_for(member)
      claude = platform!(scope, "claude")
      {:ok, asset} = Catalogue.register_asset(scope, asset_params(claude))
      bolt = prohibit!(admin, "bolt")

      assert {:error, %Ash.Error.Invalid{errors: errors}} =
               Catalogue.update_asset(scope, asset, %{platform_id: bolt.id})

      assert Enum.any?(errors, &match?(%PlatformRisk{}, &1))

      assert {:ok, moved} =
               Catalogue.update_asset(scope, asset, %{
                 platform_id: bolt.id,
                 confirm_platform_risk: true
               })

      assert moved.platform_id == bolt.id

      # Already there: a later edit does not ask again, even if the platform now blocks.
      prohibit!(admin, "bolt", block: true)
      assert {:ok, _} = Catalogue.update_asset(scope, moved, %{summary: "A better summary"})
      assert {:ok, _} = Catalogue.replace_content(scope, moved, "A new revision")

      # Moving another asset there is refused.
      {:ok, other_asset} = Catalogue.register_asset(scope, asset_params(claude))

      assert {:error, _} =
               Catalogue.update_asset(scope, other_asset, %{
                 platform_id: bolt.id,
                 confirm_platform_risk: true
               })
    end

    test "a block set after the changeset was prepared still stops the save", %{
      member: member,
      admin: admin
    } do
      scope = scope_for(member)
      bolt = prohibit!(admin, "bolt")

      changeset =
        Idavoll.Catalogue.Asset
        |> Ash.Changeset.for_create(
          :register,
          asset_params(bolt, %{confirm_platform_risk: true}),
          Idavoll.Accounts.Scope.ash_opts(scope)
        )

      assert changeset.valid?
      prohibit!(admin, "bolt", block: true)

      assert {:error, %Ash.Error.Invalid{errors: errors}} = Ash.create(changeset)
      assert Enum.any?(errors, &match?(%PlatformBlocked{}, &1))
      assert {:ok, []} = Catalogue.list_my_assets(scope)
    end

    test "a secret and a prohibited platform are both reported", %{member: member, admin: admin} do
      bolt = prohibit!(admin, "bolt")
      leaky = "AKIA" <> String.duplicate("K3", 8)

      assert {:error, %Ash.Error.Invalid{errors: errors}} =
               Catalogue.register_asset(
                 scope_for(member),
                 asset_params(bolt, %{content: "key = #{leaky}"})
               )

      assert Enum.any?(errors, &match?(%PlatformRisk{}, &1))
      assert Enum.any?(errors, &match?(%Idavoll.Catalogue.Errors.SecretRisk{}, &1))
    end
  end

  describe "omitted platform" do
    setup do
      admin = scope_for(admin_fixture())
      {:ok, platforms} = Catalogue.list_platforms(admin)
      %{admin: admin, other: Enum.find(platforms, &(&1.key == "other"))}
    end

    defp register_without_platform(confirm) do
      Catalogue.register_asset(scope_for(user_fixture()), %{
        title: "No platform",
        summary: "Given none",
        asset_type: :script,
        registered_via: :web_form,
        source_kind: :none,
        confirm_platform_risk: confirm
      })
    end

    test "a prohibited fallback needs confirmation", %{admin: admin, other: other} do
      {:ok, _} = Catalogue.set_platform_status(admin, other, :prohibited)
      assert {:error, _} = register_without_platform(false)
      assert {:ok, asset} = register_without_platform(true)
      assert asset.platform_id == other.id
    end

    test "a blocked fallback fails even when confirmed", %{admin: admin, other: other} do
      {:ok, other} = Catalogue.set_platform_status(admin, other, :prohibited)
      {:ok, _} = Catalogue.set_platform_blocking(admin, other, true)
      assert {:error, _} = register_without_platform(true)
    end
  end
end
