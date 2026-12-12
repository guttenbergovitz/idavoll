defmodule IdavollWeb.SessionControllerTest do
  use IdavollWeb.ConnCase, async: true

  import Idavoll.AccountsFixtures

  alias IdavollWeb.UserAuth

  test "sign-in page shows the dev form in tests", %{conn: conn} do
    html = conn |> get(~p"/sign-in") |> html_response(200)
    assert html =~ ~s(id="dev-sign-in-form")
  end

  test "dev sign-in starts a session and lands on Find", %{conn: conn} do
    conn = post(conn, ~p"/dev/sign-in", %{"email" => "ada@example.com"})
    assert redirected_to(conn) == ~p"/discover"
    assert get_session(conn, :user_token)

    conn = conn |> recycle() |> get(~p"/discover")
    assert html_response(conn, 200) =~ "What colleagues share"
  end

  test "signed-out visitors are sent to sign-in and come back afterwards", %{conn: conn} do
    conn = get(conn, ~p"/teams")
    assert redirected_to(conn) == ~p"/sign-in"

    conn = conn |> recycle() |> post(~p"/dev/sign-in", %{"email" => "ada@example.com"})
    assert redirected_to(conn) == ~p"/teams"
  end

  test "sign-out ends the session", %{conn: conn} do
    user = user_fixture()
    conn = conn |> log_in_user(user) |> delete(~p"/sign-out")
    assert redirected_to(conn) == ~p"/"
    refute get_session(conn, :user_token)
  end

  test "a disabled user's existing session is rejected on the next request (S5)", %{conn: conn} do
    user = user_fixture()
    conn = log_in_user(conn, user)
    Idavoll.Repo.update!(Ecto.Changeset.change(user, status: :disabled))
    assert conn |> get(~p"/teams") |> redirected_to() == ~p"/sign-in"
  end

  test "return paths must stay on this site (S6)" do
    assert UserAuth.safe_return_to("/teams?x=1") == "/teams?x=1"

    for bad <- [
          "https://evil.example",
          "//evil.example",
          "/\\evil.example",
          "/ok\r\nLocation: x",
          "/\t/evil.example",
          nil
        ] do
      assert UserAuth.safe_return_to(bad) == "/discover"
    end
  end

  test "state-changing requests without a CSRF token are rejected (S8)", %{conn: conn} do
    conn = conn |> init_test_session(%{}) |> put_private(:plug_skip_csrf_protection, false)

    assert_error_sent 403, fn ->
      post(conn, ~p"/dev/sign-in", %{"email" => "ada@example.com"})
    end
  end
end
