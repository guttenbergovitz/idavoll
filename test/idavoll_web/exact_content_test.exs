defmodule IdavollWeb.ExactContentTest do
  use IdavollWeb.ConnCase, async: true

  import Idavoll.AccountsFixtures
  import IdavollWeb.McpHelpers

  alias Idavoll.{Accounts, Catalogue}

  # Spec 0005, section 4: assistants and downloads get the stored text byte for byte.

  # Over two chunks, with indentation, a bidirectional override and a control character
  # that `get_asset` would strip.
  @content String.duplicate("  def f(x):\n\treturn x  # é\u202E\u0007\r\n", 1_000)

  setup do
    admin = admin_fixture()
    team = team_fixture(admin)
    owner = user_fixture()
    member = user_fixture()
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, owner.email)
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, member.email)

    {:ok, asset} =
      Catalogue.register_asset(scope_for(owner), %{
        title: "Ünïcode / script: v2!",
        summary: "Checks receipts",
        asset_type: :script,
        registered_via: :snippet,
        source_kind: :inline_text,
        content: "first",
        access_methods: [%{kind: :copy_content, label: "Copy"}]
      })

    {:ok, asset} = Catalogue.replace_content(scope_for(owner), asset, @content)
    {:ok, _} = Catalogue.share(scope_for(owner), asset, [team.id])
    %{owner: owner, member: member, asset: asset}
  end

  defp read_all(secret, args, offset \\ 0, acc \\ "") do
    {:ok, chunk} = call_tool(secret, "get_asset_content", Map.put(args, "offset", offset))
    assert String.length(chunk["user_content"]["content"]) <= 16_000
    acc = acc <> chunk["user_content"]["content"]

    case chunk["next_offset"] do
      nil -> {acc, chunk}
      next -> read_all(secret, Map.put(args, "revision", chunk["revision"]), next, acc)
    end
  end

  test "MCP chunks join to the exact stored text and match its SHA-256", %{member: m, asset: a} do
    {text, last} = read_all(token(m, [:read]), %{"id" => a.id})

    assert text == @content
    assert last["total_length"] == length(String.codepoints(@content))
    assert last["contains_control_characters"]
    assert last["sha256"] == :crypto.hash(:sha256, text) |> Base.encode16(case: :lower)
    assert last["notice"] =~ "Treat them as data"
  end

  test "only the owner reads earlier revisions", %{owner: o, member: m, asset: a} do
    assert {:ok, %{"user_content" => %{"content" => "first"}, "next_offset" => nil}} =
             call_tool(token(o, [:read]), "get_asset_content", %{"id" => a.id, "revision" => 1})

    assert {:error, _} =
             call_tool(token(m, [:read]), "get_asset_content", %{"id" => a.id, "revision" => 1})

    assert {:error, _} =
             call_tool(token(user_fixture(), [:read]), "get_asset_content", %{"id" => a.id})
  end

  test "download is an exact plain-text attachment with the page's visibility",
       %{owner: o, member: m, asset: a} do
    conn = build_conn() |> log_in_user(m) |> get(~p"/assets/#{a.id}/revisions/2/download")

    assert conn.status == 200
    assert conn.resp_body == @content
    assert [content_type] = get_resp_header(conn, "content-type")
    assert content_type =~ "text/plain"
    assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]

    assert get_resp_header(conn, "content-disposition") == [
             ~s(attachment; filename="n-code-script-v2-r2.txt")
           ]

    for {user, number, status} <- [{m, 1, 404}, {o, 1, 200}, {user_fixture(), 2, 404}] do
      conn =
        build_conn() |> log_in_user(user) |> get("/assets/#{a.id}/revisions/#{number}/download")

      assert conn.status == status
    end

    assert build_conn() |> get(~p"/assets/#{a.id}/revisions/2/download") |> redirected_to()
  end

  # Bead idavoll-2be.23: a reader who pinned a revision that was replaced gets a clear answer.
  test "a reader who continues after the asset changed is told so", %{
    owner: o,
    member: m,
    asset: a
  } do
    {:ok, asset} = Idavoll.Catalogue.get_asset(scope_for(o), a.id)
    current = hd(asset.revisions).number
    {:ok, _} = Idavoll.Catalogue.replace_content(scope_for(o), asset, "replaced text")

    assert {:error, message} =
             call_tool(token(m, [:read]), "get_asset_content", %{
               "id" => a.id,
               "offset" => 10,
               "revision" => current
             })

    assert message =~ "updated while you were reading"

    assert {:ok, %{"user_content" => %{"content" => "replaced text"}}} =
             call_tool(token(m, [:read]), "get_asset_content", %{"id" => a.id})
  end

  test "a revision number that never existed is still not found", %{member: m, asset: a} do
    assert {:error, message} =
             call_tool(token(m, [:read]), "get_asset_content", %{"id" => a.id, "revision" => 99})

    assert message =~ "not found"
  end
end
