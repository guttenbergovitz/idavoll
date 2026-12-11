defmodule Idavoll.Accounts.OidcClient do
  @moduledoc """
  OpenID Connect client on `:req` and `:crypto`, ported from Ravner's `Ravner.Accounts.OidcClient`
  including its ID token signature verification (ADR 0003, threat model T7).

  Discovery, authorisation code flow with PKCE (`S256`), `state` and `nonce`, ID token signature
  verification against the provider JWKS (`RS256`, `ES256` only), and `iss`, `aud`, `azp`, `exp`,
  `nonce` claim checks. Configuration comes from `config :idavoll, :oidc` (set in `runtime.exs`).
  Mapping claims to users lives in `Idavoll.Accounts.authenticate_oidc_claims/2`.
  """

  require Logger

  alias Idavoll.Accounts.OidcCache

  @timeout_ms 8_000
  # Asymmetric algorithms only: "none" and HMAC (HS*) are rejected, since an HMAC key
  # would be the client secret and "none" carries no signature.
  @allowed_algs ["RS256", "ES256"]
  # Tolerated clock difference between Idavoll and the provider (review 0001, F8).
  @clock_skew_s 60
  # Discovery and signing keys change rarely. A key that is not in the cached set is looked up
  # again, but not more often than once a minute (review 0001, F2).
  @discovery_ttl_ms :timer.minutes(10)
  @jwks_ttl_ms :timer.minutes(10)
  @jwks_min_refresh_ms :timer.minutes(1)
  # RFC 8725 3.5: refuse weak RSA keys.
  @min_rsa_bits 2048

  @doc "The OIDC configuration map, or nil when OIDC is not configured."
  def config, do: Application.get_env(:idavoll, :oidc)

  def configured?, do: is_map(config())

  @doc "The discovery document for `issuer`, cached for a few minutes."
  def discover(issuer, opts \\ []) when is_binary(issuer) do
    OidcCache.fetch({:discovery, issuer, cache_scope(opts)}, @discovery_ttl_ms, fn ->
      fetch_discovery(issuer, opts)
    end)
  end

  # Test stubs bring their own `req_options`, so each stub gets its own cache entries.
  defp cache_scope(opts), do: :erlang.phash2(Keyword.get(opts, :req_options, []))

  defp fetch_discovery(issuer, opts) do
    url = String.trim_trailing(issuer, "/") <> "/.well-known/openid-configuration"

    req =
      Req.new(url: url, receive_timeout: @timeout_ms, retry: false, redirect: false)
      |> Req.merge(Keyword.get(opts, :req_options, []))

    case Req.get(req) do
      {:ok, %Req.Response{status: 200, body: %{"authorization_endpoint" => _} = doc}} ->
        check_discovery(doc, issuer)

      {:ok, %Req.Response{status: status}} ->
        {:error, {:discovery_http_error, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  # The document must describe the configured issuer and use secure endpoints (review 0001, F4).
  defp check_discovery(doc, issuer) do
    endpoints = [doc["authorization_endpoint"], doc["token_endpoint"], doc["jwks_uri"]]

    cond do
      String.trim_trailing(to_string(doc["issuer"]), "/") != String.trim_trailing(issuer, "/") ->
        {:error, :discovery_issuer_mismatch}

      not Enum.all?(endpoints, &secure_endpoint?/1) ->
        {:error, :insecure_endpoint}

      true ->
        {:ok, doc}
    end
  end

  @doc "https only; http is allowed for localhost so a local identity provider works in development."
  def secure_endpoint?(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: "https", host: host} when is_binary(host) and host != "" -> true
      %URI{scheme: "http", host: host} when host in ["localhost", "127.0.0.1"] -> true
      _ -> false
    end
  end

  def secure_endpoint?(_), do: false

  @doc """
  Builds the authorisation redirect URL with fresh PKCE verifier, `state` and `nonce`.
  Store the three values in the signed session and check them in the callback.
  """
  def build_authorization_request(redirect_uri, opts \\ []) do
    with %{} = config <- config() || {:error, :oidc_not_configured},
         {:ok, doc} <- discover(config.issuer, opts) do
      state = random_token(24)
      nonce = random_token(24)
      code_verifier = random_token(32)

      query =
        URI.encode_query(%{
          "response_type" => "code",
          "client_id" => config.client_id,
          "redirect_uri" => redirect_uri,
          "scope" => "openid email profile",
          "state" => state,
          "nonce" => nonce,
          "code_challenge" => pkce_challenge(code_verifier),
          "code_challenge_method" => "S256"
        })

      endpoint = doc["authorization_endpoint"]
      separator = if String.contains?(endpoint, "?"), do: "&", else: "?"

      {:ok,
       %{
         url: endpoint <> separator <> query,
         state: state,
         nonce: nonce,
         code_verifier: code_verifier
       }}
    end
  end

  @doc "Exchanges the authorisation `code` and returns verified ID token claims."
  def exchange_code(code, redirect_uri, code_verifier, expected_nonce, opts \\ []) do
    with %{} = config <- config() || {:error, :oidc_not_configured},
         {:ok, doc} <- discover(config.issuer, opts),
         {:ok, body} <-
           post_token_exchange(
             doc["token_endpoint"],
             %{
               "grant_type" => "authorization_code",
               "code" => code,
               "redirect_uri" => redirect_uri,
               "client_id" => config.client_id,
               "client_secret" => config.client_secret,
               "code_verifier" => code_verifier
             },
             opts
           ) do
      decode_and_validate_id_token(body["id_token"], doc, config.client_id, expected_nonce, opts)
    end
  end

  @doc """
  Verifies the ID token signature against the provider's JWKS (`jwks_uri` from the discovery
  document), then validates `iss`, `aud`, `azp`, `exp` and `nonce`. `opts` accepts
  `:req_options`, merged into the JWKS request (used by tests).
  """
  def decode_and_validate_id_token(
        id_token,
        discovery_doc,
        expected_aud,
        expected_nonce,
        opts \\ []
      )

  def decode_and_validate_id_token(id_token, discovery_doc, expected_aud, expected_nonce, opts)
      when is_binary(id_token) do
    with [header_b64, payload_b64, sig_b64] <- String.split(id_token, "."),
         {:ok, header} <- decode_segment(header_b64),
         {:ok, claims} <- decode_segment(payload_b64),
         {:ok, signature} <- Base.url_decode64(sig_b64, padding: false),
         :ok <-
           verify_signature(
             header,
             "#{header_b64}.#{payload_b64}",
             signature,
             discovery_doc,
             opts
           ),
         :ok <- validate_claims(claims, discovery_doc["issuer"], expected_aud, expected_nonce) do
      {:ok, claims}
    else
      {:error, _} = err -> err
      _ -> {:error, :invalid_id_token}
    end
  end

  def decode_and_validate_id_token(_, _, _, _, _), do: {:error, :missing_id_token}

  defp post_token_exchange(token_endpoint, form, opts) when is_binary(token_endpoint) do
    req =
      Req.new(
        url: token_endpoint,
        form: form,
        receive_timeout: @timeout_ms,
        retry: false,
        redirect: false
      )
      |> Req.merge(Keyword.get(opts, :req_options, []))

    case Req.post(req) do
      {:ok, %Req.Response{status: 200, body: %{} = body}} ->
        {:ok, body}

      {:ok, %Req.Response{status: status}} ->
        # The body may echo the authorisation code; log the status only (threat model T23).
        Logger.warning("OIDC token exchange failed with status #{status}")
        {:error, {:token_exchange_failed, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp post_token_exchange(_endpoint, _form, _opts), do: {:error, :missing_token_endpoint}

  defp decode_segment(segment) do
    with {:ok, json} <- Base.url_decode64(segment, padding: false),
         {:ok, %{} = map} <- Jason.decode(json) do
      {:ok, map}
    else
      _ -> {:error, :invalid_id_token}
    end
  end

  # ponytail: no cap on the size of the provider's responses (only an idle timeout). Ceiling: a
  # hostile or broken provider can send a large body. Upgrade path: stream with `into:` and stop
  # after a fixed number of bytes.
  # RFC 7515 4.1.11: no critical extensions are understood, so any "crit" header is rejected.
  defp verify_signature(%{"crit" => _}, _input, _signature, _doc, _opts),
    do: {:error, :unsupported_crit}

  defp verify_signature(%{"alg" => alg} = header, signing_input, signature, discovery_doc, opts)
       when alg in @allowed_algs do
    with {:ok, jwk} <- fetch_signing_key(discovery_doc["jwks_uri"], header, opts),
         true <- safe_verify(alg, jwk, signing_input, signature) do
      :ok
    else
      false -> {:error, :invalid_signature}
      {:error, _} = err -> err
    end
  end

  defp verify_signature(_header, _input, _signature, _doc, _opts),
    do: {:error, :unsupported_alg}

  defp fetch_signing_key(jwks_uri, header, opts, mode \\ :cached)

  defp fetch_signing_key(jwks_uri, header, opts, mode) when is_binary(jwks_uri) do
    key = {:jwks, jwks_uri, cache_scope(opts)}

    with {:ok, keys} <- OidcCache.fetch(key, @jwks_ttl_ms, fn -> request_jwks(jwks_uri, opts) end) do
      case {select_key(keys, header), mode} do
        {{:error, :signing_key_not_found}, :cached} ->
          refetch_signing_key(key, jwks_uri, header, opts)

        {result, _mode} ->
          result
      end
    end
  end

  defp fetch_signing_key(_jwks_uri, _header, _opts, _mode), do: {:error, :missing_jwks_uri}

  # The provider may have rotated its keys. Look again, at most once a minute per key set.
  defp refetch_signing_key(key, jwks_uri, header, opts) do
    if (OidcCache.age(key) || @jwks_min_refresh_ms) >= @jwks_min_refresh_ms do
      OidcCache.delete(key)
      fetch_signing_key(jwks_uri, header, opts, :refetched)
    else
      {:error, :signing_key_not_found}
    end
  end

  defp request_jwks(jwks_uri, opts) do
    req =
      Req.new(url: jwks_uri, receive_timeout: @timeout_ms, retry: false, redirect: false)
      |> Req.merge(Keyword.get(opts, :req_options, []))

    case Req.get(req) do
      {:ok, %Req.Response{status: 200, body: %{"keys" => keys}}} when is_list(keys) ->
        {:ok, keys}

      {:ok, %Req.Response{status: status}} ->
        {:error, {:jwks_http_error, status}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp select_key(keys, %{"alg" => alg} = header) do
    kty = if alg == "ES256", do: "EC", else: "RSA"

    candidates =
      Enum.filter(keys, fn key ->
        key["kty"] == kty and key["use"] in [nil, "sig"] and key["alg"] in [nil, alg]
      end)

    matching =
      case header["kid"] do
        nil -> candidates
        kid -> Enum.filter(candidates, &(&1["kid"] == kid))
      end

    case matching do
      [key] -> {:ok, key}
      [] -> {:error, :signing_key_not_found}
      _ -> {:error, :ambiguous_signing_key}
    end
  end

  # A malformed key from the provider must fail closed with an error, not a crash (review 0001, F7).
  defp safe_verify(alg, jwk, input, signature) do
    verify_with_jwk(alg, jwk, input, signature)
  rescue
    _ -> {:error, :invalid_signing_key}
  end

  defp verify_with_jwk("RS256", %{"n" => n, "e" => e}, input, signature)
       when is_binary(n) and is_binary(e) do
    with {:ok, n} <- Base.url_decode64(n, padding: false),
         {:ok, e} <- Base.url_decode64(e, padding: false),
         true <- strong_rsa_key?(n, e) do
      :crypto.verify(:rsa, :sha256, input, signature, [e, n])
    else
      _ -> {:error, :invalid_signing_key}
    end
  end

  defp verify_with_jwk("ES256", %{"crv" => "P-256", "x" => x, "y" => y}, input, signature)
       when is_binary(x) and is_binary(y) and byte_size(signature) == 64 do
    with {:ok, x} <- Base.url_decode64(x, padding: false),
         {:ok, y} <- Base.url_decode64(y, padding: false),
         32 <- byte_size(x),
         32 <- byte_size(y) do
      <<r::unsigned-big-integer-size(256), s::unsigned-big-integer-size(256)>> = signature
      # JWS carries ECDSA signatures as raw r || s; :crypto expects DER.
      der = :public_key.der_encode(:"ECDSA-Sig-Value", {:"ECDSA-Sig-Value", r, s})
      :crypto.verify(:ecdsa, :sha256, input, der, [<<4, x::binary, y::binary>>, :secp256r1])
    else
      _ -> {:error, :invalid_signing_key}
    end
  end

  defp verify_with_jwk(_alg, _jwk, _input, _signature), do: false

  # A modulus under 2048 bits or a tiny public exponent is not accepted (review 0001, F11).
  defp strong_rsa_key?(n, e) do
    bits = (byte_size(n) - leading_zero_bytes(n)) * 8
    bits >= @min_rsa_bits and :binary.decode_unsigned(e) >= 65_537
  end

  defp leading_zero_bytes(<<0, rest::binary>>), do: 1 + leading_zero_bytes(rest)
  defp leading_zero_bytes(_), do: 0

  # Stricter than the Ravner original: a missing expected issuer or nonce fails instead of
  # skipping the check, so a caller bug cannot silently disable replay protection.
  defp validate_claims(claims, expected_iss, expected_aud, expected_nonce) do
    aud = claims["aud"]
    now = System.system_time(:second)

    with :ok <- check(:issuer_mismatch, is_binary(expected_iss) and claims["iss"] == expected_iss),
         :ok <-
           check(
             :audience_mismatch,
             aud == expected_aud or (is_list(aud) and expected_aud in aud)
           ),
         :ok <-
           check(
             :authorized_party_mismatch,
             single_audience?(aud) or claims["azp"] == expected_aud
           ),
         :ok <-
           check(
             :token_expired,
             is_integer(claims["exp"]) and claims["exp"] + @clock_skew_s >= now
           ),
         :ok <- check(:token_not_yet_valid, optional_not_after?(claims["nbf"], now)),
         :ok <- check(:issued_in_future, optional_not_after?(claims["iat"], now)) do
      check(:nonce_mismatch, is_binary(expected_nonce) and claims["nonce"] == expected_nonce)
    end
  end

  # OIDC Core 3.1.3.7: with several audiences, azp must be this client.
  defp single_audience?(aud), do: not is_list(aud) or length(aud) <= 1

  # nbf and iat are optional; when present they must not lie in the future beyond the skew.
  defp optional_not_after?(nil, _now), do: true
  defp optional_not_after?(time, now) when is_integer(time), do: time - @clock_skew_s <= now
  defp optional_not_after?(_other, _now), do: false

  defp check(_reason, true), do: :ok
  defp check(reason, _false), do: {:error, reason}

  defp pkce_challenge(verifier),
    do: :crypto.hash(:sha256, verifier) |> Base.url_encode64(padding: false)

  defp random_token(bytes),
    do: :crypto.strong_rand_bytes(bytes) |> Base.url_encode64(padding: false)
end
