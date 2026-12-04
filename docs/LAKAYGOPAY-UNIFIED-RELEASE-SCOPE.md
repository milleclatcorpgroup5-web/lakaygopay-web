# LakayGoPay — scope global pou yon sèl livrezon

Dokiman sa a se lis konplè travay obligatwa pou pwochen livrezon inifye LakayGoPay. Li pa deklare fonksyon ki poko teste kòm fonksyonèl.

## Règ livrezon
- Yon sèl aplikasyon LakayGoPay, yon sèl Supabase Auth, yon sèl pwofil, yon sèl sistèm wòl, yon sèl sistèm bous/ledger ak yon sèl administrasyon.
- KANÈ SA entegre kòm modil Ekonomi/Epay anndan LakayGoPay; pa kreye yon dezyèm aplikasyon oswa dezyèm ledger.
- Tout travay devlopman fèt sou branch entegrasyon an. Pa fè merge oswa deplwaman pa moso. Yon sèl release apre revizyon, tès, ak apwobasyon.
- Pa modifye balans, tranzaksyon istorik oswa done finansye Production pandan devlopman.
- Pa febli RLS, MFA, PIN, kontwòl wòl, idempotans, audit oswa verifikasyon kont aktif.
- Mòd lajan reyèl rete fèmen. Pa aktive okenn rail san patnè otorize, kontra, otorizasyon legal/regilasyon, kle sekirite ak tès sètifikasyon.

## A. Fonksyon aktyèl pou fini epi pwouve
| ID | Fonksyon | Travay obligatwa | Prèv pou aksepte |
|---|---|---|---|
| A1 | PIN tranzaksyon | Verifye setup, konfimasyon, hash/salt, verifikasyon sèvè, rate-limit/lockout, reset/recovery ak status endpoint. Pa janm voye PIN nan log. | Tès PIN kòrèk/pa kòrèk, kont san PIN, kont sispann, tantativ repete; API status konfime pin_configured. |
| A2 | Bouton transfè pèsonèl | Verifye tout eta bouton an, validasyon fòm, wallet sous/destinasyon, loading/disabled, erè ak retry. Revize PR #60 commit 0ea86c6 kòm koreksyon UI sèlman, pa kòm prèv Production. | Tès browser/API ak transfè reyèlman otorize nan sandbox; bouton bay repons vizib epi pa double-submit. |
| A3 | Konfimasyon/rezilta | Montre rezime anvan konfimasyon, id tranzaksyon apre repons sèvè, montan/lajan, estati final, erè klè; pa montre siksè anvan sèvè konfime. | Tès success, rejected, timeout, network loss ak refresh. |
| A4 | Anti-double transaction | Idempotency key inik pou chak entansyon; menm kle + menm payload retounen menm rezilta; menm kle + payload diferan rejte; DB unique constraint/atomic RPC; retry san double debit. | Tès paralèl, double-click, timeout/retry, refresh; egzakteman yon ledger movement. |
| A5 | QR pèsonèl | Create, expiry, lookup, masked recipient details, amount/currency match, pay, single-use, revoke/expired, token security. | Tès QR valab/ekspire/itilize deja/move token, kliyan diferan, montan fiks ak montan ouvè. |
| A6 | QR machann | Create, expiry, lookup, verify merchant status, amount/currency, PIN, pay, idempotency, confirmation and reconciliation. | Tès machann aktif/inaktif, QR ekspire, double scan, double pay, mismatch ak failed payment. |

