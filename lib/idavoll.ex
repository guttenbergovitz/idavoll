defmodule Idavoll do
  @moduledoc """
  The core: the `Accounts` and `Catalogue` facades, their Ash resources and the plain Ecto paths
  (`Usage`). Web and MCP use the facades and never the `Repo` (AGENTS.md, ADR 0006); the boundary
  compiler enforces that (bead idavoll-yx7).
  """

  use Boundary,
    deps: [],
    exports: {:all, except: [Repo]},
    # The core reads the public URL and the key base from the endpoint's configuration
    # (MCP links, the OAuth issuer, the redaction key). These are lookups, not web logic.
    dirty_xrefs: [IdavollWeb.Endpoint]
end
