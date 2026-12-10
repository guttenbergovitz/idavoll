defmodule IdavollWeb.SessionInvalidationTest do
  use IdavollWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import Idavoll.AccountsFixtures

  alias Idavoll.Accounts

  # Spec 0001, section 3 and threat model T6.

  test "an open view redirects to sign-in once its session token is gone", %{conn: conn} do
    user = user_fixture()
    {:ok, view, _} = conn |> log_in_user(user) |> live(~p"/teams")

    Accounts.delete_all_session_tokens(user)
    send(view.pid, :check_session)

    assert_redirect(view, ~p"/sign-in")
  end

  test "an open view keeps working while the session is valid", %{conn: conn} do
    {:ok, view, _} = conn |> log_in_user(user_fixture()) |> live(~p"/teams")
    send(view.pid, :check_session)
    assert render(view) =~ "Teams"
  end

  test "disabling a user ends their sessions and broadcasts a disconnect" do
    user = user_fixture()
    token = Accounts.create_session_token(user)
    topic = Accounts.live_socket_id(user)
    Phoenix.PubSub.subscribe(Idavoll.PubSub, topic)

    assert {:ok, %{status: :disabled}} = Accounts.disable_user(user)
    assert Accounts.get_user_by_session_token(token) == nil
    assert_receive %Phoenix.Socket.Broadcast{topic: ^topic, event: "disconnect"}
  end

  test "a disabled user's open view is redirected on the next check", %{conn: conn} do
    user = user_fixture()
    {:ok, view, _} = conn |> log_in_user(user) |> live(~p"/assets/new")

    {:ok, _} = Accounts.disable_user(user)
    send(view.pid, :check_session)

    assert_redirect(view, ~p"/sign-in")
  end
end
