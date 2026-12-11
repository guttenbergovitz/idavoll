# Spec 0010: Artifact uploads

- Status: implemented (2026-12-11)
- Source: ADR 0005 (storage on PostgreSQL behind a behaviour), threat model section 8, specs 0007 and 0009
- Bead: idavoll-2be.7

## Scope

In: uploading one file per revision of an asset, storing it in PostgreSQL, downloading it, showing text files, and MCP access to text files and metadata of binary files.
Out: rendering or running HTML in the browser, unpacking archives, antivirus scanning (an operator hook, documented), object-store backend, uploads through MCP, previews of binary files.

## 1. Files and limits

Acceptance criteria:

1. A revision of an asset with `source_kind = stored_artifact` holds exactly one file: bytes, original file name (sanitised), detected media type, size, SHA-256. Several files are uploaded as one zip.
2. Maximum 5 MB per file and 25 MB of stored files per asset across all revisions. Over the limit fails with a clear validation error before the bytes are written.
3. Allowed extensions: txt, md, csv, json, yaml, yml, html, js, py, sh, pdf, zip. Anything else, and executable binaries (ELF, Mach-O, PE magic bytes), is rejected.
4. The type is verified from the content (magic bytes for pdf and zip, UTF-8 validity for text types), not from the extension or the client's header. A mismatch (for example a `.txt` that is a zip, or a `.pdf` that is not a PDF) is rejected.
5. File names are reduced to a safe base name (no path separators, no control characters, bounded length). The stored name is only ever used in a response header after encoding.
6. Zip files are stored as is. The server never unpacks them.

## 2. Registration and new versions

1. The registration form (`RegisterLive`) and the edit page get a file input (LiveView upload, `allow_upload` with the limits above, one file). Asset types and `registered_via = upload`, `source_kind = stored_artifact` follow the domain model.
2. A new file version is a new revision through the existing revision-adding action, so history, hashes and the paper trail behave as for snippets.
3. The upload is processed in the Ash action (explicit action, policy, actor, audit). The web layer only hands over the consumed bytes and the client file name.
4. Text files (utf-8) are scanned for secrets as in spec 0009, with the same warning and `confirm_secret_risk` flow. Binary files are not scanned (documented).

## 3. Storage

1. A storage behaviour (ADR 0005) with a PostgreSQL implementation: a table for artifact bytes (`bytea`) linked one to one to the revision, append-only like revisions (the redaction flag from spec 0007 applies to text files only).
2. Database constraints: size at most 5 MB, non-empty, SHA-256 length 32 bytes, one artifact per revision. Version tables do not hold bytes.

## 4. Download

1. `GET /assets/:id/revisions/:revision_id/download` (controller, authenticated browser pipeline). The same access rules as reading content: the owner, members of teams it is shared with, a governance admin with an active grant (spec 0006, a read is logged as a grant use like content). Otherwise 404.
2. Headers on every download: `Content-Disposition: attachment; filename*=UTF-8''<encoded>` plus a safe ASCII `filename`, `X-Content-Type-Options: nosniff`, `Content-Type: application/octet-stream` for html, js, sh, py and zip, the real type for the others that are not active content (txt, md, csv, json, yaml, pdf), `Content-Security-Policy: sandbox; default-src 'none'`, `Cache-Control: private, no-store`.
3. Retired assets can still be downloaded by those who may read them.
4. Downloads are rate limited per user.

## 5. Display

1. The asset page shows the file card: name, type, size, SHA-256, a download button. Text files show a text preview, escaped, at most 200 KB, in a `<pre>`; HTML is shown as source text, never rendered.
2. Binary files have no preview.

## 6. MCP

1. `get_asset` returns file metadata (name, type, size, SHA-256) and for binary files no content.
2. `get_asset_content` returns text files as for snippets, chunked and pinned to a revision (bead 2be.23 is not required for this spec but chunks must carry the revision id); for binary files it returns an error that says the content is not available over MCP, with the metadata.
3. Uploading through MCP is not offered.

## 7. Redaction

Spec 0007 applies to the bytes of text files (replace in the stored text and recompute hashes). It cannot redact binary files; the redaction screen says so and the owner can retire the asset or upload a clean revision.

## 8. Tests that must exist

1. Limits: file over 5 MB, asset over 25 MB, disallowed extension, executable magic bytes, `.txt` that is a zip, `.pdf` that is not a PDF.
2. File name sanitisation (path traversal, control characters, very long, unicode).
3. Download: owner, shared member, other member (404), governance admin with and without grant; all required headers; HTML is `application/octet-stream` with `attachment`; filename encoding cannot inject headers.
4. Secret warning for a text upload and none for binary.
5. Redaction of a text file; clear message for binary.
6. MCP metadata for binary, content for text, error for binary content.
7. Adversarial: zip bomb is not unpacked (no code path unpacks), upload of an empty file.

## 9. Documentation

Threat model section 8 replaced by a real uploads section (malware, content-type confusion, `Content-Disposition`, stored XSS through HTML, path traversal, zip bombs, size abuse and storage exhaustion, antivirus hook for operators), CHANGELOG, domain-model update, ADR 0005 consequence note, installation note on antivirus and backups.

## Implementation notes

Tests: `test/idavoll/catalogue/artifact_file_test.exs` (limits, types, names), `test/idavoll/catalogue_artifacts_test.exs` (actions, constraints, secret warning, redaction including file names and the 16 MB ceiling, query logging), `test/idavoll_web/controllers/artifact_download_test.exs` (access, headers, rate limit), `test/idavoll_web/live/artifact_upload_live_test.exs` (upload, preview, redaction, governance view), `test/idavoll_web/mcp/mcp_artifact_test.exs` (metadata, chunks, binary error, untrusted file name, revision pinning).

Deviations and additions:

- The download route is shared with the numeric text download and told apart by the UUID.
- A governance download is logged with `Logger.info` tied to the grant, not stored as its own audit row. Non-owners can download only the current revision.
- Revision `content` is empty for files; the bytes live in `asset_artifacts`. Idempotency hashes the file bytes.
- Secret hits on a file use the field `file`, and `filename` for the name. Binary files are scanned for the file name only.
- Redaction also scrubs the file name (the audit details never hold it); the result can never contain the secret. The table limit is 16 MB (uploads 5 MB) so redaction can lengthen a file; a result over 16 MB, or over 64 MB for all files of an asset, is refused.
- Accepted residual risks: SQL decodes the whole text per MCP chunk (bead: store text metadata for O(1) reads); the 5 MB limit is not a DB check because of the redaction ceiling (bead: DB-level 5 MB insert limit).
- MCP: the file name is `file.user_content.name`; `get_asset_content` requires `revision` when `offset` > 0, and reads chunks from storage in SQL. Offsets for files count code points.
- Queries carrying file bytes run with query logging off.
- The governance view offers a download and an escaped preview of the current revision during an active grant.
- No visual browser check of the upload screens was done.
