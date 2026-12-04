# LakayGoPay — intégration du module KANÈ SA

## Décision d'architecture

LakayGoPay reste le produit, le nom, l'application et le dépôt de référence. KANÈ SA devient un module interne d'épargne personnelle dans LakayGoPay ; il ne reste pas une application, un domaine, un système d'authentification ou une base de données séparés.

Le dépôt de référence est `milleclatcorpgroup5-web/lakaygopay-web`. La branche de travail est `integration/lakaygopay-kanesa-unification`. La branche `main` et l'environnement Production ne sont pas modifiés par cette préparation.

## Source et état du module KANÈ SA

Le kit fourni est KANÈ SA v1.7.0-dev.0. Son README indique explicitement qu'il s'agit d'un kit MVP de développement/préparation, non prêt pour l'argent réel. Il comprend notamment les plans d'épargne, demandes de dépôt et retrait, calcul des frais, contrôles de risque, ledger/audit, support, notifications, conformité de base et vues d'administration. Les rails entrants/sortants/sandbox sont verrouillés ; les intégrations réelles MonCash/NatCash, les webhooks et les paiements de retrait ne sont pas implémentés.

## Architecture cible

- **Une seule application :** LakayGoPay, avec une navigation et une identité visuelle unifiées.
- **Une seule identité :** Supabase Auth existant de LakayGoPay ; aucun deuxième système d'inscription ou de connexion.
- **Une seule base :** projet Supabase actuellement utilisé par LakayGoPay. Aucun nouveau projet Supabase KANÈ SA.
- **Un seul ledger financier :** le ledger double entrée LakayGoPay reste la source de vérité pour les fonds et les soldes. Le module Épargne ne crée pas un second solde parallèle.
- **Modules :** Portefeuille, Transferts, QR, Marchands, Cartes (préparation seulement), Épargne, Historique, Notifications, Support et Administration.
- **Backend :** conserver les Cloudflare Pages Functions et les RPC SQL sécurisées de LakayGoPay. Les routes API Next.js de KANÈ SA doivent être adaptées aux Pages Functions ; ne pas introduire un deuxième backend de production.

## Règles de modélisation à respecter

1. Réutiliser `auth.users` et le profil LakayGoPay existant. Ne pas créer une table de profils concurrente ni attribuer de rôles depuis le navigateur.
2. Introduire les tables d'épargne sous un espace de noms distinct (par exemple `savings_plans`, `savings_deposit_requests`, `savings_withdrawal_requests`, `savings_controls`) après comparaison de chaque table et contrainte avec le schéma actuel.
3. Chaque dépôt d'épargne confirmé doit correspondre à un mouvement vérifiable dans le ledger commun. Une demande en attente ou autorisée n'est pas un dépôt et ne doit pas augmenter le solde.
4. Les fonds affectés à un objectif doivent être suivis comme allocation/engagement comptable dans le ledger commun, pas comme une deuxième balance modifiable côté client.
5. Les retraits d'épargne doivent passer par des écritures compensatoires et les règles de retrait ; ne jamais supprimer ni modifier une écriture historique.
6. Toutes les mutations financières doivent être côté serveur/SQL, authentifiées, autorisées, atomiques, idempotentes et auditées.
7. Les données historiques LakayGoPay restent intactes. Aucun backfill ou transfert de soldes n'est autorisé sans migration réversible, rapprochement et approbation séparée.

## Correspondance fonctionnelle initiale

