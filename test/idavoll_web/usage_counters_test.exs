defmodule IdavollWeb.UsageCountersTest do
  use IdavollWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures
  import IdavollWeb.McpHelpers

  alias Idavoll.{Accounts, Catalogue, Usage}

  setup do
    admin = admin_fixture()
    team = team_fixture(admin)
    owner = user_fixture(display_name: "Owner")
    reader = user_fixture(display_name: "Reader")
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, owner.email)
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, reader.email)

    register = fn attrs ->
      {:ok, asset} =
        Catalogue.register_asset(
          scope_for(owner),
          Map.merge(
            %{
              title: "Weekly report #{System.unique_integer([:positive])}",
              summary: "Builds the Monday numbers",
              asset_type: :script,
              registered_via: :snippet,
              source_kind: :inline_text,
              content: "print('hi')",
              access_methods: [%{kind: :copy_content, label: "Copy"}]
            },
            attrs
          )
        )

      {:ok, asset} = Catalogue.share(scope_for(owner), asset, [team.id])
      asset
    end

    %{owner: owner, reader: reader, register: register, asset: register.(%{})}
  end

  defp counts(asset), do: Usage.totals([asset.id])[asset.id]

  describe "the asset page" do
    test "a view by someone else is counted once the page is connected", %{
      conn: conn,
      reader: reader,
      asset: asset
    } do
      {:ok, _view, _html} = conn |> log_in_user(reader) |> live(~p"/assets/#{asset.id}")
      assert counts(asset).view == 1
    end

    test "the disconnected first render is not counted", %{
      conn: conn,
      reader: reader,
      asset: asset
    } do
      conn = conn |> log_in_user(reader) |> get(~p"/assets/#{asset.id}")
      assert html_response(conn, 200)
      assert counts(asset).view == 0
    end

    test "copying and opening a link are counted", %{
      conn: conn,
      reader: reader,
      register: register
    } do
      linked =
        register.(%{
          asset_type: :web_app,
          registered_via: :external_reference,
          source_kind: :external_url,
          content: nil,
          external_url: "https://example.org/app",
          access_methods: [%{kind: :open_link, label: "Open", url: "https://example.org/app"}]
        })

      {:ok, view, _} = conn |> log_in_user(reader) |> live(~p"/assets/#{linked.id}")
      view |> element("#open-link") |> render_click()
      assert counts(linked).open == 1

      copyable = register.(%{})
      {:ok, view, _} = build_conn() |> log_in_user(reader) |> live(~p"/assets/#{copyable.id}")
      render_hook(view, "copied", %{})
      assert counts(copyable).copy == 1
    end

    test "the owner sees the numbers and is not counted", %{
      conn: conn,
      owner: owner,
      reader: reader,
      asset: asset
    } do
      {:ok, _, _} = conn |> log_in_user(reader) |> live(~p"/assets/#{asset.id}")

      {:ok, view, _} = build_conn() |> log_in_user(owner) |> live(~p"/assets/#{asset.id}")
      render_hook(view, "copied", %{})

      assert has_element?(view, "#asset-usage-counts")
      assert has_element?(view, "#usage-view", "1")
      assert has_element?(view, "#usage-copy", "0")
      assert counts(asset).copy == 0
    end

    test "other people do not see the numbers", %{conn: conn, reader: reader, asset: asset} do
      {:ok, view, _} = conn |> log_in_user(reader) |> live(~p"/assets/#{asset.id}")
      refute has_element?(view, "#asset-usage-counts")
    end
  end

  describe "downloads" do
    test "a text download by a reader is counted, the owner's is not", %{
      conn: conn,
      owner: owner,
      reader: reader,
      asset: asset
    } do
      path = ~p"/assets/#{asset.id}/revisions/1/download"
      assert conn |> log_in_user(reader) |> get(path) |> response(200)
      assert counts(asset).download == 1

      assert build_conn() |> log_in_user(owner) |> get(path) |> response(200)
      assert counts(asset).download == 1
    end

    test "a file download by a reader is counted", %{
      conn: conn,
      reader: reader,
      register: register
    } do
      file =
        register.(%{
          asset_type: :document,
          registered_via: :upload,
          source_kind: :stored_artifact,
          content: nil,
          file: %{filename: "notes.md", data: "# Notes\n"},
          access_methods: [%{kind: :download, label: "Download"}]
        })

      {:ok, full} = Catalogue.get_asset(scope_for(reader), file.id)
      revision = hd(full.revisions)

      conn =
        conn
        |> log_in_user(reader)
        |> get(~p"/assets/#{file.id}/revisions/#{revision.id}/download")

      assert response(conn, 200)
      assert counts(file).download == 1
    end
  end

  describe "assistants over MCP" do
    test "get_asset counts as one read, the owner's own does not", %{
      owner: owner,
      reader: reader,
      asset: asset
    } do
      {:ok, _} = call_tool(token(reader, [:read]), "get_asset", %{"id" => asset.id})
      {:ok, _} = call_tool(token(owner, [:read]), "get_asset", %{"id" => asset.id})
      assert counts(asset).mcp == 1
    end

    test "reading content counts the first chunk only", %{reader: reader, register: register} do
      long = register.(%{content: String.duplicate("a", 40_000)})
      secret = token(reader, [:read])

      {:ok, first} = call_tool(secret, "get_asset_content", %{"id" => long.id})
      assert first["next_offset"]
      before = counts(long).mcp

      {:ok, _} =
        call_tool(secret, "get_asset_content", %{
          "id" => long.id,
          "offset" => first["next_offset"],
          "revision" => first["revision"]
        })

      assert counts(long).mcp == before
      assert before == 1
    end
  end

  describe "Discover" do
    test "orders by how often things are taken and shows the number", %{
      conn: conn,
      reader: reader,
      register: register
    } do
      quiet = register.(%{title: "Quiet one"})
      busy = register.(%{title: "Busy one"})

      Idavoll.Repo.insert_all(Idavoll.Usage.DailyCount, [
        %{asset_id: busy.id, day: Date.utc_today(), kind: :copy, count: 4},
        %{asset_id: busy.id, day: Date.utc_today(), kind: :view, count: 99}
      ])

      conn = log_in_user(conn, reader)
      {:ok, view, _} = live(conn, ~p"/discover?sort=popular")
      assert has_element?(view, "#taken-#{busy.id}", "4 opens")
      refute has_element?(view, "#taken-#{quiet.id}")

      ids =
        view
        |> render()
        |> LazyHTML.from_fragment()
        |> LazyHTML.query("#discover-results > a")
        |> Enum.map(&LazyHTML.attribute(&1, "id"))
        |> List.flatten()

      assert List.first(ids) =~ "assets-"

      assert Enum.find_index(ids, &String.contains?(&1, busy.id)) <
               Enum.find_index(ids, &String.contains?(&1, quiet.id))
    end

    test "the order can be changed from the page", %{conn: conn, reader: reader} do
      {:ok, view, _} = conn |> log_in_user(reader) |> live(~p"/discover")

      view
      |> form("#discover-search", search: %{"q" => "", "type" => "", "sort" => "popular"})
      |> render_change()

      assert_patch(view, "/discover?sort=popular")
      assert has_element?(view, "#discover-sort option[value=popular][selected]")
    end
  end
end
