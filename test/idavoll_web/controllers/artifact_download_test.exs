defmodule IdavollWeb.ArtifactDownloadTest do
  use IdavollWeb.ConnCase, async: false

  import Ecto.Query, only: [from: 2]
  import Idavoll.AccountsFixtures

  alias Idavoll.{Accounts, Catalogue, Repo}

  @pdf "%PDF-1.7\n1 0 obj\n<<>>\nendobj\n%%EOF"

  setup do
    admin = admin_fixture()
    team = team_fixture(admin)
    owner = user_fixture()
    member = user_fixture()
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, owner.email)
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, member.email)

    asset = register(owner, "report.md", "# Report\n")
    {:ok, asset} = Catalogue.share(scope_for(owner), asset, [team.id])

    %{admin: admin, team: team, owner: owner, member: member, asset: asset}
  end

  defp register(owner, filename, data, attrs \\ %{}) do
    {:ok, asset} =
      Catalogue.register_asset(
        scope_for(owner),
        Map.merge(
          %{
            title: "Quarterly figures #{System.unique_integer([:positive])}",
            summary: "The numbers behind the quarterly review",
            asset_type: :document,
            registered_via: :upload,
            source_kind: :stored_artifact,
            file: %{filename: filename, data: data},
            access_methods: [%{kind: :download, label: "Download"}]
          },
          attrs
        )
      )

    asset
  end

  defp revision_id(asset, number \\ 1) do
    Repo.one(
      from r in "asset_revisions",
        where: r.asset_id == type(^asset.id, :binary_id) and r.number == ^number,
        select: type(r.id, :binary_id)
    )
  end

  defp download(user, asset, revision_id) do
    conn = build_conn()
    conn = if user, do: log_in_user(conn, user), else: conn
    get(conn, "/assets/#{asset.id}/revisions/#{revision_id}/download")
  end

  defp header(conn, name), do: conn |> get_resp_header(name) |> List.first()

  describe "who may download" do
    test "the owner gets the exact bytes", %{owner: owner, asset: asset} do
      conn = download(owner, asset, revision_id(asset))
      assert response(conn, 200) == "# Report\n"
    end

    test "a member of a team it is shared with gets the current revision", %{
      member: member,
      asset: asset
    } do
      assert response(download(member, asset, revision_id(asset)), 200) == "# Report\n"
    end

    test "another member, an anonymous visitor and unknown ids get 404 or a sign-in redirect", %{
      asset: asset
    } do
      stranger = user_fixture()
      id = revision_id(asset)

      assert response(download(stranger, asset, id), 404)
      assert response(download(stranger, asset, Ecto.UUID.generate()), 404)
      assert response(download(stranger, Map.put(asset, :id, "not-a-uuid"), id), 404)
      assert redirected_to(download(nil, asset, id))
    end

    test "only the owner downloads an earlier revision", %{
      owner: owner,
      member: member,
      asset: asset
    } do
      first = revision_id(asset)

      {:ok, _} =
        Catalogue.replace_content(scope_for(owner), asset, nil,
          file: %{filename: "v2.md", data: "# V2\n"}
        )

      assert response(download(owner, asset, first), 200) == "# Report\n"
      assert response(download(member, asset, first), 404)
      assert response(download(member, asset, revision_id(asset, 2)), 200) == "# V2\n"
    end

    test "a revision of another asset cannot be reached through this asset", %{
      owner: owner,
      member: member,
      asset: asset
    } do
      other = register(owner, "other.md", "# Other\n")
      assert response(download(member, asset, revision_id(other)), 404)
    end

    test "a revision without a file (pasted text) is not a file download", %{owner: owner} do
      {:ok, snippet} =
        Catalogue.register_asset(scope_for(owner), %{
          title: "A snippet",
          summary: "Pasted text",
          asset_type: :snippet,
          registered_via: :snippet,
          source_kind: :inline_text,
          content: "hello"
        })

      assert response(download(owner, snippet, revision_id(snippet)), 404)
    end

    test "a retired asset stays downloadable for its owner only", %{
      owner: owner,
      member: member,
      asset: asset
    } do
      id = revision_id(asset)
      {:ok, _} = Catalogue.retire_asset(scope_for(owner), asset)

      assert response(download(owner, asset, id), 200)
      assert response(download(member, asset, id), 404)
    end
  end

  describe "governance admins" do
    setup %{admin: admin} do
      %{reviewer: admin_fixture(), admin: admin}
    end

    test "need an active grant of their own (S22)", %{reviewer: reviewer, asset: asset} do
      id = revision_id(asset)
      assert response(download(reviewer, asset, id), 404)

      {:ok, _} =
        Catalogue.open_governance_access(scope_for(reviewer), asset.id, "Checking a report")

      assert response(download(reviewer, asset, id), 200) == "# Report\n"
    end

    test "another admin's grant does not help", %{reviewer: reviewer, admin: admin, asset: asset} do
      {:ok, _} =
        Catalogue.open_governance_access(scope_for(reviewer), asset.id, "Checking a report")

      assert response(download(admin, asset, revision_id(asset)), 404)
    end

    test "an expired grant stops working", %{reviewer: reviewer, asset: asset} do
      {:ok, grant} =
        Catalogue.open_governance_access(scope_for(reviewer), asset.id, "Checking a report")

      Repo.query!(
        "ALTER TABLE governance_accesses DISABLE TRIGGER governance_accesses_append_only"
      )

      Repo.query!(
        "UPDATE governance_accesses SET expires_at = now() - interval '1 minute', inserted_at = now() - interval '20 minutes' WHERE id = $1",
        [Ecto.UUID.dump!(grant.id)]
      )

      Repo.query!(
        "ALTER TABLE governance_accesses ENABLE TRIGGER governance_accesses_append_only"
      )

      assert response(download(reviewer, asset, revision_id(asset)), 404)
    end
  end

  describe "headers" do
    defp assert_safe_headers(conn) do
      assert header(conn, "x-content-type-options") == "nosniff"
      assert header(conn, "content-security-policy") == "sandbox; default-src 'none'"
      assert header(conn, "cache-control") == "private, no-store"
      assert header(conn, "content-disposition") =~ ~r/^attachment; filename="/
      refute header(conn, "content-disposition") =~ ~r/[\r\n]/
    end

    test "text files keep their type, always as an attachment", %{owner: owner} do
      for {name, data, type} <- [
            {"a.txt", "text", "text/plain"},
            {"a.md", "# md", "text/markdown"},
            {"a.csv", "a,b", "text/csv"},
            {"a.json", "{}", "application/json"},
            {"a.yaml", "a: 1", "application/yaml"},
            {"a.pdf", @pdf, "application/pdf"}
          ] do
        asset = register(owner, name, data)
        conn = download(owner, asset, revision_id(asset))
        assert response(conn, 200) == data
        assert header(conn, "content-type") == type
        assert_safe_headers(conn)
      end
    end

    test "html, scripts and zip archives are octet-stream", %{owner: owner} do
      zip = <<"PK", 3, 4, 20, 0, 0, 0, 8, 0, 1, 2, 3, 4>>

      for {name, data} <- [
            {"page.html", "<script>alert(1)</script>"},
            {"run.js", "alert(1)"},
            {"run.py", "print(1)"},
            {"run.sh", "echo 1"},
            {"all.zip", zip}
          ] do
        asset = register(owner, name, data)
        conn = download(owner, asset, revision_id(asset))
        assert response(conn, 200) == data
        assert header(conn, "content-type") == "application/octet-stream"
        assert header(conn, "content-disposition") =~ "attachment"
        assert_safe_headers(conn)
      end
    end

    test "file names are encoded and cannot inject headers", %{owner: owner} do
      asset = register(owner, "zażółć \"gęślą\"; x=1\r\nSet-Cookie: a=b.txt", "x")
      conn = download(owner, asset, revision_id(asset))
      disposition = header(conn, "content-disposition")

      assert disposition ==
               ~s(attachment; filename="za____ g__l__ x_1Set-Cookie a_b.txt"; ) <>
                 "filename*=UTF-8''za%C5%BC%C3%B3%C5%82%C4%87%20g%C4%99%C5%9Bl%C4%85%3B%20x%3D1Set-Cookie%20a%3Db.txt"

      refute Enum.any?(get_resp_header(conn, "set-cookie"), &String.starts_with?(&1, "a=b"))
      assert_safe_headers(conn)
    end
  end

  describe "rate limit" do
    setup do
      previous = Application.get_env(:idavoll, :download_rate_limit)
      Application.put_env(:idavoll, :download_rate_limit, 2)

      on_exit(fn ->
        if previous,
          do: Application.put_env(:idavoll, :download_rate_limit, previous),
          else: Application.delete_env(:idavoll, :download_rate_limit)
      end)
    end

    test "limits downloads per user", %{owner: owner, member: member, asset: asset} do
      id = revision_id(asset)

      assert response(download(owner, asset, id), 200)
      assert response(download(owner, asset, id), 200)
      conn = download(owner, asset, id)
      assert response(conn, 429)
      assert header(conn, "retry-after")

      assert response(download(member, asset, id), 200)
    end
  end
end