| Domaine | Cible d'intégration |
|---|---|
| Compte / connexion | Réutiliser Supabase Auth et les profils LakayGoPay |
| Portefeuilles HTG/USD/EUR | Conserver les portefeuilles existants et leur séparation par devise |
| Transfert personnel / marchand | Conserver les RPC et contrôles PIN/idempotence LakayGoPay |
| QR personnel / marchand | Conserver les demandes et paiements QR LakayGoPay |
| Épargne personnelle | Ajouter les plans, objectifs, contributions et allocations d'épargne |
| Dépôts d'épargne | Créer des demandes ; créditer seulement après confirmation vérifiée |
| Retraits d'épargne | Quote de frais, contrôle de risque, réserve, approbation et règlement séparés |
| Administration | Un seul centre admin avec permissions dédiées aux opérations d'épargne |
| Audit / rapprochement | Journal et rapprochement unifiés, sans remplacer les logs existants |
| Cartes, POS, Tap-to-Phone, offline, gateway | Modules de préparation distincts ; aucune émission ni rail réel activé sans partenaire et validation |

## Plan d'exécution sur la branche d'intégration

### Phase A — inventaire et compatibilité
- Comparer les migrations KANÈ SA 0001–0008 avec le schéma Supabase LakayGoPay.
- Identifier collisions de noms, rôles, profils, ledger, devises, RLS, fonctions SECURITY DEFINER et séquences déjà appliquées.
- Cartographier chaque route Next.js KANÈ SA vers une Cloudflare Pages Function LakayGoPay.
- Exclure toute migration de fondation KANÈ SA qui créerait un second modèle Auth/profil/ledger.

### Phase B — modèle d'épargne commun
- Concevoir des migrations additives et idempotentes sous noms `savings_*`.
- Lier les plans au même `auth.users.id`.
- Définir les écritures ledger pour contribution, allocation, déblocage et retrait.
- Ajouter RLS, permissions serveur, idempotence, audit et tests SQL.
- N'appliquer aucune migration sur Production pendant cette phase.

### Phase C — interface unifiée
- Ajouter l'espace Épargne à la navigation LakayGoPay.
- Adapter les écrans clients et admin KANÈ SA au système de session, design et permissions LakayGoPay.
- Garder les parcours de portefeuille, transferts et QR existants.
- Ne pas conserver une deuxième page d'inscription ou un deuxième dashboard indépendant.

### Phase D — tests intégrés
- Tests unitaires et SQL des frais, objectifs, dépôts, retraits et limites.
- Tests d'intégration Auth/RLS/ledger et tests d'idempotence/double soumission.
- Vérification des écritures débit/crédit, du rapprochement et des journaux d'audit.
- Tests de non-régression des transferts personnels, QR, PIN et fonctions marchands.
- Vérification qu'aucune route client ne peut écrire directement dans le ledger.

### Phase E — déploiement contrôlé
- Publier d'abord une PR et exécuter CI/tests sans modifier Production.
- Faire une revue des migrations et un plan de retour arrière.
- Toute migration Production et tout changement de paramètres financiers exigent une approbation distincte.
- Après déploiement approuvé, effectuer une seule campagne de vérification générale avec comptes de test et opérations sans valeur réelle.

## Verrous financiers non négociables

- `live_mode=false`
- `kill_switch=true`
- Rails inbound, outbound et sandbox désactivés.
- Fournisseurs bancaires, MonCash et NatCash désactivés ; aucun secret fournisseur ajouté.
- Émission de cartes et paiements externes désactivés.
- Aucun fonds réel, aucune transaction réelle de test et aucune modification des soldes existants.
- Ne jamais affaiblir RLS, PIN, MFA ou les permissions SQL pour faire passer un test.

## Critères de sortie

L'intégration ne sera déclarée terminée que si : une seule session fonctionne dans tous les modules ; les comptes et profils sont partagés ; le ledger commun reste équilibré ; les dépôts/retraits d'épargne respectent les contrôles ; les tests d'idempotence passent ; transferts et QR existants passent leurs tests de non-régression ; les journaux et rapprochements concordent ; tous les rails réels restent verrouillés ; et le rapport de vérification générale documente les résultats réels.

**Statut :** décision d'architecture et branche de travail créées. L'intégration du code, les migrations et les tests ne sont pas encore terminés. Aucun changement Production ni aucune migration de base n'a été effectué.
