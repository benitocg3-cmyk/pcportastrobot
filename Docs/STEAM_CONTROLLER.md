# Steam Controller (2026)

Le profil concerne la nouvelle Steam Controller de 2026 (Triton), avec deux sticks,
deux pavés tactiles et quatre boutons arrière. Il est disponible dans les interfaces
Windows, Linux et l'ancien lanceur Windows. Les anciens profils gardent leurs indices.

## Utilisation native

1. Utiliser un moteur reconstruit avec la série `Source/kyty-hybrid` jusqu'au patch
   `0098-feat-controller-steam-controller-2026-profile.patch`, ainsi que le lanceur
   reconstruit. Les fichiers sources seuls ne mettent pas à jour un `kyty_gpu.dll`
   déjà installé. La version SDL épinglée par le projet est 3.4.16 et contient le
   pilote Triton.
2. Connecter la manette par USB, Bluetooth ou avec son Puck.
3. Dans **Controller > Preferred Controller**, choisir **Steam Controller (2026)**.
   Le mode **Auto** utilise également ces commandes quand la manette est détectée.
4. Activer les commandes de mouvement pour utiliser le gyroscope. Sous Windows,
   l'option est dans **Advanced** ; sous Linux, dans **Controller > Motion Controls**.
   Le profil respecte le choix de désactiver les capteurs et la force de vibration.
5. Si Steam intercepte la manette, désactiver Steam Input pour le raccourci concerné
   ou quitter Steam, puis relancer le jeu.

| Entrée physique | Entrée transmise au jeu |
|---|---|
| Stick gauche / droit | Déplacement / caméra |
| A / B / X / Y | Croix / Rond / Carré / Triangle |
| L1 / R1, L2 / R2, clics des sticks, croix directionnelle | Équivalents PS5 |
| Menu | Options |
| Pavé tactile gauche | Moitié gauche du pavé PS5, premier contact |
| Pavé tactile droit | Moitié droite du pavé PS5, second contact |
| Clic de l'un des pavés | Clic du pavé PS5 |
| R4 / L4 / R5 | A (Croix) / X (Carré) / B (Rond) |
| View / L5 | Inclinaison avec le stick droit si le gyroscope est absent ou désactivé |
| Gyroscope / accéléromètre | Commandes de mouvement du jeu lorsque les capteurs sont activés |

Le réglage existant « Hold / Press View/Back » s'applique aussi à L5. Les liaisons
personnalisées `Pad:` et `Pad=Disabled` prennent la priorité sur les boutons du profil.
Le clic gauche supplémentaire est exposé sous le nom `Misc2` pour les liaisons `Pad:`.
Les deux contacts tactiles restent indépendants lorsqu'on utilise les pavés ensemble.

La vibration utilise la sortie rumble de SDL, avec le réglage de force du lanceur.
Le profil ne convertit pas les effets audio, les vibrations HD ni les gâchettes
adaptatives de la DualSense. Les boutons Steam et Quick Access restent réservés au
système/à Steam. Grip Sense et le toucher capacitif des sticks n'ont pas de liaison
spécifique dans ce profil.

## Alternative Steam Input

