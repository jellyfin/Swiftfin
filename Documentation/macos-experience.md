# Swiftfin pour Mac

## Point de départ

La cible `Swiftfin macOS` du projet Xcode compile l’app native Mac à partir du dossier `Swiftfin macOS`. Elle partage le SDK Jellyfin, la configuration du client, les unités de temps de lecture et l’icône Swiftfin avec le reste du projet. Les cibles iPhone et tvOS gardent leurs vues et leur moteur de lecture.

## Parcours et proposition

| Écran ou parcours | Proposition sur Mac | Dans cette version |
| --- | --- | --- |
| Connexion, choix du serveur et profil | Une feuille attachée à la fenêtre et un menu de compte dans la barre d’outils. Pour des profils enregistrés, garder le choix du serveur et de l’utilisateur au même endroit. Ajouter Quick Connect à cette feuille. | Démonstration prête au lancement, connexion par adresse et identifiants, session restaurée depuis le trousseau et déconnexion. Les adresses IPv4 Tailscale sont prises en charge en HTTP. |
| Accueil | Un titre mis en avant, suivi des reprises et nouveautés. La barre latérale reste stable pendant la navigation. | Reprises, « À suivre » et ajouts récents, avec visuels locaux ou données Jellyfin. |
| Bibliothèques, collections et favoris | Barre latérale native redimensionnable et masquable. Grille adaptative, tri accessible depuis la barre d’outils et actions dans un menu contextuel. | Films, séries et bibliothèques vidéo paginées, affiches ou liste, tri par titre, ajout, année ou note, filtre vu/non vu, ajout et retrait des favoris. |
| Recherche | Champ natif en haut à droite et résultats dans le panneau principal. Une recherche peut ouvrir une fiche tout en conservant la destination de départ. | Oui, sur le catalogue de démo ou sur le serveur. |
| Fiche, saisons et épisodes | Affiche et actions primaires en tête. Permettre de parcourir les épisodes sans quitter la série et garder les informations techniques sous la fiche. | Synopsis, distribution, note, studios, choix de version et informations techniques regroupées par type de piste. Choix de saison et lecture par épisode. |
| Lecteur | Fenêtre autonome. Double-cliquer sur la vidéo bascule le plein écran natif. Volume à gauche, transport au centre, pistes et plein écran à droite, avec la progression sur toute la largeur. Garder les commandes visibles en pause et les révéler au mouvement de la souris. | AVPlayer, raccourcis, vitesse, cadrage, sélection des pistes côté Jellyfin en HLS et synchronisation de la progression. |
| File, chapitres et informations techniques | Proposer un inspecteur à droite du film en mode fenêtré. En plein écran, ouvrir un panneau temporaire par action explicite qui se ferme avec Échap avant de quitter le plein écran. | Sauts de chapitre depuis le menu du lecteur. La file de lecture et son inspecteur restent à intégrer. |
| TV en direct, guide et enregistrements | Une destination « TV en direct » quand le serveur fournit le service. Grille horaire avec en-têtes fixes, détail du programme à droite et programmation dans une feuille. | À intégrer. |
| Édition de médias, images et sous-titres | Actions contextuelles depuis la fiche. Une feuille pour l’éditeur court, un panneau dédié pour la recherche d’images ou de sous-titres. | À intégrer. |
| Réglages, personnalisation et diagnostic | Une vraie fenêtre Réglages accessible avec ⌘,. Regrouper Lecture, Apparence, Comptes et Avancé. Afficher les journaux dans une fenêtre utilitaire quand nécessaire. | Réglages de visibilité des commandes et de durée des sauts. |
| Administration Jellyfin | Fenêtre ou destination séparée réservée aux comptes autorisés, avec une liste et un panneau de détail. Accès depuis le menu de compte. | À intégrer. |

## Choix d’interface

