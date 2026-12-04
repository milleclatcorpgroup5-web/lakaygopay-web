# Phase 2.3 — Financial workflow and Admin/PIN audit

**Audit date:** 2026-12-01  
**Repository:** `milleclatcorpgroup5-web/lakaygopay-web`  
**Reviewed branch:** `main`  
**Base commit:** `1ea3852d5a8b110cdc7dcba08cce5dee2b35cfa4`  
**Scope:** Merchant QR payment, Personal Receive, deposits, withdrawals, Admin authorization and PIN controls.

## Executive result

Merchant QR and Personal Receive have a coherent server-side design in the current source: authenticated user validation, transaction-PIN verification before settlement, server-authorized financial RPC wrappers, idempotency, wallet/ledger checks and audit records. The repository already contains API-level mock tests for both flows.

They are **not yet certified for live-money use**. The current tests mock Supabase responses; they do not execute the SQL against a disposable database or prove concurrency/rollback behavior in PostgreSQL. Production function definitions and grants must be compared to the reviewed migration/source before any live pilot.

The deposits and withdrawals workstream is incomplete. The original financial-core migration explicitly says real deposits and withdrawals are not enabled. The repository has no customer deposit API route or deposit RPC implementation. The withdrawal route calls two RPCs that were not present in the Production function inventory supplied during the audit, and the migration that defines the request RPC is incompatible with the Production schema reported by the owner.

**No Production database, balance, ledger, permission, secret, Cloudflare binding or payment-rail setting was changed in this audit. Keep real-money processing disabled.**

## 1. Merchant QR Payment — source review

### Controls observed

- `functions/api/payment-requests/pay.js` validates the session, validates QR/wallet UUIDs and amount, requires an idempotency key, and verifies the customer's 4-digit transaction PIN before calling the server-only settlement wrapper.
- The API calls `pay_merchant_qr_request_server_authorized`; it does not call the inner settlement RPC directly.
- `202611220001_merchant_qr_production_safe.sql` defines a wrapper that requires the database role `service_role`, checks that the supplied actor has an active profile, sets the request JWT subject, and delegates to the inner function.
- The inner payment function serializes a payer/key pair with an advisory transaction lock, fingerprints the payload, rejects reuse of the same key with different data, and stores a replay response.
- It locks the QR request, merchant, both wallets, both wallet-balance rows and the relevant ledger accounts. It checks QR expiry/state, active merchant/profile, self-payment, wallet ownership, wallet status, currency, balance metadata and available funds.
- It creates a debit and a credit ledger entry, updates both wallet balances, calls `post_ledger_transaction`, marks the QR request paid, stores the idempotency response, and writes an audit event in the same database transaction.
- QR creation is a request, not a payment. The request has a fixed 24-hour expiry and creation does not move funds.

### Result

**Source design: satisfactory foundation. Production readiness: not yet proven.**

The existing `tests/merchant-qr.test.mjs` verifies API validation, PIN-before-settlement wiring, the server-only RPC name and response mapping using mocked fetch calls. It does not run the SQL function or test concurrent PostgreSQL execution.

### Tests still required

1. Same payer + same key + same payload returns the original response and creates no second ledger transaction.
2. Same payer + same key + changed QR, wallet or amount is rejected.
3. Two simultaneous attempts for the same QR/key create exactly one posting.
4. Expired, already-paid, suspended-merchant, self-payment, inactive-wallet, wrong-currency and insufficient-balance cases create no ledger/balance change.
5. A forced failure between debit, credit, posting and QR-state update rolls back every write.
6. Direct calls by `anon` or `authenticated` to internal payment RPCs fail; only the server wrapper is executable by `service_role`.

## 2. Personal Receive — source review

### Controls observed

- `functions/api/receive-requests.js` validates the user, wallet UUID, amount, 15–30 minute expiry and idempotency key. It calls `create_personal_receive_request` using the validated user's JWT.
- The creation function checks `auth.uid()`, active profile, wallet ownership, personal-wallet type, active wallet, wallet-balance existence and the matching customer liability ledger account.
- Request creation uses an advisory lock and a payload fingerprint. Reusing a key with a changed wallet/amount/expiry is rejected.
- `functions/api/receive-requests/pay.js` validates the user, QR token, sender wallet and amount, checks the transaction PIN, then calls `pay_personal_receive_request_server_authorized`.
- The server wrapper is restricted to `service_role`, checks the actor is active, sets the JWT subject and delegates to the payment function.
- The payment function locks the receive request, enforces fixed/open amount rules and expiry, checks the receiver account is active, and reuses `transfer_funds` for wallet ownership, currency, balance, row-lock, double-entry, posting and transfer-idempotency controls.
- It marks the receive request paid and records an audit event only after the transfer is posted.
- Lookup returns a recipient name and a masked phone number; it does not itself move money.

