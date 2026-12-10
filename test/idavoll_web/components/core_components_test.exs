defmodule IdavollWeb.CoreComponentsTest do
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest
  import IdavollWeb.CoreComponents

  # daisyUI was removed; these classes would render unstyled.
  @daisy ~w(toast alert alert-info alert-error btn btn-primary input-error fieldset label table-zebra list-row)

  defp refute_daisy(html) do
    classes =
      Regex.scan(~r/class="([^"]*)"/, html, capture: :all_but_first)
      |> Enum.flat_map(fn [c] -> String.split(c) end)

    assert Enum.filter(classes, &(&1 in @daisy)) == []
  end

  test "flash renders the message without daisyUI classes" do
    html = render_component(&flash/1, kind: :error, flash: %{"error" => "Something failed"})
    assert html =~ "Something failed"
    assert html =~ ~s(role="alert")
    refute_daisy(html)
  end

  test "input shows errors and button renders" do
    html =
      render_component(&input/1,
        name: "asset[name]",
        value: "",
        label: "Name",
        errors: ["can't be blank"]
      )

    assert html =~ "can&#39;t be blank"
    refute_daisy(html)

    refute_daisy(
      render_component(&button/1, inner_block: [%{inner_block: fn _, _ -> "Save" end}])
    )
  end
end
