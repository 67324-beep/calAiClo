# CalAi

Suivi des calories pour iOS et Android, reconstruit en salle blanche à partir du parcours de Cal AI :
photo d'un repas → Google Gemini reconnaît les aliments et estime le poids, les calories, les protéines,
les glucides et les lipides de chacun. Tout reste modifiable, et une correction en texte relance l'analyse.
Il faut une clé API Gemini (gratuite sur aistudio.google.com) à saisir dans Réglages → Analyse IA.

| dossier | contenu |
| --- | --- |
| `App/Sources` | app iOS SwiftUI + SwiftData (iOS 17+), analyse dans `AI/` |
| `android/` | app Android Kotlin + Jetpack Compose (Android 9+), analyse dans `ai/` |
| `docs/MODEL.md` | fonctionnement de l'analyse Gemini, coûts, confidentialité |
| `replica/` | recon de l'app d'origine, matrice de fonctionnalités, tokens de design |
| `.github/workflows/build-ipa.yml` | IPA iOS non signée (macOS) |
| `.github/workflows/build-apk.yml` | APK Android signée (Ubuntu) |

## Construire

- **iOS** : sur Mac, `brew install xcodegen && xcodegen generate`, puis ouvrir le projet. Sans Mac, chaque push
  sur `main` produit l'artefact `CalAi-unsigned-ipa` (à signer / sideloader).
- **Android** : chaque push qui touche `android/` produit l'artefact `CalAi-apk` (fichier `CalAi.apk` à installer
  sur le téléphone). En local : Android Studio, ouvrir le dossier `android/`.

### Clé de signature Android

Pour que chaque nouvelle APK s'installe par-dessus l'ancienne (sans perdre les données), le workflow signe avec
une clé fixe lue dans deux secrets du dépôt (Settings → Secrets and variables → Actions) :

- `ANDROID_KEYSTORE_BASE64` : le fichier PKCS12 encodé en base64 (alias `calai`) ;
- `ANDROID_KEYSTORE_PASSWORD` : son mot de passe.

Sans ces secrets, l'APK est signée avec une clé de debug temporaire : elle s'installe, mais une mise à jour
demande de désinstaller d'abord. Ne jamais committer la clé (`.gitignore` exclut `signing/`, `*.p12`, `*.jks`).
