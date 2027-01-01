# Vault Cards natif (Mac + iPhone)

Spec : `docs/specs/2026-11-25-app-apple-native.md` · Plan : `docs/plans/2026-11-25-app-apple-native.md`

- `VaultCardsCore/` : paquet Swift (Foundation seule) — FSRS (port de ts-fsrs, MIT), file de session, format du dossier
  de synchro et fusion. Tests : `cd apple/VaultCardsCore && swift test` (Xcode 16 ou Swift 5.10+).
- Vecteurs FSRS : `node tools/dev/fsrs-vectors.ts` régénère `Tests/VaultCardsCoreTests/Fixtures/fsrs-vectors.json`.
- `VaultCards/` + `project.yml` : app SwiftUI Mac + iPhone. Ouvrir dans Xcode :
  `brew install xcodegen && cd apple && xcodegen && open VaultCards.xcodeproj`, choisir son équipe dans
  « Signing & Capabilities », puis lancer sur l'iPhone ou le Mac.
- Pour lancer les tests d’interface dans Xcode, sélectionner le schéma `VaultCards`, un simulateur iPhone, puis
  **Product → Test** (⌘U). Ils utilisent une base en mémoire, sans toucher aux cartes du simulateur.
- Pour voir l’app avec des cartes fictives, lancer une version Debug avec `-demo` (`-demo-empty` : sans carte, `-demo-many` : 250 cartes et 70 tags,
  `-demo-key` : comme si une clé IA était enregistrée). Les vraies cartes et la vraie clé ne sont pas touchées.
- Synchro : onglet « Synchro » sur Mac, Réglages › Synchro sur iPhone. Choisir le même dossier (iCloud Drive, Google Drive…) sur chaque appareil. L'app y
  écrit `VaultCards/` (format v1 de la spec) ; la base locale reste hors de ce dossier. Au premier plan, l'app
  surveille le dossier (`NSFilePresenter`) : un changement d'un autre appareil est lu en quelques secondes, sinon à la
  synchro de secours, une par minute.
- Pour reprendre les données de l’ancienne PWA, suivre le [guide de transfert](../docs/retrait-pwa.md).
  L’export lit les cartes et révisions synchronisées avec Supabase. Il est indépendant de l’installation de l’app.
- Écrans : `VaultCards/iPhone/` (direction « Strates ») et `VaultCards/Mac/`. Le reste de `VaultCards/` est commun.
- Sur iPhone, « Créer » propose « À la main » et « Avec l’IA » (texte, photo, fichier ou dictée). Les cartes proposées
  se trient dans « Cartes › à trier ».
- Sur Mac, « Nouvelles cartes » et le menu « + » de l’accueil proposent les mêmes choix. « À la main » ouvre l’éditeur
  sans clé. Fichier, Photo, Texte et Vocal ouvrent « Générer ». Sans clé, l’app propose d’ouvrir « Réglages ».
- Pour générer des cartes, enregistrer sa clé API Anthropic dans « Réglages » (trousseau de l’appareil). Sur Mac, dans
  « Générer », choisir Texte (écrit ou dicté, transcrit sur l’appareil), Photo ou Fichier, puis « Créer les
  brouillons ». L’envoi à Anthropic est annoncé sous le bouton. Les cartes proposées arrivent dans « Brouillons »,
  à accepter, modifier ou rejeter.
- Icône : sources dans `apple/design/` (`icon-ios.svg` plein cadre, `icon-macos.svg` avec la forme et la marge du Mac),
  exportées en PNG dans `VaultCards/Assets.xcassets/AppIcon.appiconset` (iOS 1024 sans transparence, Mac 16 à 1024).
