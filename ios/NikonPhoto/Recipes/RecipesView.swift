import SwiftUI
import PhotoDomain
import UniformTypeIdentifiers

struct RecipesView: View {
    @Environment(Library.self) private var library
    @State private var cloud = false
    @State private var draft: Recipe?
    @State private var query = ""
    @State private var group = ""
    private var groups: [String] {
        Set(library.data.recipes.map(\.category).filter { !$0.isEmpty }).sorted()
    }
    @State private var favorites = false
    @State private var importing = false
    @State private var error: String?
    @State private var remove: Recipe?
    private var results: [Recipe] {
        library.data.recipes.filter { recipe in
            (group.isEmpty || recipe.category == group) && (!favorites || recipe.favorite) && (query.isEmpty ||
                [recipe.name,recipe.category,recipe.camera,recipe.profile,recipe.notes,recipe.whiteBalance]
                    .joined(separator: " ").localizedCaseInsensitiveContains(query))
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Header(tag: "COLOR NOTES", title: "色彩方案") {
                    Button { importing = true } label: { RoundIcon("square.and.arrow.down") }.accessibilityLabel("导入个人方案")
                    Button { draft = Recipe() } label: { RoundIcon("plus") }.accessibilityLabel("新建个人方案")
                }
                Button { cloud = true } label: {
                    ActionRow(symbol: "camera.filters", title: "影调方案库与相机同步",
                              detail: "\(TonalRecipeCollection.bundled.count) 款可写入方案  ·  已导入 NP3 \(library.data.controls.count)")
                }.buttonStyle(.plain).accessibilityIdentifier("cloud.open")
                if library.data.recipes.isEmpty { introduction }
                else {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("搜索名称、风格或相机", text: $query)
                        Button { favorites.toggle() } label: { Image(systemName: favorites ? "heart.fill" : "heart").frame(width: 40, height: 44) }
                            .accessibilityLabel("只看收藏")
                    }.padding(.horizontal, 12).background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
                    HStack {
                        SectionTitle("我的方案", results.count)
                        if !groups.isEmpty || !group.isEmpty {
                            Menu {
                                Button("全部风格") { group = "" }
                                ForEach(groups, id: \.self) { value in Button(value) { group = value } }
                            } label: { Label(group.isEmpty ? "风格" : group, systemImage: "line.3.horizontal.decrease").lineLimit(1) }
                        }
                    }
                    if results.isEmpty { ContentUnavailableView("没有匹配的方案", systemImage: "magnifyingglass") }
                    LazyVStack(spacing: 14) {
                        ForEach(results) { note in card(note) }
                    }
                }
                Label("个人笔记仅供拍摄参考，不能用作机身优化校准文件。", systemImage: "info.circle")
                    .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
            }.page()
        }
        .background(Color.night.ignoresSafeArea())
        .sheet(isPresented: $cloud) { CloudView() }
        #if DEBUG && targetEnvironment(simulator)
        .onAppear { if ProcessInfo.processInfo.arguments.contains("show-cloud") || ProcessInfo.processInfo.arguments.contains("show-recipe-detail") { cloud = true } }
        #endif
        .sheet(item: $draft) { note in RecipeEditor(note: note) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { response in
            Task {
                do {
                    let url = try response.get()
                    draft = try await library.vault?.readNote(url)
                } catch { self.error = "无法打开，请选择本 App 导出的个人方案 JSON 文件。" }
            }
        }
        .message($error)
        .alert("删除「\(remove?.name ?? "")」？", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }),
               presenting: remove) { recipe in
            Button("删除", role: .destructive) { commit(recipe, remove: true) }
            Button("取消", role: .cancel) {}
        }
    }
    private var introduction: some View {
        VStack(alignment: .leading, spacing: 20) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(colors: [Color(hex:"243448"), Color(hex:"695175"), Color(hex:"E38F6E"), Color(hex:"FFDA97")],
                               startPoint: .bottomLeading, endPoint: .topTrailing)
                HStack(spacing: 7) {
                    ForEach(["293846","64506D","B07570","EA9B70","FFD89A"], id: \.self) { hex in
                        RoundedRectangle(cornerRadius: 6).fill(Color(hex: hex)).frame(height: 112)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.24)))
                    }
                }.padding(15).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .rotationEffect(.degrees(-9)).padding(.horizontal, 46).frame(maxHeight: .infinity)
            }.frame(height: 215).tile(23)
            VStack(alignment: .leading, spacing: 9) {
                Text("记下喜欢的色彩").font(.title2.bold())
                Text("把优化校准、白平衡和拍摄心得放在一起，配上一张实拍参考图，下次拍摄时随手查阅。")
                    .font(.subheadline).foregroundStyle(.secondary).lineSpacing(4)
            }
            Button { draft = Recipe() } label: { Label("新建个人方案", systemImage: "plus") }.buttonStyle(Primary())
                .accessibilityIdentifier("new.recipe")
            Button("从 JSON 文件导入") { importing = true }.frame(maxWidth: .infinity).font(.subheadline.bold())
        }
    }
    private func card(_ note: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let cover = library.data.shots.first(where: { $0.id == note.cover }) {
                Thumb(url: cover.thumb).frame(height: 152).tile(12)
            }
            HStack {
                Text(note.name).font(.headline)
                Spacer()
                Button { var copy = note; copy.favorite.toggle(); commit(copy) } label: {
                    Image(systemName: note.favorite ? "heart.fill" : "heart").frame(width: 38,height: 42)
                }.accessibilityLabel("收藏")
                Menu {
                    Button("编辑") { draft = note }
                    Button("复制为新方案") { var copy = note; copy.id = UUID(); copy.name += " 副本"; draft = copy }
                    Button("删除", role: .destructive) { remove = note }
                } label: { Image(systemName: "ellipsis").frame(width: 38,height: 42) }
            }
            Text([note.camera,note.category,note.profile,note.whiteBalance == "色温" ? "\(note.temperature) K" : note.whiteBalance]
                .filter { !$0.isEmpty }.joined(separator: "  ·  ")).font(.subheadline).foregroundStyle(.secondary)
            if !note.notes.isEmpty { Text(note.notes).font(.footnote).lineLimit(3) }
        }.padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 18))
            .contentShape(Rectangle()).onTapGesture { draft = note }
    }
    private func commit(_ note: Recipe, remove: Bool = false) {
        Task {
            do { try await library.update { try await $0.save(note, remove: remove) } }
            catch { self.error = error.localizedDescription }
        }
    }
}

