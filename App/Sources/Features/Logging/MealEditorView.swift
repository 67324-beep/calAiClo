import SwiftData
import SwiftUI
import UIKit

/// Review and correct a CalorieK estimate (or enter a meal by hand), then save.
/// The estimate is always presented as an estimate, with its 90 % interval.
struct MealEditorView: View {
    enum Mode {
        case new(prediction: NutritionPrediction?, photo: UIImage?, date: Date)
        case edit(Meal)
    }

    let mode: Mode
    let onDone: () -> Void

    @Environment(\.modelContext) private var context
    @State private var name = ""
    @State private var calories = 0.0
    @State private var weight = 0.0
    @State private var protein = 0.0
    @State private var carbs = 0.0
    @State private var fat = 0.0
    @State private var servings = 1.0
    @State private var loaded = false
    @State private var fieldsVersion = 0
    @State private var confirmDelete = false

    init(mode: Mode, onDone: @escaping () -> Void) {
        self.mode = mode
        self.onDone = onDone
    }

    private var prediction: NutritionPrediction? {
        if case .new(let p, _, _) = mode { return p }
        return nil
    }

    private var existing: Meal? {
        if case .edit(let m) = mode { return m }
        return nil
    }

    private var estimate: [Double]? {
        if let p = prediction { return p.rawValues }
        if let m = existing, let c = m.estimatedCalories {
            return [c, m.estimatedWeightGrams ?? 0, m.estimatedProteinGrams ?? 0, m.estimatedCarbsGrams ?? 0, m.estimatedFatGrams ?? 0]
        }
        return nil
    }

    private var isEdited: Bool {
        guard let e = estimate else { return false }
        return zip(e, [calories, weight, protein, carbs, fat]).contains { abs($0 - $1) > 0.5 }
    }

    private var isValid: Bool {
        let values = [calories, weight, protein, carbs, fat]
        return !name.trimmingCharacters(in: .whitespaces).isEmpty
            && values.allSatisfy { $0.isFinite && $0 >= 0 && $0 < 20_000 }
            && servings > 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.lg) {
                photoHeader
                TextField("Nom du repas", text: $name)
                    .font(DS.Font.title)
                    .submitLabel(.done)
                if estimate != nil { EstimateBanner(prediction: prediction, interval: prediction?.calorieInterval90 ?? NutritionPrediction.defaultInterval90Kcal, edited: isEdited, reset: resetToEstimate) }

                VStack(spacing: DS.Space.md) {
                    NumberField(title: "Calories", unit: "kcal", icon: "flame.fill", tint: DS.Colors.text, value: $calories)
                    NumberField(title: Macro.protein.label, unit: "g", icon: Macro.protein.icon, tint: Macro.protein.color, value: $protein)
                    NumberField(title: Macro.carbs.label, unit: "g", icon: Macro.carbs.icon, tint: Macro.carbs.color, value: $carbs)
                    NumberField(title: Macro.fat.label, unit: "g", icon: Macro.fat.icon, tint: Macro.fat.color, value: $fat)
                    NumberField(title: "Poids estimé", unit: "g", icon: "scalemass", tint: DS.Colors.textMuted, value: $weight)
                }
                .id(fieldsVersion)

                Stepper(value: $servings, in: 0.5...10, step: 0.5) {
                    HStack {
                        Text("Portions").font(DS.Font.headline)
                        Spacer()
                        Text(servings.formatted(.number.precision(.fractionLength(0...1)))).font(DS.Font.rounded(17))
                    }
                }
                .card(padding: DS.Space.md)

                if servings != 1 {
                    Text("Total : \(Int((calories * servings).rounded())) kcal · P \(Int((protein * servings).rounded())) g · G \(Int((carbs * servings).rounded())) g · L \(Int((fat * servings).rounded())) g")
                        .font(DS.Font.footnote).foregroundStyle(DS.Colors.textMuted)
                }

                Button(existing == nil ? "Enregistrer" : "Mettre à jour", action: save)
                    .buttonStyle(.primary)
                    .disabled(!isValid)
                    .padding(.top, DS.Space.sm)

                if existing != nil {
                    Button("Supprimer ce repas", role: .destructive) { confirmDelete = true }
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(DS.Colors.danger)
                }
            }
            .padding(DS.Space.xl)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(DS.Colors.bg)
        .navigationTitle(existing == nil ? "Nouveau repas" : "Modifier le repas")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if existing != nil {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer", action: onDone) }
            }
        }
        .confirmationDialog("Supprimer ce repas ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive, action: delete)
        }
        .onAppear(perform: load)
    }

    @ViewBuilder private var photoHeader: some View {
        if case .new(_, let photo?, _) = mode {
            Image(uiImage: photo).resizable().scaledToFill()
                .frame(maxWidth: .infinity).frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
        } else if let data = existing?.photoData, let image = UIImage(data: data) {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(maxWidth: .infinity).frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        switch mode {
        case .new(let p, _, let date):
            name = Self.defaultName(for: date)
            if let p {
                calories = p.calories.rounded()
                weight = p.weightGrams.rounded()
                protein = p.proteinGrams.rounded()
                carbs = p.carbsGrams.rounded()
                fat = p.fatGrams.rounded()
            }
        case .edit(let m):
            name = m.name
            calories = m.calories
            weight = m.weightGrams
            protein = m.proteinGrams
            carbs = m.carbsGrams
            fat = m.fatGrams
            servings = m.servings
        }
        fieldsVersion += 1
    }

    private func resetToEstimate() {
        guard let e = estimate else { return }
        calories = e[0].rounded(); weight = e[1].rounded(); protein = e[2].rounded(); carbs = e[3].rounded(); fat = e[4].rounded()
        fieldsVersion += 1
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        switch mode {
        case .new(let p, let photo, let date):
            let meal = Meal(name: trimmed, createdAt: date, photoData: photo.flatMap(Self.storedJPEG),
                            calories: calories, weightGrams: weight, proteinGrams: protein,
                            carbsGrams: carbs, fatGrams: fat, servings: servings,
                            source: p == nil ? .manual : .photo, estimate: p)
            context.insert(meal)
        case .edit(let m):
            m.name = trimmed
            m.calories = calories
            m.weightGrams = weight
            m.proteinGrams = protein
            m.carbsGrams = carbs
            m.fatGrams = fat
            m.servings = servings
        }
        try? context.save()
        onDone()
    }

    private func delete() {
        if let m = existing {
            context.delete(m)
            try? context.save()
        }
        onDone()
    }

    /// Photos are stored downscaled (≤ 1024 px) — analysis always used the full-resolution original.
    private static func storedJPEG(_ image: UIImage) -> Data? {
        let maxSide: CGFloat = 1024
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.75)
    }

    static func defaultName(for date: Date) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 4..<11: return "Petit-déjeuner"
        case 11..<15: return "Déjeuner"
        case 15..<18: return "Collation"
        default: return "Dîner"
        }
    }
}

