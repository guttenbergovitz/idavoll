# Spec 0012: snippet language and syntax colouring

Status: implemented in `[Unreleased]`. Tracked in beads `idavoll-2be.13`.

## Goal

A pasted snippet looks like code, not prose: dark block, language label, line numbers, colours.

## Behaviour

1. Every asset has `content_language`, one of `text` (default), `elixir`, `javascript`, `html`, `json`, `bash`, `python`, `sql`, `yaml`, `markdown`. A database check constraint repeats the list.
2. Owners choose it on registration and in the edit form (snippets only). MCP `register_asset` and `update_asset` accept `language`; `get_asset` returns it.
3. The asset page renders snippets as a code block. Elixir, JavaScript and HTML are coloured by Makeup on the server; other languages show as plain text in the same block.
4. Colours are CSS classes (`.highlight .k` and so on in `app.css`), never inline styles, so the CSP (`style-src 'self'`) is unchanged. Makeup escapes the code. Copy reads the text of the code element only, not the line numbers.

## Not done

Lexers for the other languages (add a `makeup_*` dependency and a clause in `IdavollWeb.CodeComponents`). The language is a detail of the asset, not of a revision, so changing it does not create a revision.
