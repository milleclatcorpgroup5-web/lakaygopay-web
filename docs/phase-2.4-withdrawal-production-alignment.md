# Phase 2.4 — Withdrawal Production Alignment

## Scope and safety
This branch is isolated from `main`. No Production database, balances, ledger rows, secrets, Cloudflare configuration, or payment rails are changed by this work.

Real-money deposits and payouts remain disabled. A withdrawal request is a reservation/request only; it must never initiate a MonCash, NatCash, bank, card, or cash-agent payout.

## Production facts supplied by the project owner
The read-only Production inventory reports:

- `withdrawal_requests.requested_by_user_id` exists; `requested_by` does not.
- Allowed withdrawal statuses are `pending`, `approved`, `rejected`, `processing`, `paid`, `failed`, and `cancelled`.
- `withdrawal_requests` has a unique constraint on `(requested_by_user_id, idempotency_key)`.
- `withdrawal_requests.wallet_id` references `wallets(id)`.
- `wallet_balances` is keyed by `wallet_id` and contains `balance`, `owner_user_id`, `merchant_id`, and `currency`.
- `ledger_entries` contains `transaction_id` and `account_id`; it does not contain `wallet_id`.
- `ledger_accounts` contains `wallet_id`.
- The Production function inventory did not contain `create_withdrawal_request` or `record_withdrawal_approval`.

## Confirmed source/schema incompatibilities
The existing `202611150001_backend_completion.sql` withdrawal implementation must not be applied to Production as-is. It:
- inserts into `withdrawal_requests.requested_by` instead of `requested_by_user_id`;
- inserts status `submitted`, which violates the Production status check;
- refers to `ledger_entries.wallet_id`, which is absent in Production;
- depends on `idempotency_keys`, whose existence was not confirmed in Production;
- fingerprints the request without the encrypted destination reference.

The same migration's `post_wallet_transfer` implementation uses schema names that do not match the reported Production ledger schema. Do not deploy that function replacement.

The deployed `post_wallet_transfer` function references `withdrawal_requests` and subtracts reservations with statuses `submitted`, `awaiting_second_approval`, `approved`, and `processing`. The Production status check does not permit the first two statuses. Its source also needs schema compatibility review before any use. The current transfer wrapper shown in Production calls `transfer_funds`, not `post_wallet_transfer`.

## Required implementation contract
Before adding a replacement migration, verify every outgoing-money path and the exact current function definitions. A correct implementation must:

1. Use only the Production column names and allowed statuses.
2. Verify the authenticated actor server-side, active profile, wallet ownership/membership, active wallet, and currency.
3. Serialize reservation creation against every outgoing operation on the same wallet.
4. Calculate available funds using the authoritative Production balance model and subtract only active reservations (`pending`, `approved`, `processing`); never reserve rejected, paid, failed, or cancelled requests.
5. Make idempotency payload-bound, including wallet, amount, destination type, and a non-reversible digest of the destination reference. Do not store plaintext destination data.
6. Record approvals append-only, enforce eligible roles, prevent self-approval, and define whether one or two distinct approvers are required before implementation.
7. Keep `paid` unavailable to Admin approval actions. Only a future verified provider callback/reconciliation process may mark a payout paid.
8. Write audit records in the same database transaction as the state change.
9. Keep provider payout execution and all real-money rails disabled.

## Blocking verification before SQL implementation
The Production `transfer_funds` function must be checked for how it reads and updates `wallet_balances`, whether it subtracts withdrawal reservations, and which row locks it takes. Merchant QR settlement and Personal Receive outgoing paths must be checked as well. A reservation function alone is insufficient if another outgoing path can spend the same balance without subtracting reservations.

## Test requirements
Run only in a disposable Supabase test project:
- same idempotency key + same payload returns the same request;
- same key + changed wallet, amount, destination type, or destination digest is rejected;
- concurrent requests cannot reserve more than available balance;
- concurrent transfer/QR/Personal Receive cannot spend reserved funds;
- insufficient funds, inactive wallet/profile, wrong owner, wrong currency, invalid status, and self-approval leave balances and ledger unchanged;
- approval decisions are immutable and duplicate decisions are rejected;
- no request or approval can mark a payout paid;
- rollback leaves no partial request, reservation, ledger, idempotency, or audit record.

## Status
Planning and schema-alignment stage. No replacement migration or Production mutation is authorized by this document.


## Follow-up read-only outgoing-path scan

The project owner ran a read-only catalog scan against Production. It returned:

| Function | Mentions withdrawal requests | Uses wallet_balances | Uses FOR UPDATE | Uses ledger_accounts |
|---|---:|---:|---:|---:|
| `pay_merchant_qr_request` | false | true | true | true |
| `pay_personal_receive_request` | false | true | true | true |
| `post_wallet_transfer` | true | false | true | false |
| `transfer_funds` | false | true | true | true |

Interpretation: the three current outgoing functions `transfer_funds`, `pay_merchant_qr_request`, and `pay_personal_receive_request` do not even reference `withdrawal_requests` by name. The legacy-looking `post_wallet_transfer` is the only function that does, but it does not use the reported Production `wallet_balances` / `ledger_accounts` model. This is a strong indicator that the existing withdrawal reservation check is not integrated into the current outgoing paths.

