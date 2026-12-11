defmodule IdavollWeb.CodeComponentsTest do
  use ExUnit.Case, async: true

  alias IdavollWeb.CodeComponents

  test "colours Elixir with token classes and no inline styles" do
    html = CodeComponents.highlight("def hi, do: :ok", :elixir)
    assert html =~ ~s(class="k)
    refute html =~ "style="
  end

  test "escapes markup in every language, coloured or plain" do
    for language <- [:text, :elixir, :javascript, :html, :python] do
      html = CodeComponents.highlight("<script>alert(1)</script>", language)
      refute html =~ "<script>", "#{language} left a raw tag"
    end
  end

  test "languages without a lexer are plain escaped text" do
    assert CodeComponents.highlight("a < b", :python) == "a &lt; b"
  end

  test "a final line break does not add a numbered line" do
    assert CodeComponents.line_count("one") == 1
    assert CodeComponents.line_count("one\n") == 1
    assert CodeComponents.line_count("one\ntwo") == 2
    assert CodeComponents.line_count("one\ntwo\n\n") == 3
    assert CodeComponents.line_count("") == 1
  end
end
