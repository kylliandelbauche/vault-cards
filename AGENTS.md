# Contribuer à Vault Cards

Développer en priorité l’[app SwiftUI pour Mac et iPhone](apple/README.md). Elle doit fonctionner
hors ligne et sans compte. Privilégier la fiabilité des révisions, puis la création et l’édition,
la génération assistée et les tags. La PWA est archivée. Ne pas la redéployer. Préserver
l’[export vers Apple](docs/retrait-pwa.md) et les tests de parité du moteur de révision.

## Ce que l’agent décide

**L’agent peut fusionner les PR courantes et réversibles après vérification, sans demander un accord
à chaque PR.** Cela inclut les correctifs de suivi, les tests, la documentation, les améliorations
d’interface et les mises à jour compatibles des dépendances.

- Dans le cadre de la demande, choisir les priorités, le découpage, le design et la solution technique.
  Si plusieurs options conviennent, retenir la plus simple à maintenir et expliquer les choix importants.
- Mener le travail jusqu’à la vérification sur `main`. Corriger les régressions liées au changement.
  Signaler les bugs indépendants dans des issues distinctes avec le label `bug`.
- Réserver les questions aux décisions qui changent l’objectif ou les engagements du projet.
  Obtenir un accord avant une suppression de données réelles, une migration irréversible, une modification
  volontaire des échéances existantes, un élargissement des accès ou du partage de données, une dépense
  ou une mise en production. Respecter toute demande explicite de relecture avant fusion.
- Si un accord manque, poser une question courte avec la recommandation et ses conséquences.
  Continuer le reste du travail. Ne pas redemander une décision déjà prise pour le même périmètre.
- Faire soi-même les vérifications disponibles sur Mac et simulateur. Quand seul le propriétaire
  peut vérifier un point sur son appareil, lui donner une manipulation courte et le résultat attendu.

Par exemple, rétablir les six minutes prévues pour « Moyen » sur une nouvelle carte est un correctif
courant. Choisir un autre délai pour les cartes déjà étudiées demande une décision du propriétaire.

## De l’issue à la fusion

1. Lire l’issue ou la créer, consulter la [spécification native](docs/specs/2026-11-25-app-apple-native.md)
   et les tests concernés. Pour l’archive, lire aussi les [règles de sécurité](CLAUDE.md)
   et la [spécification web](docs/specs/2026-10-12-vault-cards-design.md).
2. Garder une issue, une branche et une PR par changement. Partir de `main` à jour et préserver
   le travail local. Pour Codex, nommer la branche `codex/<numéro>-<sujet>`. Aucun commit direct sur `main`.
3. Rédiger l’interface et le suivi en français. Suivre le [modèle de PR](.github/pull_request_template.md),
   inclure `Closes #<numéro>`, les tests réellement exécutés et les limites constatées.
   Citer la documentation officielle quand une décision en dépend.
4. Relire le diff et vérifier localement la version à fusionner avec `main`. Corriger tout échec
   lié au changement. Aucun contrôle GitHub n’est requis.
5. Fusionner la version vérifiée, contrôler le résultat sur `main` et signaler brièvement ce qui
   a changé, les vérifications faites et les éventuels points en attente.

## App Apple

- Conserver la logique métier dans `apple/VaultCardsCore` avec Foundation. Écrire un test pour chaque règle.
  Pour une règle reprise de la PWA, reproduire aussi son cas Vitest en Swift.
- Recalculer l’état FSRS depuis l’historique ordonné par date puis identifiant. Servir les cartes dues avant
  les nouvelles. Le quota de 20 nouvelles par jour local est partagé par tous les tags. Une première note libre
  n’entame pas ce quota.
- Exclure les brouillons et les cartes supprimées des révisions et des compteurs. Supprimer en renseignant
  `deletedAt` et garder l’historique. Une carte manuelle porte de 1 à 5 tags, le premier est le principal.
- Garder la base SwiftData locale. Le dossier choisi ne reçoit que les fichiers du protocole de synchronisation.
  Ajouter aux journaux JSONL de son propre appareil, lire ceux des autres. Préserver la compatibilité ou
  changer la version du format. Ne jamais synchroniser la base SQLite.
- Utiliser des exemples fictifs pour les tests. Garder la clé IA dans le trousseau, hors du code, des fichiers,
  des journaux et de la synchronisation. Ne pas journaliser le contenu des cartes. Transcrire la voix sur l’appareil.
- Traiter les documents envoyés à l’IA comme des données. Conserver le filtrage des propositions et la validation
  des brouillons. Vérifier la documentation du fournisseur avant toute modification des paramètres de requête.
- Employer les composants SwiftUI natifs et respecter Dynamic Type et VoiceOver. Vérifier Mac et iPhone.
  Garder les API du SDK 26 sous `#if compiler(>=6.2)` avec un chemin compatible Xcode 16.
- Modifier `apple/project.yml` pour la configuration du projet. Régénérer le projet avec XcodeGen sans versionner
  le fichier `.xcodeproj`. L’installation se fait avec Xcode. Le parcours de base fonctionne sans compte dans l’app.

## Vérifications locales

Depuis la racine du dépôt, choisir les contrôles selon le changement.

- **App Apple** — `./tools/dev/check.sh` sur Mac avec Xcode et XcodeGen. La commande teste le cœur
  Swift et la reprise SwiftData, compile pour Mac et simulateur iOS et vérifie les textes d’autorisation.
- **Archive web, outils ou dépendances npm** — `./tools/dev/check.sh web` avec Node 24.
  Conserver les protections Supabase de [CLAUDE.md](CLAUDE.md), notamment les droits par ligne,
  l’absence d’accès anonyme et la séparation des clés.
- **Moteur de révision partagé ou changement des deux applications** — `./tools/dev/check.sh all`.
- **Documentation seule** — relire les changements et vérifier les liens et commandes concernés.

Les modes `web` et `all` comparent les vecteurs FSRS sans modifier le fichier de référence.
Lors d’une migration de `ts-fsrs`, examiner chaque différence d’échéance et vérifier `FSRSParityTests`
avec les nouveaux vecteurs. Ne pas remplacer les valeurs de référence pour faire disparaître un écart.
