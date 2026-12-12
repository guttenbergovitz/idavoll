defmodule IdavollWeb.Plugs.ClientIp do
  @moduledoc """
  Sets `conn.remote_ip` to the client's address when Idavoll runs behind a reverse proxy (bead
  idavoll-2be.32, threat model 7a). Every rate limit keys on `conn.remote_ip`, so without this
  all visitors would share the proxy's address and one budget.

  `X-Forwarded-For` is only believed when the direct peer is a trusted proxy. The list is read
  from right to left and each hop is accepted while the address before it is trusted, so a
  client cannot pick its own address by sending the header itself. Trusted proxies come from
  `TRUSTED_PROXIES` (comma-separated addresses or CIDR ranges) and are checked at boot.
  """
  @behaviour Plug

  import Bitwise

  @key {__MODULE__, :trusted}

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    case trusted() do
      [] -> conn
      trusted -> %{conn | remote_ip: resolve(conn.remote_ip, forwarded(conn), trusted)}
    end
  end

  @doc "Parses and stores the trusted proxies from config. Raises on an entry it cannot read."
  def configure!(entries \\ Application.get_env(:idavoll, :trusted_proxies, [])) do
    :persistent_term.put(@key, Enum.map(entries, &parse_range!/1))
  end

  defp trusted, do: :persistent_term.get(@key, [])

  @doc false
  def resolve(peer, hops, trusted) do
    hops
    |> Enum.reverse()
    |> Enum.reduce_while(normalise(peer), fn hop, current ->
      with true <- trusted?(current, trusted),
           {:ok, ip} <- parse_address(hop) do
        {:cont, ip}
      else
        _ -> {:halt, current}
      end
    end)
  end

  defp forwarded(conn) do
    conn
    |> Plug.Conn.get_req_header("x-forwarded-for")
    |> Enum.flat_map(&String.split(&1, ","))
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp trusted?(ip, ranges), do: Enum.any?(ranges, &in_range?(ip, &1))

  defp in_range?(ip, {network, bits}) when tuple_size(ip) == tuple_size(network) do
    size = tuple_size(ip) * width(ip)
    mask = (1 <<< size) - (1 <<< (size - bits))
    band(to_integer(ip), mask) == band(to_integer(network), mask)
  end

  defp in_range?(_ip, _range), do: false

  defp parse_range!(entry) do
    with [address | rest] <- String.split(String.trim(entry), "/"),
         {:ok, ip} <- parse_address(address),
         {:ok, bits} <- prefix(rest, ip) do
      {ip, bits}
    else
      _ -> raise ArgumentError, "TRUSTED_PROXIES: cannot read #{inspect(entry)}"
    end
  end

  defp prefix([], ip), do: {:ok, tuple_size(ip) * width(ip)}

  defp prefix([bits], ip) do
    max = tuple_size(ip) * width(ip)

    case Integer.parse(bits) do
      {n, ""} when n >= 0 and n <= max -> {:ok, n}
      _ -> :error
    end
  end

  defp prefix(_more, _ip), do: :error

  defp parse_address(text) do
    case :inet.parse_strict_address(String.to_charlist(text)) do
      {:ok, ip} -> {:ok, normalise(ip)}
      {:error, _} -> :error
    end
  end

  # An IPv4 client seen through an IPv6 socket (::ffff:a.b.c.d) is the IPv4 address.
  defp normalise({0, 0, 0, 0, 0, 0xFFFF, high, low}),
    do: {high >>> 8, band(high, 0xFF), low >>> 8, band(low, 0xFF)}

  defp normalise(ip), do: ip

  defp width(ip) when tuple_size(ip) == 4, do: 8
  defp width(_ip), do: 16

  defp to_integer(ip),
    do: ip |> Tuple.to_list() |> Enum.reduce(0, fn part, acc -> (acc <<< width(ip)) + part end)
end
