# V�rifier les fichiers d'effets r�ellement lus

Le profil de particules reste exp�rimental : le premier retour en jeu ne constate pas d'am�lioration visible. Les 163 remplacements sont pr�sents et intacts, mais ce contr�le de fichiers ne prouve pas qu'ils sont charg�s. Plusieurs effets communs de mort des ennemis, dont des �missions de petits carr�s/symboles, ne sont pas inclus dans le profil. Ne pas pr�senter la r�duction des param�tres XML comme une r�duction mesur�e des particules � l'�cran ou un gain de FPS.

Ce diagnostic enregistre les ouvertures et lectures de fichiers **depuis avant le lancement du jeu**, afin de voir si les d�finitions `.jpx` sont lues dans `mods`, dans le dump original, ou si d'autres ressources sont utilis�es. L'ancienne trace de destructions commence en cours de jeu : elle ne contient aucune lecture `.jpx` dans sa fen�tre de 15 secondes et ne permet pas de trancher pour le chargement initial.

## Apr�s accord pour cet enregistrement

1. Extraire ce paquet � c�t� de `AstroHybrid.exe`, en fusionnant `Tools`. Garder le profil actuel pour examiner son chargement.
2. Fermer le jeu. Clic droit sur `Verifier_chargement_effets.bat` puis **Ex�cuter en tant qu'administrateur**. Attendre � ENREGISTREMENT ACTIF �.
3. Lancer le jeu **normalement depuis son lanceur habituel**. Le diagnostic ne lance aucun jeu et ne modifie ni Steam, ni la manette, ni les r�glages, ni les mods.
4. Rejoindre la zone habituelle et briser quelques objets ou ennemis. Revenir dans la fen�tre du diagnostic et appuyer sur **Entr�e** pour sauvegarder ; arr�t automatique apr�s deux minutes au maximum.
5. Donner le chemin affich� vers `Build\effect-file-traces\...\effect-files.etl`. Le jeu reste ouvert. Si la fen�tre est ferm�e accidentellement, `Arreter_verification_effets.bat` en administrateur sauvegarde uniquement la session de ce diagnostic.

Le profil WPR collecte les �v�nements de fichiers, processus et modules, sans piles d'appels ni �chantillonnage CPU. La trace est s�quentielle (le d�but est conserv�), plafonn�e � 512 Mio bruts ; buffers de 64 Mio, 3 Gio libres requis avant d�marrage. La sauvegarde peut prendre un moment apr�s l'arr�t. Aucune autre session WPR n'est annul�e. Les traces peuvent contenir des chemins de fichiers d'autres processus : elles restent locales et ne font pas partie des paquets publi�s.

La lecture d'un remplacement prouvera son utilisation comme fichier ; il faudra encore v�rifier qu'il commande bien les fragments visibles et mesurer son co�t. Une absence de lecture n'a de sens que si le d�marrage et le chargement de la zone ont effectivement eu lieu pendant l'enregistrement.

AstroHybrid par **imnotsharingmyname** : https://github.com/imnotsharingmyname/pcportastrobot. Cr�dits conserv�s dans `NOTICE`. Diagnostic pr�par� dans https://github.com/benitocg3-cmyk/pcportastrobot.
