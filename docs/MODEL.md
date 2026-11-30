# CalorieK dans Assiette — reconstruire, valider, mesurer

Voir aussi : [MODEL_AUDIT.md](MODEL_AUDIT.md) (phase 1).

## Analyse principale : modèle de vision Gemini (depuis le 2026-11-30)

Retour du test réel : CalorieK « ne détecte rien ». Le code était fidèle à la référence PyTorch (parité CI) ;
la limite vient du modèle : il ne nomme aucun aliment, il sort 5 nombres, et il n'a vu que des plateaux de
la cafétéria Nutrition5k photographiés du dessus. CalAI, d'après ce que ses fondateurs ont dit publiquement,
s'appuie sur de grands modèles de vision du commerce via API. L'app fait pareil avec Google Gemini, dont
l'offre gratuite couvre un usage personnel (une première version avec Claude a été remplacée : trop chère).

```
Photo → MealAnalyzer (App/Sources/AI/MealAnalyzer.swift)
  ├─ clé Gemini enregistrée → GeminiVisionService : JPEG ≤ 1024 px (≈ 2 tuiles de 258 tokens),
  │    POST v1beta/models/{modèle}:generateContent, en-tête x-goog-api-key,
  │    responseMimeType application/json + responseJsonSchema (repli : schéma dans le prompt si refusé),
  │    thinkingLevel minimal/low (high pour l'« analyse approfondie »).
  │    Sortie : contains_food, meal_name, items[{name, portion, grams, calories, protein_g, carbs_g, fat_g}],
  │    confidence, notes. Totaux = somme des éléments.
  │    Modèles : gemini-3.8-flash (défaut), gemini-3.5-flash-lite, gemini-3.1-flash-lite. Quota gratuit
  │    épuisé (429 RESOURCE_EXHAUSTED) sur l'un → l'app essaie le suivant.
  ├─ pas de clé, hors ligne, clé refusée, tous les quotas épuisés → CalorieK sur l'iPhone, raison affichée
  └─ « aucun aliment » → écran d'erreur (jamais de chiffres inventés)
Gemini et CalorieK tournent en parallèle (async let) sur la même photo : Gemini donne l'estimation
principale, CalorieK s'affiche comme « deuxième avis » (kcal, macros, écart) avec « Utiliser ces valeurs ».
Éditeur : liste des aliments (suppression d'un aliment), champ « Corriger l'analyse » qui relance
le modèle avec la correction en texte, valeurs modifiables, aliments enregistrés avec le repas.
```

Coût : gratuit dans les limites quotidiennes de l'offre gratuite (par projet Google, remise à zéro à minuit,
heure du Pacifique). En payant, avec les prix publiés au 2026-11-30, gemini-3.1-flash-lite coûte environ
0,25 $ par million de tokens en entrée et 1,50 $ en sortie, soit de l'ordre de 0,0005 à 0,001 $ par photo.
En version gratuite, Google peut utiliser les requêtes pour améliorer ses produits ; l'app le dit dans les Réglages.
La clé est stockée dans le trousseau (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
Réglages → Analyse IA → « Tester avec une photo d'exemple » vérifie la clé et l'aller-retour.

## Architecture CalorieK (analyse hors ligne)

```
Photo (caméra: UIImage / galerie: HEIC-JPEG + EXIF)
  └─ CalorieKService (actor, hors thread principal)          App/Sources/ML/CalorieKService.swift
       └─ CalorieKEngine                                      App/Sources/ML/CalorieKEngine.swift
            1. redressement EXIF + conversion sRGB (pixel-exact)
            2. PILBilinearResizer → 224×224 (port bit-exact de Pillow)   PILBilinearResizer.swift
            3. CVPixelBuffer BGRA
            4. MLModel CalorieK.mlmodelc (normalisation x/127,5−1 intégrée, compute units .all)
            5. nutrition[1,5] → NutritionPrediction                   NutritionPrediction.swift
  └─ MealEditorView : estimation ±119 kcal, valeurs corrigeables, enregistrement SwiftData
```

Aucun appel réseau. Si le modèle manque, l'app affiche une erreur explicite — jamais de valeur simulée.

## Reconstruire le modèle

Sur un Mac (Apple Silicon conseillé, Python 3.11) :

```bash
python3.11 -m venv ml/.venv && source ml/.venv/bin/activate
pip install -r ml/requirements.txt
python -I ml/convert_caloriek.py --out ml/build --hf-samples 8 --images ~/Pictures/repas   # dossier optionnel
cp -R ml/build/CalorieK_fp16.mlpackage App/Model/CalorieK.mlpackage
```

Le script :

1. télécharge `caloriek.pt` à la révision épinglée `9049a8f9…` et calcule son SHA-256 ;
2. tente `torch.load(weights_only=True)`. **Si ça échoue**, il s'arrête : le fichier est un pickle complet
   (la fiche officielle le charge ainsi). Relancez avec `--trust-pickle` seulement si vous acceptez
   d'exécuter ce pickle (dans la CI : lancer le workflow à la main avec `trust_pickle = true`) ;
3. charge les poids en `strict=True` (encodeur **et** tête — toute clé manquante fait échouer) ;
4. exécute le pipeline **exact de la fiche** (AutoImageProcessor + pooler_output + tête) = référence ;
5. vérifie que son propre prétraitement est identique à celui du processeur officiel ;
6. remplace l'attention-pooling par une version à opérations simples (mêmes poids) et vérifie l'égalité ;
7. convertit en ML Program iOS 17, en fp32 (référence) et fp16 (livré), avec métadonnées
   (ordre des sorties, intervalle 90 %, révision, SHA-256) ;
8. sur macOS, compare Core ML (CPU et ALL) à PyTorch et échoue si |Δkcal| > 1 (fp32) ou > 10 (fp16).

Rapports : `ml/build/parity/PARITY.md` et `reference.json`.

### Valider le chemin Swift de l'app

```bash
swiftc -O -o build/parity tools/parity/main.swift \
  App/Sources/ML/CalorieKEngine.swift App/Sources/ML/PILBilinearResizer.swift App/Sources/ML/NutritionPrediction.swift
build/parity ml/build/parity ml/build/CalorieK_fp16.mlpackage 10
```

Compile **le code ML de l'app** pour macOS, et pour chaque image : compare les pixels 224×224 produits en
Swift à ceux de Pillow, puis les 5 sorties Core ML à PyTorch → `ml/build/parity/SWIFT_PARITY.md`.

L'algorithme du redimensionneur a été vérifié bit-exact contre Pillow 13.0.0 (0 pixel différent sur
68 tailles, dont 4032×3024 et 3024×4032) via un miroir Python ligne à ligne. La version Swift elle-même
n'a pas encore été exécutée : c'est ce que fait l'outil ci-dessus.

