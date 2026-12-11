defmodule IdavollWeb.DownloadController do
  @moduledoc """
  Downloads the exact stored text of a revision by number (spec 0005, section 4); a revision
  id selects an uploaded file instead (spec 0010). Same visibility as the
  asset page. Served as an attachment in plain text so a browser never renders or runs it (T12).
  """
  use IdavollWeb, :controller

  alias Idavoll.Catalogue

  def show(conn, %{"id" => id, "number" => segment}) do
    case Ecto.UUID.cast(segment) do
      {:ok, revision_id} -> IdavollWeb.ArtifactDownload.call(conn, id, revision_id)
      :error -> show_text(conn, id, segment)
    end
  end

  defp show_text(conn, id, number) do
    with {number, ""} <- Integer.parse(number),
         {:ok, asset, revision} <- Catalogue.get_revision(conn.assigns.current_scope, id, number) do
      Idavoll.Usage.record(conn.assigns.current_scope, asset, :download)

      conn
      |> put_resp_content_type("text/plain")
      |> put_resp_header("x-content-type-options", "nosniff")
      |> put_resp_header(
        "content-disposition",
        ~s(attachment; filename="#{filename(asset, revision)}")
      )
      |> send_resp(200, revision.content || "")
    else
      _ -> conn |> put_status(:not_found) |> text("Not found")
    end
  end

  # ASCII only, so the header needs no encoding and cannot be broken by the title.
  defp filename(asset, revision) do
    slug =
      asset.title
      |> String.downcase()
      |> String.replace(~r/[^a-z0-9]+/, "-")
      |> String.trim("-")
      |> String.slice(0, 60)

    "#{if(slug == "", do: "asset", else: slug)}-r#{revision.number}.txt"
  end
end
