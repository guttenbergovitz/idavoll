defmodule Idavoll.Catalogue.SecretScanTest do
  use ExUnit.Case, async: true

  alias Idavoll.Catalogue.SecretScan

  # Fake values built at runtime, so no real-looking credential sits in the repository.
  @samples [
    aws_access_key_id: "AKIA" <> String.duplicate("A1", 8),
    github_token: "ghp_" <> String.duplicate("a1", 18),
    slack_token: "xoxb-" <> String.duplicate("1234567890-", 2),
    stripe_key: "sk_live_" <> String.duplicate("a1", 10),
    anthropic_key: "sk-ant-api03-" <> String.duplicate("aB1_", 8),
    openai_key: "sk-proj-" <> String.duplicate("aB1", 12),
    pem_private_key: "-----BEGIN RSA PRIVATE KEY-----\nMIIE",
    jwt: "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dummysignature123",
    credential_assignment: "db_password = Tr0ub4dor&3x"
  ]

  for {name, sample} <- @samples do
    test "detects #{name}" do
      assert [{:content, unquote(name)}] =
               SecretScan.scan(%{content: "before " <> unquote(sample) <> " after"})
    end
  end

  test "stays quiet on ordinary text" do
    text = """
    Builds the Monday report. Ask the finance team for the password reset link.
    The token field is optional, see https://example.test/docs and run `make report`.
    secret_value = 42
    """

    assert SecretScan.scan(%{summary: text, content: text}) == []
  end

  test "ignores placeholder assignments" do
    assert SecretScan.scan(%{content: "password: <your password>\napi_key=${API_KEY}"}) == []
  end

  test "reports field and pattern names only, once per pair" do
    hits =
      SecretScan.scan(%{
        usage_notes: "api_key: abcdefgh12345 and token: zyxwvuts98765",
        title: "Plain title"
      })

    assert hits == [{:usage_notes, :credential_assignment}]
    refute inspect(hits) =~ "abcdefgh"
  end

  test "a long adversarial string is scanned in linear time" do
    long = String.duplicate("password ", 20_000) <> String.duplicate("A", 60_000)
    {micros, []} = :timer.tc(fn -> SecretScan.scan(%{content: long}) end)
    assert micros < 1_000_000
  end
end
