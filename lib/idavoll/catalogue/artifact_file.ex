defmodule Idavoll.Catalogue.ArtifactFile do
  @moduledoc """
  Pure validation of an uploaded file (spec 0010, section 1). The type is decided from the
  content, never from the extension or the client's header. Nothing here unpacks or runs a file.
  """

  @max_file_bytes 5 * 1024 * 1024
  # Redaction may lengthen a file (a short secret becomes a longer marker); uploads stay at 5 MB.
  @max_redacted_bytes 16 * 1024 * 1024
  @max_redacted_asset_bytes 64 * 1024 * 1024
  @max_asset_bytes 25 * 1024 * 1024
  @max_name_length 100

  @text_types %{
    "txt" => "text/plain",
    "md" => "text/markdown",
    "csv" => "text/csv",
    "json" => "application/json",
    "yaml" => "application/yaml",
    "yml" => "application/yaml",
    "html" => "text/html",
    "js" => "text/javascript",
    "py" => "text/x-python",
    "sh" => "application/x-sh"
  }
  @binary_types %{"pdf" => "application/pdf", "zip" => "application/zip"}

  # Active content is never served with its real type, so a browser cannot run it.
  @active_types ~w(text/html text/javascript text/x-python application/x-sh application/zip)

  @executable_magic [
    <<0x7F, "ELF">>,
    <<0xFE, 0xED, 0xFA, 0xCE>>,
    <<0xFE, 0xED, 0xFA, 0xCF>>,
    <<0xCE, 0xFA, 0xED, 0xFE>>,
    <<0xCF, 0xFA, 0xED, 0xFE>>,
    <<0xCA, 0xFE, 0xBA, 0xBE>>,
    "MZ"
  ]

  @zip_magic [<<"PK", 3, 4>>, <<"PK", 5, 6>>]

  # Control characters other than tab and line breaks, and bidirectional overrides that can make
  # code read differently from how it runs (Trojan Source).
  @suspicious ~r/[\x00-\x08\x0B\x0C\x0E-\x1F\x7F\x{202A}-\x{202E}\x{2066}-\x{2069}]/u

  def suspicious?(text), do: Regex.match?(@suspicious, text)
  def max_file_bytes, do: @max_file_bytes
  def max_redacted_asset_bytes, do: @max_redacted_asset_bytes
  def max_redacted_bytes, do: @max_redacted_bytes
  def max_asset_bytes, do: @max_asset_bytes
  def text_media_types, do: @text_types |> Map.values() |> Enum.uniq()
  def text?(media_type), do: media_type in Map.values(@text_types)
  def extensions, do: Enum.sort(Map.keys(@text_types) ++ Map.keys(@binary_types))

  @doc "Checks name and bytes; returns the stored metadata or one safe, human-readable message."
  def validate(name, bytes) when is_binary(bytes) do
    filename = sanitise_name(name)
    extension = extension(filename)

    with :ok <- check_size(bytes),
         {:ok, media_type, text?} <- check_extension(extension),
         :ok <- check_not_executable(bytes),
         :ok <- check_content(extension, bytes) do
      {:ok,
       %{
         filename: filename,
         media_type: media_type,
         size: byte_size(bytes),
         sha256: :crypto.hash(:sha256, bytes),
         text?: text?
       }}
    end
  end

  def validate(_name, _bytes), do: {:error, "the file could not be read"}

  defp check_size(<<>>), do: {:error, "the file is empty"}

  defp check_size(bytes) when byte_size(bytes) > @max_file_bytes,
    do: {:error, "the file must be at most 5 MB"}

  defp check_size(_bytes), do: :ok

  defp check_extension(extension) do
    cond do
      type = @text_types[extension] ->
        {:ok, type, true}

      type = @binary_types[extension] ->
        {:ok, type, false}

      true ->
        {:error, "this file type is not allowed (allowed: #{Enum.join(extensions(), ", ")})"}
    end
  end

  defp check_not_executable(bytes) do
    if Enum.any?(@executable_magic, &String.starts_with?(bytes, &1)),
      do: {:error, "executable files are not allowed"},
      else: :ok
  end

  defp check_content("pdf", bytes) do
    if String.starts_with?(bytes, "%PDF-"),
      do: :ok,
      else: {:error, "the file is not a PDF"}
  end

  defp check_content("zip", bytes) do
    if Enum.any?(@zip_magic, &String.starts_with?(bytes, &1)),
      do: :ok,
      else: {:error, "the file is not a zip archive"}
  end

  defp check_content(_text_extension, bytes) do
    cond do
      Enum.any?(@zip_magic, &String.starts_with?(bytes, &1)) or
          String.starts_with?(bytes, "%PDF-") ->
        {:error, "the file content does not match its text extension; upload it as .zip or .pdf"}

      not String.valid?(bytes) ->
        {:error, "text files must be valid UTF-8"}

      String.contains?(bytes, <<0>>) ->
        {:error, "text files must not contain NUL bytes"}

      true ->
        :ok
    end
  end

  @doc "A safe base name: no path, control or format characters, no quotes, bounded length."
  def sanitise_name(name) when is_binary(name) do
    base =
      name
      |> String.split(["/", "\\"])
      |> List.last()
      |> to_string()
      |> String.replace(~r/[\p{C}"<>:|?*]/u, "")
      |> String.trim()
      |> String.trim(".")
      |> String.trim()

    if base == "", do: "file", else: bound(base)
  end

  def sanitise_name(_name), do: "file"

  defp bound(name) do
    if String.length(name) <= @max_name_length do
      name
    else
      extension = extension(name)
      suffix = if extension == "", do: "", else: "." <> extension
      suffix = if String.length(suffix) >= @max_name_length, do: "", else: suffix
      String.slice(name, 0, @max_name_length - String.length(suffix)) <> suffix
    end
  end

  defp extension(filename) do
    case Path.extname(filename) do
      "." <> extension -> String.downcase(extension)
      "" -> ""
    end
  end

  @doc """
  The name with every `secret` replaced by `marker`. When that would change the extension, the
  stored type would no longer match, so a placeholder keeps the original extension. The result never contains the secret.
  """
  def redact_name(name, secret, marker) do
    safe_marker = String.replace(marker, ":", "-")
    redacted = name |> String.replace(secret, safe_marker) |> sanitise_name()
    extension = extension(name)
    suffix = if extension == "", do: "", else: "." <> extension

    candidates = [
      if(extension(redacted) == extension and redacted != "file", do: redacted),
      "redacted" <> suffix,
      "file" <> suffix,
      "f-" <>
        binary_part(Base.encode16(:crypto.hash(:sha256, name), case: :lower), 0, 8) <> suffix
    ]

    Enum.find(candidates, "file" <> suffix, &(&1 && not String.contains?(&1, secret)))
  end

  @doc "The Content-Type a download is served with (spec 0010, section 4)."
  def download_content_type(media_type) when media_type in @active_types,
    do: "application/octet-stream"

  def download_content_type(media_type), do: media_type
end
