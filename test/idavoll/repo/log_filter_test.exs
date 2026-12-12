defmodule Idavoll.Repo.LogFilterTest do
  use ExUnit.Case, async: true

  alias Idavoll.Repo.LogFilter

  defp event(text, module \\ Ecto.Adapters.SQL),
    do: %{level: :debug, meta: %{mfa: {module, :log, 5}}, msg: {:string, text}}

  test "query lines on OAuth tables are dropped" do
    for table <- ~w(oauth_clients oauth_consents oauth_refresh_tokens oauth_authorization_codes) do
      assert LogFilter.filter(event(["QUERY OK source=\"#{table}\"\nSELECT ", "o0.\"id\""]), []) ==
               :stop
    end
  end

  test "other queries and other log lines pass" do
    assert LogFilter.filter(event(~s(QUERY OK source="assets"\nSELECT a0."id")), []) == :ignore
    assert LogFilter.filter(event("oauth_clients mentioned", MyApp.Other), []) == :ignore
    assert LogFilter.filter(%{level: :info, meta: %{}, msg: {:report, %{}}}, []) == :ignore
  end

  test "it is installed at boot" do
    %{filters: filters} = :logger.get_primary_config()
    assert Keyword.has_key?(filters, LogFilter)
  end
end
