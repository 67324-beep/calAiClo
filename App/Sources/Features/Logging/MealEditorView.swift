import SwiftData
import SwiftUI
import UIKit

/// Review and correct a photo estimate (or enter a meal by hand), then save.
/// The estimate is always presented as an estimate, with where it came from.
struct MealEditorView: View {
    enum Mode {
        case new(estimate: MealEstimate?, photo: UIImage?, date: Date)
        case edit(Meal)
    }

    typealias Refine = (_ correction: String, _ previous: MealEstimate?) async throws -> MealEstimate

    let mode: Mode
    let refine: Refine?
    let onDone: () -> Void

    @Environment(\.modelContext) private var context
    @State private var estimate: MealEstimate?
    @State private var items: [FoodItem] = []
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
    @State private var correction = ""
    @State private var refining = false
    @State private var refineError: String?
    /// "Saisie": the meal typed for Gemini, and the one actually estimated (kept for corrections).
    @State private var mealDescription = ""
    @State private var describedText: String?
    @State private var describing = false
    @State private var describeError: String?

    init(mode: Mode, refine: Refine? = nil, onDone: @escaping () -> Void) {
        self.mode = mode
        self.refine = refine
        self.onDone = onDone
    }

    private var existing: Meal? {
        if case .edit(let m) = mode { return m }
        return nil
    }

    /// Manual entry with nothing estimated yet: offer to estimate it from a description.
    private var canDescribe: Bool {
        if case .new(_, .none, _) = mode { return estimate == nil }
        return false
    }

    /// Corrections re-run the photo analysis, or the description analysis for a meal estimated from text.
    private var activeRefine: Refine? {
        if let refine { return refine }
        guard let described = describedText else { return nil }
        return { correction, previous in
            try await MealAnalyzer.analyze(description: described, correction: correction, previous: previous)
        }
    }

    private var hasPhoto: Bool {
        if case .new(_, let photo, _) = mode { return photo != nil }
        return existing?.photoData != nil
    }

    /// Reference values the "edited" badge and the reset button compare against.
    private var reference: [Double]? {
        if let e = estimate { return e.rawValues }
        if let m = existing, let c = m.estimatedCalories {
            return [c, m.estimatedWeightGrams ?? 0, m.estimatedProteinGrams ?? 0, m.estimatedCarbsGrams ?? 0, m.estimatedFatGrams ?? 0]
        }
        return nil
    }

