import AVFoundation
import PhotosUI
import SwiftData
import SwiftUI

struct HomeView: View {
    @Bindable var profile: UserProfile
    @Query(sort: \Meal.createdAt, order: .reverse) private var meals: [Meal]

    @State private var selectedDate = Calendar.current.startOfDay(for: .now)
    @State private var showAddMenu = false
    @State private var pendingChoice: AddChoice?
    @State private var showCamera = false
    @State private var capturedImage: UIImage?
    @State private var showLibrary = false
    @State private var libraryItem: PhotosPickerItem?
    @State private var logging: LoggingRequest?
    @State private var editingMeal: Meal?
    @State private var alertMessage: String?

    private var dayMeals: [Meal] {
        meals.filter { Calendar.current.isDate($0.createdAt, inSameDayAs: selectedDate) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.lg) {
                    WeekStrip(selectedDate: $selectedDate, loggedDays: loggedDays)
                    let totals = DayTotals(meals: dayMeals)
                    CalorieRingCard(consumed: totals.calories, target: Double(profile.targetCalories))
                    HStack(spacing: DS.Space.md) {
                        MacroCard(macro: .protein, consumed: totals.protein, target: Double(profile.targetProtein))
                        MacroCard(macro: .carbs, consumed: totals.carbs, target: Double(profile.targetCarbs))
                        MacroCard(macro: .fat, consumed: totals.fat, target: Double(profile.targetFat))
                    }
                    Text(Calendar.current.isDateInToday(selectedDate) ? "Aujourd'hui" : selectedDate.formatted(.dateTime.weekday(.wide).day().month()))
                        .font(DS.Font.title)
                        .padding(.top, DS.Space.sm)
                    if dayMeals.isEmpty {
                        EmptyMealsView()
                    } else {
                        ForEach(dayMeals) { meal in
                            Button { editingMeal = meal } label: { MealRow(meal: meal) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, DS.Space.xl)
                .padding(.bottom, 120)
            }
            .background(DS.Colors.surface.opacity(0.5))
            .navigationTitle("CalAi")
            .overlay(alignment: .bottomTrailing) { fab }
        }
        // 1. choose how to log
        .sheet(isPresented: $showAddMenu, onDismiss: startPendingChoice) {
            AddMealMenu { choice in
                pendingChoice = choice
                showAddMenu = false
            }
            .presentationDetents([.height(250)])
            .presentationDragIndicator(.visible)
        }
        // 2a. camera
        .fullScreenCover(isPresented: $showCamera, onDismiss: {
            if let image = capturedImage {
                capturedImage = nil
                logging = LoggingRequest(kind: .photo(.camera(image)))
            }
        }) {
            CameraPicker { capturedImage = $0 }.ignoresSafeArea()
        }
        // 2b. library
        .photosPicker(isPresented: $showLibrary, selection: $libraryItem, matching: .images, preferredItemEncoding: .current)
        .onChange(of: libraryItem) { _, item in
            guard let item else { return }
            Task {
                do {
                    if let data = try await item.loadTransferable(type: Data.self) {
                        // Let the picker finish closing first: presenting the analysis cover during its
                        // dismissal animation makes SwiftUI tear the cover down and rebuild it.
                        try? await Task.sleep(for: .milliseconds(600))
                        logging = LoggingRequest(kind: .photo(.library(data)))
                    } else {
                        alertMessage = "Cette photo n'a pas pu être chargée."
                    }
                } catch {
                    alertMessage = "Cette photo n'a pas pu être chargée : \(error.localizedDescription)"
                }
                libraryItem = nil
            }
        }
        // 3. analyse + edit + save
        .fullScreenCover(item: $logging) { request in
            LogMealFlow(request: request, mealDate: mealDate)
        }
        .sheet(item: $editingMeal) { meal in
            NavigationStack { MealEditorView(mode: .edit(meal)) { editingMeal = nil } }
        }
        .alert("Oups", isPresented: Binding(get: { alertMessage != nil }, set: { if !$0 { alertMessage = nil } })) {
            Button("Réglages") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
    }

    private var fab: some View {
        Button { showAddMenu = true } label: {
            Image(systemName: "plus")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(DS.Colors.onAccent)
                .frame(width: 64, height: 64)
                .background(DS.Colors.accent, in: Circle())
                .shadow(color: .black.opacity(0.2), radius: 12, y: 8)
        }
        .padding(DS.Space.xxl)
        .accessibilityLabel("Ajouter un repas")
    }

    private var loggedDays: Set<Date> {
        Set(meals.map { Calendar.current.startOfDay(for: $0.createdAt) })
    }

    /// Logged meals land on the selected day, at the current time of day.
    private var mealDate: Date {
        let cal = Calendar.current
        if cal.isDateInToday(selectedDate) { return .now }
        let time = cal.dateComponents([.hour, .minute, .second], from: .now)
        return cal.date(byAdding: time, to: cal.startOfDay(for: selectedDate)) ?? selectedDate
    }

    private func startPendingChoice() {
        guard let choice = pendingChoice else { return }
        pendingChoice = nil
        switch choice {
        case .camera:
            guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                alertMessage = "Aucun appareil photo disponible sur cet appareil."
                return
            }
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .denied, .restricted:
                alertMessage = "L'accès à l'appareil photo est refusé. Autorisez-le dans Réglages pour scanner un repas."
            default:
                showCamera = true
            }
        case .library:
            showLibrary = true
        case .describe:
            logging = LoggingRequest(kind: .describe)
        case .manual:
            logging = LoggingRequest(kind: .manual)
        }
    }
}

