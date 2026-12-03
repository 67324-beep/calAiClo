import SwiftData
import SwiftUI

struct SettingsView: View {
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var context
    @State private var confirmReset = false
    @State private var hasKey = VisionSettings.hasAPIKey

    var body: some View {
        NavigationStack {
            Form {
                Section("Profil") {
                    Picker("Sexe", selection: Binding(get: { profile.sex }, set: { profile.sex = $0 })) {
                        ForEach(Sex.allCases) { Text($0.label).tag($0) }
                    }
                    DatePicker("Date de naissance", selection: $profile.birthDate, displayedComponents: .date)
                    Stepper("Taille : \(Int(profile.heightCm)) cm", value: $profile.heightCm, in: 120...220, step: 1)
                    Stepper("Poids : \(profile.weightKg.formatted(.number.precision(.fractionLength(0...1)))) kg",
                            value: $profile.weightKg, in: 35...250, step: 0.5)
                    Picker("Activité", selection: Binding(get: { profile.activity }, set: { profile.activity = $0 })) {
                        ForEach(ActivityLevel.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Objectif", selection: Binding(get: { profile.goal }, set: { profile.goal = $0 })) {
                        ForEach(Goal.allCases) { Text($0.label).tag($0) }
                    }
                    Button("Recalculer mes objectifs") { profile.recomputeTargets() }
                }

                Section {
                    Stepper("Calories : \(profile.targetCalories) kcal", value: $profile.targetCalories, in: 800...6000, step: 50)
                    Stepper("Protéines : \(profile.targetProtein) g", value: $profile.targetProtein, in: 0...400, step: 5)
                    Stepper("Glucides : \(profile.targetCarbs) g", value: $profile.targetCarbs, in: 0...800, step: 5)
                    Stepper("Lipides : \(profile.targetFat) g", value: $profile.targetFat, in: 0...300, step: 5)
                } header: {
                    Text("Objectifs quotidiens")
                } footer: {
                    Text("Recommandations générales, pas un avis médical.")
                }

                Section("Analyse des photos") {
                    NavigationLink {
                        VisionSettingsView()
                    } label: {
                        LabeledContent("Analyse IA", value: hasKey ? "Activée" : "Clé requise")
                    }
                }

                Section("À propos") {
                    Text("Chaque photo est envoyée à Google Gemini, qui reconnaît les aliments et estime les portions. Les valeurs sont des estimations, toujours modifiables. Une connexion internet est nécessaire pour analyser une photo.")
                        .font(DS.Font.footnote).foregroundStyle(DS.Colors.textMuted)
                    Button("Effacer toutes les données", role: .destructive) { confirmReset = true }
                }
            }
            .navigationTitle("Réglages")
            .onAppear { hasKey = VisionSettings.hasAPIKey }
            .onDisappear { try? context.save() }
            .confirmationDialog("Effacer le profil, les repas et les pesées ? Cette action est définitive.",
                                isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Tout effacer", role: .destructive, action: resetAll)
            }
        }
    }

    private func resetAll() {
        try? context.delete(model: Meal.self)
        try? context.delete(model: WeightEntry.self)
        try? context.delete(model: UserProfile.self)
        try? context.save()
    }
}

/// API key (Keychain), model and depth for the Gemini vision analysis.
struct VisionSettingsView: View {
    @State private var keyField = ""
    @State private var savedKey = VisionSettings.hasAPIKey
    @State private var model = VisionSettings.model
    @State private var deep = VisionSettings.deepAnalysis
    @State private var testing = false
    @State private var testResult: String?

    var body: some View {
        Form {
            Section {
                if savedKey {
                    LabeledContent("Clé API", value: "Enregistrée")
                    Button("Supprimer la clé", role: .destructive) {
                        VisionSettings.apiKey = nil
                        savedKey = false
                        testResult = nil
                    }
                } else {
                    SecureField("AIza…", text: $keyField)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Enregistrer la clé") {
                        VisionSettings.apiKey = keyField
                        keyField = ""
                        savedKey = VisionSettings.hasAPIKey
                    }
                    .disabled(keyField.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("Clé API Gemini (gratuite)")
            } footer: {
                Text("Créez une clé gratuite sur aistudio.google.com (bouton « Get API key », sans carte bancaire). Elle est stockée dans le trousseau de l'iPhone. Chaque photo analysée est envoyée à Google ; en version gratuite, Google peut s'en servir pour améliorer ses produits. Si le quota gratuit d'un modèle est épuisé, l'app passe au suivant.")
            }

            Section {
                Picker("Modèle", selection: $model) {
                    ForEach(VisionModel.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
                Toggle("Analyse approfondie", isOn: $deep)
            } header: {
                Text("Modèle de vision")
            } footer: {
                Text("L'analyse approfondie estime les portions avec plus de soin, mais elle est plus lente et consomme plus de quota.")
            }

            if savedKey {
                Section {
                    Button(testing ? "Test en cours…" : "Tester avec une photo d'exemple") { runTest() }
                        .disabled(testing)
                    if let testResult {
                        Text(testResult).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                    }
                }
            }
        }
        .navigationTitle("Analyse IA")
        .onChange(of: model) { _, v in VisionSettings.model = v }
        .onChange(of: deep) { _, v in VisionSettings.deepAnalysis = v }
    }

    /// Sends a synthetic picture (a drawn apple and a glass) to check the key and the round trip.
    private func runTest() {
        testing = true
        testResult = nil
        Task {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let size = CGSize(width: 800, height: 600)
            let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                UIColor.white.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
                UIColor.systemRed.setFill(); ctx.cgContext.fillEllipse(in: CGRect(x: 150, y: 200, width: 260, height: 250))
                UIColor.brown.setFill(); ctx.fill(CGRect(x: 272, y: 150, width: 16, height: 60))
                UIColor.systemGreen.setFill(); ctx.cgContext.fillEllipse(in: CGRect(x: 290, y: 140, width: 70, height: 35))
            }
            do {
                guard let jpeg = GeminiVisionService.prepareJPEG(image) else { throw GeminiVisionService.VisionError.invalidImage }
                let e = try await GeminiVisionService.shared.analyze(jpeg: jpeg)
                let list = e.items.map { "\($0.name) \(Int($0.grams.rounded())) g → \(Int($0.calories.rounded())) kcal" }
                    .joined(separator: "\n")
                testResult = "OK · \(e.modelLabel) · \(String(format: "%.1f", e.milliseconds / 1000)) s\n\(list)"
            } catch {
                testResult = error.localizedDescription
            }
            testing = false
        }
    }
}
