# Vault Cards natif (Mac + iPhone)

Spec : `docs/specs/2026-11-25-app-apple-native.md` · Plan : `docs/plans/2026-11-25-app-apple-native.md`

- `VaultCardsCore/` : paquet Swift (Foundation seule) — FSRS (port de ts-fsrs, MIT), file de session, format du dossier
  de synchro et fusion. Tests : `cd apple/VaultCardsCore && swift test` (Xcode 16 ou Swift 5.10+).
- Vecteurs FSRS : `node tools/dev/fsrs-vectors.ts` régénère `Tests/VaultCardsCoreTests/Fixtures/fsrs-vectors.json`.
- `VaultCards/` + `project.yml` : app SwiftUI Mac + iPhone. Ouvrir dans Xcode :
  `brew install xcodegen && cd apple && xcodegen && open VaultCards.xcodeproj`, choisir son équipe dans
  « Signing & Capabilities », puis lancer sur l'iPhone ou le Mac.
- Pour tester les raccourcis de création dans Xcode, sélectionner le schéma `VaultCards`, un simulateur iPhone
  sans clé API, puis **Product → Test** (⌘U). Les tests ouvrent l’éditeur sans enregistrer et vérifient l’accès
  aux réglages depuis les quatre sources IA.
- Synchro : onglet « Synchro », choisir le même dossier (iCloud Drive, Google Drive…) sur chaque appareil. L'app y
  écrit `VaultCards/` (format v1 de la spec) ; la base locale reste hors de ce dossier. Au premier plan, l'app
  surveille le dossier (`NSFilePresenter`) : un changement d'un autre appareil est lu en quelques secondes, sinon à la
  synchro de secours, une par minute.
- Pour reprendre les données de l’ancienne PWA, suivre le [guide de transfert](../docs/retrait-pwa.md).
  L’export lit les cartes et révisions synchronisées avec Supabase. Il est indépendant de l’installation de l’app.
- Sur l’accueil, « Nouvelles cartes » et le menu « + » proposent les mêmes choix. « À la main » ouvre l’éditeur
  sans clé. Fichier, Photo, Texte et Vocal ouvrent « Générer ». Sans clé, l’app propose d’ouvrir « Réglages ».
- Pour générer depuis une note, enregistrer sa clé API Anthropic dans « Réglages » (trousseau de l’appareil).
  Choisir un fichier Markdown ou texte, puis confirmer l’envoi à Anthropic. Les cartes proposées arrivent en
  brouillons à accepter, modifier ou rejeter.
- Boîte de réception : même onglet, écrire, dicter (transcrit sur l'appareil) ou joindre une photo, puis « Envoyer à
  l'IA » ; les cartes arrivent en brouillons.
- Icône : sources dans `apple/design/` (`icon-ios.svg` plein cadre, `icon-macos.svg` avec la forme et la marge du Mac),
  exportées en PNG dans `VaultCards/Assets.xcassets/AppIcon.appiconset` (iOS 1024 sans transparence, Mac 16 à 1024).
