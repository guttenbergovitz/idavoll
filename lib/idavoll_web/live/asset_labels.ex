defmodule IdavollWeb.AssetLabels do
  @moduledoc "Plain-language labels for catalogue values, shared by registration and asset pages."

  @asset_types [
    web_app: "Web app",
    script: "Script",
    snippet: "Snippet",
    prompt: "Prompt",
    skill: "Skill",
    agent: "Agent",
    llm_artifact: "AI assistant on another platform",
    bot: "Bot",
    mcp_server: "MCP server",
    automation: "Automation",
    internal_api: "Internal API",
    browser_extension: "Browser extension",
    dataset: "Dataset",
    document: "Document",
    other: "Other"
  ]

  @environments [
    none: "Nowhere, it is reference material",
    external_web: "A website or hosted app",
    chat_platform: "A chat or AI platform",
    workflow_platform: "A workflow or automation platform",
    user_machine: "The user's own computer",
    other: "Somewhere else"
  ]

  @languages [
    text: "Plain text",
    elixir: "Elixir",
    javascript: "JavaScript",
    html: "HTML",
    json: "JSON",
    bash: "Bash",
    python: "Python",
    sql: "SQL",
    yaml: "YAML",
    markdown: "Markdown"
  ]

  @auth_methods [
    none: "No sign-in",
    oauth: "Sign in with the organisation account",
    token: "A token the owner hands out",
    other: "Something else, ask the owner"
  ]

  def auth_options, do: Enum.map(@auth_methods, fn {value, label} -> {label, value} end)
  def auth(value), do: Keyword.get(@auth_methods, value, "Not said")

  def language_options, do: Enum.map(@languages, fn {value, label} -> {label, value} end)
  def language(value), do: Keyword.get(@languages, value, "Plain text")

  def asset_type_options, do: Enum.map(@asset_types, fn {value, label} -> {label, value} end)
  def environment_options, do: Enum.map(@environments, fn {value, label} -> {label, value} end)

  def asset_type(value), do: Keyword.get(@asset_types, value, "Other")
  def environment(value), do: Keyword.get(@environments, value, "Somewhere else")

  @doc "Host shown next to external links so a link cannot pretend to be internal (threat model T13)."
  def host(url) when is_binary(url), do: URI.parse(url).host || url
  def host(_), do: nil
end
