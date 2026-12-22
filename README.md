# Murmure

Dictée vocale pour Mac, entièrement locale, qui vit dans le notch. Tu tiens une touche, tu parles, tu relâches: le texte est collé dans l'app active. Pas de compte, pas d'abonnement, pas de limite d'usage.

![La dernière dictée, ouverte d'un clic sur l'île](design/apercu-ile/p-dictee.png)

## Ce que ça fait

- **Dictée à la touche.** Tenir la touche pour parler, relâcher pour coller. Deux tapes rapides: mode mains libres. Échap annule.
- **Plusieurs touches de dictée.** Une par clavier si tu veux: Fn, Option, Commande droite, Contrôle ou une touche de fonction.
- **Nettoyage par IA locale.** Ponctuation, majuscules, hésitations retirées, corrections (« non, je veux dire… »). Le ton se règle par application.
- **Paragraphes et listes.** Une énumération devient une liste à puces, des étapes numérotées deviennent une liste numérotée, un changement de sujet annoncé ouvre un paragraphe.
- **Langue de sortie.** Automatique: le texte sort dans la langue que tu parles, phrase par phrase, en français ou en anglais. Ou toujours en français, ou toujours en anglais: une phrase dite dans l'autre langue est traduite.
- **Mise à jour automatique.** murmure regarde une fois par jour s'il y a une version plus récente sur GitHub, vérifie sa signature et l'installe quand le Mac ne sert pas. Dans Réglages > À propos, on peut préférer l'installer d'un clic.
- **Dictée traduite.** Une deuxième touche colle la traduction de ce que tu dis.
- **Fichier audio.** Glisse un enregistrement sur l'île pour le transcrire.
- **Collage sûr.** Le texte va seulement dans l'app où la dictée a commencé. Si une autre app est passée devant, il reste au presse-papiers.
- **Réessayer.** La dernière dictée (même annulée avec Échap) se retranscrit depuis le menu ou la palette, par exemple après un changement de moteur. L'audio reste en mémoire, jamais sur le disque.
- **Corriger partout.** Dans la palette, ⌘E sur une dictée ajoute au dictionnaire le mot mal compris et sa bonne graphie.
- **Apprendre de tes corrections.** Quand tu corriges le même mot plusieurs fois dans un texte collé, murmure propose de l'ajouter au dictionnaire.
- **Le reste.** Dictionnaire personnel, historique consultable, raccourci pour recoller la dernière dictée, pause de la musique pendant la dictée, statistiques. L'interface suit la langue du Mac (français ou anglais).

Pensé pour le français québécois mêlé d'anglais; fonctionne aussi pour dicter en anglais.

La même dictée existe dans [canif](https://github.com/fil-dum/canif), avec d'autres outils autour du notch. Un seul des deux suffit.

## Vie privée

L'audio et le texte ne quittent pas ton Mac. La transcription et le nettoyage se font sur l'appareil. Murmure se connecte seulement pour regarder une fois par jour s'il y a une nouvelle version sur GitHub, et pour télécharger une fois le modèle de transcription choisi, au premier usage. Aucun suivi, aucune statistique envoyée ailleurs.

## Ce qu'il faut

- Un Mac à puce Apple (Apple Silicon).
- macOS 26 ou plus récent.
- Apple Intelligence activé pour le nettoyage par IA. Sans lui, seules les règles simples s'appliquent (hésitations, dictionnaire).
- Un écran à notch n'est pas requis: sans notch, une pilule apparaît en haut de l'écran pendant la dictée.

## Installation

1. Télécharge `Murmure.zip` dans la section **Releases** de ce dépôt et décompresse-le.
2. Glisse `Murmure` dans le dossier Applications, puis ouvre-la.
3. macOS refuse le premier lancement, parce que l'app n'est pas notariée par Apple (il faut un compte développeur payant). Ouvre Réglages Système > Confidentialité et sécurité, descends jusqu'au message sur Murmure et clique **Ouvrir quand même**.
4. L'assistant demande deux permissions: le micro (pour t'entendre) et l'accessibilité (pour capter la touche et coller le texte).
5. Le modèle de transcription se télécharge au premier lancement.
6. Si tu dictes avec la touche Fn: dans Réglages Système > Clavier, mets « Appuyer sur la touche Globe pour » à **Ne rien faire**. Sinon, une tape sur Fn ouvre le sélecteur d'emojis.

Si l'étape 3 ne propose rien, cette commande lève le blocage:

```bash
xattr -dr com.apple.quarantine /Applications/Murmure.app
```

Murmure n'a pas d'icône dans le Dock: elle se trouve dans la barre de menus (le « m »).

## Moteurs de transcription

| Moteur | Par |
|---|---|
| Parakeet Ultra (par défaut) | [FluidAudio](https://github.com/FluidInference/FluidAudio) |
| Parakeet TDT v3 | FluidAudio |
| Whisper large-v3 turbo | [WhisperKit](https://github.com/argmaxinc/WhisperKit) |
| Apple (SpeechTranscriber) | macOS |

Le nettoyage, la mise en forme et la traduction utilisent le modèle de langage intégré à macOS (Foundation Models).

## Compiler soi-même

Il faut les outils en ligne de commande d'Apple (`xcode-select --install`) ou Xcode.

```bash
scripts/bundle.sh release
```

L'app est assemblée dans `build/Murmure.app`. Le script la signe avec l'identité « Murmure Dev » si elle existe dans ton trousseau, sinon en signature ad hoc. Avec une signature ad hoc, macOS redemande la permission d'accessibilité après chaque recompilation.

Les tests:

```bash
scripts/test.sh
```

`murmure-bench` compare les moteurs sur un dossier d'enregistrements et mesure le nettoyage (`swift run murmure-bench`).

## Limites connues

- Projet personnel, fourni tel quel.
- La langue de sortie distingue le français et l'anglais seulement. Le moteur Apple n'écoute qu'une langue à la fois.
- La traduction passe par le petit modèle local d'Apple: elle est correcte, pas soignée.
- Un nouveau paragraphe ne s'ouvre que si le changement de sujet est annoncé (« sinon », « autre chose », « en passant »).

## Nom

Ce projet n'a aucun lien avec [Murmure de Kieirra](https://github.com/Kieirra/murmure), une autre app de dictée locale, pour Windows et Linux.

## Licence

MIT. Voir [LICENSE](LICENSE). FluidAudio et WhisperKit ont leurs propres licences, jointes à l'app dans `Contents/Resources/LICENCES.txt`.
