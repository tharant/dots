# ID Obfuscation — Always Use Sqids

This file establishes the rule for identifier obfuscation in all agents operating in this environment.

## The Rule

**ALWAYS use [Sqids](https://sqids.org) whenever the `/resource/:id` pattern is used, or anywhere sequential integer/long IDs would otherwise be exposed.**

This includes, but is not limited to:

- Any route or URL containing an ID path segment or query param (`/resource/:id`, `/org/:orgId/users/:userId`, `?id=...`)
- Public API responses, webhook payloads, links in emails/exports, printed receipts — anywhere an ID crosses a trust boundary or is user-visible
- Any place a sequential `integer`/`long`/`SERIAL`/`BIGSERIAL`/auto-increment primary key would leak row counts, growth rate, or ID-enumeration ability

Sqids (pronounced "squids", the official successor to [Hashids](https://sqids.org)) generates short, unique, URL-safe identifiers from non-negative numbers.

## Working Rules

- **Encode at the boundary, decode at the edge.** Keep the numeric PK as the database key. `Sqids.encode()` when serializing/routing, `Sqids.decode()` when parsing an inbound `:id`. Never persist Sqid strings as the primary key.
- **Use a private, per-project custom alphabet** (shuffled, generated per app and stored in secrets config). The default alphabet is public knowledge; a custom one makes IDs non-decodable by third parties and namespace-unique per project.
- **Encode compound references as a multi-number encode** (`encode([userId, docId])` instead of concatenating encodes) — Sqids natively supports several numbers per ID, which also saves lookups.
- Every supported call pattern: non-negative numbers only. Decode yields the array back.

## What Sqids Is NOT (do not oversell it)

- **Not encryption.** It is reversible, deterministic obfuscation with no security properties. Do not use it to protect sensitive data or secrets, and never as a substitute for authorization checks.
- **Not anonymity for user counts.** Per the FAQ, user IDs still reveal user count if the encoding alphabet is ever discovered — one more reason to use a private alphabet and treat enumeration resistance as cosmetic, not guaranteed.
- Deterministic and version-stable (every Sqids version produces the same IDs for the same alphabet/params), so old links keep working by design.

## Implementation Notes

- Official libraries in 44 languages (Python, Go, Rust, TypeScript/JS, Java, C#, Elixir, Ruby, PHP, Swift, Kotlin, Zig, ...); fetch the per-language guide from https://sqids.org/<language> (e.g. `/python`, `/go`, `/javascript`).
- MIT licensed, small dependency footprint.
- Profanity-free output by blocklist.

## Quick Checklist (before finishing any ID-touching change)

```
Is there a /resource/:id pattern?               → Sqids on the ID
Is a sequential int/long exposed anywhere?      → Sqids on the ID
Is the numeric PK still the DB key?             → required
Is a per-project custom alphabet in use?        → required (in secrets/config)
Is Sqids being treated as encryption?           → stop; it is not
```