Ajouter `AstroHybrid.exe` (ou l'application Linux) comme jeu non-Steam, puis lancer
ce raccourci depuis Steam et choisir le modèle **Gamepad** dans la disposition de
la manette. Valve décrit cette procédure pour les applications non-Steam :
<https://help.steampowered.com/en/faqs/view/33E8-5EDF-24E6-4CFB>.

Le jeu reçoit alors généralement une manette Xbox virtuelle. Choisir **Auto** ou
**Xbox** dans le lanceur. Le profil **Steam Controller (2026)** accepte aussi la
manette virtuelle comme solution de repli lorsqu'aucune Steam Controller native
n'est visible par SDL.

Configurer les boutons arrière et les pavés dans Steam. Pour les passages qui
demandent une inclinaison, utiliser View/Back avec le stick droit. Ce chemin XInput
ne transmet pas les mesures brutes du gyroscope ni les deux contacts tactiles au
jeu ; une configuration Steam de gyroscope vers stick reste une émulation de stick.
Le projet n'installe et ne publie pas de disposition Steam dans le compte utilisateur.

## Vérification

Le patch ajoute la cible CTest `steam_controller_profile` :

```sh
cmake --build <build-kyty> --target steam_controller_profile_tests host_input_tests controller_settings_tests
ctest --test-dir <build-kyty> --output-on-failure -R '^(steam_controller_profile|host_input(_steam_profile|_steam_custom)?|controller_settings)
```

Elle vérifie les identités matérielles, les deux contacts, les coordonnées et le
relâchement des boutons partagés. Les tests de `ControllerDetectorTests` couvrent
la détection, la sauvegarde du profil et les variables de lancement. Aucun de ces
tests ne remplace la validation matérielle des trois connexions, du mouvement et
de la vibration.

Dans les logs du jeu, une manette native doit apparaître dans la famille
`Steam Controller (2026)`, avec ses capacités réelles `rumble` et `motion`.
`ASTROHYBRID_PAD_PREFER=steam` sélectionne cette famille sans passer par le lanceur.
`SDL_JOYSTICK_HIDAPI_STEAM=0` permet de désactiver explicitement le pilote Steam HID.

Validation au 2 décembre 2026 : les interfaces Windows et Avalonia compilent en
Release, les 84 tests du projet Windows passent, ainsi que les 27 contrôles C++ du
profil. L'audit des dépendances du lanceur Windows passe également. Les projets de
tests des services Linux compilent ; leur exécution demande un hôte Linux.

La reconstruction complète du moteur Windows a réussi avec les 98 patches, LLVM
22.1.3 et les intégrations graphiques existantes. Les cinq processus de tests natifs
passent, dont les tests du traitement réel des boutons arrière, de leurs appuis
simultanés, des relâchements, des appuis rapides et des liaisons personnalisées.
Le paquet complet passe le contrôle `GameSetup.IsReleaseLayout = True` et l’audit
des dépendances (11 assemblages, 23 références fournies).

[Compilation complète et résultats](https://github.com/benitocg3-cmyk/pcportastrobot/actions/runs/46941886116).

La validation en jeu avec la manette reste nécessaire avant de proposer la PR au
dépôt d’origine. Les tests ciblés ne valident pas les échanges réels USB,
Bluetooth ou Puck, les capteurs ni les moteurs de vibration.

Référence des identités matérielles :
[table de la version SDL épinglée](https://github.com/libsdl-org/SDL/blob/fa2c02bb6e21974a89ea9824bc53c9932abe5f9c/src/joystick/controller_list.h).

```

Elle vérifie les identités matérielles, les deux contacts, les coordonnées et le
relâchement des boutons partagés. Les tests de `ControllerDetectorTests` couvrent
la détection, la sauvegarde du profil et les variables de lancement. Aucun de ces
tests ne remplace la validation matérielle des trois connexions, du mouvement et
de la vibration.

Dans les logs du jeu, une manette native doit apparaître dans la famille
`Steam Controller (2026)`, avec ses capacités réelles `rumble` et `motion`.
`ASTROHYBRID_PAD_PREFER=steam` sélectionne cette famille sans passer par le lanceur.
`SDL_JOYSTICK_HIDAPI_STEAM=0` permet de désactiver explicitement le pilote Steam HID.

Validation au 2 décembre 2026 : les interfaces Windows et Avalonia compilent en
Release, les 84 tests du projet Windows passent, ainsi que les 27 contrôles C++ du
profil. L'audit des dépendances du lanceur Windows passe également. Les projets de
tests des services Linux compilent ; leur exécution demande un hôte Linux.

La reconstruction complète du moteur Kyty et la validation en jeu avec la manette
restent nécessaires. Les tests C++ ciblés vérifient le traitement des entrées sans
valider les échanges réels USB, Bluetooth ou Puck.

Référence des identités matérielles :
[table de la version SDL épinglée](https://github.com/libsdl-org/SDL/blob/fa2c02bb6e21974a89ea9824bc53c9932abe5f9c/src/joystick/controller_list.h).
