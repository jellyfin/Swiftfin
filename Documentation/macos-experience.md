# Proposition Swiftfin pour Mac

## Point de départ

Le projet Xcode définit deux apps, iOS et tvOS. Dans la cible iOS de ce checkout, Mac Catalyst et la distribution « Designed for iPhone/iPad » sont désactivés. Le comportement observé dans l’app utilisée sur Mac peut donc dépendre d’un autre build ou d’un autre mode de distribution.

La navigation partagée repose sur [MainTabView](../Shared/Coordinators/Tabs/MainTabView.swift) et sur des présentations modales dans [NavigationInjectionView](../Shared/Coordinators/Navigation/NavigationInjectionView.swift). Le [conteneur de lecture](../Shared/Views/VideoPlayer/Container/VideoPlayer+Container.swift) est un pont entre SwiftUI et UIKit qui gère notamment les zones sûres, la géométrie des commandes et les panneaux de lecture. Le [double-toucher iOS](../Swiftfin/Views/VideoPlayer/Gestures/VideoPlayerContainerView+TapGesture.swift) déclenche une action configurable. Le code confirme ces dépendances, mais le chevauchement de la sidebar dans le build Mac rapporté reste à reproduire sur ce build précis.

## Parcours et proposition

| Écran ou parcours | Proposition sur Mac | Dans le prototype |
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

## Essayer la proposition

Depuis la racine du dépôt, sur macOS 26 ou ultérieur, avec Xcode 26 ou ultérieur :

```sh
./Tools/macOSPrototype/run.sh
```

Le script compile une app macOS indépendante, la signe localement et l’ouvre. Le premier lancement de la compilation récupère le SDK Swift de Jellyfin et ses dépendances. L’option `--build-only` produit et vérifie le paquet sans l’ouvrir.

1. Lire l’extrait d’**Orbital**, déplacer la souris, puis double-cliquer dans l’image. Utiliser **Échap** pour revenir. La sidebar reste dans la fenêtre du catalogue, avec sa sélection.
2. Essayer **Espace**, **←** et **→** dans le lecteur. Ouvrir **Séries → Latitude Nord** pour explorer les épisodes, puis rechercher un titre dans la barre d’outils.
3. Utiliser **⌘O** pour lire un fichier local ou le menu de compte pour connecter un serveur Jellyfin.

Les médias de démonstration sont des extraits muets de 24 secondes réalisés à partir des illustrations du prototype. Le catalogue connecté réutilise le SDK Jellyfin du dépôt. Le trousseau conserve le jeton de session. La lecture demande une source compatible avec AVPlayer ou un flux HLS fourni par le serveur. Le lecteur reprend la position enregistrée, transmet le début, la progression et l’arrêt à Jellyfin, puis actualise le catalogue.

Vérifié sur macOS 27.2 avec Xcode 27.2 et sur un serveur Jellyfin 12.4.0 accessible par Tailscale. L’app a chargé les bibliothèques, les reprises, « À suivre », les visuels de la fiche et de la distribution. Elle a ouvert une saison et lu un film MKV en HLS ainsi qu’un épisode. Sur le film, les tests ont couvert le changement audio, la lecture avec une piste PGS sélectionnée, le saut de chapitre, l’entrée en plein écran par double-clic et la sortie avec Échap. Avec un serveur simulé, l’app a restauré la session après relance, repris à la position enregistrée et transmis la progression et l’arrêt pour la version choisie sur la fiche. À la fermeture du lecteur, la fiche et sa barre latérale sont restées ouvertes.

## Intégration dans Swiftfin

Créer une cible macOS dédiée, puis extraire les parties de modèle et d’orchestration utilisables sans UIKit. Les candidats sont la session Jellyfin, les requêtes de catalogue, la résolution des sources, les profils de lecture et les événements de progression. Garder un point d’entrée SwiftUI spécifique à chaque plateforme.

Pour une version installable, raccorder les écrans aux sessions, préférences et mécanismes de lecture de Swiftfin. La parité MPV, la file, l’image dans l’image et les commandes multimédias système restent à traiter. [Commandes multimédias système](https://developer.apple.com/documentation/mediaplayer/handling-external-player-events-notifications)
