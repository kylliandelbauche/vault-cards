# Contribuer à Vault Cards

L’app principale est l’app SwiftUI pour Mac et iPhone dans [apple/](apple/README.md).
La PWA à la racine est archivée. Ne pas la redéployer. Conserver l’[export vers Apple](docs/retrait-pwa.md)
et les tests qui vérifient les échéances du moteur Swift.
Traiter en priorité la révision, puis la création et l’édition, la génération assistée et les tags.

## Travailler sur une modification

- Lire l’issue, la [spécification native](docs/specs/2026-11-25-app-apple-native.md) et les tests concernés.
  Pour la PWA, consulter aussi [CLAUDE.md](CLAUDE.md) et la [spécification web](docs/specs/2026-10-12-vault-cards-design.md).
- Garder une issue, une branche et une PR par changement. Pour Codex, nommer la branche
  `codex/<numéro>-<sujet>`. Partir de `main` et préserver le travail local en cours. Aucun commit direct sur `main`.
- Signaler les bugs hors périmètre dans des issues distinctes avec le label `bug`.
- Rédiger l’interface, les explications et les commentaires de suivi en français. Suivre le
  [modèle de PR](.github/pull_request_template.md), inclure `Closes #<numéro>` et indiquer les tests réellement faits.
  Citer la documentation officielle quand une décision en dépend.
- Attendre la réussite des contrôles et **l’accord explicite du propriétaire pour chaque PR** avant toute fusion.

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
  Garder les API du SDK 26 sous `#if compiler(>=6.2)` avec un chemin compatible Xcode 16 tant que la CI en dépend.
- Modifier `apple/project.yml` pour la configuration du projet. Régénérer le projet avec XcodeGen sans versionner
  le fichier `.xcodeproj`. L’installation se fait avec Xcode. Le parcours de base fonctionne sans compte dans l’app.

## Contrôles avant de pousser

Depuis la racine du dépôt, exécuter le cœur Swift sur Mac.

```sh
(cd apple/VaultCardsCore && swift test)
```

Pour l’app native, générer le projet et vérifier les deux destinations. Les commandes de référence et le contrôle
des textes d’autorisation figurent dans [la CI](.github/workflows/ci.yml).

```sh
(
  cd apple || exit 1
  xcodegen &&
  xcodebuild -project VaultCards.xcodeproj -scheme VaultCards -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build &&
  xcodebuild -project VaultCards.xcodeproj -scheme VaultCards -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO build
)
```

Pour la PWA, ses outils ou ses dépendances, utiliser Node 24. Garder la sécurité Supabase décrite dans
[CLAUDE.md](CLAUDE.md), notamment les droits par ligne, l’absence d’accès anonyme et la séparation des clés.

```sh
npm ci
npm run lint && npm run typecheck && npm test && npm run build
node tools/dev/fsrs-vectors.ts && git diff --exit-code -- apple/VaultCardsCore/Tests/VaultCardsCoreTests/Fixtures/fsrs-vectors.json
```

Lors d’une migration de `ts-fsrs`, examiner chaque différence d’échéance et vérifier `FSRSParityTests`
avec les nouveaux vecteurs. Ne pas remplacer les valeurs de référence pour faire disparaître un écart.
