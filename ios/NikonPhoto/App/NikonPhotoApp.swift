import SwiftUI
import PhotoDomain
import ImageCore

@MainActor @Observable final class Library {
    var data = Catalog()
    var tab = 0
    var pendingCopies = Set<String>()
    var failure: String?
    var editor: Session?
    var afterRecovery: Session?
    var recoveryPrompt: Recovery?
    var vault: Vault?
    func open(_ shot: Shot, project: Design? = nil) {
        if let found = data.recoveries.first(where: { record in record.source == shot.id && (project == nil ? !data.designs.contains(where: { item in item.id == record.id }) : record.id == project?.id) }) {
            recoveryPrompt = found
        } else {
            editor = Session(shot: shot, design: project, initial: project?.frame ?? Frame())
        }
    }
    func start() async {
        do {
            failure = nil
            let service = try await Vault.open()
            data = try await service.catalog()
            #if DEBUG && targetEnvironment(simulator)
            let args = ProcessInfo.processInfo.arguments
            if args.contains("show-camera") || args.contains("show-import") || args.contains("show-review") { tab = 1 }
            if args.contains("show-cloud") || args.contains("show-recipes") || args.contains("show-recipe-detail") { tab = 2 }
            // Publishing the vault removes the loading view and cancels its task.
            // Prepare the test library before starting that transition.
            if args.contains("show-batch") || args.contains("show-exports") || args.contains("show-projects"),
               let url = Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg") {
                let (shot, _) = try await service.ingest(url, name: "暮色山湖.jpg")
                if !args.contains("show-batch") && !data.designs.contains(where: { $0.source != nil }) {
                    let painter = Painter(shot)
                    for preset in FramePresets.choices(for: shot).filter({ ["拍摄手记", "暮色柔焦", "晴日拍立得"].contains($0.name) }) {
                        var project = preset
                        project.source = shot.id
                        let thumb = try await painter.draw(project.frame, maxPixels: 480)
                        try await service.save(project, image: thumb.image)
                    }
                }
                data = try await service.catalog()
            }
            #endif
            vault = service
            #if DEBUG && targetEnvironment(simulator)
            let examples = ["show-blur": "暮色柔焦", "show-milk": "奶油柔光", "show-instant": "晴日拍立得",
                            "show-film": "电影胶片", "show-mail": "旅行信笺", "show-rose": "樱粉留影",
                            "show-gold": "黑金典藏", "show-finder": "雾蓝取景", "show-forest": "森林日记",
                            "show-folio": "侧栏画册"]
            let example = args.compactMap { examples[$0] }.first
            let editorScreens = ["studio", "corners", "aligned", "export", "templates", "text", "icons", "brands", "library", "collection"]
            if example != nil || editorScreens.contains(where: { args.contains("show-"+$0) }) {
                try await sample()
                if let shot = editor?.shot {
                    if let example {
                        editor?.initial = FramePresets.choices(for: shot).first { $0.name == example }?.frame ?? .signature
                    }
                    if args.contains("show-corners") {
                        editor?.initial.photoCornerPercent = 12
                    }
                    if args.contains("show-collection") {
                        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FrameProofs")
                        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        let painter = Painter(shot)
                        let designs = FramePresets.choices(for: shot)
                        try await Task.detached {
                            for (i, design) in designs.enumerated() {
                                let proof = try await painter.draw(design.frame, maxPixels: 960)
                                if !proof.conflicts.isEmpty { throw StudioError(design.name) }
                                let path = folder.appendingPathComponent(String(format: "%02d.jpg", i+1))
                                try Studio.write(proof.image, to: path, jpegQuality: 96, metadataFrom: nil)
                            }
                            try Data().write(to: folder.appendingPathComponent("complete"))
                        }.value
                    }
                    if args.contains("show-aligned") {
                        var example = Frame.signature
                        example.layers[0].bandPosition = .left
                        var name = Mark(kind: .text, body: "")
                        name.bind(.fileName, info: shot.info, fileName: shot.name)
                        name.bandPosition = .right
                        name.size = 3.5
                        example.layers.append(name)
                        editor?.initial = example
                    }
                    if args.contains("show-brands") {
                        var example = Frame.signature
                        var badge = Mark(kind: .icon, body: CameraEmblem.nikonBadge.rawValue)
                        badge.size = 7
                        example.layers = [badge]
                        editor?.initial = example
                    }
                }
            }
            if args.contains("show-recovery"), let first = data.shots.first {
                try await service.autosave(Recovery(id: UUID(), source: first.id, name: "山湖 · 旅行手记", frame: .signature, revision: 1))
                data = try await service.catalog()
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
    var recovery: Recovery?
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
    @State private var recipeCamera = RecipeCameraClient()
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
                    .sheet(item: $model.recoveryPrompt, onDismiss: {
                        if let next = library.afterRecovery { library.afterRecovery = nil; library.editor = next }
                    }) { item in RecoverySheet(item: item) }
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
            .environment(recipeCamera)
            .tint(.gold)
            .preferredColorScheme(.dark)
        }
    }
}
