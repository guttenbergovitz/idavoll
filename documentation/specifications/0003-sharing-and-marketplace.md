# Spec 0003: Sharing and marketplace

- Status: done. Discover lists shared assets only; your own private ones stay in My Apps.
- Bead: idavoll-2be.4
- Slice steps 4 to 6. Milestone: one employee publishes a snippet, another finds it and uses it.

Acceptance criteria:

1. The owner shares an asset with one or more of their teams (`share_with_teams`) and can make it private again (`make_private`). Each change writes one history row.
2. Members of a team an asset is shared with can open the asset page and copy, download or open it. Non-members get "not found" (security test S1).
3. `/discover` lists non-retired assets the user can see, with search on title and summary and filters for asset type. Asset cards show name, purpose, owner, type, last updated and the access method.
4. Duplicate hints on registration include shared assets the user can see, and still never invisible ones (S3).
5. An end-to-end test: user A registers a snippet and shares it with team T; user B in T finds it in Discover, opens it and sees the copy action; user C outside T cannot find or open it.
