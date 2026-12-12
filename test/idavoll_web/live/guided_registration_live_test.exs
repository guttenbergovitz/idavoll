defmodule IdavollWeb.GuidedRegistrationLiveTest do
  use IdavollWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue

  @skill "---\nname: weekly-report\ndescription: Builds the Monday numbers\n---\n# Steps\n"

  setup %{conn: conn} do
    user = user_fixture()
    scope = scope_for(user)
    {:ok, platforms} = Catalogue.list_platforms(scope)

    %{
      conn: log_in_user(conn, user),
      scope: scope,
      claude: Enum.find(platforms, &(&1.key == "claude")),
      chatgpt: Enum.find(platforms, &(&1.key == "chatgpt"))
    }
  end

  defp choose(conn, kind) do
    {:ok, view, _} = live(conn, ~p"/assets/new")
    view |> element("#kind-#{kind}") |> render_click()
    view
  end

  defp zip(files) do
    entries = Enum.map(files, fn {name, data} -> {String.to_charlist(name), data} end)
    {:ok, {_, bytes}} = :zip.create(~c"s.zip", entries, [:memory])
    bytes
  end

  describe "the kind chooser" do
    test "shows only the choices until one is made", %{conn: conn} do
      {:ok, view, _} = live(conn, ~p"/assets/new")
      assert has_element?(view, "#kind-hint")
      assert has_element?(view, "#register-details[hidden]")

      view |> element("#kind-prompt") |> render_click()
      refute has_element?(view, "#kind-hint")
      refute has_element?(view, "#register-details[hidden]")
    end

    test "offers plain-language choices and keeps the full form behind them", %{conn: conn} do
      {:ok, view, _} = live(conn, ~p"/assets/new")

      for kind <- ~w(skill prompt hosted script connector other) do
        assert has_element?(view, "#kind-#{kind}")
      end

      assert has_element?(view, "#mode-choices")
      assert has_element?(view, "#asset_asset_type")
    end

    test "a skill hides the technical fields and asks for a zip", %{conn: conn} do
      view = choose(conn, "skill")
      assert has_element?(view, "#kind-skill[aria-pressed=true]")
      refute has_element?(view, "#mode-choices")
      refute has_element?(view, "select[name='asset[asset_type]']")
      refute has_element?(view, "select[name='asset[execution_environment]']")
      refute has_element?(view, "#asset_external_url")
      assert has_element?(view, "input[name='asset[asset_type]'][value=skill]")
      assert has_element?(view, "#skill-hint")
      assert has_element?(view, "#register-form input[type=file]")
    end

    test "a prompt asks for text without a language", %{conn: conn} do
      view = choose(conn, "prompt")
      assert has_element?(view, "textarea[name='asset[content]']")
      refute has_element?(view, "select[name='asset[content_language]']")
    end

    test "a script asks for a language and no link", %{conn: conn} do
      view = choose(conn, "script")
      assert has_element?(view, "select[name='asset[content_language]']")
      refute has_element?(view, "#asset_external_url")
    end

    test "an app on another platform asks for a link and no text", %{conn: conn} do
      view = choose(conn, "hosted")
      assert has_element?(view, "#asset_external_url")
      refute has_element?(view, "textarea[name='asset[content]']")
      assert has_element?(view, "#asset_platform_id")
    end

    test "a connector asks for its address, sign-in and data, and the link is optional", %{
      conn: conn
    } do
      view = choose(conn, "connector")
      assert has_element?(view, "#connector-fields #asset_endpoint_url")
      assert has_element?(view, "#connector-fields select[name='asset[auth_method]']")
      assert has_element?(view, "#connector-fields textarea[name='asset[data_touched]']")
      assert has_element?(view, "#asset_external_url")
      refute has_element?(view, "select[name='asset[asset_type]']")
    end

    test "the connector fields appear in the full form once MCP server is the type", %{conn: conn} do
      {:ok, view, _} = live(conn, ~p"/assets/new")
      refute has_element?(view, "#connector-fields")

      view
      |> form("#register-form", asset: %{"asset_type" => "mcp_server"})
      |> render_change()

      assert has_element?(view, "#connector-fields")
    end

    test "something else brings back the full set of choices", %{conn: conn} do
      view = choose(conn, "skill")
      view |> element("#kind-other") |> render_click()
      assert has_element?(view, "#mode-choices")
      assert has_element?(view, "select[name='asset[asset_type]']")
      assert has_element?(view, "select[name='asset[execution_environment]']")
    end
  end

  describe "registering through a chosen kind" do
    test "a prompt becomes a prompt that runs on a chat platform", %{conn: conn, scope: scope} do
      view = choose(conn, "prompt")

      assert {:error, {:live_redirect, %{to: "/assets/" <> id}}} =
               view
               |> form("#register-form",
                 asset: %{
                   "title" => "Meeting notes prompt",
                   "summary" => "Turns rough notes into minutes",
                   "content" => "Summarise [notes] as minutes."
                 }
               )
               |> render_submit()

      {:ok, asset} = Catalogue.get_asset(scope, id)
      assert %{asset_type: :prompt, execution_environment: :chat_platform} = asset
      assert asset.registered_via == :snippet
    end

    test "an app on another platform needs its link", %{
      conn: conn,
      scope: scope,
      chatgpt: chatgpt
    } do
      view = choose(conn, "hosted")

      attrs = %{
        "title" => "Support assistant",
        "summary" => "Answers first-line questions",
        "platform_id" => chatgpt.id
      }

      html = view |> form("#register-form", asset: attrs) |> render_submit()
      assert html =~ "register-form"
      assert {:ok, []} = Catalogue.list_my_assets(scope)

      assert {:error, {:live_redirect, %{to: "/assets/" <> id}}} =
               view
               |> form("#register-form",
                 asset: Map.put(attrs, "external_url", "https://chatgpt.com/g/g-example")
               )
               |> render_submit()

      {:ok, asset} = Catalogue.get_asset(scope, id)
      assert %{asset_type: :llm_artifact, registered_via: :external_reference} = asset
    end

    test "a skill zip registers with the name taken from SKILL.md", %{
      conn: conn,
      scope: scope,
      claude: claude
    } do
      view = choose(conn, "skill")

      input =
        file_input(view, "#register-form", :artifact, [
          %{name: "weekly.zip", content: zip([{"SKILL.md", @skill}]), type: "application/zip"}
        ])

      render_upload(input, "weekly.zip")

      assert {:error, {:live_redirect, %{to: "/assets/" <> id}}} =
               view
               |> form("#register-form", asset: %{"platform_id" => claude.id})
               |> render_submit()

      {:ok, asset} = Catalogue.get_asset(scope, id)
      assert %{asset_type: :skill, title: "weekly-report"} = asset
      assert asset.platform_id == claude.id
    end
  end

  describe "registering and showing a connector" do
    defp connector_attrs(extra \\ %{}) do
      Map.merge(
        %{
          "title" => "Sales sheet connector",
          "summary" => "Lets an assistant read the sales sheet",
          "endpoint_url" => "https://tools.example.org/mcp",
          "auth_method" => "token",
          "data_touched" => "Reads the sales sheet <b>only</b>."
        },
        extra
      )
    end

    test "registers without a link and shows the panel and matching steps", %{
      conn: conn,
      scope: scope
    } do
      view = choose(conn, "connector")

      assert {:error, {:live_redirect, %{to: "/assets/" <> id}}} =
               view |> form("#register-form", asset: connector_attrs()) |> render_submit()

      {:ok, asset} = Catalogue.get_asset(scope, id)
      assert %{asset_type: :mcp_server, auth_method: :token, source_kind: :none} = asset

      {:ok, show, _} = live(conn, ~p"/assets/#{id}")
      assert has_element?(show, "#connector-endpoint", "https://tools.example.org/mcp")
      assert has_element?(show, "#connector-auth", "token")
      assert has_element?(show, "#connector-data", "<b>only</b>")
      refute has_element?(show, "#connector-data b")
      assert has_element?(show, "#how-to-use li", "Ask the owner for a token")
    end

    test "a missing sign-in method keeps the form and saves nothing", %{conn: conn, scope: scope} do
      view = choose(conn, "connector")

      html =
        view
        |> form("#register-form", asset: connector_attrs(%{"auth_method" => ""}))
        |> render_submit()

      assert html =~ "say how people sign in"
      assert {:ok, []} = Catalogue.list_my_assets(scope)
    end

    test "the edit form shows the connector fields only for connectors", %{
      conn: conn,
      scope: scope
    } do
      {:ok, connector} =
        Catalogue.register_asset(scope, %{
          title: "Sales sheet connector",
          summary: "Lets an assistant read the sales sheet",
          asset_type: :mcp_server,
          registered_via: :web_form,
          source_kind: :none,
          endpoint_url: "https://tools.example.org/mcp",
          auth_method: :oauth,
          data_touched: "Reads the sales sheet."
        })

      {:ok, other} =
        Catalogue.register_asset(scope, %{
          title: "Plain app",
          summary: "Nothing special",
          asset_type: :web_app,
          registered_via: :web_form,
          source_kind: :none
        })

      {:ok, edit, _} = live(conn, ~p"/assets/#{connector.id}/edit")
      assert has_element?(edit, "#connector-fields")

      {:ok, plain, _} = live(conn, ~p"/assets/#{other.id}/edit")
      refute has_element?(plain, "#connector-fields")

      {:ok, show, _} = live(conn, ~p"/assets/#{other.id}")
      refute has_element?(show, "#connector")
    end
  end

  describe "the How to use it panel" do
    test "a Claude skill shows checked steps with their date and source", %{
      conn: conn,
      scope: scope,
      claude: claude
    } do
      {:ok, asset} =
        Catalogue.register_asset(scope, %{
          title: "Weekly report",
          summary: "Builds the Monday numbers",
          asset_type: :skill,
          registered_via: :upload,
          source_kind: :stored_artifact,
          platform_id: claude.id,
          file: %{filename: "weekly.zip", data: zip([{"SKILL.md", @skill}])},
          access_methods: [%{kind: :download, label: "Download"}]
        })

      {:ok, show, _} = live(conn, ~p"/assets/#{asset.id}")
      assert has_element?(show, "#how-to-use li", "Upload a skill")
      assert has_element?(show, "#how-to-use-source time[datetime='2026-12-11']")
      assert has_element?(show, "#how-to-use-source", "Claude Help Center")
      assert has_element?(show, "#download-artifact")
    end

    test "checked vendors show their date, others say the guidance is general, links leave safely",
         %{
           conn: conn,
           scope: scope,
           chatgpt: chatgpt
         } do
      {:ok, asset} =
        Catalogue.register_asset(scope, %{
          title: "Support assistant",
          summary: "Answers first-line questions",
          asset_type: :llm_artifact,
          registered_via: :external_reference,
          source_kind: :external_url,
          external_url: "https://chatgpt.com/g/g-example",
          platform_id: chatgpt.id,
          access_methods: [
            %{kind: :open_link, label: "Open", url: "https://chatgpt.com/g/g-example"}
          ]
        })

      {:ok, show, _} = live(conn, ~p"/assets/#{asset.id}")
      # ChatGPT links have checked steps since bead idavoll-9q6.
      assert has_element?(show, "#how-to-use li", "ChatGPT")
      assert has_element?(show, "#how-to-use-source time[datetime='2026-12-12']")
      assert has_element?(show, "#how-to-use-source", "OpenAI Help Center")
      assert has_element?(show, "#asset-link a[rel='noopener noreferrer'][target=_blank]")
      assert has_element?(show, "#asset-link-host", "chatgpt.com")

      # A platform without checked steps still says the guidance is general.
      {:ok, acme} = Catalogue.add_platform(scope_for(admin_fixture()), %{name: "Acme Studio"})

      {:ok, other} =
        Catalogue.register_asset(scope, %{
          title: "Acme helper",
          summary: "Does Acme things",
          asset_type: :llm_artifact,
          registered_via: :external_reference,
          source_kind: :external_url,
          external_url: "https://acme.example/app",
          platform_id: acme.id,
          access_methods: [%{kind: :open_link, label: "Open", url: "https://acme.example/app"}]
        })

      {:ok, show, _} = live(conn, ~p"/assets/#{other.id}")
      assert has_element?(show, "#how-to-use-source", "not checked against a vendor screen")
      refute has_element?(show, "#how-to-use-source time")
    end
  end
end