// MARK: - Pieces

struct WeekStrip: View {
    @Binding var selectedDate: Date
    let loggedDays: Set<Date>

    private var days: [Date] {
        let cal = Calendar.current
        let start = cal.dateInterval(of: .weekOfYear, for: selectedDate)?.start ?? selectedDate
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    var body: some View {
        HStack(spacing: DS.Space.xs) {
            shiftButton(-7, "chevron.left", "Semaine précédente")
            ForEach(days, id: \.self) { day in
                let selected = Calendar.current.isDate(day, inSameDayAs: selectedDate)
                let future = day > .now
                Button {
                    selectedDate = Calendar.current.startOfDay(for: day)
                } label: {
                    VStack(spacing: DS.Space.xs) {
                        Text(day.formatted(.dateTime.weekday(.narrow))).font(DS.Font.caption)
                        Text(day.formatted(.dateTime.day())).font(DS.Font.rounded(16))
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(selected ? DS.Colors.accent : .clear))
                            .overlay(Circle().strokeBorder(DS.Colors.border, style: StrokeStyle(lineWidth: 1, dash: loggedDays.contains(Calendar.current.startOfDay(for: day)) ? [] : [3])))
                            .foregroundStyle(selected ? DS.Colors.onAccent : DS.Colors.text)
                    }
                    .frame(maxWidth: .infinity)
                    .foregroundStyle(DS.Colors.textMuted)
                    .opacity(future ? 0.4 : 1)
                }
                .buttonStyle(.plain)
                .disabled(future)
                .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
            }
            shiftButton(7, "chevron.right", "Semaine suivante")
                .disabled(days.last.map { $0 >= Calendar.current.startOfDay(for: .now) } ?? true)
        }
        .padding(.vertical, DS.Space.sm)
    }

    private func shiftButton(_ delta: Int, _ icon: String, _ label: String) -> some View {
        Button {
            if let d = Calendar.current.date(byAdding: .day, value: delta, to: selectedDate) {
                selectedDate = min(Calendar.current.startOfDay(for: d), Calendar.current.startOfDay(for: .now))
            }
        } label: {
            Image(systemName: icon).font(.footnote.weight(.semibold)).frame(width: 24, height: 44)
        }
        .foregroundStyle(DS.Colors.textMuted)
        .accessibilityLabel(label)
    }
}

struct CalorieRingCard: View {
    let consumed: Double
    let target: Double

    var body: some View {
        let left = target - consumed
        HStack {
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                Text("\(Int(abs(left).rounded()))").font(DS.Font.display).contentTransition(.numericText())
                Text(left >= 0 ? "Calories restantes" : "Calories au-dessus de l'objectif")
                    .font(DS.Font.body)
                    .foregroundStyle(left >= 0 ? DS.Colors.textMuted : DS.Colors.danger)
                Text("\(Int(consumed.rounded())) / \(Int(target)) kcal").font(DS.Font.caption).foregroundStyle(DS.Colors.textMuted)
            }
            Spacer()
            ProgressRing(progress: target > 0 ? consumed / target : 0,
                         color: left >= 0 ? DS.Colors.accent : DS.Colors.danger, lineWidth: 10) {
                Image(systemName: "flame.fill").font(.title2).foregroundStyle(DS.Colors.text)
            }
            .frame(width: 96, height: 96)
        }
        .card(padding: DS.Space.xl)
        .accessibilityElement(children: .combine)
    }
}