## B. Gwo fonksyon peman pou konstwi
| ID | Fonksyon | Travay devlopman | Kondisyon anvan aktive |
|---|---|---|---|
| B1 | Finansman bous Visa/Mastercard | Payment intent, hosted/tokenized card entry via certified PSP, 3DS/SCA where required, webhook signature verification, reconciliation, refunds/chargebacks and ledger posting. | PSP/acquirer agreement, supported country/card eligibility, PCI scope validation, keys, compliance and certification. Never store PAN/CVV. |
| B2 | Kat → bous LakayGoPay | Tokenized card charge and server-confirmed wallet credit; webhook idempotency and reversal/refund handling. | B1 prerequisites and explicit settlement model. |
| B3 | Transfè ant kat | Determine supported card-to-card rail (network/issuer/PSP), authorization, recipient validation, fees, limits, reversals and compliance. | Contracted provider/network support. Do not simulate card-to-card settlement as an internal wallet transfer. |
| B4 | Kat LakayGo fizik/vityèl | Card lifecycle: eligibility, application, KYC, issuer provisioning, tokenization, activation, freeze/unfreeze, replacement, expiry, limits and dispute flow. | Issuing bank/program manager, BIN sponsorship, network certification, KYC/AML and legal approval. Existing card-interest UI is not card issuance. |
| B5 | POS LakayGoPay machann | Merchant terminal app/API, authenticated cashier/device, sale/refund/void, receipts, settlement/reconciliation and device controls. | Acquirer/processor, merchant onboarding, PCI/security review and certified terminal path. |
| B6 | Tap-to-Phone | NFC contactless acceptance through approved SoftPOS SDK, device attestation, PIN/CVM and transaction cryptography. | Acquirer + approved SoftPOS vendor, compatible certified devices, PCI CPoC/MPoC and network approvals. |
| B7 | Mòd offline | Define permitted offline use cases, transaction limits, signed queue, device binding, expiry, replay prevention, risk controls and safe synchronization. | Acquirer/network authorization and explicit risk policy. Never promise offline final settlement; pending ≠ paid. |
| B8 | Gateway peman | Partner API, merchant credentials, payment intents, checkout, signed webhooks, idempotency, refunds, reconciliation, rate limits, API versioning and developer docs. | Acquiring/PSP partner, security assessment, compliance and settlement contracts. |

## C. Modil KANÈ SA / Ekonomi
- Kontinye sèvi ak LakayGoPay Auth, profile, role, wallets, ledger, audit ak notifications ki deja egziste.
- Plan ekonomi yo se metadata jiskaske gen yon tranzaksyon ledger konfime.
- Kontribisyon dwe mare ak yon tranzaksyon ledger LakayGoPay ki deja valide; pa ajoute balans paralèl.
- Demann depo/retrè, kalkil frè, risk, KYC/AML, support, admin, notifikasyon ak rekonsilyasyon dwe gen otorizasyon sèvè, idempotans, audit ak RLS.
- Retrè pa dwe make kòm peye anvan yon rail ekstèn konfime settlement la.
- Pa aplike migration KANÈ SA orijinal yo dirèkteman: yo gen objè ki ta double profile/role/ledger/audit/Auth.

## D. Sekirite, tès ak release gate
1. Schema review sou tout migration yo; verifye non kolòn, foreign keys, policies, grants, indexes, triggers ak rollback.
2. Unit tests pou validasyon montan/lajan/date/token/PIN.
3. API integration tests ak JWT reyèl pou owner/non-owner, kont aktif/sispann, role, invalid session ak RLS.
4. Finans: atomicity, idempotency, concurrency, double-submit, insufficient funds, currency mismatch, timeout/retry, webhook replay/signature.
5. QR: expiry, single-use, token leakage, ownership, merchant eligibility, amount/currency tampering.
6. Frontend: mobile Android/tablet, loading/error/success states, accessibility, no dead buttons.
7. Security review: secret handling, no PAN/CVV storage, no PIN/log leakage, least privilege, RLS and service-role isolation.
8. Build/lint/test pipeline must pass. Record exact commit and test output.
9. Pre-production staging/sandbox only where supported; no real money and no production migration until explicitly authorized.
10. One release candidate containing all completed code, migrations, docs and tests; only then merge/deploy once.

## E. Estati verifikasyon jodi a
- Branch travay: `integration/lakaygopay-kanesa-unification`.
- Savings plan UI/API and additive migration have been committed to the branch.
- The savings migration has NOT been applied to Production.
- The branch has NOT been merged or deployed to Production.
- PIN, personal transfer, confirmation, idempotency, QR end-to-end, and the B1–B8 payment capabilities are NOT certified as Production-ready by this document.
- B1–B8 require external providers, certification and legal/regulatory prerequisites; code scaffolding alone cannot make them live.