- `NavigationSplitView` sépare les destinations de premier niveau du détail. La recherche et les actions de catalogue sont dans la barre d’outils native. [Barres latérales](https://developer.apple.com/design/human-interface-guidelines/sidebars) · [Barres d’outils](https://developer.apple.com/design/human-interface-guidelines/toolbars)
- Le transport vidéo emploie Liquid Glass au-dessus de l’image. Les fiches, listes et formulaires utilisent les fonds système. [Guide d’adoption de Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)
- Le lecteur bascule sa propre fenêtre avec `NSWindow.toggleFullScreen`. Les commandes réapparaissent au mouvement du pointeur et restent accessibles au clavier. [Plein écran](https://developer.apple.com/design/human-interface-guidelines/going-full-screen) · [Lecture vidéo](https://developer.apple.com/design/human-interface-guidelines/playing-video)

## Compiler et lancer

Avec macOS 26 ou ultérieur, ouvrir `Swiftfin.xcodeproj`, sélectionner le schéma **Swiftfin macOS** et la destination **My Mac**, puis lancer **Run**. La version d’Xcode utilisée par le projet est indiquée dans [la configuration CI](../.github/workflows/ci.yml). Depuis la racine du dépôt, le même schéma peut être lancé en ligne de commande.

```sh
./Tools/macOS/run.sh
```

Le script compile et signe localement `Swiftfin.app`. L’option `--build-only` vérifie le paquet sans l’ouvrir et `--test` exécute les tests du schéma Xcode. L’app Mac stocke son jeton dans le trousseau associé à sa propre identité. En passant de l’ancien prototype à cette cible, il faut se reconnecter une fois.

L’action Test du schéma utilise un hôte isolé du catalogue et du trousseau de la session Jellyfin. La même isolation s’applique à `./Tools/macOS/run.sh --test`.

Au démarrage, Swiftfin tente de restaurer la session sans ouvrir de dialogue système. Si le trousseau demande une autorisation, la fenêtre du catalogue propose de l’accorder ou de passer à la démo. La session enregistrée reste disponible pour la prochaine tentative.

1. Lire l’extrait d’**Orbital**, déplacer la souris, puis double-cliquer dans l’image. Utiliser **Échap** pour revenir. La sidebar reste dans la fenêtre du catalogue, avec sa sélection.
2. Essayer **Espace**, **←** et **→** dans le lecteur. Ouvrir **Séries → Latitude Nord** pour explorer les épisodes, puis rechercher un titre dans la barre d’outils.
3. Utiliser **⌘O** pour lire un fichier local ou le menu de compte pour connecter un serveur Jellyfin.

Les médias de démonstration sont des extraits muets de 24 secondes réalisés à partir des illustrations du prototype. Le catalogue connecté réutilise le SDK Jellyfin du dépôt. Le trousseau conserve le jeton de session. La lecture demande une source compatible avec AVPlayer ou un flux HLS fourni par le serveur. Le lecteur reprend la position enregistrée, transmet le début, la progression et l’arrêt à Jellyfin, puis actualise le catalogue.

La cible Xcode a été vérifiée sur macOS 27.2 avec Xcode 27.2. Sur un serveur Jellyfin 12.4.0 accessible par Tailscale, elle a chargé les bibliothèques, la bannière, les portraits et les informations du média. La session a été restaurée après relance. Les essais de lecture de la cible Xcode utilisent un serveur simulé. Ils couvrent la reprise, le plein écran par double-clic, la sortie avec Échap et le retour à la fiche. Les essais du prototype sur Jellyfin réel avaient aussi couvert un film MKV en HLS, le changement de piste audio, les sous-titres PGS, un saut de chapitre et un épisode.

## Intégrations restantes

La session et les réglages Mac restent propres à cette cible. La parité MPV, la file, l’image dans l’image et les commandes multimédias système restent à traiter. [Commandes multimédias système](https://developer.apple.com/documentation/mediaplayer/handling-external-player-events-notifications)
