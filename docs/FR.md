# Utiliser UltraConvert en français

UltraConvert convertit vos fichiers sur votre Mac. Pour une première conversion, vous pouvez utiliser la fenêtre principale sans configurer le Finder ni les règles de dossier.

## Installer l’app

Si [Homebrew](https://brew.sh/fr/) est installé, ouvrez Terminal et exécutez les commandes suivantes.

```sh
brew tap samuel-zhang01/ultraconvert
brew install --cask samuel-zhang01/ultraconvert/ultraconvert
```

Ouvrez UltraConvert depuis le dossier Applications. Pour une installation manuelle, suivez le [guide du programme d’installation](../README.md#manual-installer). Conservez tous les fichiers du dossier extrait. Les outils de conversion sont installés séparément.

## Choisir la langue

L’app suit les préférences de macOS. Pour utiliser le français uniquement dans UltraConvert, ouvrez **Réglages Système → Général → Langue et région → Applications**. Cliquez sur **+**, choisissez **UltraConvert**, puis **Français**. Relancez l’app. Les règles et les destinations enregistrées restent les mêmes.

![Conversion de WAV en MP3 avec le réglage de qualité et la taille estimée](images/converter-fr.png)

## Convertir un fichier

1. Cliquez sur **Ajouter…** ou déposez des fichiers dans la fenêtre.
2. Choisissez un format pour chaque catégorie. Pour un fichier WAV, sélectionnez par exemple MP3. L’option **Qualité personnalisée** permet d’ajuster la taille et la qualité. La taille affichée est une estimation.
3. Choisissez **À côté des originaux** pour enregistrer chaque résultat près du fichier source. Pour enregistrer le lot dans un autre dossier, cliquez sur **Choisir…**. Le bouton **Par défaut** mémorise ce dossier pour les prochains lots. Vous le retrouverez sous **Dossier enregistré**.
4. Vérifiez la destination et cliquez sur **Convertir**. Cliquez ensuite sur **Résultats** pour retrouver les fichiers. En cas d’échec, cliquez sur **Rapport** pour en connaître la raison.

**Effacer** vide la liste sans supprimer les fichiers du Mac. **Retirer la sélection** enlève seulement les éléments sélectionnés. Une conversion manuelle conserve les originaux. Les règles de dossier peuvent déplacer les originaux si vous activez cette option. Testez d’abord une règle sur une copie.

## Ajuster la qualité et la taille

Pour un MP3, activez **Qualité personnalisée** et déplacez le curseur. L’estimation dépend de la durée et du débit audio. Pour une seule vidéo, cliquez sur **Estimer la taille…**. Après avoir déplacé le curseur, cliquez sur **Réestimer…**. Le résultat réel dépend des scènes de la vidéo. Pour les images, aucune taille estimée ne s’affiche.

## Depuis le Finder

Faites un clic secondaire sur un ou plusieurs fichiers et choisissez **Services → Convertir ici avec UltraConvert — Choisir le format…**. Choisissez la catégorie et le format, puis cliquez sur **Vérifier la conversion**. Vérifiez la destination dans l’app avant de cliquer sur **Convertir**.

Les deux actions rapides d’Automator conservent leurs noms anglais. Certains messages des outils de conversion et les anciennes entrées de l’historique peuvent également apparaître en anglais.

[Guide complet en anglais](USAGE.md) · [Versions et téléchargements](https://github.com/samuel-zhang01/UltraConvert/releases/latest)
