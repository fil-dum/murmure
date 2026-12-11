# Banc d'essai Murmure

3 enregistrements, 11 s d'audio au total.

| Moteur | Chargement | Délai médian | Délai max | Erreur de mots |
|---|---|---|---|---|
| Parakeet TDT v3 | 61.8 s | 54 ms | 62 ms | 21.8 % |
| Parakeet Ultra | 67.4 s | 41 ms | 42 ms | 19.6 % |
| Whisper large-v3 turbo | 481.7 s | 622 ms | 1222 ms | 21.8 % |
| Apple (SpeechTranscriber) | 0.3 s | 79 ms | 83 ms | 18.1 % |

## Transcriptions

### phrase1 (3.2 s)
- **Référence:** Bonjour, ceci est un test de dictée pour Murmure.
- **Parakeet TDT v3** (54 ms): Bonjour, ceci est un test de dicté pour Murmure.
- **Parakeet Ultra** (39 ms): Bonjour, ceci est un test de dicté pour Murmure.
- **Whisper large-v3 turbo** (1222 ms): Bonjour, ceci est un test de dictée pour murmures.
- **Apple (SpeechTranscriber)** (73 ms): Bonjour, ceci est un test de dictée pour murmure

### phrase2 (4.2 s)
- **Référence:** J'ai pushé le fix sur la branche main, mais le build a planté dans Onshape.
- **Parakeet TDT v3** (62 ms): J'ai pu cher le fixe sur la branche main, mais le bid a planté dans un chape.
- **Parakeet Ultra** (42 ms): J'ai pûché le fixe sur la branche main, mais le bide a planté dans son chape.
- **Whisper large-v3 turbo** (622 ms): J'ai pu chier le fixe sur la branche main, mais le bide a planté dans un chape.
- **Apple (SpeechTranscriber)** (83 ms): J'ai pluché le fixe sur la branche main, mais le bida planté dans un chape

### phrase3 (3.7 s)
- **Référence:** On se voit demain à dix heures pour la revue de conception du prototype.
- **Parakeet TDT v3** (54 ms): On se voit demain à 10h pour la revue de conception du prototype.
- **Parakeet Ultra** (41 ms): On se voit demain à 10h pour la revue de conception du prototype.
- **Whisper large-v3 turbo** (515 ms): On se voit demain à 10h pour la revue de conception du prototype.
- **Apple (SpeechTranscriber)** (79 ms): On se voit demain à 10h pour la revue de conception du prototype
