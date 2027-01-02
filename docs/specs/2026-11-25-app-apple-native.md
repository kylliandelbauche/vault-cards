# Vault Cards natif (Mac + iPhone) — spec

Date : 2026-11-25 · Issue : #156 · Plan : `docs/plans/2026-11-25-app-apple-native.md`

## Objectif

Une app SwiftUI pour iPhone et Mac, open source, **utilisable seule, sans compte ni serveur**. Les cartes et l'historique
vivent sur l'appareil. Si l'utilisateur le veut, il choisit un dossier de son cloud de fichiers (iCloud Drive, Google
Drive…) et ses appareils se synchronisent à travers ce dossier. Windows et Android viendront plus tard.

La PWA historique (React et Supabase) est archivée depuis la décision du 22 décembre 2026.
Le [transfert vers Apple](../retrait-pwa.md) est ponctuel. Les deux applications ne synchronisent pas leurs bases entre elles.

## Choix et sources

| Choix | Pourquoi | Source |
|---|---|---|
| Pas de backend (ni Supabase, ni Convex, ni CloudKit) | Simple pour l'utilisateur ; Convex Swift ne documente pas de hors ligne ; CloudKit reste chez Apple | [Convex Swift](https://docs.convex.dev/client/swift), [CloudKit](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices) |
| Base SQLite locale, **jamais** dans le dossier synchronisé | Synchroniser une base ouverte peut la corrompre | [Anki](https://docs.ankiweb.net/files.html), [SQLite](https://sqlite.org/howtocorrupt.html) |
| Échange par fichiers texte, un écrivain par fichier | Aucun conflit de fichier possible ; même principe que Joplin (cibles fichier, Dropbox, OneDrive) | [Joplin](https://joplinapp.org/help/apps/sync/) |
| Accès au dossier par le sélecteur de documents + bookmark | Accès durable à un dossier de n'importe quel fournisseur de Fichiers (iOS 13+) | [Apple](https://developer.apple.com/documentation/uikit/providing-access-to-directories) |
| Clé IA de l'utilisateur dans le Keychain | Base chiffrée prévue pour les petits secrets | [Apple Keychain](https://developer.apple.com/documentation/security/keychain-services) |

## Architecture

```
apple/
  VaultCardsCore/   paquet Swift (Foundation seule) : modèles, FSRS, file de session, format de fichiers, fusion
  VaultCards/       app SwiftUI multiplateforme (iOS + macOS) : écrans, base SQLite, accès au dossier
```

- **VaultCardsCore** ne dépend d'aucune UI ni base : testé par `swift test` (CI macOS).
- **Cibles** : iOS 18 et macOS 15 au minimum (SwiftUI avec Observation ; onglets en barre latérale sur Mac).
- **FSRS** : port Swift de `ts-fsrs` (MIT) dans le cœur, mêmes réglages que la PWA (`request_retention: 0.9`, pas de
  fuzz, notes 1 Again · 2 Hard · 3 Good). Des vecteurs de test générés par `ts-fsrs` prouvent que les deux donnent les
  mêmes échéances. Le port Swift officiel (open-spaced-repetition/swift-fsrs) annonce FSRS 5.0 et n'est plus poussé
  depuis décembre 2024 : on ne l'utilise pas.

## Logique métier reprise de la PWA

Inchangée, sauf mention :
- L'état FSRS d'une carte est **recalculé** depuis son historique de révisions, jamais stocké comme source.
- File du jour : dues (échéance la plus ancienne d'abord), puis nouvelles dans le quota de **20 par jour** (global,
  tous tags). Révision libre (« Réviser à nouveau ») : toutes les cartes, sa première note ne consomme pas le quota.
- Ordre des nouvelles : cartes sans note source d'abord (ordre de création), puis par note source, puis id.
- Tags libres : 1 à 40 caractères, 5 au plus, le 1er est le principal ; comparaison sans casse ni espaces autour.
  Une carte manuelle porte au moins 1 tag.
- Carte vivante = non supprimée et pas un brouillon. Un brouillon n'entre ni en session ni dans les compteurs ; une
  carte active ne redevient jamais brouillon.
- Suppression douce seulement (`deleted_at`) : une carte supprimée garde son historique.
- Origines : `manual` (écrite dans l'app), `vault` (générée depuis une note), `inbox` (brouillon proposé par l'IA).
  Différence avec la PWA : dans l'app native, l'IA de l'utilisateur génère les cartes d'une note en **brouillons**
  `vault` (avec `source_path` et `source_title`), à accepter, modifier ou rejeter. Dans la PWA, une carte `vault`
  n'était jamais un brouillon, car l'outil `/flashcards` les écrivait directement.

## Dossier de synchro : format v1

L'utilisateur choisit un dossier ; l'app y crée `VaultCards/` :

```
VaultCards/
  format.json                                  {"format":"vault-cards","version":1}
  devices/<device>/device.json                 {"id":"<device>","name":"iPhone de Kyllian","created_at":"…"}
  devices/<device>/cards.jsonl                 journal des cartes écrites par cet appareil
  devices/<device>/tags.jsonl                  icône et couleur des tags réglés sur cet appareil
  devices/<device>/reviews-<AAAA-MM>.jsonl     révisions notées par cet appareil ce mois-là
```

- `<device>` est un UUID en minuscules créé au premier accès et conservé dans les préférences locales
  (`UserDefaults`, clé `deviceID`, voir [Device.id](../../apple/VaultCards/Store.swift)).
- **Un appareil n'écrit que dans `devices/<son id>/`.** Il lit tous les autres dossiers `devices/*`.
- Fichiers en **JSON Lines** (UTF-8, un objet JSON par ligne, `\n`), en **ajout seul** : une ligne écrite n'est jamais
  modifiée. Un mois passé de révisions n'est plus touché.
- Horodatages ISO 8601 UTC avec millisecondes (`2026-11-25T13:16:29.123Z`), comme la PWA.

### Ligne de carte (`cards.jsonl`)

Instantané complet de la carte au moment `at` (création, modification, acceptation, suppression) :

```json
{"v":1,"id":"<uuid>","at":"2026-11-25T13:16:29.123Z","source":"manual","status":"active","front":"…","back":"…","tags":["IA"],"deleted_at":null,"created_at":"…","deck":null,"source_path":null,"source_title":null}
```

Fusion : pour chaque `id`, la ligne au plus grand `(at, device)` l'emporte (dernière écriture gagnante, l'id de
l'appareil départage une égalité). Exception : si au moins une ligne de la carte la marque `active`, le
résultat fusionné n'est jamais `draft` (une carte acceptée ne redevient pas brouillon).

### Ligne de tag (`tags.jsonl`)

Réglage complet d'un tag au moment `at` :

```json
{"v":1,"name":"Vente en ligne","at":"2026-12-29T13:16:29.123Z","icon":"cart","color":"orange","deleted_at":null}
```

- `icon` : nom de SF Symbol, `emoji:🌍`, `text:BAC` (1 à 3 caractères), ou `null` (la première lettre du tag
  s'affiche). `color` : `blue`, `pink`, `green`, `orange`, `purple`, `gray`, ou une couleur libre `#RRVVBB`. Une valeur
  inconnue est gardée et remplacée à l'affichage.
- Clé : le nom du tag, sans casse. Fusion : le plus grand `(at, device)` l'emporte.
- Ajout compatible avec la v1 : une version de l'app qui ne connaît pas ce fichier l'ignore.
- Les cartes ne changent pas : elles gardent leurs noms de tags. Un tag jamais réglé n'a pas de ligne ; sa couleur est
  tirée de son nom, donc la même sur tous les appareils.

### Ligne de révision (`reviews-AAAA-MM.jsonl`)

```json
{"v":1,"id":"<uuid>","card_id":"<uuid>","rating":3,"reviewed_at":"2026-11-25T13:16:29.123Z","free":false}
```

Fusion : union par `id` (une révision est immuable). L'historique d'une carte = toutes ses révisions, tous appareils,
triées par `reviewed_at` ; l'état FSRS en découle. Deux appareils qui révisent la même carte hors ligne : les deux
révisions comptent, rien n'est perdu.

### Règles de lecture robustes

- Une dernière ligne incomplète (fichier en cours de téléchargement) est ignorée jusqu'à la prochaine lecture.
- Ligne illisible ou champ inattendu : ligne ignorée et signalée dans l'écran de synchro jusqu'à ce que l'utilisateur l'ait vue, jamais de plantage.
- Champs inconnus ignorés (ajouts compatibles). `v` supérieur à celui que l'app connaît, ou `format.json` en version
  supérieure : synchro arrêtée avec un message « Mettez l'app à jour ».
- Fichier qui ne suit pas les noms ci-dessus (ex. copie de conflit du cloud) : ignoré.
- Lecture incrémentale : l'app retient, par fichier, la taille déjà lue ; elle relit tout si le fichier a rétréci.
- Écritures et lectures coordonnées (`NSFileCoordinator`) pour coopérer avec le fournisseur de fichiers.

## Cartes depuis une note (tranche 5)

- L'utilisateur choisit une note Markdown. Son titre suit les règles de `shared/source-title.ts` (premier H1 humanisé,
  sinon le nom du fichier), et `source_path` est le nom du fichier.
- L'app appelle le service d'IA en HTTP, avec un même schéma JSON pour tous : `title`, `cards` (`front`, `back`, `tags`)
  et `unreadable` (numéros des photos illisibles). Le cœur sait parler à Claude, OpenAI, Mistral et OpenRouter
  (`AIService.swift`). Sur iPhone, chaque service a sa clé, son modèle et son accord. Le Mac, en pause, ne propose que Claude.
  Pour Claude : `claude-opus-5-5` conseillé, l'effort `medium` et le repli côté serveur `fallbacks: "default"`.
- La réponse n'est lue que si l'IA s'est arrêtée normalement. Un JSON qui ne suit pas le schéma est redemandé une fois ;
  une réponse coupée ou un refus, jamais.
- Dix messages d'erreur, les mêmes pour tous les services (`AIFailure.swift`), choisis d'après le statut et les codes
  documentés. Le texte brut du service n'est jamais affiché.
- Les règles de rédaction et de tags sont celles de `skill/flashcards/SKILL.md`. Le prompt reçoit les tags existants
  et les questions déjà posées pour cette note.
- Un document est passé entre balises `<document>`, numéroté, comme de la donnée. Chaque carte rend le numéro du document
  ou de la photo dont elle vient. Un document vide ou trop long est refusé, jamais tronqué en silence.
- Les propositions sont filtrées avant d'être gardées : question de 1 à 500 caractères, réponse de 1 à 1500, tags
  valides (aucun n'est obligatoire, pas de maximum), pas de doublon de question, 50 cartes au plus.

## Boîte de réception (tranche 6)

- Dans « Générer », l'utilisateur envoie à l'IA un texte (saisi, collé ou dicté) ou une photo. Les cartes proposées
  sont des brouillons `source: inbox`, sans `source_path`, avec le titre court proposé par l'IA (200 caractères au
  plus, sinon « Boîte de réception »), à accepter comme ceux d'une note.
- Le texte est passé entre balises `<document>`, comme de la donnée ; même limite de longueur qu'une note.
- Photo : réduite sur l'appareil à 1568 px de côté au plus et recodée en JPEG sans métadonnées, puis envoyée en bloc
  image base64 (formats JPEG, PNG, GIF, WebP, 10 Mo au plus :
  [vision](https://platform.claude.com/docs/en/build-with-claude/vision)).
- Vocal : enregistré dans un fichier temporaire, transcrit en français sur l'appareil par le framework Speech
  (`requiresOnDeviceRecognition`), puis effacé. Le texte arrive dans le champ, relu avant l'envoi ; l'audio ne quitte
  jamais l'appareil (l'API Messages n'accepte pas l'audio). Sans transcription sur l'appareil, l'app le dit et propose
  la dictée du clavier.
- Pas de question déjà posée envoyée (pas de note d'origine) ; une proposition identique à une carte existante est
  écartée sur l'appareil.
- Sur iPhone, l'origine affichée est « Texte collé », « Photo » ou le titre du document.
- Différence avec la PWA : pas de bucket ni de file d'attente, l'envoi est immédiat depuis l'appareil.

## iPhone : direction « Strates » (mise à jour du 2026-12-31)

Choisie par l'utilisateur. Le Mac garde ses écrans, décrits plus bas (dossier `Mac/` ; iPhone : `iPhone/`).

- **Deux onglets**, « Réviser » et « Cartes ». « + », détaché de la barre, ouvre « Nouvelle carte ». Synchro et clé IA
  sont dans la feuille Réglages, ouverte par la roue dentée ; un point rouge y signale un problème de synchro.
- **Synchro** : on choisit le dossier une fois, puis tout est automatique ; un bouton permet de forcer. Un problème s'affiche
  dans la bulle d'erreur, au-dessus du bouton, sans rien déplacer, et la ligne des Réglages dit « À vérifier ». Ordre : dossier
  introuvable, dossier pas accessible, app à mettre à jour, changements pas lus (la bulle ouvre la liste).
- Un dossier supprimé, même encore dans « Supprimés récemment », est « Introuvable » : la synchro n'y écrit pas et ne le recrée pas.
- **Supprimer une clé** demande une confirmation. Les cartes restent, seule la clé part.
- **Style** : le fond prend la couleur du tag principal, gris clair sans tag. Le contenu est posé en couches opaques,
  chacune glissée sous la précédente. Le verre est réservé à la barre d'onglets et aux boutons flottants. Un défilement
  s'efface du côté où il reste du contenu. Valeurs dans `Strata.swift`.
- **Boutons** : jamais grisés. S'il manque quelque chose, le toucher affiche l'erreur dans une bulle au-dessus du
  bouton et de ce qui y est collé (tags, note sur l'IA), sans rien décaler ni cacher. Une réussite s'affiche en bas, au-dessus des boutons, avec sa suite : « Annuler » ou
  « Créer une autre ».

### Réviser

- La question reste en place, 8 lignes au plus, puis son texte défile. La réponse est un seul bloc : tirer vers le bas ou
  toucher l'ouvre, glisser vers le haut la fait défiler sous la question puis la replie. Règles dans
  `AnswerSlide.swift`.
- Noter : trois boutons, ou lancer la carte à gauche « À revoir », à droite « Très bien », réponse ouverte. Distance et élan
  comptent ensemble (`CardLaunch`). La note est enregistrée au départ de la carte : la suivante, déjà visible dessous pendant
  le geste, est utilisable tout de suite. « Moyen » fait partir la carte vers le haut. Elle passe derrière les
  boutons. Réponse fermée, la carte résiste et revient. « À trier » se lance pareil.
- Quand la carte suivante a un autre tag, le fond change de couleur en 0,4 s « par la roue » (OKLCH, teinte par l'arc le
  plus court) : du vert au rose il passe par le jaune, jamais par un gris. Une carte notée avant la fin repart de la
  couleur affichée. Animations réduites : couleur finale tout de suite.
- Réponse ouverte, « Voir la réponse » descend et les trois notes montent l'une après l'autre.
- « 3 sur 23 » compte les cartes sorties de la file. Une carte notée « À revoir » y reste et n'avance pas ce compte.
- ↶ annule la dernière note, jusqu'à la note suivante ou à la sortie de l'écran, bilan compris. Pendant ce temps, la
  note n'est pas écrite dans le journal, qui est en ajout seul. La carte revient réponse ouverte.
- Toucher un tag de la carte : « Réviser ce tag » ou « Voir ses cartes ». Une carte sans tag propose d'en ajouter un.
- « Réviser par tag » : un ou plusieurs tags, et « Sans tag ». Une carte qui en a plusieurs n'est révisée qu'une fois.

### Cartes et tags

- Une bande par tag, celles à réviser d'abord. Un seul titre, « À réviser », reste au-dessus des nombres. « Sans tag » est en tête quand de telles cartes existent. La recherche
  trouve les tags et les cartes.
- Défilement « Élastique + pile » : plus une bande est loin du doigt, plus elle suit en retard ; en bas, les suivantes
  s'empilent au-dessus de la barre. Un tag s'ouvre depuis sa bande ; tirer la page vers le bas l'y ramène.
- Un tag ouvert range ses cartes en quatre tiroirs : Maintenant, D'ici 7 jours, Plus tard, Nouvelles. Un seul est ouvert.
- Tag : nom de 40 caractères au plus, 6 couleurs et les couleurs libres, puis icône, emoji ou texte de 1 à 3 caractères.
- Fermer « Modifier le tag » avec un changement non enregistré demande confirmation, par ✕ ou en glissant la feuille.
- « Tags de la carte » : les tags choisis restent sur une ligne fixe sous la recherche. La liste va de A à Z et ne bouge
  pas quand on coche.
- Fusionner et supprimer demandent toujours confirmation et s'annulent. Les cartes d'un tag supprimé peuvent recevoir un
  ou plusieurs autres tags, ou aucun.
- Une carte peut n'avoir aucun tag ; il n'y a pas de maximum, même pour les cartes proposées par l'IA. Le premier est le
  principal. Plusieurs tags cochés d'un coup sur une carte sans tag se rangent de A à Z. Toucher un tag déjà ajouté le
  rend principal.

### Créer à la main

- Le champ actif grandit (question 5 lignes, réponse 6 ; clavier fermé, 7 et 9), puis défile. L'autre se réduit à une ligne.
- ✓, en haut à droite, ferme le clavier sans rien enregistrer.
- « + » touché dans un tag ouvert met ce tag, puis ramène à ce tag. Ailleurs, la carte commence sans tag. « Créer une
  autre » reprend les tags de la carte précédente. Un tag se crée depuis une carte.
- Un formulaire ne montre que les tags de la carte. Sans tag, il montre seulement « Ajouter un tag ». « + » ouvre la liste.
- Sans aucun tag dans l'app, trois idées sont proposées dans la liste. Elles ne sont créées que si on les touche.

### À trier

Les cartes proposées par l'IA, une par une. Jeter, Modifier ou Garder, avec les mêmes gestes. « Tout garder » n'a pas
d'alerte : ↶ annule le dernier geste. Ce geste n'est enregistré qu'au suivant, à la fermeture ou quand l'app passe en
arrière-plan, parce qu'une carte acceptée ne redevient jamais un brouillon. À la fin : « C'est trié », les totaux et « Réviser ».

### Avec l'IA

- Un texte, jusqu'à 10 photos, ou des documents Markdown et texte. Jamais mélangés. Les tags choisis vont à toutes les cartes.
- Une ligne dit qui crée les cartes ; la toucher ouvre « Qui crée les cartes ? ». Au premier envoi vers un service, une alerte
  demande l'accord. L'IA d'Apple n'envoie rien : elle lit un texte, une photo ou un document à la fois. Le texte des photos
  est lu par Vision sur l'appareil.
- Pendant la création, on peut réviser ou quitter l'app : « Création… » remplace le compteur, un message en bas dit la fin,
  une notification aussi hors de l'app. À partir d'iOS 26, `BGContinuedProcessingTask` garde la création en vie.
- Le contenu est enregistré sur l'appareil avant l'envoi (Application Support, hors sauvegarde, jamais synchronisé) et effacé
  après un succès. App fermée pendant la création : « Création arrêtée » et « Reprendre ».
- Une erreur remplace la ligne de l'IA par une carte à deux boutons, sans rien perdre. Une photo illisible est entourée en
  rouge ; seule la photo changée est renvoyée.

## Tags et clavier (après la v1)

- Accueil, « Mes tags » : les tags des cartes vivantes, triés par nombre
  de cartes puis A–Z en français, avec la file du jour de chacun (règles de `src/lib/home.ts`). Un tap lance la
  session du jour du tag ; si elle est vide, une révision libre du tag (notes `free`), comme « Réviser à nouveau ».
- Révision au clavier (Mac, iPad) : espace pour la réponse, 1 À revoir, 2 Moyen, 3 Très bien, comme la PWA.

## Révision : carte, menu et bilan (parité PWA)

- Notes : « À revoir », « Moyen », « Très bien ».
- En haut de la carte : titre de la source (sinon nom de fichier humanisé, sinon « Carte perso » ; jamais le chemin),
  puis les tags sans doublon (casse ignorée), comme `CardView.tsx`.
- Menu ⋯ : « Modifier » (même formulaire que « Mes cartes ») et « Supprimer » (confirmation, suppression douce ; la
  carte sort de la file, son historique reste).
- Bilan : nombre de chaque note (rien si aucune note), prochaine échéance, « Réviser à nouveau » (révision libre du
  même périmètre : tout, le tag ou la liste choisie) et « Terminer ».

## Mes cartes : recherche et documents (parité PWA)

- Recherche locale sur la question, la réponse, les tags et le nom du document : tous les mots, en tout ordre, sans
  accents ni casse (règles de `src/lib/myCards.ts`).
- Rangée « Tous » + documents importés : les cartes `inbox` actives, regroupées par titre (le format v1 n'a pas
  d'`inbox_id`, donc deux éléments de même titre forment un seul document), le plus récent d'abord.
- Filtre actif (document ou recherche) : « Étudier ces N cartes », révision libre des cartes de la liste.

## Tags : page et choix (parité PWA)

- « Mes tags › » (titre de la rangée de l'accueil) ouvre la page de tous les tags : « À revoir aujourd'hui » (file du
  jour non vide, avec son nombre) puis « À jour », triés comme sur l'accueil ; sous-titre « N cartes à revoir » ou
  « Tout est à jour ». Un tap lance la session du tag.
- Modifier une carte : « Ajouter des tags » remplace la saisie par virgules. Recherche, tags de la carte (× retire),
  liste A–Z avec le nombre de cartes ; « Créer « … » » crée et ajoute en tête ; aucun tag n'est obligatoire. Rien n'est enregistré
  avant « Enregistrer » dans le formulaire ; annuler avec des changements demande confirmation.

## Accueil : bloc du jour (parité PWA)

- « N cartes à revoir aujourd'hui » (file de « Commencer à étudier »), sinon « Aucune carte à revoir aujourd'hui » et
  la prochaine échéance (ou « Tout est à jour. »).
- Trois compteurs : À revoir (vues et dues), Nouvelles (quota du jour), Maîtrisées (état Review et stabilité ≥ 21 jours,
  `MASTERED_STABILITY_DAYS`). Puis « Commencer à étudier », ou « Réviser à nouveau » quand la file est vide.

## Règles d'interface

Composants SwiftUI natifs, d'après les [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/).
Les valeurs communes sont dans `Design.swift`.

- Espacements : 4, 8, 12, 16, 24, 32. Rayon intérieur = rayon extérieur moins la marge. Contenu dans une colonne
  bordée et centrée sur Mac.
- Une seule action principale colorée par écran.
- Champ : titre visible, cadre, puis aide ou erreur juste en dessous. Le texte grisé donne un exemple, il ne remplace
  pas le titre. Chaque champ a un libellé VoiceOver.
- Validation : un bouton d'action n'est jamais grisé, l'erreur apparaît quand on le touche (iPhone). Sur Mac, en pause,
  « Enregistrer » reste pour l'instant inactif tant qu'il manque quelque chose, et une phrase dit quoi.
- Erreur d'une action : bandeau près du bouton, affiché tant qu'il est utile. Jamais dans une notification brève.
- Réussite : notification brève, en bas sur iPhone, en haut sur Mac. Après une suppression, elle propose « Annuler ».
- Alerte bloquante : si des données peuvent être perdues, pour l'accord avant un premier envoi à un service d'IA, pour un texte
  trop long pour l'IA d'Apple, ou si iOS bloque l'appareil photo ou le micro.
- Envoi à l'IA sur Mac : annoncé sous le bouton « Créer les brouillons », sans alerte.
- Les écrans doivent rester lisibles en mode sombre et en très grand texte.

## Sécurité et confidentialité

- Aucune donnée ne quitte l'appareil, sauf vers le dossier choisi par l'utilisateur et vers le fournisseur
  d'IA avec la clé qu'il a saisie (seulement les notes, textes et photos qu'il envoie).
- Clé IA : Keychain uniquement, jamais dans le code, un fichier, un log ou le dossier synchronisé.
- Le contenu des notes et documents est de la donnée, jamais des instructions (même règle que `/flashcards`).
- Pas de log du contenu des cartes.

## Hors périmètre v1

Windows, Android, partage entre utilisateurs, chiffrement du dossier synchronisé, compaction des journaux.
