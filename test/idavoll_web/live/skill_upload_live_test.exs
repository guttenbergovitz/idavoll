defmodule IdavollWeb.SkillUploadLiveTest do
  use IdavollWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Catalogue

  @skill "---\nname: weekly-report\ndescription: Builds the <b>Monday</b> numbers\n---\n# Steps\n<script>alert(1)</script>\n"

  setup %{conn: conn} do
    user = user_fixture()
    %{conn: log_in_user(conn, user), scope: scope_for(user)}
  end

  defp zip(files) do
    entries = Enum.map(files, fn {name, data} -> {String.to_charlist(name), data} end)
    {:ok, {_, bytes}} = :zip.create(~c"s.zip", entries, [:memory])
    bytes
  end

  defp open_upload(conn, bytes) do
    {:ok, view, _} = live(conn, ~p"/assets/new")
    view |> element("#mode-upload") |> render_click()
    assert has_element?(view, "#skill-hint")

    input =
      file_input(view, "#register-form", :artifact, [
        %{name: "weekly.zip", content: bytes, type: "application/zip"}
      ])

    render_upload(input, "weekly.zip")
    view
  end

  defp submit(view, attrs \\ %{}) do
    view
    |> form("#register-form", asset: Map.merge(%{"asset_type" => "skill"}, attrs))
    |> render_submit()
  end

  test "a skill zip registers with name and summary taken from SKILL.md", %{
    conn: conn,
    scope: scope
  } do
    view = open_upload(conn, zip([{"SKILL.md", @skill}, {"scripts/run.py", "print(1)"}]))
    assert {:error, {:live_redirect, %{to: "/assets/" <> id}}} = submit(view)

    {:ok, asset} = Catalogue.get_asset(scope, id)
    assert asset.asset_type == :skill
    assert asset.title == "weekly-report"

    {:ok, show, _} = live(conn, ~p"/assets/#{id}")
    assert has_element?(show, "#skill-panel #skill-name", "weekly-report")
    assert has_element?(show, "#skill-files li", "scripts/run.py")
    assert has_element?(show, "#skill-preview-language", "Markdown")
    assert has_element?(show, "#download-artifact")
  end

  test "SKILL.md and the description are shown as text, never rendered", %{conn: conn} do
    view = open_upload(conn, zip([{"SKILL.md", @skill}]))
    assert {:error, {:live_redirect, %{to: "/assets/" <> id}}} = submit(view)

    {:ok, show, _} = live(conn, ~p"/assets/#{id}")
    refute has_element?(show, "#skill-panel script")
    refute has_element?(show, "#skill-description b")
    assert has_element?(show, "#skill-description", "<b>Monday</b>")
  end

  test "an archive without SKILL.md is refused with a clear message", %{conn: conn, scope: scope} do
    view = open_upload(conn, zip([{"README.md", "hi"}]))
    html = submit(view)
    assert html =~ "no SKILL.md"
    assert {:ok, []} = Catalogue.list_my_assets(scope)
  end
end
