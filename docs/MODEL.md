# Analyse des repas dans CalAi

## Pourquoi Gemini

Le modèle embarqué CalorieK a été essayé puis retiré (2026-12-03) : il ne nomme aucun aliment, il sort
5 nombres, et il n'a vu que des plateaux de la cafétéria Nutrition5k photographiés du dessus ; en test réel
il « ne détectait rien ». CalAI, d'après ce que ses fondateurs ont dit publiquement,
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
  ├─ pas de clé, hors ligne, clé refusée, tous les quotas épuisés → écran d'erreur avec la raison,
  │    « Réessayer » ou « Saisir manuellement »
  └─ « aucun aliment » → écran d'erreur (jamais de chiffres inventés)
Éditeur : liste des aliments (suppression d'un aliment), champ « Corriger l'analyse » qui relance
le modèle avec la correction en texte, valeurs modifiables, aliments enregistrés avec le repas.
```

Coût : gratuit dans les limites quotidiennes de l'offre gratuite (par projet Google, remise à zéro à minuit,
heure du Pacifique). En payant, avec les prix publiés au 2026-11-30, gemini-3.1-flash-lite coûte environ
0,25 $ par million de tokens en entrée et 1,50 $ en sortie, soit de l'ordre de 0,0005 à 0,001 $ par photo.
En version gratuite, Google peut utiliser les requêtes pour améliorer ses produits ; l'app le dit dans les Réglages.
La clé est stockée dans le trousseau sur iOS (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) et, sur
Android, chiffrée en AES-GCM avec une clé du Keystore Android.
Réglages → Analyse IA → « Tester avec une photo d'exemple » vérifie la clé et l'aller-retour.

## Android

Même logique, en Kotlin : `android/app/src/main/java/com/example/calai/ai/GeminiVisionService.kt` (même
requête, même schéma, même chaîne de modèles et mêmes messages d'erreur), `ImagePrep.kt` (orientation EXIF,
JPEG ≤ 1024 px). Données : un fichier `data.json` (écriture atomique) et les photos dans le stockage privé
de l'app. L'appareil photo passe par l'app Caméra du téléphone (aucune permission caméra demandée).
