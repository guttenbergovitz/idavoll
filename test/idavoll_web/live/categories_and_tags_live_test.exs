defmodule IdavollWeb.CategoriesAndTagsLiveTest do
  use IdavollWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures
  import IdavollWeb.McpHelpers

  alias Idavoll.{Accounts, Catalogue}

  setup %{conn: conn} do
    admin = admin_fixture()
    team = team_fixture(admin)
    owner = user_fixture(display_name: "Owner")
    reader = user_fixture(display_name: "Reader")
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, owner.email)
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, reader.email)
    {:ok, finance} = Catalogue.get_category_by_key(scope_for(owner), "finance")

    share = fn attrs ->
      {:ok, asset} =
        Catalogue.register_asset(
          scope_for(owner),
          Map.merge(
            %{
              title: "Thing #{System.unique_integer([:positive])}",
              summary: "Does a thing",
              asset_type: :web_app,
              registered_via: :web_form,
              source_kind: :none
            },
            attrs
          )
        )

      {:ok, asset} = Catalogue.share(scope_for(owner), asset, [team.id])
      asset
    end

    %{
      conn: conn,
      admin: admin,
      owner: owner,
      reader: reader,
      finance: finance,
      share: share
    }
  end

  describe "registering and editing" do
    test "the form asks for a category and tags and saves them", ctx do
      ctx.share.(%{tags: ["excel"]})
      {:ok, view, _} = ctx.conn |> log_in_user(ctx.owner) |> live(~p"/assets/new")
      view |> element("#kind-prompt") |> render_click()

      assert has_element?(view, "#asset_category_id option[selected]", "Other")
      assert has_element?(view, "#asset-tag-suggestions", "excel")

      assert {:error, {:live_redirect, %{to: "/assets/" <> id}}} =
               view
               |> form("#register-form",
                 asset: %{
                   "title" => "Invoice prompt",
                   "summary" => "Explains an invoice",
                   "content" => "Explain [invoice].",
                   "category_id" => ctx.finance.id,
                   "tags_text" => "Invoices, Month End, , invoices"
                 }
               )
               |> render_submit()

      {:ok, asset} = Catalogue.get_asset(scope_for(ctx.owner), id)
      assert asset.category_id == ctx.finance.id
      assert asset.tags == ["invoices", "month-end"]
    end

    test "too many tags show an error on the tags field", ctx do
      {:ok, view, _} = ctx.conn |> log_in_user(ctx.owner) |> live(~p"/assets/new")
      view |> element("#kind-prompt") |> render_click()
      tags = Enum.map_join(1..11, ", ", &"tag#{&1}")

      html =
        view
        |> form("#register-form",
          asset: %{
            "title" => "Invoice prompt",
            "summary" => "Explains an invoice",
            "content" => "Explain it.",
            "tags_text" => tags
          }
        )
        |> render_submit()

      assert html =~ "use at most 10 tags"
    end

    test "editing shows and replaces the tags", ctx do
      asset = ctx.share.(%{tags: ["excel", "invoices"], category_id: ctx.finance.id})
      {:ok, view, _} = ctx.conn |> log_in_user(ctx.owner) |> live(~p"/assets/#{asset.id}/edit")
      assert has_element?(view, "#edit_tags_text[value='excel, invoices']")
      assert has_element?(view, "#asset_category_id option[selected]", "Finance")

      assert {:error, {:live_redirect, _}} =
               view
               |> form("#edit-asset-form", asset: %{"tags_text" => "power-bi"})
               |> render_submit()

      {:ok, saved} = Catalogue.get_asset(scope_for(ctx.owner), asset.id)
      assert saved.tags == ["power-bi"]
      assert saved.category_id == ctx.finance.id
    end
  end

  describe "the asset page and Discover" do
    test "the asset page shows the category and links tags to Discover", ctx do
      asset = ctx.share.(%{tags: ["excel"], category_id: ctx.finance.id})
      {:ok, view, _} = ctx.conn |> log_in_user(ctx.reader) |> live(~p"/assets/#{asset.id}")
      assert has_element?(view, "#asset-category[href='/discover?category=finance']", "Finance")
      assert has_element?(view, "#asset-tags a[href='/discover?tag=excel']", "excel")
    end

    test "tags are shown as text, never as markup", ctx do
      asset = ctx.share.(%{tags: ["<b>bold</b>"]})
      {:ok, view, _} = ctx.conn |> log_in_user(ctx.reader) |> live(~p"/assets/#{asset.id}")
      refute has_element?(view, "#asset-tags b")
      assert has_element?(view, "#asset-tags", "bbold")
    end

    test "Discover filters by category and tag and can clear the tag", ctx do
      excel = ctx.share.(%{title: "Excel helper", tags: ["excel"], category_id: ctx.finance.id})
      other = ctx.share.(%{title: "Rota planner", tags: ["rota"]})
      conn = log_in_user(ctx.conn, ctx.reader)

      {:ok, view, _} = live(conn, ~p"/discover?category=finance")
      assert has_element?(view, "#assets-#{excel.id}")
      refute has_element?(view, "#assets-#{other.id}")
      assert has_element?(view, "#discover-category option[selected]", "Finance")

      {:ok, view, _} = live(conn, ~p"/discover?tag=excel")
      assert has_element?(view, "#discover-tag-filter", "excel")
      assert has_element?(view, "#card-tags-#{excel.id}", "excel")
      refute has_element?(view, "#assets-#{other.id}")

      view |> element("#clear-tag") |> render_click()
      assert has_element?(view, "#assets-#{other.id}")
    end

    test "changing a filter keeps the tag", ctx do
      excel = ctx.share.(%{title: "Excel helper", tags: ["excel"]})
      {:ok, view, _} = ctx.conn |> log_in_user(ctx.reader) |> live(~p"/discover?tag=excel")

      view
      |> form("#discover-search",
        search: %{"q" => "", "type" => "", "category" => "", "sort" => "popular"}
      )
      |> render_change()

      assert_patch(view, "/discover?sort=popular&tag=excel")
      assert has_element?(view, "#assets-#{excel.id}")
    end
  end

  describe "governance" do
    test "administrators manage categories, others are turned away", ctx do
      {:ok, view, _} = ctx.conn |> log_in_user(ctx.admin) |> live(~p"/governance/categories")

      view |> form("#add-category-form", category: %{name: "Research"}) |> render_submit()
      {:ok, research} = Catalogue.get_category_by_key(scope_for(ctx.admin), "research")
      assert has_element?(view, "#category-#{research.id}", "Custom")

      view |> element("#retire-#{research.id}") |> render_click()
      assert has_element?(view, "#category-#{research.id}", "Retired")

      {:ok, other} = Catalogue.get_category_by_key(scope_for(ctx.admin), "other")
      refute has_element?(view, "#retire-#{other.id}")

      assert {:error, {_, %{to: "/"}}} =
               build_conn() |> log_in_user(ctx.reader) |> live(~p"/governance/categories")
    end

    test "the governance overview filters by category", ctx do
      finance_asset = ctx.share.(%{title: "Finance thing", category_id: ctx.finance.id})
      other_asset = ctx.share.(%{title: "Other thing"})
      {:ok, view, _} = ctx.conn |> log_in_user(ctx.admin) |> live(~p"/governance")

      view
      |> form("#governance-filters", filters: %{"category_id" => ctx.finance.id})
      |> render_change()

      assert has_element?(view, "#governance-asset-#{finance_asset.id}", "Finance")
      refute has_element?(view, "#governance-asset-#{other_asset.id}")
    end
  end

  describe "MCP" do
    test "register and update take a category key and tags, get_asset returns them", ctx do
      writer = token(ctx.owner, [:read, :write])

      {:ok, asset} =
        call_tool(writer, "register_asset", %{
          "title" => "Invoice checker",
          "summary" => "Checks invoices",
          "kind" => "web_app",
          "source" => "none",
          "category" => "finance",
          "tags" => ["Excel", "invoices", ""]
        })

      assert asset["category"]["key"] == "finance"
      assert asset["user_content"]["tags"] == ["excel", "invoices"]

      {:ok, updated} =
        call_tool(writer, "update_asset", %{"id" => asset["id"], "tags" => ["power-bi"]})

      assert updated["user_content"]["tags"] == ["power-bi"]
      assert updated["category"]["key"] == "finance"
    end

    test "an unknown category lists the valid keys", ctx do
      writer = token(ctx.owner, [:read, :write])

      assert {:error, message} =
               call_tool(writer, "register_asset", %{
                 "title" => "Invoice checker",
                 "summary" => "Checks invoices",
                 "kind" => "web_app",
                 "source" => "none",
                 "category" => "astrology"
               })

      assert message =~ "unknown category"
      assert message =~ "finance"
    end

    test "search_assets filters by category and tag", ctx do
      excel = ctx.share.(%{title: "Excel helper", tags: ["excel"], category_id: ctx.finance.id})
      _rota = ctx.share.(%{title: "Rota planner", tags: ["rota"]})
      reader = token(ctx.reader, [:read])

      {:ok, by_category} = call_tool(reader, "search_assets", %{"category" => "finance"})
      assert Enum.map(by_category, & &1["id"]) == [excel.id]

      {:ok, by_tag} = call_tool(reader, "search_assets", %{"tag" => "excel"})
      assert Enum.map(by_tag, & &1["id"]) == [excel.id]
      assert hd(by_tag)["user_content"]["tags"] == ["excel"]
    end
  end
end
