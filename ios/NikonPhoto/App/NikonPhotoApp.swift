import SwiftUI
import PhotoDomain
import ImageCore

@MainActor @Observable final class Library {
    var data = Catalog()
    var tab = 0
    var failure: String?
    var editor: Session?
    var vault: Vault?
    func start() async {
        do {
            failure = nil
            let service = try await Vault.open()
            data = try await service.catalog()
            vault = service
            #if DEBUG && targetEnvironment(simulator)
            let args = ProcessInfo.processInfo.arguments
            if args.contains("show-import") { tab = 1 }
            if args.contains("show-recipes") { tab = 2 }
            if args.contains("show-studio") || args.contains("show-export") || args.contains("show-templates") {
                try await sample()
            }
            #endif
        } catch { failure = error.localizedDescription }
    }
    func update(_ action: (Vault) async throws -> Void) async throws {
        guard let vault else { throw StudioError("照片库还没有准备好。") }
        try await action(vault)
        data = try await vault.catalog()
    }
    func sample() async throws {
        guard let url = Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"), let vault else {
            throw StudioError("找不到示例图片。")
        }
        let (shot, _) = try await vault.ingest(url, name: "暮色山湖.jpg")
        data = try await vault.catalog()
        editor = Session(shot: shot, initial: .signature)
    }
}

struct Session: Identifiable {
    let id = UUID()
    let shot: Shot
    var design: Design?
    var initial: Frame = Frame()
}
extension Frame {
    static var signature: Frame {
        var frame = Frame()
        for edge in EdgeSide.allCases { frame.setThickness(edge == .bottom ? 1300 : 400, on: edge) }
        var title = Mark(kind: .text, body: "A L P E N G L O W")
        title.font = "Georgia"
        title.size = 4.6
        title.y = 48
        frame.layers = [title]
        return frame
    }
}

@main struct NikonPhotoApp: App {
    @State private var library = Library()
    var body: some Scene {
        WindowGroup {
            @Bindable var model = library
            Group {
                if library.vault != nil {
                    TabView(selection: $model.tab) {
                        Tab("照片库", systemImage: "photo.stack", value: 0) {
                            NavigationStack { Gallery() }
                        }
                        Tab("导入", systemImage: "square.and.arrow.down", value: 1) {
                            NavigationStack { ImportView() }
                        }
                        Tab("色彩方案", systemImage: "swatchpalette", value: 2) {
                            NavigationStack { RecipesView() }
                        }
                    }
                    .fullScreenCover(item: $model.editor) { session in Editor(session: session) }
                } else if let message = library.failure {
                    ContentUnavailableView {
                        Label("无法打开照片库", systemImage: "externaldrive.badge.exclamationmark")
                    } description: { Text(message) } actions: {
                        Button("重试") { Task { await library.start() } }
                    }
                } else {
                    ProgressView("正在打开照片库").task { await library.start() }
                }
            }
            .environment(library)
            .tint(.gold)
            .preferredColorScheme(.dark)
        }
    }
}
