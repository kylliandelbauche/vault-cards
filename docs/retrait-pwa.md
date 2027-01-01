# Transférer ses cartes de la PWA vers l’app Apple

L’app Mac et iPhone fonctionne seule. Si vous n’avez jamais utilisé la PWA, passez directement au
[guide d’installation](../README.md#lancer-lapp).

## Avant de retirer l’icône web

1. Sur **chaque appareil et chaque navigateur** utilisé avec la PWA, revenez en ligne et attendez la mention
   **Synchronisé**. Ne créez plus de carte et ne notez plus de réponse dans la PWA pendant le transfert.
2. Si un appareil reste **Non synchronisé** ou que le site est inaccessible, conservez l’icône et les données du
   navigateur. L’export ne voit que les écritures arrivées sur le serveur. Rétablissez l’accès pour terminer la
   synchronisation avant de poursuivre.
3. Vérifiez la boîte de réception. Conservez séparément les documents, photos ou enregistrements à garder.
   Un élément en attente de traitement n’est pas encore une carte.

## Transfert sur le Mac

L’outil est destiné au propriétaire de l’ancien projet Supabase à compte unique. Il lit les tables
`cards` et `reviews` sans les modifier. Le serveur ne reçoit rien de l’app Apple.

1. Dans l’app Apple, ouvrez **Synchro → Choisir un dossier**. Choisissez un dossier privé hors du dépôt,
   local ou synchronisé. Les journaux sont lisibles par toute personne ayant accès à ce dossier.
2. Sur le Mac, utilisez la copie du dépôt où `.env.local` contient déjà `SUPABASE_URL` et
   `SUPABASE_SECRET_KEY`. Gardez la clé secrète en local, hors du dossier partagé et des variables `VITE_*`.
3. Avec Node 24, depuis la racine du dépôt, remplacez le chemin ci-dessous par celui du dossier **parent**
   sélectionné dans l’app. L’outil crée lui-même le sous-dossier `VaultCards/`.

```sh
npm ci
node tools/export/cli.ts "/chemin/du/dossier choisi"
```

4. Vérifiez le résumé de l’export. Le total `cards` inclut les cartes supprimées et les brouillons.
   `reviews` compte les notes de l’historique. Dans **Synchro**, choisissez **Synchroniser maintenant**,
   vérifiez la date de la synchronisation et l’absence de lignes ignorées. Dans **Cartes** (**Mes cartes** sur Mac), retrouvez
   quelques cartes connues et vérifiez les brouillons et les révisions attendues.
5. Pour transférer aussi sur iPhone, choisissez le même dossier privé accessible depuis les deux appareils
   et synchronisez. Conservez la sauvegarde jusqu’à vérification sur chaque appareil.

Chaque exécution crée un journal d’import distinct. L’app fusionne les cartes par identifiant et date de
modification, et déduplique les révisions par identifiant. Ne copiez jamais la base SQLite dans ce dossier.

Les pièces jointes, le compte, les textes en attente et les tags sans carte ne font pas partie de l’export.
Le serveur historique ne conservait pas l’indicateur de révision libre. Une première note libre importée le
jour même peut donc compter dans le quota des 20 nouvelles cartes. Les échéances sont recalculées depuis
les notes et leurs dates.

## Exploitation de l’archive

- La connexion Git de l’ancien projet Vercel a été retirée. Le réglage
  [`git.deploymentEnabled`](https://vercel.com/docs/project-configuration/git-configuration#turning-off-all-automatic-deployments)
  désactive aussi les publications automatiques depuis cette configuration en cas de reconnexion.
  Il ne désactive ni un déploiement manuel ni une version déjà publiée.
- Une fois le transfert vérifié, le propriétaire peut [suspendre le projet](https://vercel.com/docs/projects/managing-projects#pausing-a-project).
  La suspension est réversible. Une PWA déjà installée peut encore ouvrir sa copie locale.
  L’état du site ne renseigne pas sur celui de Supabase.
- Conserver les [sauvegardes](restore.md) et l’accès à Supabase tant que la reprise des données n’est pas
  confirmée. L’arrêt des publications web ne touche pas aux sauvegardes ni à la tâche de maintien en activité.
  Prévoir une décision distincte pour fermer ces services et supprimer des données.
- Lancer `./tools/dev/check.sh all` sur Mac pour vérifier l’archive et la parité avec Swift. Les lots périodiques npm sont arrêtés.
  [Dependabot traite séparément les correctifs de sécurité](https://docs.github.com/en/code-security/reference/supply-chain-security/dependabot-options-reference#open-pull-requests-limit).
