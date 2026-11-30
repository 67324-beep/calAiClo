import SwiftData
import SwiftUI

struct OnboardingView: View {
    private enum Step: Int, CaseIterable {
        case welcome, sex, birthDate, body, activity, goal, plan
    }

    @Environment(\.modelContext) private var context
    @State private var step: Step = .welcome
    @State private var sex: Sex?
    @State private var birthDate = Calendar.current.date(byAdding: .year, value: -30, to: .now) ?? .now
    @State private var heightCm = 170
    @State private var weightKg = 70
    @State private var activity: ActivityLevel?
    @State private var goal: Goal?

    private var maxBirthDate: Date { Calendar.current.date(byAdding: .year, value: -13, to: .now) ?? .now }
    private var minBirthDate: Date { Calendar.current.date(byAdding: .year, value: -100, to: .now) ?? .now }

    var body: some View {
        VStack(spacing: 0) {
            if step != .welcome {
                header
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content }
                    .padding(.horizontal, DS.Space.xxl)
                    .padding(.top, DS.Space.xxl)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            Button(step == .plan ? "C'est parti" : (step == .welcome ? "Commencer" : "Continuer"), action: next)
                .buttonStyle(.primary)
                .disabled(!canContinue)
                .padding(DS.Space.xxl)
        }
        .background(DS.Colors.bg)
        .animation(DS.Motion.base, value: step)
    }

    private var header: some View {
        HStack(spacing: DS.Space.lg) {
            Button {
                if let prev = Step(rawValue: step.rawValue - 1) { step = prev }
            } label: {
                Image(systemName: "chevron.left").font(.headline)
                    .frame(width: 40, height: 40)
                    .background(DS.Colors.surface, in: Circle())
            }
            .accessibilityLabel("Retour")
            ProgressView(value: Double(step.rawValue), total: Double(Step.allCases.count - 1))
                .tint(DS.Colors.accent)
        }
        .foregroundStyle(DS.Colors.text)
        .padding(.horizontal, DS.Space.xxl)
        .padding(.top, DS.Space.sm)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome:
            VStack(alignment: .leading, spacing: DS.Space.lg) {
                Spacer(minLength: 80)
                Image(systemName: "fork.knife.circle.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(DS.Colors.accent)
                Text("Assiette").font(DS.Font.display)
                Text("Photographiez votre assiette, obtenez une estimation des calories et des macros — calculée directement sur votre iPhone, sans serveur.")
                    .font(DS.Font.body).foregroundStyle(DS.Colors.textMuted)
            }
        case .sex:
            question("Votre sexe", "Il sert au calcul de votre métabolisme de base.")
            VStack(spacing: DS.Space.md) {
                ForEach(Sex.allCases) { s in
                    OptionCard(title: s.label, isSelected: sex == s) { sex = s }
                }
            }
        case .birthDate:
            question("Votre date de naissance", "Votre âge influence vos besoins énergétiques.")
            DatePicker("Date de naissance", selection: $birthDate, in: minBirthDate...maxBirthDate, displayedComponents: .date)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
        case .body:
            question("Taille et poids", "Vous pourrez les modifier à tout moment.")
            HStack {
                VStack {
                    Text("Taille").font(DS.Font.headline)
                    Picker("Taille", selection: $heightCm) {
                        ForEach(120...220, id: \.self) { Text("\($0) cm").tag($0) }
                    }
                    .pickerStyle(.wheel)
                }
                VStack {
                    Text("Poids").font(DS.Font.headline)
                    Picker("Poids", selection: $weightKg) {
                        ForEach(35...200, id: \.self) { Text("\($0) kg").tag($0) }
                    }
                    .pickerStyle(.wheel)
                }
            }
        case .activity:
            question("Votre niveau d'activité", "En moyenne, sur une semaine.")
            VStack(spacing: DS.Space.md) {
                ForEach(ActivityLevel.allCases) { a in
                    OptionCard(title: a.label, subtitle: a.detail, isSelected: activity == a) { activity = a }
                }
            }
        case .goal:
            question("Votre objectif", "Nous ajustons votre apport quotidien en conséquence.")
            VStack(spacing: DS.Space.md) {
                ForEach(Goal.allCases) { g in
                    OptionCard(title: g.label, systemImage: g.icon, isSelected: goal == g) { goal = g }
                }
            }
        case .plan:
            question("Votre plan est prêt", "Recommandation quotidienne, modifiable dans les réglages.")
            PlanSummary(targets: computedTargets)
        }
    }

    private func question(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            Text(title).font(DS.Font.title)
            Text(subtitle).font(DS.Font.body).foregroundStyle(DS.Colors.textMuted)
        }
        .padding(.bottom, DS.Space.xxl)
    }

    private var canContinue: Bool {
        switch step {
        case .sex: return sex != nil
        case .activity: return activity != nil
        case .goal: return goal != nil
        default: return true
        }
    }

    private var age: Int { Calendar.current.dateComponents([.year], from: birthDate, to: .now).year ?? 30 }

    private var computedTargets: NutritionTargets {
        NutritionTargets.compute(sex: sex ?? .male, age: age, heightCm: Double(heightCm), weightKg: Double(weightKg),
                                 activity: activity ?? .light, goal: goal ?? .maintain)
    }

    private func next() {
        if let nextStep = Step(rawValue: step.rawValue + 1) {
            step = nextStep
            return
        }
        let profile = UserProfile(sex: sex ?? .male, birthDate: birthDate, heightCm: Double(heightCm),
                                  weightKg: Double(weightKg), activity: activity ?? .light, goal: goal ?? .maintain)
        context.insert(profile)
        context.insert(WeightEntry(weightKg: Double(weightKg)))
        try? context.save()
    }
}

struct PlanSummary: View {
    let targets: NutritionTargets

    var body: some View {
        VStack(spacing: DS.Space.lg) {
            HStack {
                VStack(alignment: .leading) {
                    Text("\(targets.calories)").font(DS.Font.display)
                    Text("kcal par jour").font(DS.Font.body).foregroundStyle(DS.Colors.textMuted)
                }
                Spacer()
                Image(systemName: "flame.fill").font(.largeTitle)
            }
            .card(padding: DS.Space.xl)
            HStack(spacing: DS.Space.md) {
                macro(.protein, targets.protein)
                macro(.carbs, targets.carbs)
                macro(.fat, targets.fat)
            }
        }
    }

    private func macro(_ m: Macro, _ grams: Int) -> some View {
        VStack(alignment: .leading, spacing: DS.Space.xs) {
            Image(systemName: m.icon).foregroundStyle(m.color)
            Text("\(grams) g").font(DS.Font.rounded(20, .bold))
            Text(m.label).font(DS.Font.caption).foregroundStyle(DS.Colors.textMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: DS.Space.md)
    }
}
