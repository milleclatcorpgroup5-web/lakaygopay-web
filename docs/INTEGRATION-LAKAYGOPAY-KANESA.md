# LakayGoPay + KANÈ SA — plan entegrasyon inifye

## Desizyon pwodwi
LakayGoPay se sèl aplikasyon, sèl mak, sèl Supabase Auth ak sèl baz done. KANÈ SA vin modil ekonomi pèsonèl anndan LakayGoPay.

## Règ finansye ki pa negosyab
- Pa kreye dezyèm pwofil, sistèm wòl, wallet, balans oswa ledger.
- Tout mouvman lajan dwe pase nan ledger LakayGoPay ki deja egziste.
- Pa janm konsidere yon demann kòm depo konfime oswa retrè peye.
- Pa aktive MonCash, NatCash, bank, kat oswa okenn rail lajan reyèl san otorizasyon legal/regilasyon ak patnè apwopriye.
- Kenbe RLS, idempotans, PIN, MFA, audit ak kontwòl kont aktif.
- Pa modifye ni re-ekri balans/ledger Production.

## Premye pake kòd: modil plan ekonomi
Migration `202612040001_lakaygopay_savings_module.sql` ajoute sèlman `public.lg_savings_plans`. Li pa kreye profile, role, wallet, ledger, balance, Auth trigger, ni depo/retrè finansye. RLS pèmèt chak kliyan wè/kreye/modifye sèlman pwòp plan li. API `/api/savings/plans` sèvi ak JWT kliyan epi respekte RLS.

**Enpòtan:** plan ekonomi yo se objektif/angajman. Yo poko kenbe oswa deplase lajan; pa gen montan ki kredite nan objektif la jis paske yon plan egziste.

## Rès entegrasyon KANÈ SA
Pwochen travay yo dwe konplete kòm yon sèl pakè: koòdone plan ekonomi, aktivite kontribisyon ki mare ak transfè ledger reyèl, demann depo/retrè ki pa ka peye san fonksyon finansye apwouve, kalkil frè, risk/AML/KYC, notifikasyon, sipò, admin, audit ak rekonsilyasyon. Chak etap dwe gen tès ak verifikasyon schema anvan deplwaman.

## Estati deplwaman
Branch entegrasyon sèlman. Migration pa aplike nan Production. Pa gen deplwaman Production nan komit sa a.
