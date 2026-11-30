import Charts
import SwiftData
import SwiftUI

struct ProgressScreen: View {
    @Bindable var profile: UserProfile
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]
    @Query(sort: \Meal.createdAt) private var meals: [Meal]
    @State private var showWeightSheet = false

    private struct DayPoint: Identifiable {
        let day: Date
        let calories: Double
        var id: Date { day }
    }

    private var last7Days: [DayPoint] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        return (0..<7).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let total = meals.filter { cal.isDate($0.createdAt, inSameDayAs: day) }.reduce(0) { $0 + $1.totalCalories }
            return DayPoint(day: day, calories: total)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.lg) {
                    weightCard
                    caloriesCard
                }
                .padding(DS.Space.xl)
            }
            .background(DS.Colors.surface.opacity(0.5))
            .navigationTitle("Progrès")
            .sheet(isPresented: $showWeightSheet) {
                LogWeightSheet(initial: profile.weightKg) { kg in
                    context.insert(WeightEntry(weightKg: kg))
                    profile.weightKg = kg
                    profile.recomputeTargets()
                    try? context.save()
                }
                .presentationDetents([.medium])
            }
        }
    }

    private var weightCard: some View {
        VStack(alignment: .leading, spacing: DS.Space.md) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Poids").font(DS.Font.headline)
                    Text("\(profile.weightKg.formatted(.number.precision(.fractionLength(0...1)))) kg").font(DS.Font.number)
                }
                Spacer()
                Button("Ajouter") { showWeightSheet = true }
                    .font(DS.Font.headline)
                    .padding(.horizontal, DS.Space.lg).padding(.vertical, DS.Space.sm)
                    .foregroundStyle(DS.Colors.onAccent)
                    .background(DS.Colors.accent, in: Capsule())
            }
            if weights.count < 2 {
                Text("Ajoutez au moins deux pesées pour voir votre courbe.")
                    .font(DS.Font.footnote).foregroundStyle(DS.Colors.textMuted)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Chart(weights) { entry in
                    LineMark(x: .value("Date", entry.date), y: .value("Poids", entry.weightKg))
                        .interpolationMethod(.catmullRom)
                        .foregroundStyle(DS.Colors.accent)
                    PointMark(x: .value("Date", entry.date), y: .value("Poids", entry.weightKg))
                        .foregroundStyle(DS.Colors.accent)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 180)
            }
        }
        .card(padding: DS.Space.xl)
    }

    private var caloriesCard: some View {
        VStack(alignment: .leading, spacing: DS.Space.md) {
            Text("Calories — 7 derniers jours").font(DS.Font.headline)
            Chart {
                ForEach(last7Days) { point in
                    BarMark(x: .value("Jour", point.day, unit: .day), y: .value("kcal", point.calories))
                        .foregroundStyle(point.calories > Double(profile.targetCalories) ? DS.Colors.danger : DS.Colors.accent)
                        .cornerRadius(6)
                }
                RuleMark(y: .value("Objectif", profile.targetCalories))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
                    .foregroundStyle(DS.Colors.textMuted)
                    .annotation(position: .top, alignment: .leading) {
                        Text("Objectif \(profile.targetCalories)").font(DS.Font.caption).foregroundStyle(DS.Colors.textMuted)
                    }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow))
                }
            }
            .frame(height: 200)
        }
        .card(padding: DS.Space.xl)
    }
}

struct LogWeightSheet: View {
    let initial: Double
    let onSave: (Double) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var tenths = 700

    var body: some View {
        VStack(spacing: DS.Space.lg) {
            Text("Nouvelle pesée").font(DS.Font.title)
            Picker("Poids", selection: $tenths) {
                ForEach(Array(stride(from: 350, through: 2500, by: 1)), id: \.self) { t in
                    Text(String(format: "%.1f kg", Double(t) / 10)).tag(t)
                }
            }
            .pickerStyle(.wheel)
            Button("Enregistrer") {
                onSave(Double(tenths) / 10)
                dismiss()
            }
            .buttonStyle(.primary)
        }
        .padding(DS.Space.xxl)
        .onAppear { tenths = Int((initial * 10).rounded()) }
    }
}
