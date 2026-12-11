defmodule Idavoll.Catalogue.SecretScan do
  @moduledoc """
  Warns about text that looks like a credential (spec 0009, threat model T15).

  A hit is never a block and never carries the matched value: `scan/1` returns field and
  pattern names only, so they can be shown and audited safely. Every pattern is built from
  bounded character classes without nested quantifiers, so matching stays linear.
  """

  @patterns [
    aws_access_key_id: ~r/\b(?:AKIA|ASIA)[0-9A-Z]{16}\b/,
    github_token: ~r/\b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{22,})/,
    slack_token: ~r/\bxox[abprs]-[A-Za-z0-9-]{10,}/,
    stripe_key: ~r/\b[sr]k_(?:live|test)_[A-Za-z0-9]{16,}/,
    anthropic_key: ~r/\bsk-ant-[A-Za-z0-9_-]{20,}/,
    openai_key: ~r/\bsk-(?!ant-)(?:proj-)?[A-Za-z0-9_-]{32,}/,
    pem_private_key: ~r/-----BEGIN (?:[A-Z]+ ){0,3}PRIVATE KEY-----/,
    jwt: ~r/\beyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}/,
    credential_assignment:
      ~r/(?<![A-Za-z])(?:password|passwd|secret|api[_-]?key|token)(?![A-Za-z])[ \t]{0,3}[:=][ \t]{0,3}["']?(?![<$\{\*%])[^\s"']{8,}/i
  ]

  @type hit :: {atom(), atom()}

  @doc "Stable names of the patterns, for documentation and tests."
  def pattern_names, do: Keyword.keys(@patterns)

  @doc "Scans a map of `field => text`. Returns the distinct `{field, pattern_name}` hits."
  @spec scan(%{optional(atom()) => String.t() | nil}) :: [hit()]
  def scan(fields) when is_map(fields) do
    for {field, text} <- Enum.sort(fields),
        is_binary(text),
        {name, regex} <- @patterns,
        Regex.match?(regex, text),
        do: {field, name}
  end
end
