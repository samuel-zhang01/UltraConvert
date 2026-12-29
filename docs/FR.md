# UltraConvert sur Mac

Convertissez une photo et un enregistrement en une seule fois. Les conversions se font sur votre Mac, sans compte ni envoi de fichiers. En mode manuel, les originaux restent en place.

[Installer](#installer-lapp) · [Premier essai](#convertir-un-fichier) · [Finder](#depuis-le-finder) · [Règles](#automatiser-un-dossier) · [English](../README.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="images/converter-fr-dark.png">
  <img src="images/converter-fr.png" alt="Deux fichiers dans la liste, avec les formats WebP pour l’image et MP3 pour l’enregistrement. Les résultats seront placés à côté des originaux.">
</picture>

## Installer l’app

L’app nécessite macOS 13 ou une version ultérieure. Certains outils peuvent exiger une version plus récente. Les tests ont été réalisés sur un Mac avec puce Apple. La version Intel reste à vérifier sur un Mac Intel.

Si [Homebrew](https://brew.sh/fr/) est installé, ouvrez Terminal et exécutez ces commandes. Le premier téléchargement inclut les outils de conversion et peut prendre quelques minutes.

```sh
brew tap samuel-zhang01/ultraconvert
brew install --cask samuel-zhang01/ultraconvert/ultraconvert
open -a UltraConvert
```

Vous préférez le [programme d’installation](https://github.com/samuel-zhang01/UltraConvert/releases/latest) ? Téléchargez le ZIP complet **`UltraConvert-VERSION-macos-universal.zip`**. Le numéro de version remplace `VERSION`. Le fichier contenant `-update-` est réservé aux mises à jour. Décompressez l’archive, gardez tous les fichiers ensemble et lancez `python3 install.py` dans le dossier extrait. Homebrew est également nécessaire. [Instructions détaillées en anglais](INSTALL.md#manual-installer)

## Choisir la langue

L’app suit les préférences de macOS. Pour utiliser le français uniquement dans UltraConvert, ouvrez **Réglages Système → Général → Langue et région → Applications**. Cliquez sur **+**, choisissez **UltraConvert**, puis **Français**. Relancez l’app. Vos règles et vos destinations restent inchangées.

## Convertir un fichier

1. Dans **Premiers pas**, cliquez sur **Ajouter…** (⌘O). Vous pouvez aussi cliquer sur **Terminé**, puis déposer des fichiers dans la liste. Pour reproduire l’exemple, enregistrez [Tone.wav](https://raw.githubusercontent.com/samuel-zhang01/UltraConvert/main/examples/Tone.wav) et [Colour.png](https://raw.githubusercontent.com/samuel-zhang01/UltraConvert/main/examples/Colour.png) sur votre Mac.
2. Choisissez un format pour chaque catégorie. Essayez **MP3** pour le son et **WebP** pour l’image. Le menu **Vérifier les formats** permet de passer directement à une catégorie. Dans l’exemple, seule la qualité audio est personnalisée (192 kbit/s).
3. Sous **Destination**, choisissez **À côté des originaux**. Vérifiez le récapitulatif au bas de la fenêtre. Pour ces deux fichiers, cliquez sur **Convertir 2 fichiers** (⌘Retour), puis sur **Résultats**. Le Finder affiche `Tone.mp3` et `Colour.webp`. Si un nom existe déjà, l’app ajoute un numéro.

**Choisir un dossier…** place le lot dans un nouveau sous-dossier à cet emplacement. Cliquez sur **Définir par défaut** pour retrouver ce choix sous **Dossier par défaut**. Si vous partagez le dossier complet, vérifiez le rapport, qui peut contenir les chemins des originaux. **Vérifier la destination** vous ramène à l’étape 3.

**Vider la liste** et **Retirer la sélection** conservent les fichiers sur le disque. En cas d’erreur, **Rétablir la liste** reste disponible jusqu’au prochain ajout. L’app vérifie à nouveau les fichiers. Pour revoir le guide, choisissez **Aide → Premiers pas…**. Utilisez ⌘1 à ⌘4 pour changer de rubrique et ⌘I pour afficher les conseils.

![Le guide Premiers pas explique les trois étapes de la conversion manuelle](images/getting-started-fr.png)

## Ajuster la qualité et la taille

Choisissez un format de sortie compatible et activez **Qualité personnalisée**. Pour recompresser un fichier dans le même format, décochez **Ignorer les fichiers déjà au format choisi** dans **Options du lot**.

- **Audio** · Pour un MP3, déplacez le curseur. L’estimation dépend de la durée et du débit audio.
- **Vidéo** · Pour une seule vidéo compatible, cliquez sur **Estimer la taille…** puis sur **Réestimer…** après chaque réglage. La taille réelle dépend des scènes.
- **Image** · Pour une image au format de sortie JPEG, WebP, AVIF ou HEIC, cliquez sur **Estimer la taille…**. L’app mesure une copie temporaire puis la supprime. Après avoir déplacé le curseur, cliquez sur **Réestimer…**. Aucun fichier n’est ajouté à la destination pendant l’estimation.

![Estimation de 180 octets pour la conversion de Colour.png en WebP avec une qualité de 75](images/image-estimate-fr.png)

Vous pouvez estimer la taille d’une image ou d’une vidéo compatible sans activer **Qualité personnalisée**.

## Options vidéo

Choisissez MP4, MOV, M4V ou MKV, puis **Options vidéo…**. H.264 offre une bonne compatibilité. HEVC peut réduire la taille du fichier. Limitez la résolution ou la fréquence d’images si nécessaire. **Sans audio** supprime le son de toutes les vidéos de la file. Cliquez sur **Appliquer**, puis vérifiez le récapitulatif. Les options sont conservées en cas de nouvelle tentative. Une nouvelle file reprend les options vidéo par défaut.

![Options vidéo avec HEVC, une limite de 720p et le son désactivé](images/video-options-fr.png)

## PDF et texte

Choisissez **PNG** ou **JPEG** pour obtenir une image par page à 144 ppp. Les pages sont numérotées et regroupées dans un dossier. **TXT** extrait le texte sélectionnable, y compris du texte masqué. Relisez le fichier avant de le partager. La reconnaissance optique des caractères n’est pas intégrée. Pour créer un PDF, choisissez une image ou un fichier TXT en UTF-8. Chaque fichier donne un PDF distinct.

Les règles créées avant la version 2.3 conservent leur périmètre initial. Pour inclure PDF ou TXT, sélectionnez explicitement le type de fichier dans **Format détecté**. Les règles de dossier doivent conserver le PDF d’origine. Pour obtenir un PDF à partir de fichiers TXT mélangés à d’autres documents, sélectionnez les fichiers TXT séparément.

## Suivre la conversion

Pour les conversions manuelles longues, la progression s’affiche dans une activité en direct ou la barre des menus. Les noms de fichiers restent privés. Pour désactiver cet affichage, décochez **Afficher la progression en dehors d’UltraConvert** dans **Options du lot**. Après une conversion réussie, appuyez sur **Retour** pour voir les résultats ou cliquez sur **Convertir à nouveau** pour créer une autre copie.

## Depuis le Finder

Faites un clic secondaire sur les fichiers, puis choisissez **Services → Convertir ici avec UltraConvert — Choisir le format…**. Choisissez la catégorie et le format, puis cliquez sur **Vérifier la conversion**. L’app vérifie la compatibilité. Vous pouvez encore modifier vos choix avant de cliquer sur **Convertir**.

<p align="center"><img width="600" src="images/finder-picker-fr.png" alt="Sélection du format MP4 dans la catégorie Vidéo"></p>

Si vous choisissez MP3 pour un enregistrement et une photo, l’app conserve le MP3 pour l’audio. Ouvrez **Vérifier les formats**, choisissez **Images → Choisir…** et sélectionnez WebP. Validez un format pour chaque catégorie avant de lancer la conversion.

Les deux actions rapides gardent leurs noms anglais. **Convert Here with UltraConvert** place les résultats à côté des originaux. **Convert to Destination with UltraConvert** utilise le dossier par défaut.

Si une commande manque, ouvrez **Réglages → Finder** dans l’app. Cliquez sur **Installer ou réparer** pour les actions rapides ou sur **Actualiser les raccourcis** pour les services. Dans Réglages Système, activez les actions dans les extensions du Finder ou les services dans **Clavier → Raccourcis clavier → Services**.

## Automatiser un dossier

![Une règle convertit un enregistrement en MP3, renomme le résultat et le place dans un dossier séparé](images/folder-actions-fr.png)

1. Dans **Règles de dossier**, choisissez **＋ Nouvelle règle… → Audio → MP3**. Sélectionnez un dossier d’entrée et un dossier de sortie situé en dehors de tous les dossiers surveillés.
2. Gardez les originaux dans le dossier d’entrée. Pour obtenir `Entretien-mp3.mp3` à partir d’`Entretien.wav`, ajoutez une action de renommage après la conversion et saisissez `{name}-{format}`.
3. Cliquez sur **Tester un fichier…** pour vérifier le résultat prévu sans rien modifier. En haut de la règle, cochez **Activer cette règle après l’enregistrement**, puis cliquez sur **Enregistrer**. Après l’analyse initiale, ajoutez une copie d’un enregistrement et consultez **Activité**.

Seuls les fichiers nouveaux ou modifiés sont traités automatiquement. **Traiter les fichiers existants…** applique les règles actives aux fichiers déjà présents. Vérifiez d’abord le sort des originaux. L’archivage et la mise à la corbeille nécessitent chacun votre accord. Si un original manque, ouvrez **Activité → Détails…** et vérifiez le dossier d’entrée, le dossier d’archives et la corbeille.

Fermer la fenêtre laisse les règles actives. Quitter l’app arrête la surveillance. Pour démarrer discrètement, activez **Lancer à l’ouverture de session** et **Démarrer sans fenêtre à l’ouverture de session** dans **Réglages → Général**. Utilisez **Ouvrir le convertisseur** dans la barre des menus.

## Résoudre un problème

- Si tous les fichiers sont déjà au format choisi, changez de format ou désactivez **Ignorer les fichiers déjà au format choisi** dans **Options du lot** (⌘B).
- En cas d’échec, sélectionnez la ligne et appuyez sur la barre d’espace pour lire le détail. Cliquez sur **Réessayer** pour vérifier les fichiers en échec avant de relancer la conversion.
- Si un fichier ou un fichier associé a changé, vérifiez sa version actuelle et sélectionnez-le à nouveau.
- Si vous avez enregistré un **Rapport**, cliquez sur **Voir le problème** pour un seul échec ou sur **Problème suivant** pour passer d’un échec à l’autre. Utilisez **⌘F** pour rechercher un nom de fichier. Appuyez sur **Échap** pour fermer la recherche, puis à nouveau pour fermer le rapport. [Voir le rapport](images/report-issues-fr.png)
- Les rapports peuvent contenir des chemins locaux. Désactivez **Enregistrer un rapport de conversion** dans **Options du lot** si vous préférez. Certains diagnostics techniques et des entrées d’historique antérieures peuvent rester en anglais.
- Si un outil manque, choisissez **Aide → Vérifier la configuration…**. [Installation et réparation](INSTALL.md#repair-the-conversion-tools)

## Mettre à jour

Utilisez le menu **UltraConvert** pour rechercher les mises à jour de l’app. Pour mettre à jour l’app et ses outils avec Homebrew, terminez les conversions, enregistrez les règles et quittez l’app. Lancez ensuite ces commandes dans l’ordre.

```sh
brew update
brew upgrade samuel-zhang01/ultraconvert/ultraconvert-runtime
brew upgrade --cask --greedy samuel-zhang01/ultraconvert/ultraconvert
```

[Guide complet en anglais](USAGE.md) · [Versions et téléchargements](https://github.com/samuel-zhang01/UltraConvert/releases/latest)
