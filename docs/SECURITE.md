# Audit de sécurité (21/12, lecture du code, rien testé sur appareil)

Périmètre lu : manifeste Android, `MainActivity` (pont `OvalApp`, liens), `Pin`, `Tunnel`, `Updater`, côté Mac `RemoteServer*` (écoute, appairage, téléchargements, envois de fichiers). **Pas lu** : `Certificate.swift` (création de l'autorité et stockage de la clé du Mac), la mise à jour de l'appli Mac, `Notifs` / `Agenda` (ce qui part vers le téléphone).

## Corrigé le 21/12
- **Important** : `MainActivity` est ouverte à toute appli du téléphone, et l'extra `url` (outil de développement) chargeait n'importe quelle adresse dans la WebView, qui reçoit le pont `OvalApp` (mise à jour, oublier le Mac, réglages…). Maintenant l'extra n'est suivi que sur l'émulateur et seulement vers `10.0.2.2` / `127.0.0.1` (`devPage()`).

- **21/12 (Android 195)** : point 5 fait (un seul envoi entrant à la fois, `429` sinon) ; points 3 et 4 : déjà couverts en partie (8 connexions en attente au plus, 10 s pour s'identifier, 5 essais de code au total), pas de limite par adresse ; point 6 fait : les extras `demo`, `guide`, `nudgeY` ne marchent plus que sur l'émulateur (comme `url`).

- **Point 2 jugé suffisant (21/12)** : le lien préremplit l'adresse et le code dans le formulaire, qui les affiche ; rien ne part tant qu'on ne touche pas « Connecter ». **Point 1 fait (21/12, Android 211)** : adresse tapée à la main, le téléphone joint d'abord le Mac sans rien envoyer, montre son empreinte (4 groupes de 4 caractères) et demande « C'est bien ton Mac ? » ; la même empreinte est écrite dans la fenêtre « Téléphone » du Mac. Le code n'est envoyé qu'après le « oui ». Avec le QR code, l'empreinte est déjà dans le lien : aucune question. Pas essayé de bout en bout sur un Mac neuf.

## Bon
- Lien chiffré (TLS) avec empreinte du Mac retenue (`Pin`) ; jetons de 32 octets tirés au hasard, seul le hachage SHA-256 est gardé sur le Mac ; code d'appairage à 6 chiffres, une fois, 10 min, 5 essais ; 5 téléphones au plus ; messages refusés avant `auth` / `pair`.
- Pages, pochettes, icônes et fichiers servis d'une liste fermée, jeton exigé (aucun chemin du disque lu) ; nom des fichiers reçus nettoyé (`safeName`) ; taille limitée (1 Go) et jamais plus d'octets que annoncé ; messages WebSocket limités à 1 Mo.
- Android : `allowBackup=false`, pas de trafic en clair sauf vers `127.0.0.1`, le relais n'écoute que la boucle locale, `exported` limité au nécessaire (les deux services exportés exigent la permission système de liaison), mises à jour acceptées seulement si signées par la même clé (Android le garantit).

## À décider / à corriger (par ordre d'importance)
1. **Première connexion sans QR code** (adresse tapée à la main) : l'empreinte du Mac est retenue à la première fois sans vérification (« confiance au premier usage »). Un appareil du même Wi-Fi qui se fait passer pour le Mac pourrait recevoir le code. Proposition : afficher l'empreinte (quelques mots) sur le téléphone et sur le Mac, ou exiger le QR code.
2. **Lien `island://?host=&pin=&key=`** : n'importe quel site ou appli peut préremplir l'adresse, le code et l'empreinte (il faut quand même toucher « Connecter »). Proposition : afficher « Se connecter à <nom ou adresse> ? » en clair avant de se connecter, comme le font les apps d'appairage.
3. **Quiconque est sur le même Wi-Fi** (café, hôtel) joint les ports 8765-8767 dès qu'un téléphone est appairé : il peut brûler les 5 essais du code (empêcher d'appairer), ouvrir des connexions qui attendent, télécharger l'APK et le certificat (publics). Il ne peut rien faire sans jeton. Propositions : compter les essais par adresse, limiter les connexions non authentifiées, n'écouter qu'à la demande (déjà vrai sans téléphone appairé).
4. **Pas de blocage après échecs de `auth`** : un jeton de 256 bits ne se devine pas ; sans importance pratique.
5. **Envois de fichiers** : plusieurs envois en même temps possibles par un téléphone appairé (disque saturable) ; le dossier Téléchargements reçoit sans avertir. Proposition : un seul envoi à la fois.
6. **Extras de test restants** (`demo`, `guide`, `nudge…`) : bénins (affichent une fausse démo, guident dans les réglages) ; les retirer de la version publique.
7. **Jeton dans l'adresse** (`?k=`) des pochettes et fichiers : reste dans le TLS et dans le relais local, pas dans des journaux ; un en-tête serait plus propre.
8. **Clé de signature Android** : sur le Mac seulement, mot de passe dans un fichier à côté (droits 600). À sauvegarder (voir `PERMISSIONS.md`).
