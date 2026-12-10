defmodule IdavollWeb.CSPTest do
  use IdavollWeb.ConnCase, async: true

  # Threat model T12: no inline scripts, no unsafe CSP sources.
  for path <- ["/", "/how-it-works"] do
    test "#{path} sends a strict CSP and has no inline scripts", %{conn: conn} do
      conn = get(conn, unquote(path))
      [csp] = get_resp_header(conn, "content-security-policy")

      assert csp =~ "script-src 'self'"
      refute csp =~ "unsafe-inline"
      refute csp =~ "unsafe-eval"

      scripts = conn |> html_response(200) |> LazyHTML.from_document() |> LazyHTML.query("script")
      assert Enum.count(scripts) >= 2
      assert Enum.all?(scripts, &(LazyHTML.attribute(&1, "src") != []))
    end
  end
end
