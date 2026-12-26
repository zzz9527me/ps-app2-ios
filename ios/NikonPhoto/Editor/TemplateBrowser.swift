import SwiftUI
import PhotoDomain

struct TemplateBrowser: View {
    let draft: Draft
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var section = 0
    @State private var group = ""
    @State private var target: Design?
    @State private var name = ""
    @State private var category = ""
    @State private var renaming = false
    @State private var removing = false
    @State private var updating = false
    @State private var busy = false
    @State private var error: String?
    private var templates: [Design] { library.data.designs.filter { $0.source == nil } }
    private var filtered: [Design] {
        let list = templates.filter { item in
            (group.isEmpty || item.category == group) &&
            (section != 1 || item.starred == true) && (section != 2 || item.lastUsed != nil) &&
            (search.isEmpty || (item.name + " " + (item.category ?? "")).localizedCaseInsensitiveContains(search))
        }
        return section == 2 ? list.sorted { ($0.lastUsed ?? .distantPast) > ($1.lastUsed ?? .distantPast) } : list
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Picker("浏览", selection: $section) {
                        Text("全部").tag(0)
                        Text("收藏").tag(1)
                        Text("最近使用").tag(2)
                    }.pickerStyle(.segmented)
                    HStack {
                        TextField("搜索名称或分类", text: $search)
                        Menu {
                            Button("全部分类") { group = "" }
                            ForEach(Set(templates.compactMap(\.category)).sorted(), id: \.self) { value in
                                Button(value) { group = value }
                            }
                        } label: { Label(group.isEmpty ? "分类" : group, systemImage: "line.3.horizontal.decrease").lineLimit(1) }
                    }.padding(14).background(Color.panel).tile(14)
                    if filtered.isEmpty {
                        ContentUnavailableView(templates.isEmpty ? "还没有模板" : "没有匹配的模板",
                            systemImage: "square.grid.2x2",
                            description: Text(templates.isEmpty ? "在编辑器中选择「存为模板」，即可复用设计。" : "试试更改搜索词或分类。"))
                    }
                    LazyVStack(spacing: 12) {
                        ForEach(filtered) { item in card(item) }
                    }
                }.page().padding(.top, 12)
            }
            .background(Color.night.ignoresSafeArea())
            .navigationTitle("我的模板").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("关闭") { dismiss() } }
        }
        .disabled(busy)
        .interactiveDismissDisabled(busy)
        .message($error)
        .alert("名称与分类", isPresented: $renaming) {
            TextField("模板名称", text: $name)
            TextField("分类，例如旅行", text: $category)
            Button("保存") {
                guard var item = target else { return }
                item.name = clean
                let value = category.trimmingCharacters(in: .whitespacesAndNewlines)
                item.category = value.isEmpty ? nil : value
                group = ""
                perform { try await $0.save(item, image: nil) }
            }.disabled(clean.isEmpty || clean.count > 80 || category.count > 24)
            Button("取消", role: .cancel) {}
        }
        .alert("删除「\(target?.name ?? "")」？", isPresented: $removing) {
            Button("删除模板", role: .destructive) {
                if let target { group = ""; perform { try await $0.delete(target) } }
            }
            Button("取消", role: .cancel) {}
        } message: { Text("保留使用此模板创建的项目。") }
        .alert("用当前设计更新「\(target?.name ?? "")」？", isPresented: $updating) {
            Button("更新") {
                guard var item = target, draft.ready else { return }
                item.frame = draft.frame
                item.frame.rawExposure = nil
                item.updated = Date()
                item.ratio = Double(draft.shot.info.width)/Double(draft.shot.info.height)
                perform { vault in
                    let thumb = try await draft.painter.draw(item.frame, background: "262628", maxPixels: 480)
                    try await vault.save(item, image: thumb.image)
                }
            }
            Button("取消", role: .cancel) {}
        }
    }
    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func perform(_ work: @escaping @MainActor (Vault) async throws -> Void) {
        busy = true
        Task {
            defer { busy = false }
            do { try await library.update { try await work($0) } }
            catch { self.error = error.localizedDescription }
        }
    }
    private func card(_ item: Design) -> some View {
        HStack(spacing: 6) {
            Button { draft.apply(item); dismiss() } label: {
                HStack(spacing: 12) {
                    Thumb(url: item.preview, fill: false).frame(width: 76, height: 68).id(item.updated)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.name).font(.headline).lineLimit(2)
                        Text(item.category ?? "未分类").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }.buttonStyle(.plain)
            Button {
                var copy = item
                copy.starred = item.starred != true
                perform { try await $0.save(copy, image: nil) }
            } label: { Image(systemName: item.starred == true ? "heart.fill" : "heart").frame(width: 40,height: 44) }
                .accessibilityLabel(item.starred == true ? "取消收藏" : "收藏")
            Menu {
                Button("名称与分类", systemImage: "tag") {
                    target = item; name = item.name; category = item.category ?? ""; renaming = true
                }
                Button("复制模板", systemImage: "doc.on.doc") {
                    section = 0; search = ""; perform { try await $0.duplicate(item) }
                }
                Button("用当前设计更新", systemImage: "arrow.triangle.2.circlepath") {
                    target = item; updating = true
                }.disabled(!draft.ready)
                Button("删除", systemImage: "trash", role: .destructive) { target = item; removing = true }
            } label: { Image(systemName: "ellipsis").frame(width: 40, height: 44) }
        }.padding(12).background(Color.panel).tile(16)
    }
}
