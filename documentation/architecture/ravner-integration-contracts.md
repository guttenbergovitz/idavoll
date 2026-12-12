# Ravner integration contracts (verified)

Status: research note for charter section 13, bead `idavoll-z1q`. No adapter exists in Idavoll. Checked by reading `../ravner` at release 0.38.2 (commit `53779fa`), 2026-12-12. Re-check before writing the adapter: Ravner changes often and none of this is a published, versioned contract.

## What Ravner exposes

### REST: JSON:API under `/api/v1`

- Router: `RavnerWeb.AshJsonApiRouter` (`ash_json_api`), domains `Ravner.Inventory.AshDomain` and `Ravner.Domains.AshDomain`.
- Resources and routes: `applications`, `projects`, `organizations`, `brands`, `domains`. Each has `get`, `index`, `post` (create), `patch` (update) and `delete`. No other resource (security scans, findings, uptime, DNS records, technology evidence) is on the REST API.
- OpenAPI 3.0 is generated from the resources at `/api/v1/open_api`, readable only with an admin web session. The `version` is Ravner's application version, so the contract changes with every Ravner release that touches these resources.
- Records have `inserted_at` and `updated_at` (`utc_datetime`), so incremental polling by `updated_at` is possible through JSON:API filters.

### MCP: `/mcp`

- `AshAi.Mcp.Router`. Read tools: `list_applications`, `get_application`, `list_projects`, `get_project`, `get_project_by_slug`, `list_organizations`, `get_organization`, `list_brands`, `get_brand`, `list_people`, `get_person`, `list_project_repositories`, `list_datastores`, `list_domains`, `get_domain`, `get_domain_by_name`, `list_domain_dns_records`, `list_domain_tech_evidence`, `list_risk_exceptions`, `get_risk_exception`, `list_users`, `get_user`.
- Write tools: `set_domain_lifecycle`, `assign_domain_project`, `assign_domain_contacts`.
- Tool names and selected fields are unversioned.

### Outbound events: notification webhooks

- Only alerts, eight types: `uptime_down`, `uptime_recovered`, `secret_leak`, `critical_cve`, `high_cve`, `ssl_expiry_urgent`, `ssl_expiry_warning`, `breach_finding`. There is no event for inventory changes (application, domain or ownership created, changed or retired).
- The `generic` format is CloudEvents 1.0 (`type` = `io.ravner.alert.<event>`, `source` = `ravner.internal`), with an HMAC-SHA256 signature when a secret is set.
- The CloudEvent `id` is random and generated each time the Oban job runs (`max_attempts: 3`). A job retry sends the same alert with a new `id`, so a consumer cannot deduplicate by `id` alone.
- Targets on private or loopback addresses are refused unless Ravner sets `allow_private_webhooks`. A self-hosted Idavoll on an internal network needs that setting on the Ravner side.

### Authentication

- REST and MCP both accept Ravner API tokens (`rav_live_…`, stored as SHA-256). A token has a role (`viewer`, `editor`, `admin`), an optional expiry, optional `allowed_ips` (CIDR) and optional `allowed_paths` (method and path). REST also accepts a shared `RAVNER_API_KEY` and web session tokens. MCP accepts a shared `RAVNER_MCP_API_KEY`, which acts as an admin service actor.
- Every token role reads globally. Scoped reads (`Ravner.Accounts.ScopeReadCheck`) apply only to users without one of these roles, so tokens get no per-organisation narrowing.
- The least-privilege set-up for Idavoll: one `viewer` token with an expiry, `allowed_paths` limited to `GET` on the routes the adapter reads, and `allowed_ips` set to Idavoll's egress address.

## Gaps against charter section 13

| Requirement | What Ravner has | Gap |
|---|---|---|
| Stable external asset identifiers | Integer primary keys. Unique `slug` on applications and unique `name` on domains. | No UUID and no field for Idavoll's asset ID. The adapter must map Idavoll assets to Ravner `id` or `slug` and store that mapping in Idavoll. |
| Versioned contracts | `/api/v1` prefix. OpenAPI generated from the resources. | Fields change with Ravner releases, and nothing checks the contract. Pin to the OpenAPI document of a tested Ravner version and add a contract test in Idavoll. |
| Idempotent event processing | CloudEvents on alerts only. | No inventory events, and the event `id` changes on job retry. Poll inventory by `updated_at`. Deduplicate alerts on `(type, subject, time)` if Idavoll consumes them at all. |
| Explicit evidence provenance | `TechEvidence` has `source` and `confidence`. Applications carry `code_custody` and `documentation_status`. | Security findings and uptime are not readable over REST or MCP, only pushed as alerts. |
| Retryable synchronisation | Polling REST is retryable on Idavoll's side. | Nothing on Ravner's side. Idavoll owns retries (Oban, once the first durable job exists). |
| Integration health reporting | `/health` on Ravner. | Idavoll must record the last successful sync and the last error itself. |
| No shared database | Holds: Ravner knows nothing about Idavoll. | None. |

## What Idavoll could use first

1. **Read-only application lookup.** Link an Idavoll asset to a Ravner application by `slug`, and show the application's criticality, lifecycle state, technical owner and hosting environment on the asset page. This needs one `viewer` token and `GET /api/v1/applications`. It is the smallest slice that brings observed state into Idavoll.
2. **Reconciliation by polling.** Compare Idavoll's declared assets with Ravner's applications and domains to produce the charter's "unregistered asset" and "metadata drift" results. This depends on the mapping from step 1.
3. **Alerts as evidence** (later). Receive `critical_cve`, `secret_leak` and `breach_finding` for linked applications. This needs a public webhook endpoint in Idavoll with signature checks, and Ravner's `allow_private_webhooks` on internal networks.

Not possible without Ravner changes: pushing declared assets to Ravner as a separate concept (Ravner has no "declared by Idavoll" field; writing through the generic `create` would mix declared and observed state), and inventory change events.

## Ravner findings outside Idavoll's scope

- **Unauthenticated admin outside production.** If no API key is configured and the environment is not `:prod`, `RequireApiAuth` and `RequireMcpAuth` give an unauthenticated request an admin actor. A Ravner instance run with a non-production `MIX_ENV`, for example a shared test server, is open. Idavoll's adapter tests must not rely on this behaviour.
- **Generic writes on REST.** Every REST resource has generic `create`, `update` and `delete` routes instead of business actions, which is what Idavoll's ADR 0006 rules out for its own resources.
