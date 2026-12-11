defmodule IdavollWeb.ContextualEditFormLiveTest do
  use IdavollWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue
  alias IdavollWeb.AssetFieldRules

  setup %{conn: conn} do
    user = user_fixture()
    %{conn: log_in_user(conn, user), scope: scope_for(user)}
  end

  defp register!(scope, attrs) do
    {:ok, asset} =
      Catalogue.register_asset(
        scope,
        Map.merge(
          %{
            title: "Weekly thing",
            summary: "Builds the Monday numbers",
            registered_via: :web_form,
            source_kind: :none,
            execution_environment: :user_machine
          },
          attrs
        )
      )

    asset
  end

  defp edit(conn, asset) do
    {:ok, view, _} = live(conn, ~p"/assets/#{asset.id}/edit")
    view
  end

  describe "rules" do
    test "environment is asked only where it is not implied by the type" do
      for type <- ~w(skill prompt llm_artifact script mcp_server),
          do: refute(AssetFieldRules.environment?(type))

      for type <- ~w(web_app bot automation internal_api document other),
          do: assert(AssetFieldRules.environment?(type))
    end

    test "a stored link is never hidden" do
      with_link = %{source_kind: :none, external_url: "https://example.org"}
      without = %{source_kind: :none, external_url: nil}
      assert AssetFieldRules.link?("script", with_link, %{})
      assert AssetFieldRules.link?("script", %{without | source_kind: :external_url}, %{})
      assert AssetFieldRules.link?("script", without, %{"external_url" => "https://x.example"})
      refute AssetFieldRules.link?("script", without, %{})
      assert AssetFieldRules.link?("web_app", without, %{})
    end
  end

  describe "the edit form" do
    test "a web app shows every detail", %{conn: conn, scope: scope} do
      view = edit(conn, register!(scope, %{asset_type: :web_app}))
      assert has_element?(view, "#asset_external_url")
      assert has_element?(view, "#asset_execution_environment")
      assert has_element?(view, "#asset_platform_id")
      refute has_element?(view, "#connector-fields")
    end

    test "a script hides where it runs and a link it does not have", %{conn: conn, scope: scope} do
      view = edit(conn, register!(scope, %{asset_type: :script}))
      refute has_element?(view, "#asset_execution_environment")
      refute has_element?(view, "#asset_external_url")
      assert has_element?(view, "#asset_usage_notes")
      assert has_element?(view, "#asset_platform_id")
    end

    test "a script that has a link keeps showing it", %{conn: conn, scope: scope} do
      asset =
        register!(scope, %{
          asset_type: :script,
          source_kind: :external_url,
          external_url: "https://example.org/script"
        })

      assert has_element?(edit(conn, asset), "#asset_external_url")
    end

    test "a prompt has no language, a script does", %{conn: conn, scope: scope} do
      attrs = %{
        registered_via: :snippet,
        source_kind: :inline_text,
        content: "Summarise [notes].",
        access_methods: [%{kind: :copy_content, label: "Copy"}]
      }

      prompt = register!(scope, Map.put(attrs, :asset_type, :prompt))
      script = register!(scope, Map.merge(attrs, %{asset_type: :script, title: "Other thing"}))

      refute has_element?(edit(conn, prompt), "#asset_content_language")
      assert has_element?(edit(conn, script), "#asset_content_language")
    end

    test "changing the type changes the fields at once", %{conn: conn, scope: scope} do
      view = edit(conn, register!(scope, %{asset_type: :web_app}))
      assert has_element?(view, "#asset_execution_environment")

      view |> form("#edit-asset-form", asset: %{"asset_type" => "skill"}) |> render_change()
      refute has_element?(view, "#asset_execution_environment")

      view |> form("#edit-asset-form", asset: %{"asset_type" => "mcp_server"}) |> render_change()
      assert has_element?(view, "#connector-fields")
      refute has_element?(view, "#asset_execution_environment")

      view |> form("#edit-asset-form", asset: %{"asset_type" => "web_app"}) |> render_change()
      refute has_element?(view, "#connector-fields")
      assert has_element?(view, "#asset_execution_environment")
    end

    test "saving keeps the values of fields that are hidden", %{conn: conn, scope: scope} do
      asset = register!(scope, %{asset_type: :script, execution_environment: :workflow_platform})
      view = edit(conn, asset)

      assert {:error, {:live_redirect, _}} =
               view
               |> form("#edit-asset-form", asset: %{"summary" => "A new summary for it"})
               |> render_submit()

      {:ok, saved} = Catalogue.get_asset(scope, asset.id)
      assert saved.summary == "A new summary for it"
      assert saved.execution_environment == :workflow_platform
      assert saved.external_url == nil
    end
  end
end
