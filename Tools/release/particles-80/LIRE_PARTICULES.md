# Essai : �missions des effets de destruction � 80 %

**�tat de validation : le premier retour en jeu ne constate aucune am�lioration visible.** Les remplacements sont install�s, mais leur chargement et leur effet � l'�cran restent � prouver. Plusieurs effets communs de mort des ennemis et leurs petits carr�s/symboles sont exclus de ce profil. Les tests de g�n�ration ne constituent pas une mesure de FPS ni du nombre r�el de particules affich�es.

Ce compl�ment exp�rimental r�duit de **20 % au maximum** le nombre �mis par certains effets de poussi�re, fum�e et petits d�bris visuels lors des destructions. Les petites �missions de 1 � 4 particules sont conserv�es. Il ne garantit aucun gain de FPS : la simulation des objets, la physique, les collisions et la traduction graphique peuvent aussi limiter le jeu.

Le g�n�rateur lit vos propres fichiers `.jpx` et cr�e des remplacements dans le dossier `mods` pris en charge par AstroHybrid. **Le dump original reste intact.** Aucun fichier du jeu n'est distribu� dans ce paquet. Aucun fichier de physique, objet interactif, dur�e de vie ou shader n'est modifi�. La validation visuelle et en jeu reste � faire ; arr�ter l'essai si un effet utile manque ou si une destruction se comporte diff�remment.

Ce compl�ment ne remplace ni la DLL native ni ses correctifs pr�c�dents. Il ne change aucun r�glage graphique, aucune commande de manette et aucun r�glage Steam. Il ne lance jamais le jeu et ne demande pas les droits administrateur.

## Utilisation

1. Extraire tout le paquet **� c�t� de `AstroHybrid.exe`**, en fusionnant le dossier `Tools`.
2. Lancer `Preparer_particules_80.bat`. Il d�tecte le dump depuis les r�glages du lanceur et affiche le nombre de fichiers et d'�metteurs admissibles. Cette �tape **n'active rien**. Le rapport est dans `Build\particle-profiles\prepared-...\profile.json`.
3. Fermer le jeu, puis lancer `Activer_particules_80.bat`. Un conflit avec un autre mod est refus� avant la copie ; aucun mod existant n'est �cras�. Les empreintes et les r�gles de r�duction sont rev�rifi�es.
4. Lancer le jeu avec la m�thode habituelle et recharger le niveau. Refaire le m�me trajet en bougeant et en cassant les m�mes objets. V�rifier l'aspect des d�bris et le d�roulement des destructions.
5. Pour revenir aux effets d'origine : fermer le jeu puis lancer `Desactiver_particules_80.bat`. Seuls les remplacements install�s par cet outil sont retir�s. Les autres mods restent en place. Si un remplacement a �t� modifi� entre-temps, la suppression est refus�e pour pr�server cette modification.

Garder la m�me r�solution, le m�me DLSS et les m�mes r�glages pour comparer ; repartir d'objets intacts et laisser le niveau finir de charger. Le nombre th�orique d'�missions du rapport n'est pas le nombre de particules simultan�ment visibles. � 20 % de particules en moins � ne signifie pas � 20 % de FPS en plus �. Les freezes ne sont pas d�clar�s corrig�s avant mesure.

Python 3.9 ou plus r�cent doit �tre d�j� install� ; aucune d�pendance ni installation automatique. Le dump doit �tre disponible sous forme de dossier contenant `data\prein\effects\gfx` (pas une archive ZAR seule). Le lanceur doit prendre en charge les remplacements `mods` via `APS5_PATH_OVERLAYS` ; une variable de routage personnalis�e doit �tre examin�e avant activation.

## Projet d'origine

AstroHybrid par **imnotsharingmyname** : https://github.com/imnotsharingmyname/pcportastrobot

Compl�ment pr�par� dans le fork https://github.com/benitocg3-cmyk/pcportastrobot. Les cr�dits du projet sont conserv�s dans `NOTICE`. Les graphes des tests sont enti�rement synth�tiques.