struct RecipeEditor: View {
    @State var note: Recipe
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var shared: URL?
    var body: some View {
        NavigationStack {
            Form {
                Section("个人方案") {
                    TextField("给方案起个名字", text: $note.name)
                    LabeledContent("相机") { TextField("机型", text: $note.camera).multilineTextAlignment(.trailing) }
                    LabeledContent("风格") { TextField("分类", text: $note.category).multilineTextAlignment(.trailing) }
                    Toggle("收藏", isOn: $note.favorite)
                }
                if !library.data.shots.isEmpty {
                    Section("参考照片 · 仅本机可见") {
                        ScrollView(.horizontal) {
                            LazyHStack {
                                Button("无") { note.cover = nil }.frame(width: 44)
                                ForEach(library.data.shots) { shot in
                                    Button { note.cover = shot.id } label: {
                                        Thumb(url: shot.thumb).frame(width: 72,height: 64).tile(8)
                                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gold, lineWidth: note.cover == shot.id ? 3 : 0))
                                    }
                                }
                            }.buttonStyle(.plain)
                        }
                    }
                }
                Section("拍摄设置") {
                    LabeledContent("优化校准") { TextField("名称", text: $note.profile).multilineTextAlignment(.trailing) }
                    Picker("白平衡", selection: $note.whiteBalance) {
                        ForEach(["自动","自然光自动","直射阳光","阴天","背阴","白炽灯","色温"], id: \.self) { Text($0) }
                    }
                    if note.whiteBalance == "色温" { Stepper("色温  \(note.temperature) K", value: $note.temperature, in: 1000...20000, step: 50) }
                    Stepper("琥珀 / 蓝  \(note.amber)", value: $note.amber, in: -12...12)
                    Stepper("绿 / 洋红  \(note.green)", value: $note.green, in: -12...12)
                    Stepper("对比度  \(note.contrast)", value: $note.contrast, in: -12...12)
                    Stepper("饱和度  \(note.saturation)", value: $note.saturation, in: -12...12)
                    Stepper("锐化  \(note.sharpening)", value: $note.sharpening, in: -12...12)
                    Stepper("清晰度  \(note.clarity)", value: $note.clarity, in: -12...12)
                }
                Section("拍摄笔记") {
                    TextField("光线、场景和其他设置", text: $note.notes, axis: .vertical).lineLimit(3...10)
                }
                Section {
                    if let shared { ShareLink(item: shared) { Label("分享 JSON 文件", systemImage: "square.and.arrow.up") } }
                    else {
                        Button("生成个人方案文件") {
                            Task {
                                do { shared = try await library.vault?.shareNote(note) }
                                catch { self.error = error.localizedDescription }
                            }
                        }.disabled(!note.valid)
                    }
                } footer: { Text("仅包含文字和参数，不含参考照片。参数为个人记录，实际可用范围以相机为准。") }
            }
            .navigationTitle("个人色彩方案").navigationBarTitleDisplayMode(.inline)
            .onChange(of: note) { shared = nil }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        Task {
                            note.name = note.name.trimmingCharacters(in: .whitespacesAndNewlines)
                            note.modified = Date()
                            do { try await library.update { try await $0.save(note) }; dismiss() }
                            catch { self.error = error.localizedDescription }
                        }
                    }.disabled(!note.valid)
                }
            }.message($error)
        }
    }
}
