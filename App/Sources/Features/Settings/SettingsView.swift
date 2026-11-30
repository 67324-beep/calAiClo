import CoreML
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
                    NavigationLink("Modèle hors ligne CalorieK") { ModelDiagnosticsView() }
                }

                Section("À propos") {
                    Text("Avec une clé Gemini, la photo est envoyée à Google pour reconnaître les aliments et estimer les portions. Sans clé ou hors connexion, CalorieK (Dralkh, licence MIT) estime les valeurs sur l'iPhone, sans nommer les aliments.")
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

/// On-device benchmarks for PRD phases 5 and 7 (reference device: iPhone 15).
struct ModelDiagnosticsView: View {
    @State private var status: CalorieKService.Status = .notLoaded
    @State private var metadata: [String: String] = [:]
    @State private var units: MLComputeUnits = .all
    @State private var running = false
    @State private var result: CalorieKService.BenchmarkResult?
    @State private var errorMessage: String?
    @State private var stability: String?

    private let unitOptions: [MLComputeUnits] = [.all, .cpuAndNeuralEngine, .cpuAndGPU, .cpuOnly]

    var body: some View {
        Form {
            Section("Modèle") {
                switch status {
                case .notLoaded: LabeledContent("État", value: "Non chargé")
                case .ready(let version, let ms):
                    LabeledContent("État", value: "Prêt")
                    LabeledContent("Version", value: version)
                    LabeledContent("Chargement", value: String(format: "%.0f ms", ms))
                case .failed(let message):
                    Text(message).foregroundStyle(DS.Colors.danger)
                }
                ForEach(["precision", "source_revision", "checkpoint_sha256"], id: \.self) { key in
                    if let v = metadata[key] {
                        LabeledContent(key, value: v).font(DS.Font.caption).lineLimit(1).truncationMode(.middle)
                    }
                }
            }

            Section {
                Picker("Unités de calcul", selection: $units) {
                    ForEach(unitOptions, id: \.rawValue) { Text($0.label).tag($0) }
                }
                Button(running ? "Mesure en cours…" : "Lancer le benchmark (30 inférences)") { run() }
                    .disabled(running)
                Button("Test de stabilité (50 analyses)") { runStability() }
                    .disabled(running)
            } header: {
                Text("Performances")
            } footer: {
                Text("Mesure le chargement à froid, la latence d'inférence (médiane, p90), le prétraitement d'une photo 12 MP et l'empreinte mémoire.")
            }

            if let result {
                Section("Résultats") {
                    Text(result.report).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                    ShareLink(item: result.report) { Label("Partager les résultats", systemImage: "square.and.arrow.up") }
                }
            }
            if let stability {
                Section("Stabilité") {
                    Text(stability).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                }
            }
            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(DS.Colors.danger) }
            }
        }
        .navigationTitle("CalorieK")
        .task { await refresh() }
    }

    private func refresh() async {
        let service = CalorieKService.shared
        try? await service.prepare()
        status = await service.status
        metadata = await service.metadata
        units = await service.computeUnits
    }

    private func run() {
        running = true
        errorMessage = nil
        Task {
            let service = CalorieKService.shared
            await service.setComputeUnits(units)
            do {
                result = try await service.benchmark(runs: 30)
            } catch {
                errorMessage = error.localizedDescription
            }
            status = await service.status
            metadata = await service.metadata
            running = false
        }
    }

    /// 50 back-to-back full analyses (12 MP decode + preprocess + inference) to check memory stays flat.
    private func runStability() {
        running = true
        errorMessage = nil
        Task {
            let service = CalorieKService.shared
            await service.setComputeUnits(units)
            guard let data = Self.syntheticJPEG() else { running = false; return }
            do {
                try await service.prepare()
                let start = MemoryProbe.footprintMB()
                var peak = start
                var times: [Double] = []
                for _ in 0..<50 {
                    let p = try await service.analyze(imageData: data)
                    times.append(p.preprocessingMilliseconds + p.inferenceMilliseconds)
                    peak = max(peak, MemoryProbe.footprintMB())
                }
                let end = MemoryProbe.footprintMB()
                times.sort()
                stability = String(format: "50 analyses OK\nmémoire début %.0f Mo · pic %.0f Mo · fin %.0f Mo\nlatence totale médiane %.0f ms · max %.0f ms",
                                   start, peak, end, times[times.count / 2], times.last ?? 0)
            } catch {
                errorMessage = error.localizedDescription
            }
            running = false
        }
    }

    private static func syntheticJPEG() -> Data? {
        let size = CGSize(width: 4032, height: 3024)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.systemOrange.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor.systemGreen.setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: 800, y: 500, width: 2400, height: 2000))
        }
        return image.jpegData(compressionQuality: 0.9)
    }
}