struct EstimateBanner: View {
    let prediction: NutritionPrediction?
    let interval: Double
    let edited: Bool
    let reset: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "sparkles")
                Text("Estimation CalorieK").font(DS.Font.headline)
                Spacer()
                if edited {
                    Text("Modifiée").font(DS.Font.caption)
                        .padding(.horizontal, DS.Space.sm).padding(.vertical, 2)
                        .background(DS.Colors.surface, in: Capsule())
                }
            }
            Text("Valeurs estimées à partir de la photo, pas une mesure. Marge habituelle : ±\(Int(interval.rounded())) kcal (intervalle à 90 %). Le modèle tend à sous-estimer les repas copieux. Corrigez si besoin.")
                .font(DS.Font.footnote).foregroundStyle(DS.Colors.textMuted)
            HStack {
                if let p = prediction {
                    Text("Calculé sur l'iPhone en \(Int(p.inferenceMilliseconds.rounded())) ms")
                        .font(DS.Font.caption).foregroundStyle(DS.Colors.textMuted)
                }
                Spacer()
                if edited {
                    Button("Rétablir l'estimation", action: reset).font(DS.Font.caption.weight(.semibold))
                }
            }
        }
        .card(padding: DS.Space.md)
    }
}

/// Decimal input that accepts "12,5" and "12.5", flags invalid text, and never writes a bad value.
struct NumberField: View {
    let title: String
    let unit: String
    let icon: String
    let tint: Color
    @Binding var value: Double
    @State private var text = ""

    private var invalid: Bool { !text.isEmpty && Self.parse(text) == nil }

    var body: some View {
        HStack(spacing: DS.Space.md) {
            Image(systemName: icon).foregroundStyle(tint).frame(width: 24)
            Text(title).font(DS.Font.body)
            Spacer()
            TextField("0", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .font(DS.Font.rounded(20, .bold))
                .frame(maxWidth: 120)
                .foregroundStyle(invalid ? DS.Colors.danger : DS.Colors.text)
                .onChange(of: text) { _, newValue in
                    if newValue.isEmpty { value = 0 } else if let v = Self.parse(newValue) { value = v }
                }
                .accessibilityLabel("\(title) en \(unit)")
            Text(unit).font(DS.Font.body).foregroundStyle(DS.Colors.textMuted).frame(width: 36, alignment: .leading)
        }
        .padding(.horizontal, DS.Space.lg)
        .frame(minHeight: 56)
        .background(DS.Colors.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous).stroke(invalid ? DS.Colors.danger : .clear, lineWidth: 1.5))
        .onAppear { text = Self.format(value) }
    }

    static func parse(_ s: String) -> Double? {
        let cleaned = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let v = Double(cleaned), v.isFinite, v >= 0 else { return nil }
        return v
    }

    static func format(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}
