defmodule IdavollWeb.OAuthConsentView do
  @moduledoc """
  Consent screen for OAuth clients (ADR 0011), styled with the application stylesheet.
  The client name, scopes and redirect URI come from a client that registered itself, so
  every value is escaped.
  """

  @scope_labels %{
    "read" => "Find and read assets you can see",
    "write" => "Register and change your assets",
    "manage" => "Share and retire your assets",
    "offline_access" => "Stay connected without asking you again for 30 days"
  }

  def render(:consent, assigns) do
    scopes =
      assigns.scope
      |> String.split(" ", trim: true)
      |> Enum.map(fn scope ->
        label = Map.get(@scope_labels, scope, "Unknown permission")

        ~s(<li class="flex gap-2"><code class="font-mono text-xs">#{h(scope)}</code><span>#{h(label)}</span></li>)
      end)

    host = redirect_host(assigns.redirect_uri)

    """
    <!DOCTYPE html>
    <html lang="en" class="h-full bg-(--surface-raised)">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <title>Connect #{h(assigns.client_name)} · Idavoll</title>
        <link rel="stylesheet" href="/assets/css/app.css" />
        <script src="/assets/js/theme.js"></script>
      </head>
      <body class="min-h-full bg-(--surface-raised) text-(--text-strong)">
        <main id="oauth-consent" class="mx-auto max-w-lg px-6 py-16">
          <p class="text-xs font-light uppercase tracking-[0.2em] text-(--muted)">idavoll</p>
          <h1 id="oauth-consent-title" class="mt-4 text-2xl font-light">
            Connect <strong class="font-semibold">#{h(assigns.client_name)}</strong> to Idavoll?
          </h1>
          <p class="mt-3 text-sm text-(--text)">
            This app will act as you. It can only do what you can do, within the permissions below.
          </p>
          <ul id="oauth-consent-scopes" class="mt-6 space-y-2 border-y border-(--border) py-4 text-sm">
            #{Enum.join(scopes)}
          </ul>
          <p class="mt-4 break-all text-xs text-(--muted)">
            After you approve, you are sent back to <span id="oauth-consent-host" class="font-mono">#{h(host)}</span>.
          </p>
          <form id="oauth-consent-form" method="post" action="#{h(assigns.action_path)}" class="mt-8 flex gap-3">
            <input type="hidden" name="_csrf_token" value="#{h(assigns.csrf_token)}" />
            <input type="hidden" name="consent_request" value="#{h(assigns.consent_request)}" />
            <button id="oauth-approve" type="submit" name="action" value="approve" class="flex-1 cursor-pointer btn-line-filled px-4 py-3 text-sm">Approve</button>
            <button id="oauth-deny" type="submit" name="action" value="deny" class="flex-1 cursor-pointer border border-(--border-strong) px-4 py-3 text-sm transition hover:bg-(--surface-muted)">Deny</button>
          </form>
        </main>
      </body>
    </html>
    """
  end

  defp redirect_host(uri) do
    case URI.parse(uri) do
      %URI{host: host} when is_binary(host) -> host
      _ -> uri
    end
  end

  defp h(value),
    do: value |> to_string() |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