## Mettre à jour le modèle

1. Lire le nouveau commit de `Dralkh/CalorieK` (architecture, prétraitement, ordre des sorties, licence).
2. Mettre à jour `REPO_REVISION` (et `INTERVAL_90_KCAL` depuis `calibration.json`) dans `ml/convert_caloriek.py`.
3. Relancer la conversion et les deux contrôles de parité ; reconstruire l'app.
4. `CalorieKEngine` refuse un modèle dont l'entrée, la taille de sortie ou `outputs_order` ne correspondent pas.

## Option A ou B (phase 6)

Choix actuel : **option A, modèle intégré** (fp16 ≈ 180–190 Mo, mesurés par la CI dans l'étape « Package IPA »).
Raisons : utilisable hors ligne dès l'installation, aucune infrastructure à héberger, simple pour une app
installée hors App Store. `CalorieKModelLocator` cherche aussi `Application Support/Models/CalorieK.mlmodelc` :
l'option B (téléchargement unique) peut être ajoutée sans toucher au reste si la taille de l'app devient gênante
(limite de téléchargement cellulaire App Store : 200 Mo).

Quantification : non appliquée. fp16 est la précision native du Neural Engine. N'essayer une palettisation
int8/6 bits qu'après une référence de précision fp16 mesurée sur de vraies photos.

## Tests sur l'appareil (phase 7)

Appareil de référence : **iPhone 15** (`iPhone15,4`, A16) — remplace l'iPhone 13 Pro Max prévu dans le PRD.

Réglages → « Modèle CalorieK et performances » :

| test | comment |
| --- | --- |
| benchmark | chargement à froid, 1re prédiction, médiane et p90 sur 30 inférences, prétraitement 12 MP, mémoire (phys_footprint) — bouton « Partager » pour copier le rapport |
| compute units | comparer « Tous », « CPU + Neural Engine », « CPU + GPU », « CPU » |
| stabilité | 50 analyses complètes à la suite : mémoire début / pic / fin, latence |
| énergie | Xcode → Debug navigator → Energy Impact pendant le test de stabilité (ou Instruments › Energy Log) |

### Résultats — iPhone 15, iOS 27.0, modèle `9049a8f9-fp16`, compute units « Tous »

| mesure | valeur |
| --- | --- |
| chargement (modèle déjà compilé en cache par iOS) | 73,1 ms |
| 1re prédiction | 19,0 ms |
| inférence, 30 runs | médiane **9,2 ms**, p90 10,7 ms |
| prétraitement photo 12 MP (redimensionnement Pillow, 1 cœur) | 239,4 ms |
| mémoire phys_footprint | 31,5 Mo avant → 32,5 Mo après chargement → 176,6 Mo après les runs |

À faire : test de stabilité (50 analyses), vrai chargement à froid (premier lancement après installation),
impact énergétique.

Tests fonctionnels manuels : photo caméra, photo galerie (HEIC), photo en portrait et en paysage,
caméra refusée (réglages), mode avion (l'analyse doit marcher), app construite **sans** modèle
(message d'erreur, pas de chiffres), correction des valeurs puis enregistrement, suppression d'un repas.

## Critères d'acceptation (PRD §11) — état au 2026-11-30

| critère | état |
| --- | --- |
| CalorieK réellement chargé dans l'app | **oui** (benchmark sur iPhone 15, modèle 9049a8f9-fp16) |
| Fonctionne sans serveur / sans internet | oui par construction (aucun code réseau dans le chemin d'analyse) ; à confirmer en mode avion |
| Poids officiels | oui : révision épinglée + SHA-256 en métadonnées, chargement strict |
| Encodeur + tête intégrés | oui : graphe unique image → 5 sorties ; validé par la parité |
| 5 valeurs retournées | oui (`NutritionPrediction`, ordre vérifié à la conversion et au chargement) |
| Core ML comparé à PyTorch | automatisé (CI macOS) ; **pas encore exécuté** |
| Analyse depuis l'interface, résultats affichés | implémenté ; à tester sur l'appareil |
| Stabilité après plusieurs analyses | outil intégré (50 analyses) ; à exécuter |
| Temps d'inférence et mémoire mesurés | **oui** sur iPhone 15 : 9,2 ms d'inférence (médiane), 177 Mo après benchmark |
