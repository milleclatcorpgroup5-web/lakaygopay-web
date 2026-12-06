# LakayGoPay — SECURITY DEFINER review (2026-12-06)

Scope: the nine functions reported by Supabase Security Advisor as executable by `authenticated`. This was a read-only Production inspection of function definitions, grants, and per-function security settings. All nine are SECURITY DEFINER and set an empty search_path. All nine deny direct `anon` execution; all nine remain callable by `authenticated` as intended API workflows.

| Function | Identity / ownership / role checks | Limits / exposure | Assessment |
|---|---|---|---|
| `create_personal_receive_request` | Requires `auth.uid()`, active profile, and an active personal wallet owned by caller; merchant wallets rejected. | Positive bounded amount when specified; 15–30 minute expiry; idempotency lock/fingerprint; checks wallet balance and matching liability ledger account. | Intended authenticated workflow; no broad revoke. |
| `get_personal_receive_request_details` | Requires signed-in user; lookup uses opaque public token rather than ownership. | Returns recipient name and masked phone only; expires pending request when expired. Token is a bearer capability, so keep high entropy and avoid logging. | Intended lookup flow; keep authenticated-only. |
| `is_current_user_active` | Uses `auth.uid()` and checks caller profile status = active. | Boolean only; no cross-user data returned. | Appropriate active-account predicate. |
| `lg_family_accept_invite` | Requires signed-in user and exact invitation-email match; locks pending, unexpired invitation row. | Previously reactivated an existing membership without resetting `can_view_activity` and `can_request_payment`; it only forced `can_spend=false`. | Fix prepared in PR #89: require active profile, validate SHA-256 token hash, reset every permission to safe defaults. |
| `lg_family_create` | Requires `auth.uid()`; created family owner and guardian membership are caller. | Validates name, currency (HTG/USD/EUR/DOP), positive monthly limit; creates family wallet. | Authenticated family creation is intentional; add active-profile and finite upper-bound validation in a separate reviewed change if needed. |
| `lg_family_get_overview` | Requires `auth.uid()`; returns spaces where caller is owner or active member. | Members list is scoped to caller unless owner; invitations and audit are owner-only; invitation token_hash is removed. | Data scoping is appropriate from inspected definition. |
| `lg_family_invite` | Requires `auth.uid()`; caller must own active family. | Email/role/limits checked; API generates a 256-bit random token and stores SHA-256 digest. | Intended authenticated owner workflow; consider explicit upper bounds and token-hash format validation in follow-up. |
| `lg_family_set_limit` | Requires `auth.uid()`; owner-only active family row is locked. | Positive limit below 1e18; before/after audit record. | Appropriate owner-only workflow. |
| `lg_family_set_member_permissions` | Requires `auth.uid()`; active family owner only; cannot edit self; target membership row locked. | Rejects negative limits and invalid status; before/after audit record. | Appropriate owner-only workflow; tighten NULL/finite-number validation in follow-up. |

## Privilege snapshot

- `anon` EXECUTE: false for all nine functions.
- `authenticated` EXECUTE: true for all nine; expected for current customer/family workflows.
- `search_path`: empty for all nine.
- `SECURITY DEFINER`: true for all nine.

The Security Advisor warning is a review prompt, not proof that each function is exploitable. Do not blanket-revoke authenticated EXECUTE or convert these functions to SECURITY INVOKER without redesigning their RLS-dependent workflows.

## Production safety

This review did not execute any wallet, balance, ledger, transfer, or payment mutation. PR #89 changes only family invitation acceptance logic and includes a regression assertion excluding financial-table DML. Its migration has not been applied to Production.
