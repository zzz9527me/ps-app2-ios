import SwiftUI

struct RecoverySheet: View {
    let item: Recovery
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var confirm = false
    @State private var error: String?
    @State private var preview: CGImage?
    private var shot: Shot? { library.data.shots.first { $0.id == item.source } }
    private var project: Design? { library.data.designs.first { $0.id == item.id } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("继续上次编辑").font(.title2.bold())
                    Spacer()
                    Button { dismiss() } label: { RoundIcon("xmark") }.accessibilityLabel("关闭")
                }
                if let shot {
                    ZStack {
                        if let preview { Image(decorative: preview, scale: 1).resizable().scaledToFit() }
                        else { Thumb(url: shot.thumb, fill: false) }
                    }.frame(maxWidth: .infinity).frame(height: 210)
                    VStack(alignment: .leading, spacing: 7) {
                        Text(item.name).font(.headline)
                        Text(shot.name).lineLimit(2).foregroundStyle(.secondary)
                        Label(item.updated.formatted(date: .abbreviated, time: .standard), systemImage: "clock")
                            .foregroundStyle(Color.gold)
                        if let project {
                            Text("上次手动保存于 \(project.updated.formatted())").foregroundStyle(.secondary)
                        }
                    }.font(.subheadline)
                    Button("恢复草稿") { open(shot, recover: true) }
                        .buttonStyle(Primary()).accessibilityIdentifier("draft.restore")
                } else {
                    Text("原片已移除，重新导入同一文件即可恢复编辑。").foregroundStyle(.secondary)
                }
                Button(project == nil ? "放弃草稿" : "放弃草稿，回到手动版", role: .destructive) { confirm = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.page()
        }
        .background(Color.night.ignoresSafeArea())
        .presentationDetents([.fraction(0.82), .large])
        .message($error)
        .task {
            if let shot { preview = try? await Painter(shot).draw(item.frame, maxPixels: 800).image }
        }
        .alert("确定放弃这份草稿？", isPresented: $confirm) {
            Button("放弃草稿", role: .destructive) {
                Task {
                    do {
                        try await library.update { try await $0.discard(item.id) }
                        if let shot, project != nil { open(shot, recover: false) } else { dismiss() }
                    } catch { self.error = error.localizedDescription }
                }
            }
            Button("取消", role: .cancel) {}
        } message: { Text("放弃后无法恢复这些修改，原片和手动保存的项目会保留。") }
    }
    private func open(_ shot: Shot, recover: Bool) {
        library.afterRecovery = Session(shot: shot, design: project,
            initial: recover ? item.frame : (project?.frame ?? item.frame), recovery: recover ? item : nil)
        dismiss()
    }
}
