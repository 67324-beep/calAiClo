# Phase 1 — Audit du modèle CalorieK

Date : 2026-11-30 · Dépôt : `Dralkh/CalorieK` · révision épinglée `9049a8f95e55334bcbecbc0de82d04cb21668a39` (2026-07-13)

## Verdict

**Le modèle peut être reproduit à l'identique et converti en Core ML sans perte de fonctionnalité.**
L'architecture complète (encodeur + tête) est donnée en code dans la fiche officielle, les poids sont un
checkpoint unique, le prétraitement est celui du processeur SigLIP officiel, et aucune opération exotique
n'est utilisée (ViT standard + attention pooling + MLP + softplus). Rien n'est reconstruit « approximativement ».

## Fichiers

| fichier | taille | rôle |
| --- | --- | --- |
| `caloriek.pt` | ~375 Mo | **seuls poids** : dict `{"vision_state", "head_state", ...}`, format pickle PyTorch (pas de safetensors) |
| `config.json` | 548 o | ordre des sorties, base model, rayon d'intervalle |
| `calibration.json` | 212 o | intervalle conforme 90 % : ±118,95 kcal |
| `README.md` | 14,6 ko | code officiel de chargement et d'inférence |

Aucun fichier `.py`, aucun `preprocessor_config.json` dans le dépôt : le prétraitement vient du modèle de base.

⚠️ `caloriek.pt` est un pickle (la fiche le charge avec `weights_only=False`). Le scan HF ne liste que des
imports torch standards. Le script de conversion essaie d'abord `weights_only=True` et n'accepte le pickle
complet qu'avec le drapeau explicite `--trust-pickle`.

## Architecture exacte

```
image RGB 224×224
  └─ SiglipVisionModel  (google/siglip2-base-patch16-224, tour vision seule, ~92M params)
       patch 16 → 196 tokens, 12 couches, hidden 768
       post_layernorm
       pooler_output = tête d'attention-pooling SigLIP (probe appris + MultiheadAttention + LN + MLP)
  └─ NutritionHead (768 → 5)
       LayerNorm(768) → Linear(768,768) → GELU → Dropout(0.15)
       → Linear(768,256) → GELU → Dropout(0.10) → Linear(256,5) → softplus
```

Total ≈ 93,7 M paramètres. En inférence (`eval()`), les dropouts sont inactifs.
Le code officiel utilise `pooler_output` (non nul pour SigLIP) — **pas** de token CLS, **pas** de moyenne.

## Prétraitement (preprocessor_config.json de `google/siglip2-base-patch16-224`)

| étape | valeur |
| --- | --- |
| conversion | `Image.open(...).convert("RGB")` |
| redimensionnement | 224 × 224 **sans recadrage** (l'image est étirée), `resample=2` = PIL BILINEAR (antialiasé) |
| rescale | × 1/255 |
| normalisation | mean 0,5 / std 0,5 → `x/127,5 − 1` ∈ [−1, 1] |

Dans Core ML : entrée `ImageType` avec `scale = 1/127,5`, `bias = −1`. Dans l'app, le redimensionnement
reproduit le filtre triangulaire antialiasé de PIL (`PILBilinearResizer.swift`) plutôt qu'un scaler Core Image.

Note : le code officiel n'applique pas l'orientation EXIF. Les images d'entraînement (Nutrition5k) n'en ont pas.
L'app redresse la photo (ce que l'utilisateur voit) avant le redimensionnement.

## Sorties

Ordre (README + `config.json.tasks`) : **`[calories_kcal, mass_g, protein_g, carbohydrate_g, fat_g]`**.
Softplus ⇒ valeurs ≥ 0, **en unités brutes** : aucune normalisation / dénormalisation (ni log1p, ni z-score)
n'apparaît dans le code, la config ou la calibration. Le seul post-traitement documenté est l'intervalle 90 %
de ±118,95 kcal, affiché tel quel dans l'app.

## Licence

MIT (métadonnées HF et front-matter du README) : usage commercial et redistribution autorisés, avec la notice
de copyright/licence. À vérifier séparément : les termes de `google/siglip2-base-patch16-224` (Apache-2.0 côté
Google, à confirmer) et des jeux de données d'entraînement (Nutrition5k : CC BY 4.0 ; les deux datasets HF
dérivés n'affichent pas de licence). La notice est incluse dans `ml/LICENSE-CalorieK.md`.

## Performances annoncées (fiche)

Test Nutrition5k verrouillé (606 plats) : MAE calories 56,3 kcal, médiane 30 kcal, 84,3 % à ±100 kcal ;
MAE masse 55,3 g, protéines 6,2 g, glucides 6,3 g, lipides 5,0 g. Hors distribution (MM-Food-100K) : MAE 181 kcal.
Limites : sous-estime au-delà de ~500 kcal ; non testé sur plusieurs assiettes, produits emballés, boissons.
→ L'UI présente toujours une **estimation** avec sa marge, jamais une mesure.

## Ce que le modèle ne fait pas

Il ne nomme pas le plat et ne liste pas les ingrédients. Le nom du repas est saisi par l'utilisateur
(valeur par défaut : « Repas » + heure). Identifier le plat nécessiterait un second modèle.
