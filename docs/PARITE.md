# Apple Music et Deezer, Mac et Android (relevé du 17/12/2026, 1.2.83)

« Code » : le chemin existe et a été relu. « Catalogue » : en plus, la requête a été jouée contre la vraie API.
Rien n'a été lancé dans les apps de musique d'Andy pour faire ce relevé : la colonne « à essayer » dit quoi regarder en vrai.

| Fonction | Mac · Apple Music | Mac · Deezer | Android · Apple Music | Android · Deezer |
|---|---|---|---|---|
| Lecture / pause, suivant, précédent, barre | AppleScript + macOS | macOS + pilote | lecteur Android | lecteur Android |
| Favori | oui | oui (bouton de Deezer) | si Apple publie la note « cœur » | si Deezer la publie |
| Mélange, répétition | oui, état lu | oui, état lu | oui, **état supposé** (Android ne le donne pas) | oui, **état supposé** |
| Qualité | Lossless / Hi-Res / Atmos | HiFi ou débit | codec publié par Apple | HiFi lu sur l'écran de Deezer |
| Pochette, album, artiste | oui | oui | oui | oui |
| File : voir, jouer un titre | oui | oui (pilote) | oui | oui |
| File : ajouter, en premier, en dernier, déplacer, retirer | oui | oui (pilote) | oui (commandes d'Apple) | oui, **ordre tenu par Mirror** |
| File : vider | oui | oui (Deezer peut re-remplir) | oui | **la liste se vide, mais Deezer joue ensuite sa propre suite** |
| Recherche : titres, albums | oui (catalogue) | oui (catalogue) | oui (catalogue) | oui (catalogue) |
| Recherche : playlists | **impossible** (pas de recherche ouverte chez Apple) | oui (catalogue) | **impossible** | oui (catalogue) |
| Lancer un album depuis la recherche | piste 1 | piste 1 | piste 1 | piste 1 |
| Lancer l'album depuis un titre, « Précédemment » | part de ce titre | part de ce titre | part de ce titre (**corrigé en 1.2.83**) | part de ce titre (**corrigé en 1.2.83**, saut après ouverture) |
| Lancer le mix | titre + titres de l'artiste | mix de Deezer | titre + titres de l'artiste | titre, Deezer compose la suite |
| Historique « Précédemment » | oui | oui | oui | oui |
| Volume | oui | oui | oui | oui |
| Passer d'un appareil à l'autre, au même endroit | oui | oui | oui | oui |

## Corrigé pendant le relevé
- Android : « Lancer l'album » depuis un titre partait de la piste 1 (Apple Music et Deezer).
- Android, Deezer : un titre de la file introuvable au catalogue lançait le premier résultat, parfois une autre chanson.
- Mac : un titre de « Précédemment » introuvable lançait le premier résultat de la recherche.

## Pas testable seul (à essayer en vrai)
1. Téléphone, Apple Music : album avec 10 titres, « Précédemment » → toucher le titre 6 → il joue, puis le 7.
2. Téléphone, Deezer : pareil ; Deezer ouvre l'album puis Mirror saute au titre 6 (une seconde de piste 1 est possible).
3. Téléphone, Deezer : déplacer un titre en premier, laisser le morceau finir → c'est bien lui qui suit.
4. Favori, mélange, répétition sur le téléphone, dans les deux apps.
5. Playlists Deezer depuis la recherche, Mac et téléphone (jamais lancées en vrai).
