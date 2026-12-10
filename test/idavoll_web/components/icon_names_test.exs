defmodule IdavollWeb.IconNamesTest do
  use ExUnit.Case, async: true

  # A misspelt lucide-* name compiles fine but renders an empty square.
  test "every lucide icon used in lib/ exists in deps/lucide/icons" do
    used =
      Path.wildcard("lib/**/*.{ex,heex}")
      |> Enum.flat_map(
        &Regex.scan(~r/lucide-([a-z0-9-]+)/, File.read!(&1), capture: :all_but_first)
      )
      |> List.flatten()
      |> Enum.uniq()

    missing = Enum.reject(used, &File.exists?("deps/lucide/icons/#{&1}.svg"))

    assert used != []
    assert missing == []
  end
end
