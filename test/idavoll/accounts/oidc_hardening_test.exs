defmodule Idavoll.Accounts.OidcHardeningTest do
  # Shares the global discovery and key cache, so every test uses its own stub.
  use ExUnit.Case, async: true

  alias Idavoll.Accounts.OidcClient
  alias Idavoll.OidcTestKeys

  @issuer "https://idp.example/hardening"
  @client_id "client-123"
  @nonce "nonce-xyz"

  defp claims do
    %{
      "iss" => @issuer,
      "aud" => @client_id,
      "exp" => System.system_time(:second) + 3600,
      "nonce" => @nonce
    }
  end

  defp counting_stub(body_fun) do
    counter = :counters.new(1, [])

    plug = fn conn ->
      :counters.add(counter, 1, 1)
      Req.Test.json(conn, body_fun.(:counters.get(counter, 1)))
    end

    {plug, counter}
  end

  defp validate(token, req_options) do
    OidcClient.decode_and_validate_id_token(token, discovery_doc(), @client_id, @nonce,
      req_options: req_options
    )
  end

  defp discovery_doc do
    %{
      "issuer" => @issuer,
      "authorization_endpoint" => @issuer <> "/authorize",
      "token_endpoint" => @issuer <> "/token",
      "jwks_uri" => @issuer <> "/keys"
    }
  end

  describe "discovery and key caching (review F2)" do
    test "the discovery document is fetched once for many sign-ins" do
      {plug, counter} = counting_stub(fn _ -> discovery_doc() end)

      for _ <- 1..5,
          do: assert({:ok, _} = OidcClient.discover(@issuer, req_options: [plug: plug]))

      assert :counters.get(counter, 1) == 1
    end

    test "a failed discovery is not cached" do
      plug = fn conn -> Plug.Conn.send_resp(conn, 500, "no") end

      for _ <- 1..2,
          do:
            assert(
              {:error, {:discovery_http_error, 500}} =
                OidcClient.discover(@issuer <> "/down", req_options: [plug: plug])
            )
    end

    test "signing keys are fetched once for many tokens" do
      {key, jwk} = OidcTestKeys.generate("RS256", "k1")
      {plug, counter} = counting_stub(fn _ -> %{"keys" => [jwk]} end)
      token = OidcTestKeys.sign(claims(), "RS256", "k1", key)

      for _ <- 1..4 do
        assert {:ok, _} =
                 validate(token, plug: plug)
      end

      assert :counters.get(counter, 1) == 1
    end

    test "an unknown key id does not cause a refetch within a minute" do
      {key1, jwk1} = OidcTestKeys.generate("RS256", "k1")
      {key2, _jwk2} = OidcTestKeys.generate("RS256", "k2")
      {plug, counter} = counting_stub(fn _ -> %{"keys" => [jwk1]} end)
      opts = [plug: plug]
      ok = OidcTestKeys.sign(claims(), "RS256", "k1", key1)
      unknown = OidcTestKeys.sign(claims(), "RS256", "k2", key2)

      assert {:ok, _} =
               validate(ok, opts)

      for _ <- 1..3 do
        assert {:error, :signing_key_not_found} =
                 validate(unknown, opts)
      end

      assert :counters.get(counter, 1) == 1
    end

    test "after the provider rotates its keys, a new key id is picked up once the set is a minute old" do
      {_key1, jwk1} = OidcTestKeys.generate("RS256", "k1")
      {key2, jwk2} = OidcTestKeys.generate("RS256", "k2")

      {plug, counter} =
        counting_stub(fn n ->
          if n == 1, do: %{"keys" => [jwk1]}, else: %{"keys" => [jwk1, jwk2]}
        end)

      req_options = [plug: plug]
      opts = req_options
      new = OidcTestKeys.sign(claims(), "RS256", "k2", key2)

      assert {:error, :signing_key_not_found} =
               validate(new, opts)

      # Pretend the cached key set was stored two minutes ago.
      cache_key = {:jwks, @issuer <> "/keys", :erlang.phash2(req_options)}

      [{^cache_key, keys, stored_at, expires}] =
        :ets.lookup(Idavoll.Accounts.OidcCache, cache_key)

      :ets.insert(Idavoll.Accounts.OidcCache, {cache_key, keys, stored_at - 120_000, expires})

      assert {:ok, _} =
               validate(new, opts)

      assert :counters.get(counter, 1) == 2
    end
  end

  describe "key strength (review F11)" do
    test "a 1024-bit RSA key is refused" do
      key = :public_key.generate_key({:rsa, 1024, 65_537})
      {:RSAPrivateKey, _, n, e, _, _, _, _, _, _, _} = key

      jwk = %{
        "kty" => "RSA",
        "kid" => "weak",
        "use" => "sig",
        "n" => Base.url_encode64(:binary.encode_unsigned(n), padding: false),
        "e" => Base.url_encode64(:binary.encode_unsigned(e), padding: false)
      }

      token = OidcTestKeys.sign(claims(), "RS256", "weak", key)

      assert {:error, :invalid_signing_key} =
               validate(token, OidcTestKeys.jwks_req_options([jwk]))
    end

    test "an RSA key with a tiny public exponent is refused" do
      key = :public_key.generate_key({:rsa, 2048, 3})
      {:RSAPrivateKey, _, n, e, _, _, _, _, _, _, _} = key

      jwk = %{
        "kty" => "RSA",
        "kid" => "e3",
        "n" => Base.url_encode64(:binary.encode_unsigned(n), padding: false),
        "e" => Base.url_encode64(:binary.encode_unsigned(e), padding: false)
      }

      token = OidcTestKeys.sign(claims(), "RS256", "e3", key)

      assert {:error, :invalid_signing_key} =
               validate(token, OidcTestKeys.jwks_req_options([jwk]))
    end

    test "a 2048-bit key still works" do
      {key, jwk} = OidcTestKeys.generate("RS256", "ok")
      token = OidcTestKeys.sign(claims(), "RS256", "ok", key)

      assert {:ok, _} =
               validate(token, OidcTestKeys.jwks_req_options([jwk]))
    end
  end
end
