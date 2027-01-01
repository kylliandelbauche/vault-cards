<img align="right" src="apple/VaultCards/Assets.xcassets/AppIcon.appiconset/icon-mac-256.png" width="88" alt="">

# Vault Cards

Vault Cards est une application de cartes mémoire en français pour **Mac et iPhone**.
Créez une carte, essayez de retrouver la réponse, puis indiquez si vous la connaissiez.
Le moteur de répétition espacée FSRS calcule la prochaine révision à partir de vos réponses.

L’app fonctionne hors ligne, sans compte Vault Cards ni serveur à installer.
La synchronisation et la génération par IA sont facultatives.

<p align="center">
  <img src="docs/screenshots/apple-revision.png" width="30%" alt="Réponse longue ouverte partie par partie, avec trois notes">
  <img src="docs/screenshots/apple-cartes.png" width="30%" alt="Cartes rangées en bandes, une couleur et une icône par tag">
  <img src="docs/screenshots/apple-tags.png" width="30%" alt="Choix de la couleur et de l’icône d’un tag">
</p>

<p align="center"><sub>Captures du simulateur iPhone avec des cartes fictives.</sub></p>

## Lancer l’app

Le projet est en développement. La version native se lance depuis **Xcode** sur un Mac.
Elle cible macOS 15 ou ultérieur et iOS 18 ou ultérieur.

1. Installez Xcode 16 ou plus récent et ouvrez-le une première fois.
2. Installez [XcodeGen](https://github.com/yonaskolb/XcodeGen) si nécessaire. Avec Homebrew, lancez `brew install xcodegen`.
3. Dans Terminal, récupérez les sources et générez le projet.

```sh
git clone https://github.com/kylliandelbauche/vault-cards.git
cd vault-cards/apple
xcodegen
open VaultCards.xcodeproj
```

Dans Xcode, choisissez le schéma **VaultCards**, puis **My Mac** ou un simulateur iPhone et lancez **Product → Run** (⌘R).
Si vous avez déjà les sources, partez du dossier `apple/` et exécutez seulement les deux dernières commandes.

<details>
<summary>Installer sur son propre iPhone avec un compte Apple gratuit</summary>

1. Connectez l’iPhone au Mac. Si Xcode le demande, suivez le [guide du mode développeur](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).
2. Ajoutez votre compte Apple dans les réglages de Xcode. Dans la cible **VaultCards**, ouvrez **Signing & Capabilities**. Sélectionnez votre équipe personnelle et la signature automatique. Si l’identifiant est déjà pris, choisissez un identifiant unique pour votre copie locale.
3. Sélectionnez votre iPhone comme destination et lancez ⌘R.

Avec une équipe personnelle gratuite, [le profil expire après sept jours](https://developer.apple.com/help/account/basics/about-your-developer-account).
Relancez l’installation depuis Xcode en conservant le même identifiant. Le projet est généré à partir de `apple/project.yml`. Relancer XcodeGen peut remplacer vos réglages locaux de signature.

[Guide Apple pour lancer une app sur un appareil](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices)

</details>

## Réviser une première carte

1. Choisissez **Créer** sur iPhone, ou **+** dans **Mes cartes** sur Mac. Saisissez « Quelle est la capitale du Portugal ? » et « Lisbonne ».
2. Ajoutez un tag « Géographie », puis enregistrez la carte. Sur iPhone, choisissez aussi la couleur et l’icône du tag.
3. Ouvrez **Réviser** sur iPhone, ou lancez **Commencer à étudier** dans **Accueil** sur Mac. Répondez de mémoire, choisissez **Voir la réponse**, puis **À revoir**, **Moyen** ou **Très bien**.

Sur Mac, la touche **Espace** révèle la réponse. Les touches **1**, **2** et **3** donnent les trois notes dans cet ordre.

Les cartes à revoir passent avant les nouvelles, limitées à 20 par jour pour l’ensemble des tags.
Pour étudier librement un sujet, cherchez-le dans **Cartes** (**Mes cartes** sur Mac) et lancez la révision des résultats.
La première note donnée en révision libre ne consomme pas le quota de nouvelles cartes.

## Où vont les données ?

**Par défaut**, les cartes et l’historique restent dans une base locale sur chaque appareil.

**Pour synchroniser vos appareils**, ouvrez **Synchro** (dans les réglages sur iPhone) et choisissez le même dossier privé, par exemple dans iCloud Drive.
L’app y ajoute des journaux de cartes, de tags et de révisions. La base SQLite reste locale.
L’app ne chiffre pas ces journaux. Toute personne ayant accès au dossier peut en lire le contenu.

**Pour générer des cartes**, choisissez une note, un texte ou une photo dans **Générer** sur Mac, ou **Créer › Avec l’IA** sur iPhone.
Anthropic reçoit le contenu choisi avec les tags existants. Pour une note, l’app inclut aussi le titre et les
questions déjà associées au même nom de fichier. La dictée est transcrite sur l’appareil.
Vous pouvez relire le texte avant l’envoi. L’audio reste local.

La clé API personnelle se configure dans **Réglages** et reste dans le trousseau de l’appareil.
Elle sert à authentifier les requêtes vers Anthropic, y compris sa vérification lors de l’enregistrement.
[L’utilisation de l’API a sa propre facturation](https://support.claude.com/en/articles/9876003-why-is-claude-api-usage-billed-separately-from-my-paid-claude-plan).
Les propositions arrivent en brouillons. Vous pouvez les corriger, les accepter ou les rejeter avant toute révision.

## Développer et contribuer

Le produit principal se trouve dans [`apple/`](apple/README.md).
Depuis la racine du dépôt, lancez les vérifications sur votre Mac avec Xcode et XcodeGen.
Le script teste le cœur Swift et la reprise SwiftData, puis compile pour Mac et simulateur iOS.
Il préserve vos réglages de signature. Ajoutez `all` pour inclure l’archive web avec Node 24.

```sh
./tools/dev/check.sh
```

Consultez les [règles de contribution](AGENTS.md), la [spécification native](docs/specs/2026-11-25-app-apple-native.md)
et le [plan de développement](docs/plans/2026-11-25-app-apple-native.md).

### Application web historique

La version web est archivée. Les déploiements automatiques sont arrêtés. Si vous utilisiez la PWA,
consultez le [guide de transfert des cartes et de l’historique](docs/retrait-pwa.md) avant de retirer l’icône ou de vider le cache.
L’app Apple utilise sa propre base locale.

Les sources web restent disponibles pour le transfert et la vérification des échéances FSRS.
Pour lancer les contrôles de l’archive, utilisez Node 24 depuis la racine du dépôt.

```sh
./tools/dev/check.sh web
```

[Spécification web](docs/specs/2026-10-12-vault-cards-design.md) · [Sécurité](docs/security-checklist.md) · [Restauration](docs/restore.md) · [Outil de création pour la PWA](skill/flashcards/SKILL.md)

## Licence

[MIT](LICENSE)