    private var isEdited: Bool {
        guard let e = reference else { return false }
        return zip(e, [calories, weight, protein, carbs, fat]).contains { abs($0.rounded() - $1) > 0.5 }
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

                if canDescribe { describeBox }

                if reference != nil {
                    EstimateBanner(estimate: estimate, storedModel: existing?.modelVersion, fromPhoto: hasPhoto,
                                   edited: isEdited, reset: resetToEstimate)
                }

                if !items.isEmpty { ingredientList }

                if activeRefine != nil && estimate != nil { refineBox }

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
                    .disabled(!isValid || refining || describing)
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

    // MARK: - Pieces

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

    private var ingredientList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Aliments détectés").font(DS.Font.headline).padding(.bottom, DS.Space.sm)
            ForEach(items) { item in
                HStack(alignment: .firstTextBaseline, spacing: DS.Space.md) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(DS.Font.body)
                        Text("\(item.portion) · \(Int(item.grams.rounded())) g")
                            .font(DS.Font.caption).foregroundStyle(DS.Colors.textMuted)
                    }
                    Spacer()
                    Text("\(Int(item.calories.rounded())) kcal").font(DS.Font.rounded(15, .semibold))
                    if existing == nil {
                        Button { remove(item) } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(DS.Colors.textMuted)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Retirer \(item.name)")
                    }
                }
                .padding(.vertical, DS.Space.sm)
                if item.id != items.last?.id { Divider() }
            }
        }
        .card(padding: DS.Space.md)
    }

    private var describeBox: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            Label("Estimer avec Gemini", systemImage: "sparkles").font(DS.Font.headline)
            Text("Décrivez le plat, et la quantité si vous la connaissez : Gemini remplit les calories et les macros.")
                .font(DS.Font.footnote).foregroundStyle(DS.Colors.textMuted)
            TextField("ex. « une assiette de pâtes carbonara et un verre de vin rouge »", text: $mealDescription, axis: .vertical)
                .lineLimit(2...5)
                .textFieldStyle(.roundedBorder)
            HStack {
                if let describeError {
                    Text(describeError).font(DS.Font.caption).foregroundStyle(DS.Colors.danger)
                }
                Spacer()
                Button {
                    Task { await runDescribe() }
                } label: {
                    if describing { ProgressView() } else { Label("Estimer", systemImage: "sparkles") }
                }
                .disabled(describing || mealDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .card(padding: DS.Space.md)
    }

    private var refineBox: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            Text("Corriger l'analyse").font(DS.Font.headline)
            TextField("ex. « 2 œufs, pas d'huile, grande assiette »", text: $correction, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.roundedBorder)
            HStack {
                if let refineError {
                    Text(refineError).font(DS.Font.caption).foregroundStyle(DS.Colors.danger)
                }
                Spacer()
                Button {
                    Task { await runRefine() }
                } label: {
                    if refining { ProgressView() } else { Label("Recalculer", systemImage: "sparkles") }
                }
                .disabled(refining || correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .card(padding: DS.Space.md)
    }

    // MARK: - Actions

    private func load() {
        guard !loaded else { return }
        loaded = true
        switch mode {
        case .new(let e, _, let date):
            name = Self.defaultName(for: date)
            if let e { apply(e) }
        case .edit(let m):
            name = m.name
            calories = m.calories
            weight = m.weightGrams
            protein = m.proteinGrams
            carbs = m.carbsGrams
            fat = m.fatGrams
            servings = m.servings
            items = m.estimateItems
        }
        fieldsVersion += 1
    }

    private func apply(_ e: MealEstimate) {
        estimate = e
        items = e.items
        if let n = e.mealName { name = n }
        calories = e.calories.rounded(); weight = e.weightGrams.rounded(); protein = e.proteinGrams.rounded()
        carbs = e.carbsGrams.rounded(); fat = e.fatGrams.rounded()
        fieldsVersion += 1
    }

    private func remove(_ item: FoodItem) {
        items.removeAll { $0.id == item.id }
        calories = max(0, calories - item.calories.rounded())
        weight = max(0, weight - item.grams.rounded())
        protein = max(0, protein - item.proteinGrams.rounded())
        carbs = max(0, carbs - item.carbsGrams.rounded())
        fat = max(0, fat - item.fatGrams.rounded())
        fieldsVersion += 1
    }

    private func runDescribe() async {
        let text = mealDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        describing = true
        describeError = nil
        do {
            let result = try await MealAnalyzer.analyze(description: text)
            describedText = text
            apply(result)
        } catch {
            describeError = error.localizedDescription
        }
        describing = false
    }

    private func runRefine() async {
        guard let refine = activeRefine else { return }
        refining = true
        refineError = nil
        do {
            let result = try await refine(correction, estimate)
            apply(result)
            correction = ""
        } catch {
            refineError = error.localizedDescription
        }
        refining = false
    }

    private func resetToEstimate() {
        if let e = estimate {
            apply(e)
            return
        }
        guard let r = reference else { return }
        calories = r[0].rounded(); weight = r[1].rounded(); protein = r[2].rounded(); carbs = r[3].rounded(); fat = r[4].rounded()
        fieldsVersion += 1
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        switch mode {
        case .new(_, let photo, let date):
            var stored = estimate
            stored?.items = items
            let meal = Meal(name: trimmed, createdAt: date, photoData: photo.flatMap(Self.storedJPEG),
                            calories: calories, weightGrams: weight, proteinGrams: protein,
                            carbsGrams: carbs, fatGrams: fat, servings: servings,
                            source: estimate == nil ? .manual : .photo, estimate: stored)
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

    /// Photos are stored downscaled (≤ 1024 px) — analysis always used the original.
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
    let estimate: MealEstimate?
    let storedModel: String?
    /// false when the estimate came from a typed description ("Décrire").
    var fromPhoto = true
    let edited: Bool
    let reset: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "sparkles")
                Text("Estimation IA").font(DS.Font.headline)
                Spacer()
                if edited {
                    Text("Modifiée").font(DS.Font.caption)
                        .padding(.horizontal, DS.Space.sm).padding(.vertical, 2)
                        .background(DS.Colors.surface, in: Capsule())
                }
            }
            Text(detail).font(DS.Font.footnote).foregroundStyle(DS.Colors.textMuted)
            HStack {
                Text(footer).font(DS.Font.caption).foregroundStyle(DS.Colors.textMuted)
                Spacer()
                if edited {
                    Button("Rétablir l'estimation", action: reset).font(DS.Font.caption.weight(.semibold))
                }
            }
        }
        .card(padding: DS.Space.md)
    }

    private var detail: String {
        let source = fromPhoto ? "de la photo" : "de votre description"
        var text = "Aliments et portions estimés à partir \(source), pas une mesure. Corrigez si besoin."
        if let c = estimate?.confidence { text += " Confiance : \(c.label)." }
        if let n = estimate?.notes { text += " \(n)" }
        return text
    }

    private var footer: String {
        if let e = estimate { return "\(e.modelLabel) · \(String(format: "%.1f", e.milliseconds / 1000)) s" }
        return storedModel ?? ""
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
