import SwiftUI
import UIKit

struct LoggingRequest: Identifiable {
    enum PhotoInput {
        case camera(UIImage)   // pixels + UIImage.Orientation
        case library(Data)     // encoded HEIC/JPEG/PNG with EXIF
    }
    enum Kind {
        case photo(PhotoInput)
        case describe   // the user types what they ate, Gemini estimates it
        case manual
    }
    let id = UUID()
    let kind: Kind
}

/// Photo (or typed description) → Gemini analysis → editable result → save. Presented full screen.
struct LogMealFlow: View {
    let request: LoggingRequest
    let mealDate: Date

    private enum Phase {
        case describing
        case analyzing
        case failed(String)
        case editing(MealEstimate?)
    }

    @Environment(\.dismiss) private var dismiss
    @State private var phase: Phase = .analyzing
    @State private var photo: UIImage?
    @State private var jpeg: Data?
    @State private var mealDescription = ""
    @State private var started = false

    init(request: LoggingRequest, mealDate: Date) {
        self.request = request
        self.mealDate = mealDate
        // Open straight on the text field for "Décrire", without a flash of the analysing screen.
        if case .describe = request.kind {
            _phase = State(initialValue: .describing)
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .describing:
                    DescribeMealView(text: $mealDescription) { Task { await analyze() } }
                case .analyzing:
                    AnalyzingView(photo: photo)
                case .failed(let message):
                    AnalysisErrorView(message: message,
                                      retry: { Task { await analyze() } },
                                      manual: { phase = .editing(nil) })
                case .editing(let estimate):
                    MealEditorView(mode: .new(estimate: estimate, photo: photo, date: mealDate),
                                   refine: refineAction) { dismiss() }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            // Unstructured task on purpose: SwiftUI cancels a `.task` whenever the cover is briefly
            // torn down, which happens when it is presented while the photo picker is still closing.
            // That cancelled the Gemini request (URLError.cancelled → "Pas de connexion : annulé")
            // for every gallery photo, and `started` kept it from ever running again.
            Task { await start() }
        }
    }

    /// "Corriger l'analyse": re-runs the vision model with the user's text correction (errors stay inline).
    private var refineAction: MealEditorView.Refine? {
        guard VisionSettings.hasAPIKey else { return nil }
        if let jpeg {
            return { correction, previous in
                try await MealAnalyzer.analyze(jpeg: jpeg, correction: correction, previous: previous)
            }
        }
        let description = trimmedDescription
        guard !description.isEmpty else { return nil }
        return { correction, previous in
            try await MealAnalyzer.analyze(description: description, correction: correction, previous: previous)
        }
    }

    private var trimmedDescription: String {
        mealDescription.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func start() async {
        switch request.kind {
        case .manual:
            phase = .editing(nil)
        case .describe:
            phase = .describing
        case .photo(let input):
            switch input {
            case .camera(let image): photo = image
            case .library(let data): photo = UIImage(data: data)
            }
            jpeg = await Task.detached(priority: .userInitiated) { MealAnalyzer.prepareJPEG(input) }.value
            await analyze()
        }
    }

    private func analyze() async {
        let estimateTask: () async throws -> MealEstimate
        if case .describe = request.kind {
            let description = trimmedDescription
            guard !description.isEmpty else {
                phase = .describing
                return
            }
            estimateTask = { try await MealAnalyzer.analyze(description: description) }
        } else if let jpeg {
            estimateTask = { try await MealAnalyzer.analyze(jpeg: jpeg) }
        } else {
            phase = .failed("Cette photo n'a pas pu être lue.")
            return
        }
        phase = .analyzing
        do {
            let estimate = try await estimateTask()
            withAnimation(DS.Motion.base) { phase = .editing(estimate) }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}

struct AnalyzingView: View {
    let photo: UIImage?
    @State private var scan = false

    var body: some View {
        VStack(spacing: DS.Space.xxl) {
            ZStack {
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                } else {
                    DS.Colors.surface
                    Image(systemName: "text.bubble").font(.system(size: 64)).foregroundStyle(DS.Colors.textMuted)
                }
                LinearGradient(colors: [.clear, .white.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 80)
                    .offset(y: scan ? 140 : -140)
                    .blendMode(.plusLighter)
            }
            .frame(width: 300, height: 300)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg, style: .continuous))
            .onAppear {
                withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { scan = true }
            }
            VStack(spacing: DS.Space.sm) {
                ProgressView()
                Text(photo == nil ? "Analyse de votre repas…" : "Analyse de votre assiette…").font(DS.Font.headline)
                Text("Reconnaissance des aliments et des portions par Gemini.")
                    .font(DS.Font.footnote).foregroundStyle(DS.Colors.textMuted).multilineTextAlignment(.center)
            }
        }
        .padding(DS.Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.Colors.bg)
        .accessibilityElement(children: .combine)
    }
}

/// "Décrire": the user types the meal ("une assiette de pâtes carbonara et un verre de vin rouge").
struct DescribeMealView: View {
    @Binding var text: String
    let analyze: () -> Void
    @FocusState private var focused: Bool

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.lg) {
            Text("Qu'avez-vous mangé ?").font(DS.Font.title)
            Text("Décrivez le plat, et la quantité si vous la connaissez. Gemini estime les calories et les macros.")
                .font(DS.Font.footnote).foregroundStyle(DS.Colors.textMuted)
            TextField("ex. « une assiette de pâtes carbonara et un verre de vin rouge »", text: $text, axis: .vertical)
                .lineLimit(3...6)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
            Button("Analyser") {
                focused = false
                analyze()
            }
            .buttonStyle(.primary)
            .disabled(isEmpty)
            Spacer()
        }
        .padding(DS.Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DS.Colors.bg)
        .onAppear { focused = true }
    }
}

struct AnalysisErrorView: View {
    let message: String
    let retry: () -> Void
    let manual: () -> Void

    var body: some View {
        VStack(spacing: DS.Space.lg) {
            Image(systemName: "exclamationmark.triangle.fill").font(.largeTitle).foregroundStyle(DS.Colors.danger)
            Text("Analyse impossible").font(DS.Font.title)
            Text(message).font(DS.Font.body).foregroundStyle(DS.Colors.textMuted).multilineTextAlignment(.center)
            Button("Réessayer", action: retry).buttonStyle(.primary)
            Button("Saisir manuellement", action: manual).buttonStyle(.secondary)
        }
        .padding(DS.Space.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.Colors.bg)
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
