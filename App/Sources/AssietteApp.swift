import SwiftData
import SwiftUI

@main
struct AssietteApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .task(priority: .utility) {
                    // Load (and compile for the Neural Engine) once at launch, off the main thread.
                    await CalorieKService.shared.warmUp()
                }
        }
        .modelContainer(for: [UserProfile.self, Meal.self, WeightEntry.self])
    }
}

struct RootView: View {
    @Query private var profiles: [UserProfile]

    var body: some View {
        Group {
            if let profile = profiles.first {
                MainTabView(profile: profile)
            } else {
                OnboardingView()
            }
        }
        .tint(DS.Colors.accent)
    }
}

struct MainTabView: View {
    @Bindable var profile: UserProfile

    var body: some View {
        TabView {
            HomeView(profile: profile)
                .tabItem { Label("Accueil", systemImage: "house.fill") }
            ProgressScreen(profile: profile)
                .tabItem { Label("Progrès", systemImage: "chart.line.uptrend.xyaxis") }
            SettingsView(profile: profile)
                .tabItem { Label("Réglages", systemImage: "gearshape.fill") }
        }
    }
}