struct MacroCard: View {
    let macro: Macro
    let consumed: Double
    let target: Double

    var body: some View {
        let left = target - consumed
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            Text("\(Int(abs(left).rounded())) g").font(DS.Font.rounded(20, .bold))
            Text(left >= 0 ? "\(macro.label) restants" : "\(macro.label) en trop")
                .font(DS.Font.caption).foregroundStyle(DS.Colors.textMuted)
                .lineLimit(2, reservesSpace: true)
            ProgressRing(progress: target > 0 ? consumed / target : 0, color: macro.color, lineWidth: 6) {
                Image(systemName: macro.icon).font(.footnote).foregroundStyle(macro.color)
            }
            .frame(width: 52, height: 52)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: DS.Space.md)
        .accessibilityElement(children: .combine)
    }
}

struct MealRow: View {
    let meal: Meal

    var body: some View {
        HStack(spacing: DS.Space.md) {
            MealThumbnail(data: meal.photoData)
                .frame(width: 72, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.sm, style: .continuous))
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                HStack {
                    Text(meal.name).font(DS.Font.headline).lineLimit(1)
                    Spacer()
                    Text(meal.createdAt.formatted(date: .omitted, time: .shortened))
                        .font(DS.Font.caption).foregroundStyle(DS.Colors.textMuted)
                }
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill").font(.caption)
                    Text("\(Int(meal.totalCalories.rounded())) kcal").font(DS.Font.rounded(15))
                    if meal.source == .photo {
                        Text("estimé").font(DS.Font.caption).foregroundStyle(DS.Colors.textMuted)
                    }
                }
                HStack(spacing: DS.Space.md) {
                    MacroChip(macro: .protein, grams: meal.totalProtein)
                    MacroChip(macro: .carbs, grams: meal.totalCarbs)
                    MacroChip(macro: .fat, grams: meal.totalFat)
                }
            }
        }
        .foregroundStyle(DS.Colors.text)
        .card(padding: DS.Space.md)
    }
}

struct MealThumbnail: View {
    let data: Data?
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            DS.Colors.surface
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "fork.knife").foregroundStyle(DS.Colors.textMuted)
            }
        }
        .task(id: data) {
            guard let data else { image = nil; return }
            image = await Task.detached(priority: .utility) {
                UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 160, height: 160))
            }.value
        }
    }
}

struct EmptyMealsView: View {
    var body: some View {
        VStack(spacing: DS.Space.sm) {
            Image(systemName: "camera.viewfinder").font(.largeTitle).foregroundStyle(DS.Colors.textMuted)
            Text("Aucun repas enregistré").font(DS.Font.headline)
            Text("Touchez + pour photographier votre assiette ou saisir un repas.")
                .font(DS.Font.footnote).foregroundStyle(DS.Colors.textMuted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, DS.Space.xxxl)
        .card()
    }
}

// MARK: - Add menu

enum AddChoice { case camera, library, describe, manual }

struct AddMealMenu: View {
    let onChoose: (AddChoice) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.lg) {
            Text("Ajouter un repas").font(DS.Font.title)
            HStack(spacing: DS.Space.md) {
                tile("Scanner", "camera.fill", .camera)
                tile("Galerie", "photo.on.rectangle", .library)
                tile("Décrire", "text.bubble", .describe)
                tile("Saisie", "square.and.pencil", .manual)
            }
        }
        .padding(DS.Space.xxl)
    }

    private func tile(_ title: String, _ icon: String, _ choice: AddChoice) -> some View {
        Button { onChoose(choice) } label: {
            VStack(spacing: DS.Space.sm) {
                Image(systemName: icon).font(.title2)
                Text(title).font(DS.Font.headline).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 100)
            .foregroundStyle(DS.Colors.text)
            .background(DS.Colors.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
