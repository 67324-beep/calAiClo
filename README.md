# Assiette

Suivi des calories pour iOS (SwiftUI, iOS 17+), inspiré du parcours de Cal AI et reconstruit en salle blanche :
photo d'un repas → estimation des calories, du poids, des protéines, glucides et lipides **calculée sur l'iPhone**
par le modèle open source [CalorieK](https://huggingface.co/Dralkh/CalorieK) (MIT) via Core ML. Pas de serveur, pas d'API.

| dossier | contenu |
| --- | --- |
| `App/Sources` | app SwiftUI + SwiftData (`ML/` = CalorieKService, CalorieKEngine, NutritionPrediction) |
| `ml/` | script de conversion PyTorch → Core ML avec contrôles de parité |
| `tools/parity` | test du pipeline Swift de l'app contre PyTorch (macOS) |
| `docs/` | audit du modèle, reconstruction, tests et benchmarks |
| `replica/` | recon de l'app d'origine, matrice de fonctionnalités, tokens de design |
| `.github/workflows/build-ipa.yml` | conversion + parité + IPA non signée (macOS) |

## Construire

- **Mac** : voir `docs/MODEL.md` pour générer `App/Model/CalorieK.mlpackage`, puis
  `brew install xcodegen && xcodegen generate && open Assiette.xcodeproj`.
- **Sans Mac** : pousser sur GitHub ; le workflow produit `Assiette-unsigned.ipa` (à signer / sideloader)
  et les rapports de parité.

Les estimations sont présentées comme telles (±119 kcal, intervalle à 90 %), et toutes les valeurs restent modifiables.