### One code correction identified

`get_personal_receive_request_details(uuid)` is a SECURITY DEFINER function granted to `authenticated`. It checks that `auth.uid()` exists, but the reviewed SQL does not independently require the caller's profile to be `active`. The Worker route checks account status, but the database function is directly executable by authenticated users. Add an active-profile check inside this function as defense in depth, and test that a suspended/restricted profile cannot use the direct RPC.

### Result

**Source design: sound core with one access-control hardening item. Production readiness: not yet proven.**

The existing `tests/personal-receive.test.mjs` uses mocked Supabase calls. It covers creation, expiry validation, lookup authentication, PIN-before-payment and use of the server wrapper. It does not exercise the SQL transfer path or database concurrency.

### Tests still required

1. Same receive-request key/payload replays the same QR; changed payload is rejected.
2. Same payer/key on payment replays the same transfer; changed sender wallet/amount is rejected.
3. Parallel payment attempts produce exactly one transfer and one paid request.
4. Expired, cancelled, already-paid, inactive receiver, wrong currency and insufficient funds do not move funds.
5. A sender cannot pay their own receive request or use another user's wallet.
6. A suspended/restricted account cannot create, look up or pay a request through either API or direct RPC.
7. Direct execution of the inner pay RPC by browser roles is denied.

## 3. Deposits and withdrawals — implementation review

### Deposits

The original `202611140001_financial_core.sql` migration explicitly documents that real deposits and withdrawals are not enabled. It creates a `deposit_requests` table, but the current repository tree contains no customer deposit API route and no deposit-creation/settlement RPC. The test-credit RPC is explicitly test-only; it is not a provider deposit.

**Status: not implemented as a production cash-in workflow.** Do not display a deposit as completed or credit a wallet from a client callback. A future deposit implementation needs a licensed provider/partner, signed server-side webhooks, provider-reference uniqueness, idempotency, reconciliation, reversals and an audited ledger posting. Until then, deposit should be labelled unavailable or test-only.

### Withdrawals

The current `functions/api/withdrawals.js`:
- authenticates the customer;
- checks the transaction PIN;
- validates wallet, amount, destination type and idempotency key;
- encrypts a supplied destination reference with AES-GCM;
- calls `create_withdrawal_request` using the service-role RPC helper;
- reads the customer's own request list through their user JWT.

The admin decision endpoint `functions/api/admin/withdrawals/decision.js` calls `record_withdrawal_approval` after an Admin role/MFA check.

The Production diagnostics supplied by the owner reported that neither `create_withdrawal_request` nor `record_withdrawal_approval` exists in the Production function inventory. They also reported this Production schema:

- `withdrawal_requests.requested_by_user_id` (not `requested_by`);
- default status `pending`;
- allowed statuses `pending, approved, rejected, processing, paid, failed, cancelled`;
- `withdrawal_approvals` with unique `(withdrawal_id, admin_user_id)`.

The current `202611150001_backend_completion.sql` migration does not match that deployed schema. Its withdrawal function:
- inserts into the absent `idempotency_keys` relation;
- inserts into `withdrawal_requests.requested_by`, which is not the Production column name;
- uses `submitted` and `awaiting_second_approval`, which are not allowed by the Production status check;
- queries `ledger_entries.wallet_id`, while the Production ledger-entry schema reported by the owner has `transaction_id` and `account_id`, not `wallet_id`;
- fingerprints wallet, amount and destination type but omits the encrypted destination reference, so a reused key with a changed payout destination is not guaranteed to be rejected.

Therefore, **do not run that migration against Production** and do not treat the withdrawal API as operational. The request endpoint will fail until the RPC and schema contract are reconciled. The admin approval endpoint will also fail until its RPC is added.

### Required withdrawal correction design