Important limitation: this scan uses boolean text matching only. It does not prove whether a helper function called by one of these functions performs a reservation check, nor does it prove that `post_wallet_transfer` is reachable from a live API route. Before implementation, inspect the exact call graph and relevant function bodies. Do not infer safety from the presence of `FOR UPDATE`; row locking alone does not subtract reserved funds.

## Next blocking check
Inspect the exact deployed definitions of the three current outgoing functions and identify every RPC/helper they call. Confirm whether any called helper reads active withdrawal requests. Also verify whether `post_wallet_transfer` is called by any deployed API/Worker route. Until this is known, do not write or deploy a withdrawal reservation migration.


## Confirmatory checks — current outgoing RPCs

The project owner separately checked each current outgoing RPC with compact read-only boolean queries:

| Function | References `withdrawal_requests` | References balance logic | Contains `FOR UPDATE` |
|---|---:|---:|---:|
| `transfer_funds` | false | true | true |
| `pay_merchant_qr_request` | false | true | true |
| `pay_personal_receive_request` | false | true | true |

This confirms that none of these three function bodies directly references `withdrawal_requests`. Each does contain balance-related logic and row locking. This still does not rule out a reservation check in a helper they call; the next step is a compact call-graph/helper inspection, not a full function dump.

Do not patch all three independently until their shared balance/ledger helpers and lock order are identified. Prefer a single consistent wallet-availability primitive or a carefully coordinated shared check, with concurrency tests in a disposable database. Production remains untouched.


## Search for a dedicated reservation helper

A further read-only catalog query searched public function names for `withdraw`, `reserve`, or `available`. Production returned “Success. No rows returned.”

This means no public function with those name patterns was found. It does not prove that no generically named helper checks reservations internally. Combined with the three direct-function scans, there is currently no evidence of an integrated withdrawal-reservation check in the active outgoing paths. Next inspect only the function-call lines from the three RPC definitions and trace any helper calls; avoid another full-definition dump.


## Outgoing function call-chain scan

The project owner extracted call-like lines from the three Production RPC definitions. Relevant calls:

- `transfer_funds` calls `post_ledger_transaction`; it writes ledger entries, ledger transactions, and transfers.
- `pay_merchant_qr_request` calls `post_ledger_transaction`; it writes ledger entries, ledger transactions, merchant QR idempotency, and audit logs.
- `pay_personal_receive_request` calls `transfer_funds`, then updates the Personal Receive request and audit log.

No withdrawal-reservation helper call appeared in these extracted lines. The scan is pattern-based and may miss dynamic calls or helper names without the matched syntax, but the known call chains do not show a shared reservation guard. The Personal Receive pay path inherits the same missing reservation guard as `transfer_funds`; merchant QR performs its own settlement path and needs a matching guard of its own or a shared, correctly locked availability primitive.

Implementation must coordinate wallet row locking and reservation calculation across withdrawal creation, `transfer_funds`, and merchant QR settlement. Do not simply subtract a sum without ensuring all paths lock the same authoritative wallet/balance row in a consistent order. Personal Receive should inherit the corrected `transfer_funds` behavior. Before code changes, inspect the exact withdrawal table indexes/constraints and wallet/balance row lock order, then implement and concurrency-test only in a disposable Supabase project.


## transfer_funds lock scan

A compact Production source scan returned advisory transaction locking, `FOR UPDATE` clauses, reads from `wallet_balances`, and updates to `wallet_balances`. This confirms the function already uses transaction-scoped locking and balance-row locking. The scan did not return the predicates or lock keys, so it is not yet possible to confirm that withdrawal creation can take the same lock in the same order. Preserve existing locks; next inspect only the relevant wallet/balance predicates and lock key expression.


## Merchant QR payer-balance lock confirmation

A compact Production boolean check returned true for all three:
- the QR function contains a predicate matching `WHERE wb.wallet_id`;
- it uses the `v_payer_balance` row variable;
- it references the payer wallet parameter.

Together with the earlier scan showing `FOR UPDATE` and reads/updates of `wallet_balances`, this is consistent with the QR path locking the payer's wallet-balance row. The boolean checks do not prove the exact statement order or lock scope; inspect the short SQL fragment around the payer-balance SELECT before implementation.

The intended safe design is now clearer: withdrawal creation must lock the same authoritative `wallet_balances` row for the requested wallet before summing active reservations and inserting the request. Existing outgoing paths must continue locking that same row before checking spendable funds. The withdrawal path must not introduce a separate advisory key that fails to coordinate with existing balance-row locks. Confirm lock order and transaction boundaries in the actual deployed definitions, then test races (withdrawal vs transfer; withdrawal vs merchant QR) in a disposable Supabase project.


## Exact Merchant QR balance-lock fragment

The owner extracted the relevant Production SQL fragment:

```sql
perform wb.wallet_id
from public.wallet_balances wb
where wb.wallet_id in (v_payer_wallet.id, v_merchant_wallet.id)
order by wb.wallet_id
for update;
```

This shows Merchant QR locks both payer and merchant balance rows in deterministic `wallet_id` order before proceeding to read the payer balance. A withdrawal reservation transaction should lock its one target `wallet_balances` row using the same row-lock mechanism. This is only safe if the outgoing P2P path takes compatible locks on the same balance rows and uses a compatible lock order. Inspect the exact `transfer_funds` balance-lock fragment next; do not write the migration yet.
