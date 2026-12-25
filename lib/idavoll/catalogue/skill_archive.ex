defmodule Idavoll.Catalogue.SkillArchive do
  @moduledoc """
  Reads a skill zip without unpacking it (spec 0011, section 4). Only the central directory and
  a few small text members are inflated, in memory, with a hard output cap, so a zip bomb or a
  lying size field cannot exhaust memory. Nothing is written to disk and nothing is executed.

  A skill has `SKILL.md` at the archive root, or inside the only top-level folder. `SKILL.md`
  starts with front matter that has a `name` and a `description`.

  ponytail: the front matter reader handles flat `key: value` lines, quoted values and `>`/`|`
  blocks, not full YAML (anchors and aliases are a bomb risk). Zip64 and encryption are refused.
  Upgrade path: a real YAML parser with alias limits if skills need nested metadata.
  """

  import Bitwise, only: [band: 2]

  # Documented limits, each covered by a test.
  @max_entries 500
  @max_total_bytes 50 * 1024 * 1024
  @max_ratio 100
  @ratio_floor 1024 * 1024
  @max_path_length 255
  @max_skill_md_bytes 256 * 1024
  @scan_file_bytes 64 * 1024
  @scan_max_files 50
  @scan_total_bytes 1024 * 1024
  @front_matter_bytes 8 * 1024

  @scan_extensions ~w(.md .txt .json .yaml .yml .py .js .sh .html .csv)

  def max_entries, do: @max_entries
  def max_total_bytes, do: @max_total_bytes
  def max_ratio, do: @max_ratio
  def max_skill_md_bytes, do: @max_skill_md_bytes

  @type info :: %{
          name: String.t(),
          description: String.t(),
          skill_md: String.t(),
          files: [%{path: String.t(), size: non_neg_integer()}]
        }

  @doc "Validates the archive and returns the skill's name, description, `SKILL.md` text and file list."
  @spec parse(binary()) :: {:ok, info()} | {:error, String.t()}
  def parse(bytes) when is_binary(bytes) do
    with {:ok, entries} <- directory(bytes),
         {:ok, skill} <- find_skill(entries),
         {:ok, text} <- read_text(bytes, skill, @max_skill_md_bytes, "SKILL.md"),
         {:ok, name, description} <- front_matter(text) do
      {:ok,
       %{
         name: name,
         description: description,
         skill_md: text,
         files: Enum.map(files(entries), &%{path: &1.path, size: &1.size})
       }}
    end
  end

  def parse(_bytes), do: {:error, "the file is not a zip archive"}

  @doc """
  `SKILL.md` and the other small text files of an archive as one string, for the secret scan
  (spec 0009). Files that cannot be read or are not UTF-8 are skipped.
  """
  @spec scan_text(binary()) :: String.t()
  def scan_text(bytes) when is_binary(bytes) do
    case directory(bytes) do
      {:ok, entries} -> entries |> files() |> scannable() |> read_all(bytes)
      _ -> ""
    end
  end

  # -- central directory -------------------------------------------------------------------

  defp directory(bytes) do
    with {:ok, count, cd_size, cd_offset} <- end_record(bytes),
         :ok <- check_count(count),
         {:ok, cd} <- slice(bytes, cd_offset, cd_size),
         {:ok, entries} <- entries(cd, count, []),
         :ok <- check_sizes(entries, byte_size(bytes)),
         :ok <- check_paths(entries) do
      {:ok, entries}
    end
  end

  defp end_record(bytes) do
    size = byte_size(bytes)
    tail_length = min(size, 22 + 65_535)
    tail = binary_part(bytes, size - tail_length, tail_length)

    tail
    |> :binary.matches(<<"PK", 5, 6>>)
    |> Enum.reverse()
    |> Enum.find_value(:error, fn {position, _} -> end_record_at(tail, position) end)
    |> case do
      {:ok, _, _, _} = ok -> ok
      _ -> {:error, "the file is not a zip archive"}
    end
  end

  defp end_record_at(tail, position) do
    case tail do
      <<_::binary-size(^position), "PK", 5, 6, 0::little-16, 0::little-16, entries::little-16,
        entries::little-16, cd_size::little-32, cd_offset::little-32, comment::little-16,
        rest::binary>>
      when byte_size(rest) == comment and entries != 0xFFFF and cd_offset != 0xFFFFFFFF ->
        {:ok, entries, cd_size, cd_offset}

      _ ->
        nil
    end
  end

  defp check_count(0), do: {:error, "the archive is empty"}

  defp check_count(count) when count > @max_entries,
    do: {:error, "the archive has more than #{@max_entries} entries"}

  defp check_count(_count), do: :ok

  defp slice(bytes, offset, length) when offset + length <= byte_size(bytes),
    do: {:ok, binary_part(bytes, offset, length)}

  defp slice(_bytes, _offset, _length), do: {:error, "the archive is damaged"}

  defp entries(<<>>, 0, acc), do: {:ok, Enum.reverse(acc)}
  defp entries(_rest, 0, _acc), do: {:error, "the archive is damaged"}

  defp entries(
         <<"PK", 1, 2, _made::16, _needed::16, flags::little-16, method::little-16, _time::16,
           _date::16, crc::little-32, csize::little-32, usize::little-32, nlen::little-16,
           elen::little-16, clen::little-16, _disk::16, _int::16, _ext::32, offset::little-32,
           rest::binary>>,
         count,
         acc
       )
       when csize != 0xFFFFFFFF and usize != 0xFFFFFFFF and offset != 0xFFFFFFFF do
    case rest do
      <<path::binary-size(^nlen), _extra::binary-size(^elen), _comment::binary-size(^clen),
        next::binary>> ->
        entry = %{
          path: path,
          flags: flags,
          method: method,
          crc: crc,
          csize: csize,
          size: usize,
          offset: offset,
          dir?: String.ends_with?(path, "/")
        }

        entries(next, count - 1, [entry | acc])

      _ ->
        {:error, "the archive is damaged"}
    end
  end

  defp entries(_rest, _count, _acc), do: {:error, "the archive is damaged or uses zip64"}

  defp check_sizes(entries, archive_size) do
    total = entries |> Enum.map(& &1.size) |> Enum.sum()

    cond do
      Enum.any?(entries, &(band(&1.flags, 1) == 1)) ->
        {:error, "encrypted archives are not allowed"}

      Enum.any?(entries, &(&1.method not in [0, 8])) ->
        {:error, "the archive uses an unsupported compression method"}

      total > @max_total_bytes ->
        {:error, "the archive expands to more than #{div(@max_total_bytes, 1_048_576)} MB"}

      total > @ratio_floor and total > @max_ratio * archive_size ->
        {:error, "the archive compresses suspiciously well (zip bomb protection)"}

      true ->
        :ok
    end
  end

  defp check_paths(entries) do
    paths = Enum.map(entries, & &1.path)

    cond do
      Enum.any?(paths, &unsafe_path?/1) ->
        {:error, "the archive contains an unsafe file path"}

      length(Enum.uniq(paths)) != length(paths) ->
        {:error, "the archive lists the same path twice"}

      true ->
        :ok
    end
  end

  defp unsafe_path?(path) do
    segments = String.split(path, "/")

    path == "" or byte_size(path) > @max_path_length or not String.valid?(path) or
      String.starts_with?(path, "/") or String.contains?(path, "\\") or
      Regex.match?(~r/^[A-Za-z]:/, path) or Regex.match?(~r/[\x00-\x1F\x7F]/, path) or
      Enum.any?(segments, &(&1 == ".."))
  end

  defp files(entries), do: Enum.reject(entries, & &1.dir?)

  # -- SKILL.md ----------------------------------------------------------------------------

  defp find_skill(entries) do
    files = files(entries)
    tops = files |> Enum.map(&top_level/1) |> Enum.uniq() |> Kernel.--(["__MACOSX/"])

    root = Enum.find(files, &(&1.path == "SKILL.md"))

    nested =
      case tops do
        [dir] -> Enum.find(files, &(&1.path == dir <> "SKILL.md"))
        _ -> nil
      end

    case root || nested do
      nil -> {:error, "the archive has no SKILL.md at its root or in its single top folder"}
      skill -> {:ok, skill}
    end
  end

  defp top_level(%{path: path}) do
    case String.split(path, "/", parts: 2) do
      [_file] -> path
      [dir, _rest] -> dir <> "/"
    end
  end

  defp front_matter(text) do
    case String.split(text, ~r/\r?\n/) do
      ["---" | rest] ->
        {block, closing} = Enum.split_while(rest, &(&1 != "---"))

        cond do
          closing == [] ->
            {:error, "SKILL.md front matter is not closed with ---"}

          byte_size(Enum.join(block, "\n")) > @front_matter_bytes ->
            {:error, "SKILL.md front matter is too long"}

          true ->
            required(pairs(block, %{}))
        end

      _ ->
        {:error, "SKILL.md must start with front matter containing name and description"}
    end
  end

  defp required(pairs) do
    name = blank_to_nil(pairs["name"])
    description = blank_to_nil(pairs["description"])

    if name && description,
      do: {:ok, name, description},
      else: {:error, "SKILL.md front matter needs a name and a description"}
  end

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp blank_to_nil(_value), do: nil

  defp pairs([], acc), do: acc

  defp pairs([line | rest], acc) do
    case Regex.run(~r/^([A-Za-z0-9_-]+):\s*(.*)$/, line) do
      [_, key, value] ->
        {continuation, rest} = Enum.split_while(rest, &Regex.match?(~r/^(\s+|$)/, &1))
        pairs(rest, Map.put_new(acc, key, scalar(value, continuation)))

      _ ->
        pairs(rest, acc)
    end
  end

  defp scalar(value, continuation) do
    value = String.trim(value)

    cond do
      Regex.match?(~r/^[>|][+-]?$/, value) ->
        joiner = if String.starts_with?(value, ">"), do: " ", else: "\n"
        continuation |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == "")) |> Enum.join(joiner)

      value == "" ->
        continuation |> Enum.map_join(" ", &String.trim/1) |> String.trim()

      true ->
        strip_quotes(Enum.map_join([value | continuation], " ", &String.trim/1))
    end
  end

  defp strip_quotes(value) do
    value = String.trim(value)

    case value do
      "\"" <> rest -> String.trim_trailing(rest, "\"")
      "'" <> rest -> String.trim_trailing(rest, "'")
      _ -> value
    end
  end

  # -- reading members ---------------------------------------------------------------------

  defp read_text(bytes, entry, cap, label) do
    with {:ok, data} <- read_member(bytes, entry, cap, label),
         true <- String.valid?(data) or {:error, "#{label} must be valid UTF-8"} do
      {:ok, data}
    end
  end

  defp scannable(files) do
    files
    |> Enum.filter(&(Path.extname(&1.path) in @scan_extensions and &1.size <= @scan_file_bytes))
    |> Enum.take(@scan_max_files)
  end

  defp read_all(files, bytes) do
    {texts, _total} =
      Enum.reduce(files, {[], 0}, fn entry, {acc, total} ->
        with true <- total + entry.size <= @scan_total_bytes,
             {:ok, text} <- read_text(bytes, entry, @scan_file_bytes, "file") do
          {[text | acc], total + entry.size}
        else
          _ -> {acc, total}
        end
      end)

    texts |> Enum.reverse() |> Enum.join("\n")
  end

  # The declared size is a promise, not a fact: output is capped at it and must match it.
  defp read_member(_bytes, %{size: size}, cap, label) when size > cap,
    do: {:error, "#{label} is larger than #{div(cap, 1024)} KB"}

  defp read_member(bytes, entry, _cap, label) do
    with {:ok, compressed} <- local_data(bytes, entry),
         {:ok, data} <- expand(entry.method, compressed, entry.size),
         true <- byte_size(data) == entry.size and :erlang.crc32(data) == entry.crc do
      {:ok, data}
    else
      {:error, _} = error -> error
      _ -> {:error, "#{label} is damaged"}
    end
  end

  defp local_data(bytes, %{offset: offset, csize: csize}) do
    case bytes do
      <<_::binary-size(^offset), "PK", 3, 4, _::binary-size(22), nlen::little-16, elen::little-16,
        rest::binary>> ->
        case rest do
          <<_name::binary-size(^nlen), _extra::binary-size(^elen), data::binary-size(^csize),
            _::binary>> ->
            {:ok, data}

          _ ->
            {:error, "the archive is damaged"}
        end

      _ ->
        {:error, "the archive is damaged"}
    end
  end

  defp expand(0, data, size) when byte_size(data) == size, do: {:ok, data}
  defp expand(0, _data, _size), do: {:error, "the archive is damaged"}

  defp expand(8, data, limit) do
    z = :zlib.open()

    try do
      :ok = :zlib.inflateInit(z, -15)
      inflate(z, :zlib.safeInflate(z, data), [], 0, limit)
    catch
      :error, _ -> {:error, "the archive is damaged"}
    after
      :zlib.close(z)
    end
  end

  defp inflate(z, {status, output}, acc, size, limit) do
    chunk = IO.iodata_to_binary(output)
    size = size + byte_size(chunk)

    cond do
      size > limit -> {:error, "a file in the archive is larger than it declares"}
      status == :finished -> {:ok, IO.iodata_to_binary(Enum.reverse([chunk | acc]))}
      status == :continue -> inflate(z, :zlib.safeInflate(z, []), [chunk | acc], size, limit)
      true -> {:error, "the archive is damaged"}
    end
  end
end