1. Build the RPC against the exact Production schema; use `requested_by_user_id` and only allowed status values.
2. Lock the wallet and its `wallet_balances` row; calculate available balance from the verified wallet balance and active withdrawal reservations, not from a nonexistent `ledger_entries.wallet_id` column.
3. Define which request states reserve funds. The proposed default is to reserve `pending`, `approved` and `processing` until a final `paid/rejected/failed/cancelled` outcome is recorded.
4. Include a secure fingerprint of all material request fields, including a destination-reference digest, in the idempotency comparison. Never store the plaintext destination.
5. Enforce wallet owner/member authorization, active account, currency match, amount precision, destination requirements by destination type, and no system-wallet withdrawals.
6. Add `record_withdrawal_approval` with row locking, allowed-state transitions, role checks, no self-approval where applicable, immutable approval records, and the agreed two-person/threshold policy.
7. Keep provider payout execution separate from request approval. Do not mark `paid` without verified partner confirmation and reconciliation.

## 4. Admin authorization and PIN audit

### Controls observed in current main

- `requireAdmin` loads roles from the database and fails closed when the role table is unavailable or the user has no Admin role.
- `requireUser` validates the Supabase bearer token and requires an active profile.
- Admin PIN is six digits, PBKDF2-SHA256 with 600,000 iterations, locked after five failed attempts for 15 minutes, and bound to the authenticated session for up to 12 hours.
- PIN reset requires an AAL2 session and consumes a database-stored, one-use reset nonce.
- Customer transaction PIN is four digits, PBKDF2-SHA256, and the database locks after three failed attempts for 15 minutes. The server fails closed if the PIN-attempt RPC does not return the authoritative lock state.
- Sensitive routes can require AAL2/recent TOTP plus the Admin PIN session.

### Two hardening items

**A. “Fresh MFA” is not currently per-action fresh.** In `security.js`, `requireFreshMfa: true` requires an AAL2 JWT containing a TOTP authentication method timestamped within the previous 30 days, plus the Admin PIN verification for the same session within 12 hours. It does not itself issue and consume a new TOTP challenge for each sensitive mutation. Decide which operations require per-action step-up and enforce that policy explicitly.

PR #21 proposes one-use TOTP action grants, but it remains open, is based on an older `main` SHA than the current branch, and requires a separate database migration. Do not merge it unchanged; rebase it and review the database migration, UI behavior and all sensitive endpoints first.

**B. Admin PIN verify challenge is not atomically consumed.** The signed verification challenge includes a nonce and a snapshot of failed-attempt/last-verified state, but the current `record_admin_pin_attempt` RPC receives no challenge nonce. The row lock serializes attempt updates, but two parallel requests can both pass the Worker-side snapshot check before either update completes. If strict one-use verification is required, persist the challenge nonce and consume it atomically in the database, as the reset flow already does.

## 5. Correction and regression test plan

### Priority order

**P0 — before treating customer withdrawals as usable**
- Reconcile Production withdrawal schema with the migration/API contract.
- Implement and privilege-check `create_withdrawal_request` and `record_withdrawal_approval`.
- Ensure the feature returns a controlled unavailable response until the RPCs exist.
- Do not call a payout provider or mark a withdrawal paid in this stage.

**P1 — before a controlled non-money-moving pilot**
- Add the active-profile guard to Personal Receive lookup.
- Decide per-action MFA policy for sensitive Admin changes.
- Add atomic one-use Admin PIN challenge consumption if one-use is the requirement.
- Run the new read-only Production diagnostic and compare its result with this report.

**P1 — before deposit work**
- Keep deposits unavailable/test-only until a licensed provider/partner and webhook/reconciliation design are approved.

**P2 — regression testing**
- Keep existing `merchant-qr.test.mjs` and `personal-receive.test.mjs` in CI.
- Add deterministic database integration tests in a disposable Supabase project for replay, changed-payload rejection, parallel calls, insufficient funds, currency mismatch, expiry, unauthorized RPC invocation and rollback.
- Verify all internal money-moving RPCs have least-privilege grants and all server wrappers reject non-`service_role` calls.
- Run the full Node test workflow and retain the logs. A mock test pass is not a substitute for SQL integration tests.

## 6. Operational guardrails

- Keep `paymentsEnabled()` / real-money mode disabled.
- Keep provider credentials absent/disabled until contracts, regulatory approvals and partner testing are complete.
- Do not run `202611150001_backend_completion.sql` on Production.
- Do not manually edit wallet balances or posted ledger records.
- Implement corrections on a separate branch, test them against a disposable database, review the diff, then request explicit approval before any Production migration or deployment.

## Verification limitation

This review used the current GitHub `main` source and the Production SQL result sets previously supplied by the project owner. This audit session did not connect to Supabase Production and did not execute database migrations or dynamic financial tests. The Production schema, RPC definitions, grants and RLS must be re-read immediately before any corrective migration is approved.
