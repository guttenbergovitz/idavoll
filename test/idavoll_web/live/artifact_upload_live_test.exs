defmodule IdavollWeb.ArtifactUploadLiveTest do
  use IdavollWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue
  alias Idavoll.Catalogue.ArtifactStorage

  @pdf "%PDF-1.7\n1 0 obj\n<<>>\nendobj\n%%EOF"
  @leaky "AKIA" <> String.duplicate("K3", 8)

  setup %{conn: conn} do
    user = user_fixture()
    %{conn: log_in_user(conn, user), user: user, scope: scope_for(user)}
  end

  defp upload(view, name, content, type \\ "text/plain") do
    file_input(view, "#register-form", :artifact, [%{name: name, content: content, type: type}])
  end

  defp upload_form(view) do
    form(view, "#register-form",
      asset: %{
        "title" => "Quarterly figures",
        "summary" => "The numbers behind the quarterly review",
        "asset_type" => "document"
      }
    )
  end

  defp open_upload(conn) do
    {:ok, view, _} = live(conn, ~p"/assets/new")
    view |> element("#mode-upload") |> render_click()
    view
  end

  defp registered(scope, file) do
    {:ok, asset} =
      Catalogue.register_asset(scope, %{
        confirm_secret_risk: true,
        title: "Quarterly figures #{System.unique_integer([:positive])}",
        summary: "The numbers behind the quarterly review",
        asset_type: :document,
        registered_via: :upload,
        source_kind: :stored_artifact,
        file: file,
        access_methods: [%{kind: :download, label: "Download"}]
      })

    asset
  end

  describe "registering a file" do
    test "stores it and shows the file card", %{conn: conn, scope: scope} do
      view = open_upload(conn)
      input = upload(view, "notes.md", "# Notes\n", "text/markdown")
      assert render_upload(input, "notes.md") =~ "notes.md"

      assert {:error, {:live_redirect, %{to: "/assets/" <> id}}} =
               view |> upload_form() |> render_submit()

      {:ok, asset} = Catalogue.get_asset(scope, id)
      assert %{source_kind: :stored_artifact, registered_via: :upload} = asset
      assert [%{artifact: %{filename: "notes.md", size_bytes: 8}} = revision] = asset.revisions
      assert {:ok, "# Notes\n"} = ArtifactStorage.fetch(revision.id)

      {:ok, show, _} = live(conn, ~p"/assets/#{id}")
      assert has_element?(show, "#asset-file")
    end

    test "a file whose content does not match its extension stays on the form", %{conn: conn} do
      view = open_upload(conn)
      input = upload(view, "fake.pdf", "just text", "application/pdf")
      render_upload(input, "fake.pdf")

      html = view |> upload_form() |> render_submit()
      assert html =~ "not a PDF"
      assert has_element?(view, "#register-form")
      assert Idavoll.Repo.aggregate("assets", :count) == 0
    end

    test "submitting without a file asks for one", %{conn: conn} do
      view = open_upload(conn)
      html = view |> upload_form() |> render_submit()

      assert html =~ "choose a file"
      assert Idavoll.Repo.aggregate("assets", :count) == 0
    end

    test "other extensions are refused and files over 5 MB are rejected by the browser side",
         %{conn: conn} do
      view = open_upload(conn)
      view |> upload("tool.exe", "MZ", "application/octet-stream") |> render_upload("tool.exe")
      assert view |> upload_form() |> render_submit() =~ "not allowed"

      big = String.duplicate("a", 5 * 1024 * 1024 + 1)

      assert {:error, [[_, :too_large]]} =
               conn |> open_upload() |> upload("big.txt", big) |> render_upload("big.txt")
    end

    test "a text file with a credential warns first and saves when confirmed", %{
      conn: conn,
      scope: scope
    } do
      view = open_upload(conn)
      view |> upload("config.txt", "key = #{@leaky}\n") |> render_upload("config.txt")

      render_submit(upload_form(view))
      assert has_element?(view, "#secret-warning li", "AWS access key id")
      refute view |> element("#secret-warning") |> render() =~ @leaky
      assert {:ok, []} = Catalogue.list_my_assets(scope)

      assert {:error, {:live_redirect, %{to: "/assets/" <> _}}} =
               view
               |> upload_form()
               |> render_submit(%{"asset" => %{"confirm_secret_risk" => "true"}})

      assert {:ok, [_]} = Catalogue.list_my_assets(scope)
    end

    test "a PDF is not scanned for credentials", %{conn: conn} do
      view = open_upload(conn)
      view |> upload("a.pdf", @pdf <> "\n" <> @leaky, "application/pdf") |> render_upload("a.pdf")

      assert {:error, {:live_redirect, _}} = render_submit(upload_form(view))
    end
  end

  describe "asset page" do
    test "shows the file card with a download link and an escaped preview", %{
      conn: conn,
      scope: scope
    } do
      asset =
        registered(scope, %{
          filename: "page.html",
          data: ~s[<script>alert(1)</script><img src=x onerror=alert(2)>]
        })

      {:ok, show, html} = live(conn, ~p"/assets/#{asset.id}")

      assert has_element?(show, "#artifact-name", "page.html")
      assert has_element?(show, "#artifact-type", "text/html")
      assert has_element?(show, "#artifact-size")
      assert has_element?(show, "#artifact-sha256")
      assert has_element?(show, ~s(#download-artifact[href*="/revisions/"][href$="/download"]))
      assert has_element?(show, "#artifact-preview", "<script>alert(1)</script>")
      refute html =~ "<script>alert(1)</script>"
      refute html =~ "<img src=x"
    end

    test "binary files have no preview", %{conn: conn, scope: scope} do
      asset = registered(scope, %{filename: "report.pdf", data: @pdf})
      {:ok, show, _} = live(conn, ~p"/assets/#{asset.id}")

      assert has_element?(show, "#asset-file")
      assert has_element?(show, "#download-artifact")
      refute has_element?(show, "#artifact-preview")
    end

    test "long text is cut at 200 KB", %{conn: conn, scope: scope} do
      asset = registered(scope, %{filename: "log.txt", data: String.duplicate("é", 150_000)})
      {:ok, show, _} = live(conn, ~p"/assets/#{asset.id}")

      assert has_element?(show, "#artifact-preview-truncated")
      preview = show |> element("#artifact-preview") |> render()
      assert byte_size(preview) < 250_000
    end

    test "a shared member sees the card, a stranger nothing", %{conn: conn, scope: scope} do
      asset = registered(scope, %{filename: "report.pdf", data: @pdf})
      stranger = log_in_user(build_conn(), user_fixture())

      assert {:error, {:live_redirect, _}} = live(stranger, ~p"/assets/#{asset.id}")
      assert {:ok, _, _} = live(conn, ~p"/assets/#{asset.id}")
    end
  end

  describe "editing" do
    test "a file asset takes a new file as the next revision", %{conn: conn, scope: scope} do
      asset = registered(scope, %{filename: "v1.txt", data: "first"})
      {:ok, view, _} = live(conn, ~p"/assets/#{asset.id}/edit")

      refute has_element?(view, "#edit-content-form")
      assert has_element?(view, "#edit-file-form")

      input =
        file_input(view, "#edit-file-form", :artifact, [
          %{name: "v2.pdf", content: @pdf, type: "application/pdf"}
        ])

      render_upload(input, "v2.pdf")

      assert {:error, {:live_redirect, %{to: to}}} =
               view |> form("#edit-file-form") |> render_submit()

      assert to == "/assets/#{asset.id}"
      {:ok, asset} = Catalogue.get_asset(scope, asset.id)
      assert [%{number: 2, artifact: %{filename: "v2.pdf"}}, %{number: 1}] = asset.revisions
    end

    test "saving details keeps the download access method", %{conn: conn, scope: scope} do
      asset = registered(scope, %{filename: "v1.txt", data: "first"})
      {:ok, view, _} = live(conn, ~p"/assets/#{asset.id}/edit")

      view |> form("#edit-asset-form", asset: %{"title" => "A better title"}) |> render_submit()

      {:ok, asset} = Catalogue.get_asset(scope, asset.id)
      assert asset.title == "A better title"
      assert [%{kind: :download}] = asset.access_methods
    end

    test "a text file with a credential warns before the new revision", %{
      conn: conn,
      scope: scope
    } do
      asset = registered(scope, %{filename: "v1.txt", data: "first"})
      {:ok, view, _} = live(conn, ~p"/assets/#{asset.id}/edit")

      input =
        file_input(view, "#edit-file-form", :artifact, [
          %{name: "v2.txt", content: "k = #{@leaky}", type: "text/plain"}
        ])

      render_upload(input, "v2.txt")
      render_submit(form(view, "#edit-file-form"))

      assert has_element?(view, "#secret-warning")
      {:ok, unchanged} = Catalogue.get_asset(scope, asset.id)
      assert length(unchanged.revisions) == 1
    end
  end

  describe "redaction (spec 0007)" do
    @secret "hunter2-very-secret"

    test "removes the secret from a text file and records the new hash", %{
      conn: conn,
      scope: scope
    } do
      asset =
        registered(scope, %{filename: "notes.txt", data: "token = #{@secret}\nand #{@secret}\n"})

      [revision] = reload(scope, asset)
      before_hash = revision.content_sha256

      {:ok, view, _} = live(conn, ~p"/assets/#{asset.id}")

      view
      |> form("#redact-form", redact: %{"secret" => @secret})
      |> render_submit()

      assert {:ok, text} = ArtifactStorage.fetch(revision.id)
      refute text =~ @secret
      assert text =~ "[redacted:"
      [revised] = reload(scope, asset)
      assert revised.content_sha256 == Base.encode16(:crypto.hash(:sha256, text), case: :lower)
      assert revised.content_sha256 != before_hash
      assert revised.artifact.size_bytes == byte_size(text)
      assert revised.artifact.sha256 == :crypto.hash(:sha256, text)
      refute render(view) =~ @secret
    end

    test "binary files say so and cannot be redacted", %{conn: conn, scope: scope} do
      asset = registered(scope, %{filename: "report.pdf", data: @pdf <> @secret})
      {:ok, view, _} = live(conn, ~p"/assets/#{asset.id}")

      assert has_element?(view, "#redaction-binary-note", "cannot be redacted")
      assert {:error, :no_match} = Catalogue.redact(scope, asset.id, @secret)
    end
  end

  describe "governance view" do
    test "an active grant shows the file instead of empty content", %{scope: scope} do
      admin = admin_fixture()
      asset = registered(scope, %{filename: "report.pdf", data: @pdf})

      {:ok, view, _} = live(log_in_user(build_conn(), admin), ~p"/governance/assets/#{asset.id}")

      view
      |> form("#governance-open-form", access: %{reason: "Security review ticket 123"})
      |> render_submit()

      assert has_element?(view, "#governance-artifact-name", "report.pdf")
      assert has_element?(view, "#governance-redaction-binary-note", "cannot be redacted")
      assert has_element?(view, ~s(#governance-download-1[href$="/download"]))
      refute has_element?(view, "#governance-artifact-preview")
    end

    test "an active grant previews a text file escaped and drops it at expiry", %{scope: scope} do
      admin = admin_fixture()
      asset = registered(scope, %{filename: "page.html", data: "<script>alert(1)</script>"})

      {:ok, view, _} = live(log_in_user(build_conn(), admin), ~p"/governance/assets/#{asset.id}")
      refute has_element?(view, "#governance-artifact-preview")
      refute has_element?(view, "#governance-download-1")

      view
      |> form("#governance-open-form", access: %{reason: "Security review ticket 123"})
      |> render_submit()

      assert has_element?(
               view,
               "#governance-artifact-preview",
               "<script>alert(1)</script>"
             )

      refute render(view) =~ "<script>alert(1)</script>"
    end
  end

  defp reload(scope, asset) do
    {:ok, asset} = Catalogue.get_asset(scope, asset.id)
    asset.revisions
  end
end
