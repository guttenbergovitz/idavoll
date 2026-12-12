defmodule IdavollWeb.ArtifactDownload do
  @moduledoc """
  Serves an uploaded file as an attachment (spec 0010, section 4). Called by
  `IdavollWeb.DownloadController` when the revision segment is a revision id. The stored name
  only reaches a header encoded; active content is served as an opaque download in a sandbox.
  """
  import Phoenix.Controller, only: [text: 2]
  import Plug.Conn

  require Logger

  alias Idavoll.Catalogue
  alias Idavoll.Catalogue.ArtifactFile
  alias Idavoll.RateLimiter

  def call(conn, asset_id, revision_id) do
    scope = conn.assigns.current_scope

    with :ok <- RateLimiter.hit({:download, scope.user.id}, limit()),
         {:ok, file} <- Catalogue.fetch_artifact(scope, asset_id, revision_id) do
      log_grant_use(scope, file)
      count_download(scope, file)
      send_file(conn, file)
    else
      {:error, :rate_limited} ->
        conn
        |> put_resp_header("retry-after", "60")
        |> put_status(:too_many_requests)
        |> text("Too many downloads. Try again in a minute.")

      _ ->
        conn |> put_status(:not_found) |> text("Not found")
    end
  end

  defp limit, do: Application.get_env(:idavoll, :download_rate_limit, 30)

  defp send_file(conn, %{artifact: artifact, data: data}) do
    conn
    |> put_resp_content_type(ArtifactFile.download_content_type(artifact.media_type), nil)
    |> put_resp_header("content-disposition", disposition(artifact.filename))
    |> put_resp_header("x-content-type-options", "nosniff")
    |> put_resp_header("content-security-policy", "sandbox; default-src 'none'")
    |> put_resp_header("cache-control", "private, no-store")
    |> send_resp(200, data)
  end

  # ASCII fallback plus the RFC 5987 form; nothing else from the stored name reaches a header.
  defp disposition(filename) do
    ascii = String.replace(filename, ~r/[^A-Za-z0-9._ -]/u, "_")
    encoded = URI.encode(filename, &URI.char_unreserved?/1)
    ~s(attachment; filename="#{ascii}"; filename*=UTF-8''#{encoded})
  end

  # An administrator reading through a governance grant is audited elsewhere, not counted as use.
  defp count_download(scope, %{access: access, asset: asset}) when access in [:owner, :member],
    do: Idavoll.Usage.record(scope, asset, :download)

  defp count_download(_scope, _file), do: :ok

  # The grant row is the audit record (spec 0006); this line ties a download to it.
  defp log_grant_use(scope, %{access: :governance, asset: asset, revision: revision}) do
    # The stored record of the read (bead idavoll-2be.26); the log line below stays for operators.
    Catalogue.record_governance_read(scope, asset.id, :download)

    Logger.info(
      "governance file download admin=#{scope.user.id} asset=#{asset.id} revision=#{revision.id}"
    )
  end

  defp log_grant_use(_scope, _file), do: :ok
end
