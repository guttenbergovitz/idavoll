defmodule IdavollWeb.CodeComponents do
  @moduledoc """
  A pasted snippet shown as code: dark block, language label, line numbers and syntax colours
  (spec 0012). Colours come from Makeup token classes in `app.css`, never inline styles, so the
  CSP holds. Makeup escapes the text it renders. Languages without a lexer show as plain text.

  ponytail: Elixir, JavaScript and HTML only. Upgrade path: add a `makeup_*` lexer and a clause
  in `lexer/1`.
  """
  use IdavollWeb, :html

  alias IdavollWeb.AssetLabels

  @doc "Escaped HTML of `code` with Makeup token spans for `language`, or escaped plain text."
  def highlight(code, language) do
    case lexer(language) do
      nil -> code |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
      lexer -> Makeup.highlight_inner_html(code, lexer: lexer)
    end
  end

  defp lexer(:elixir), do: Makeup.Lexers.ElixirLexer
  defp lexer(:javascript), do: Makeup.Lexers.JsLexer
  defp lexer(:html), do: Makeup.Lexers.HTMLLexer
  defp lexer(_), do: nil

  @doc "Lines to number: a final line break ends the last line, it does not start another."
  def line_count(code) do
    parts = String.split(code, "\n")
    if length(parts) > 1 and List.last(parts) == "", do: length(parts) - 1, else: length(parts)
  end

  attr :id, :string, required: true
  attr :code, :string, required: true
  attr :language, :atom, default: :text
  attr :title, :string, default: nil
  slot :actions

  def code_block(assigns) do
    assigns =
      assigns
      |> assign(:numbers, Enum.join(1..line_count(assigns.code), "\n"))
      |> assign(:html, highlight(assigns.code, assigns.language))

    ~H"""
    <figure id={"#{@id}-block"} class="border border-neutral-800 bg-neutral-950 text-neutral-100">
      <figcaption class="flex items-center justify-between gap-3 border-b border-neutral-800 px-4 py-2">
        <span class="flex items-center gap-2 text-2xs uppercase tracking-[0.25em] text-neutral-400">
          <.icon name="lucide-code-xml" class="size-3.5" />
          <span id={"#{@id}-language"}>{AssetLabels.language(@language)}</span>
          <span :if={@title} class="normal-case tracking-normal text-neutral-500">· {@title}</span>
        </span>
        <span class="flex gap-2">{render_slot(@actions)}</span>
      </figcaption>
      <div class="flex max-h-[32rem] overflow-auto font-mono text-xs leading-relaxed">
        <pre
          aria-hidden="true"
          class="sticky left-0 select-none border-r border-neutral-800 bg-neutral-950 py-4 pr-3 pl-4 text-right text-neutral-600"
        >{@numbers}</pre>
        <pre
          id={@id}
          tabindex="0"
          class="highlight min-w-0 flex-1 p-4 whitespace-pre"
        >{Phoenix.HTML.raw(@html)}</pre>
      </div>
    </figure>
    """
  end
end
