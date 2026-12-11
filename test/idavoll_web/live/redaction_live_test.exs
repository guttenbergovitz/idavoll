defmodule IdavollWeb.RedactionLiveTest do
  use IdavollWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.{Accounts, Catalogue}

  @secret "hunter2-token"

  setup do
    admin = admin_fixture()
    team = team_fixture(admin, "Finance")
    owner = user_fixture(display_name: "Olga")
    member = user_fixture(display_name: "Mark")
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, owner.email)
    {:ok, _} = Accounts.add_member(scope_for(admin), team.id, member.email)

    {:ok, asset} =
      Catalogue.register_asset(scope_for(owner), %{
        title: "Payroll helper script",
        summary: "Calculates the monthly payroll export",
        asset_type: :script,
        registered_via: :snippet,
        source_kind: :inline_text,
        content: "token = #{@secret}",
        usage_notes: "Use #{@secret} to sign in",
        confirm_secret_risk: true
      })

    {:ok, _} = Catalogue.share(scope_for(owner), asset, [team.id])
    %{admin: admin, owner: owner, member: member, asset: asset}
  end

  describe "owner" do
    test "redacts a secret and sees the count, the history and no secret", %{
      conn: conn,
      owner: owner,
      asset: asset
    } do
      {:ok, view, _} = live(log_in_user(conn, owner), ~p"/assets/#{asset.id}")
      assert has_element?(view, "#redact-form")
      assert render(view) =~ @secret
      secret_input = "#redact-form input[name='redact[secret]']"
      id_before = view |> element(secret_input) |> render() |> input_id()

      html =
        view
        |> form("#redact-form", redact: %{secret: @secret, redaction_reason: "Pasted by mistake"})
        |> render_submit()

      refute html =~ @secret
      # A new id makes LiveView replace the inputs, so the browser drops the typed secret.
      refute view |> element(secret_input) |> render() |> input_id() == id_before
      assert has_element?(view, "#flash-info", "3 replacements made")
      assert has_element?(view, "#redaction-history li", "Olga")
      assert has_element?(view, "#redaction-history li", "3 replacements")
      assert has_element?(view, "#redact-form input[name='redact[secret]'][type=password]")
      refute has_element?(view, "#redact-form input[value]:not([value=''])")
      refute inspect(:sys.get_state(view.pid).socket.assigns) =~ @secret
    end

    test "a secret that is not found reports it and writes nothing", %{
      conn: conn,
      owner: owner,
      asset: asset
    } do
      {:ok, view, _} = live(log_in_user(conn, owner), ~p"/assets/#{asset.id}")

      html =
        view |> form("#redact-form", redact: %{secret: "not-in-the-asset"}) |> render_submit()

      assert has_element?(view, "#flash-error")
      refute html =~ "not-in-the-asset"
      refute has_element?(view, "#redaction-history li")
    end

    test "a short secret is rejected", %{conn: conn, owner: owner, asset: asset} do
      {:ok, view, _} = live(log_in_user(conn, owner), ~p"/assets/#{asset.id}")
      view |> form("#redact-form", redact: %{secret: "12345"}) |> render_submit()
      assert has_element?(view, "#flash-error", "6 characters")
      assert {:ok, []} = Catalogue.list_redactions(scope_for(owner), asset)
    end

    test "another member sees neither the form nor the history", %{
      conn: conn,
      member: member,
      asset: asset
    } do
      {:ok, view, _} = live(log_in_user(conn, member), ~p"/assets/#{asset.id}")
      refute has_element?(view, "#redact-form")
      refute has_element?(view, "#redaction-history")
    end
  end

  test "request parameter logging filters the secret and the reason" do
    filtered =
      Phoenix.Logger.filter_values(%{
        "redact" => %{"secret" => @secret, "redaction_reason" => "leaked #{@secret}"}
      })

    refute inspect(filtered) =~ @secret
  end

  defp input_id(html), do: html |> LazyHTML.from_fragment() |> LazyHTML.attribute("id") |> hd()

  describe "governance admin" do
    test "the form needs an active grant and a reason, then redacts", %{
      conn: conn,
      admin: admin,
      asset: asset
    } do
      {:ok, view, _} = live(log_in_user(conn, admin), ~p"/governance/assets/#{asset.id}")
      refute has_element?(view, "#governance-redact-form")
      assert has_element?(view, "#governance-redactions")

      view
      |> form("#governance-open-form", access: %{reason: "Security review ticket 123"})
      |> render_submit()

      assert has_element?(view, "#governance-redact-form")
      assert render(view) =~ @secret

      view
      |> form("#governance-redact-form", redact: %{secret: @secret, redaction_reason: "short"})
      |> render_submit()

      assert has_element?(view, "#flash-error", "10 characters")
      assert render(view) =~ @secret

      html =
        view
        |> form("#governance-redact-form",
          redact: %{secret: @secret, redaction_reason: "Credential leaked, ticket 77"}
        )
        |> render_submit()

      refute html =~ @secret
      assert has_element?(view, "#flash-info", "3 replacements made")
      assert has_element?(view, "#governance-redactions li", "3 replacements")
      refute inspect(:sys.get_state(view.pid).socket.assigns) =~ @secret
    end
  end
end
