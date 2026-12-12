defmodule IdavollWeb.ArtifactComponents do
  @moduledoc """
  Shared pieces of artifact uploads (spec 0010): the file picker and the helpers that read the
  chosen file for the Ash action. Bytes are read with `:postpone`, so a warning or a validation
  error keeps the chosen file and "Save anyway" can resubmit it.
  """
  use IdavollWeb, :html

  import Phoenix.LiveView, only: [allow_upload: 3, consume_uploaded_entries: 3]

  alias Idavoll.Catalogue.ArtifactFile

  @doc "Enables the single-file `:artifact` upload."
  def allow_artifact(socket) do
    allow_upload(socket, :artifact,
      accept: :any,
      max_entries: 1,
      max_file_size: ArtifactFile.max_file_bytes(),
      auto_upload: true
    )
  end

  @doc "The chosen file as the action's `file` argument, or `nil` when none was chosen."
  def read_file(socket) do
    socket
    |> consume_uploaded_entries(:artifact, fn %{path: path}, entry ->
      {:postpone, %{"filename" => entry.client_name, "data" => File.read!(path)}}
    end)
    |> List.first()
  end

  @preview_bytes 200_000

  @doc """
  The escaped-text preview of a text file: at most 200 KB, invalid UTF-8 dropped. The caller must
  have read the revision through an authorised `Idavoll.Catalogue` call first.
  """
  def text_preview(revision_id, media_type) do
    with true <- ArtifactFile.text?(media_type),
         {:ok, data} <- Idavoll.Catalogue.ArtifactStorage.fetch(revision_id) do
      text =
        data
        |> binary_part(0, min(byte_size(data), @preview_bytes))
        |> String.chunk(:valid)
        |> Enum.filter(&String.valid?/1)
        |> Enum.join()

      %{text: text, truncated?: byte_size(data) > @preview_bytes}
    else
      _ -> nil
    end
  end

  @doc "The message of the first error on the file, from the action or the upload itself."
  def file_error(%Ash.Error.Invalid{errors: errors}) do
    Enum.find_value(errors, fn
      %{field: :file, message: message} when is_binary(message) -> message
      _ -> nil
    end)
  end

  def file_error(_), do: nil

  attr :id, :string, default: "artifact"
  attr :upload, :any, required: true
  attr :error, :string, default: nil

  def file_picker(assigns) do
    ~H"""
    <div id={"#{@id}-picker"} class="mb-6">
      <label for={@upload.ref} class="mb-1 block text-sm text-neutral-700 dark:text-neutral-200">The file</label>
      <.live_file_input
        upload={@upload}
        id={"#{@id}-input"}
        class="block w-full cursor-pointer border border-neutral-300 bg-white px-3 py-2 text-xs file:mr-4 file:border-0 file:bg-neutral-100 file:px-3 file:py-1 dark:border-neutral-700 dark:bg-neutral-900 dark:file:bg-neutral-800"
      />
      <p class="mt-2 text-sm text-neutral-600 dark:text-neutral-300">
        Up to 5 MB. Text, CSV, JSON, YAML, Markdown, HTML, scripts, PDF or zip. Idavoll never opens or runs it.
      </p>
      <ul :if={@upload.entries != []} id={"#{@id}-entries"} class="mt-3 space-y-1 text-xs font-light">
        <li :for={entry <- @upload.entries} class="flex items-center gap-2">
          <.icon name="lucide-file" class="size-4 shrink-0" />
          <span>{entry.client_name}</span>
          <span class="text-neutral-500">{entry.progress}%</span>
          <span :for={err <- upload_errors(@upload, entry)} class="text-red-600">
            {upload_error(err)}
          </span>
        </li>
      </ul>
      <p :for={err <- upload_errors(@upload)} class="mt-2 text-sm text-red-700 dark:text-red-400">
        {upload_error(err)}
      </p>
      <p
        :if={@error}
        id={"#{@id}-error"}
        role="alert"
        class="mt-2 text-sm text-red-700 dark:text-red-400"
      >
        {@error}
      </p>
    </div>
    """
  end

  defp upload_error(:too_large), do: "The file must be at most 5 MB."
  defp upload_error(:too_many_files), do: "Choose one file."
  defp upload_error(_), do: "The file could not be uploaded."
end
