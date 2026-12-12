defmodule IdavollWeb.TagComponents do
  @moduledoc """
  Category and tags in the asset forms and on pages (spec 0014). Tags are owner-written text and
  always rendered escaped. Each shown tag links to Discover filtered by it.
  """
  use IdavollWeb, :html

  @doc "Category select options; `current` keeps a retired category visible on an asset that has it."
  def category_options(categories, current \\ nil) do
    for c <- categories, is_nil(c.retired_at) or c.id == current do
      {if(c.retired_at, do: "#{c.name} (retired)", else: c.name), c.id}
    end
  end

  attr :form, :map, required: true
  attr :categories, :list, required: true
  attr :current_category_id, :string, default: nil
  attr :tags_text, :string, default: ""
  attr :suggestions, :list, default: []
  attr :id_prefix, :string, default: "asset"

  def category_and_tags_fields(assigns) do
    ~H"""
    <div id={"#{@id_prefix}-category-and-tags"}>
      <.input
        field={@form[:category_id]}
        value={@form[:category_id].value || fallback_id(@categories)}
        type="select"
        label="Area"
        options={category_options(@categories, @current_category_id)}
      />
      <.input
        name="asset[tags_text]"
        id={"#{@id_prefix}_tags_text"}
        type="text"
        label="Tags (words that help people find it, separated by commas)"
        value={@tags_text}
        placeholder="excel, month-end, invoices"
        errors={tag_errors(@form)}
      />
      <p
        :if={@suggestions != []}
        id={"#{@id_prefix}-tag-suggestions"}
        class="-mt-2 mb-4 text-sm text-neutral-600 dark:text-neutral-300"
      >
        In use: {Enum.join(Enum.take(@suggestions, 12), ", ")}
      </p>
    </div>
    """
  end

  # "Other" is preselected, the same category the domain gives an asset without one.
  defp fallback_id(categories), do: Enum.find_value(categories, &(&1.key == "other" && &1.id))

  # Tag errors belong to the `tags` attribute, but the field people type in is `tags_text`.
  defp tag_errors(form), do: Enum.map(form[:tags].errors, &translate_error/1)

  attr :tags, :list, required: true
  attr :id, :string, required: true
  attr :limit, :integer, default: nil

  def tag_links(assigns) do
    assigns =
      assign(
        assigns,
        :shown,
        if(assigns.limit, do: Enum.take(assigns.tags, assigns.limit), else: assigns.tags)
      )

    ~H"""
    <ul :if={@tags != []} id={@id} class="flex flex-wrap gap-1.5">
      <li :for={tag <- @shown}>
        <.link
          navigate={~p"/discover?#{%{tag: tag}}"}
          class="inline-flex items-center gap-1 border border-neutral-200 px-2 py-0.5 text-2xs text-neutral-600 transition-colors hover:border-neutral-500 hover:text-neutral-900 dark:border-neutral-700 dark:text-neutral-400 dark:hover:text-neutral-100"
        >
          <.icon name="lucide-tag" class="size-3" />{tag}
        </.link>
      </li>
    </ul>
    """
  end
end
