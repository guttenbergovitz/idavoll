defmodule IdavollWeb.Plugs.ClientIpTest do
  # Changes the global trusted proxy list.
  use ExUnit.Case, async: false

  import Plug.Test
  import Plug.Conn

  alias IdavollWeb.Plugs.ClientIp

  setup do
    on_exit(fn -> ClientIp.configure!([]) end)
  end

  defp request(peer, forwarded \\ nil) do
    conn = %{conn(:get, "/") | remote_ip: peer}
    conn = if forwarded, do: put_req_header(conn, "x-forwarded-for", forwarded), else: conn
    ClientIp.call(conn, []).remote_ip
  end

  test "without trusted proxies the header is ignored" do
    ClientIp.configure!([])
    assert request({203, 0, 113, 9}, "198.51.100.1") == {203, 0, 113, 9}
  end

  test "a trusted proxy's header gives the client address" do
    ClientIp.configure!(["10.0.0.0/8"])
    assert request({10, 0, 0, 5}, "198.51.100.1") == {198, 51, 100, 1}
  end

  test "a peer that is not a trusted proxy cannot choose its address" do
    ClientIp.configure!(["10.0.0.0/8"])
    assert request({203, 0, 113, 9}, "198.51.100.1") == {203, 0, 113, 9}
  end

  test "a client cannot prepend a fake address through a trusted proxy" do
    ClientIp.configure!(["10.0.0.0/8"])
    # The client sent "1.2.3.4"; the proxy appended the real client 198.51.100.1.
    assert request({10, 0, 0, 5}, "1.2.3.4, 198.51.100.1") == {198, 51, 100, 1}
  end

  test "a chain of trusted proxies is walked to the first untrusted hop" do
    ClientIp.configure!(["10.0.0.0/8", "192.168.1.1"])
    assert request({10, 0, 0, 5}, "198.51.100.1, 192.168.1.1, 10.2.3.4") == {198, 51, 100, 1}
  end

  test "several header lines are read as one list" do
    ClientIp.configure!(["10.0.0.0/8"])

    conn =
      %{conn(:get, "/") | remote_ip: {10, 0, 0, 5}}
      |> Map.update!(
        :req_headers,
        &[{"x-forwarded-for", "1.2.3.4"}, {"x-forwarded-for", "198.51.100.1"} | &1]
      )

    assert ClientIp.call(conn, []).remote_ip == {198, 51, 100, 1}
  end

  test "an unreadable hop stops the walk at the last trusted address" do
    ClientIp.configure!(["10.0.0.0/8"])
    assert request({10, 0, 0, 5}, "198.51.100.1, not-an-ip") == {10, 0, 0, 5}
    assert request({10, 0, 0, 5}, "") == {10, 0, 0, 5}
    assert request({10, 0, 0, 5}) == {10, 0, 0, 5}
  end

  test "IPv6 ranges and IPv4 seen through IPv6 work" do
    ClientIp.configure!(["fd00::/8", "10.0.0.1"])

    assert request({0xFD00, 0, 0, 0, 0, 0, 0, 1}, "2001:db8::7") ==
             {0x2001, 0xDB8, 0, 0, 0, 0, 0, 7}

    assert request({0, 0, 0, 0, 0, 0xFFFF, 0x0A00, 0x0001}, "198.51.100.1") == {198, 51, 100, 1}
    assert request({10, 0, 0, 1}, "::ffff:198.51.100.1") == {198, 51, 100, 1}
  end

  test "an exact address without a prefix trusts only itself" do
    ClientIp.configure!(["10.0.0.1"])
    assert request({10, 0, 0, 1}, "198.51.100.1") == {198, 51, 100, 1}
    assert request({10, 0, 0, 2}, "198.51.100.1") == {10, 0, 0, 2}
  end

  test "an unreadable configuration entry fails at boot" do
    for bad <- ["10.0.0.0/33", "nonsense", "10.0.0.0/8/1", "fd00::/129", "10.0.0/8"] do
      assert_raise ArgumentError, ~r/TRUSTED_PROXIES/, fn -> ClientIp.configure!([bad]) end
    end
  end

  test "the endpoint uses it, so rate limits see the client" do
    ClientIp.configure!(["127.0.0.1"])
    Application.put_env(:idavoll, :oidc_rate_limit, 2)
    on_exit(fn -> Application.put_env(:idavoll, :oidc_rate_limit, 10_000) end)
    client = "198.51.100.#{rem(System.unique_integer([:positive]), 200) + 1}"

    hit = fn ip ->
      conn(:get, "/auth/oidc/login")
      |> Map.put(:remote_ip, {127, 0, 0, 1})
      |> put_req_header("x-forwarded-for", ip)
      |> IdavollWeb.Endpoint.call([])
    end

    statuses = for _ <- 1..3, do: hit.(client).status
    assert List.last(statuses) == 429
    # Another client behind the same proxy has its own budget.
    refute hit.("203.0.113.#{rem(System.unique_integer([:positive]), 200) + 1}").status == 429
  end
end
