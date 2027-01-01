import SwiftUI
import UniformTypeIdentifiers
import PhotoDomain

struct CloudView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cloud.region.global") private var international = false
    @State private var files = false
    @State private var pickingFolder = false
    @State private var link = ""
    @State private var message: String?
    @State private var pending: SavedControl?
    @State private var removing: SavedControl?
    @State private var checking: SavedControl?
    @State private var working: Task<Void,Never>?
    @State private var query = ""
    @State private var page = 0
    @State private var category = "全部"
    @State private var debugDetail = false
    private let presets = TonalRecipeCollection.bundled.presets
    private var website: URL { international ? ControlFile.global : ControlFile.china }
    private var controls: [SavedControl] {
        library.data.controls.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.origin.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Picker("类型", selection: $page) {
                        Text("影调方案库").tag(0)
                        Text("优化校准文件").tag(1)
                    }.pickerStyle(.segmented).disabled(working != nil)
                    if page == 0 { recipes } else { fileLibrary }
                }.page().padding(.top, 12)
            }
            .navigationTitle("色彩方案与相机同步").navigationBarTitleDisplayMode(.inline)
            .background(Color.night.ignoresSafeArea())
            .navigationDestination(for: TonalRecipe.self) { RecipeDetailView(recipe: $0) }
            .navigationDestination(isPresented: $debugDetail) {
                if let recipe = presets.first(where: { $0.id == "soft-portrait" }) { RecipeDetailView(recipe: recipe) }
            }
            .toolbar { Button("完成") { dismiss() }.disabled(working != nil) }
            .fileImporter(isPresented: $files, allowedContentTypes: [.data]) { result in
                guard let url = selected(result) else { return }
                run { store in
                    let data = try await store.localControl(url)
                    try await store.addControl(data)
                    return "已存入本地库 · \(data.title)"
                }
            }
            .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
                guard let folder = selected(result), let file = pending else { return }
                run { store in
                    let name = try await store.exportControl(file, root: folder)
                    return "已写入并回读 NIKON/CUSTOMPC/\(name)。请安全移除存储卡，回到机身载入并核对名称。"
                }
            }
            .message($message)
            .alert("从手机移除文件？", isPresented: presenting($removing), presenting: removing) { file in
                Button("移除", role: .destructive) { run { store in try await store.removeControl(file); return nil } }
                Button("取消", role: .cancel) {}
            } message: { _ in Text("卡内副本和机身中的优化校准会保留。") }
            .alert("已在机身上核对？", isPresented: presenting($checking), presenting: checking) { file in
                Button("记录手动核对") { run { store in try await store.markChecked(file); return nil } }
                Button("取消", role: .cancel) {}
            } message: { file in Text("请在机身上确认已载入「\(file.title)」。这里只记录你的核对时间，App 无法读取机身清单。") }
            #if DEBUG && targetEnvironment(simulator)
            .onAppear { if ProcessInfo.processInfo.arguments.contains("show-recipe-detail") { debugDetail = true } }
            #endif
        }
        .interactiveDismissDisabled(working != nil)
    }

    private var recipes: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "camera.filters").font(.title2).foregroundStyle(Color.gold)
                    Spacer()
                    Text("\(presets.count) 款 · 可直接写入").font(.caption.bold()).foregroundStyle(.black)
                        .padding(.horizontal, 10).padding(.vertical, 6).background(Color.gold, in: Capsule())
                }
                Text("影调方案库").font(.title2.bold())
                Text("离线内置人像、风光、街拍、胶片、电影感、黑白等标准优化校准。选择方案后，可通过相机热点写入 Z50II 的 C1–C9，再从机身读回校验。")
                    .font(.subheadline).foregroundStyle(.secondary).lineSpacing(3)
            }.padding(18).background(LinearGradient(colors: [Color(hex: "263548"), .panel], startPoint: .topLeading,
                                                    endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 21))

            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索方案名称或风格", text: $query)
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.foregroundStyle(.secondary) }
            }.padding(.horizontal, 12).background(Color.panel, in: RoundedRectangle(cornerRadius: 14))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(categories, id: \.self) { name in
                        Button(name) { category = name }
                            .font(.caption.bold()).foregroundStyle(category == name ? Color.black : Color.white)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(category == name ? Color.gold : Color.panel, in: Capsule())
                    }
                }
            }
            HStack { SectionTitle("选择方案", filtered.count) }
            if filtered.isEmpty { ContentUnavailableView("没有匹配的方案", systemImage: "camera.filters") }
            LazyVStack(spacing: 12) { ForEach(filtered) { recipeRow($0) } }

            VStack(alignment: .leading, spacing: 12) {
                Text("更多尼康官方云创配方").font(.headline)
                Text("官方 Imaging Recipe 可由尼康账号与联网相机直接同步。本入口继续使用尼康官方服务，不需要向本 App 提供账号密码。")
                    .font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
                Picker("账号地区", selection: $international) {
                    Text("中国大陆").tag(false)
                    Text("国际站").tag(true)
                }.pickerStyle(.segmented)
                Link(destination: website) {
                    Label("打开尼康云创", systemImage: "arrow.up.right.square")
                        .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 46).foregroundStyle(Color.gold)
                        .background(Color.gold.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                }.accessibilityIdentifier("cloud.official")
            }.padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 18))
        }
    }

    private var categories: [String] {
        var seen = Set<String>()
        return ["全部"] + presets.compactMap { seen.insert($0.cat).inserted ? $0.cat : nil }
    }
    private var filtered: [TonalRecipe] {
        presets.filter { recipe in
            (category == "全部" || recipe.cat == category) &&
            (query.isEmpty || [recipe.name, recipe.cat, recipe.desc].joined(separator: " ").localizedCaseInsensitiveContains(query))
        }
    }
    private func recipeRow(_ recipe: TonalRecipe) -> some View {
        NavigationLink(value: recipe) {
            HStack(spacing: 14) {
                Image(systemName: "camera.filters").font(.title3).foregroundStyle(Color.gold)
                    .frame(width: 44, height: 52).background(Color.gold.opacity(0.1), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text(recipe.name).font(.headline).foregroundStyle(.white)
                    Text(recipe.desc).font(.footnote).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                    Text(recipe.cat).font(.caption2.bold()).foregroundStyle(Color.gold)
                }
                Spacer(minLength: 4)
                VStack(spacing: 3) {
                    Image(systemName: "square.and.arrow.down").foregroundStyle(Color.gold)
                    Text("详情").font(.caption2.bold()).foregroundStyle(Color.gold)
                }
            }.padding(14).background(Color.panel, in: RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).accessibilityIdentifier("recipe.library.\(recipe.id)")
    }

    @ViewBuilder private var fileLibrary: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("独立的 NP3 文件").font(.headline)
            Text("仅使用有权保存和导入的文件。支持结构可识别的 0310 版本。独立优化校准不包含整份云创配方。")
                .font(.footnote).foregroundStyle(.secondary)
            Button("从文件导入 NP3") { files = true }.buttonStyle(Primary()).accessibilityIdentifier("control.import")
            DisclosureGroup("从尼康网站下载文件") {
                VStack(alignment: .leading, spacing: 12) {
                    Text("仅接受尼康站点提供的 HTTPS 原文件直链。网页、需要登录的地址和跳转链接请使用“影调方案库”底部的官方云创入口。")
                        .font(.footnote).foregroundStyle(.secondary)
                    TextField("https://…/文件名.NP3", text: $link)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                    Button("下载并校验") {
                        guard let url = ControlFile.downloadURL(link) else { return }
                        run { store in
                            let file = try await ControlDownload.get(url)
                            try Task.checkCancellation()
                            try await store.addControl(file)
                            link = ""
                            return "已下载到本地库 · \(file.title)"
                        }
                    }.disabled(ControlFile.downloadURL(link) == nil)
                }.padding(.top, 8)
            }
        }.padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 18)).disabled(working != nil)
        if working != nil {
            HStack { ProgressView(); Text("正在处理…"); Spacer(); Button("停止") { working?.cancel() } }
        }
        SectionTitle("手机上的优化校准", library.data.controls.count)
        if library.data.controls.isEmpty {
            Text("导入后可以离线查看，并将原文件另存到读卡器中的存储卡。")
                .foregroundStyle(.secondary).font(.subheadline)
        } else {
            TextField("搜索名称或来源", text: $query).textFieldStyle(.roundedBorder)
            if controls.isEmpty { Text("没有匹配的文件") }
            ForEach(controls) { file in card(file) }
        }
        Text("导出时选择包含 DCIM 的存储卡根目录。将新建 NIKON/CUSTOMPC 下的空闲编号文件。插回相机后，选择“管理优化校准 → 载入/保存 → 复制到照相机”，选择空位并确认。具体支持情况以机身为准。")
            .font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
    }

    private func card(_ file: SavedControl) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(file.title).font(.headline)
                Spacer()
                Button { removing = file } label: { Image(systemName: "trash").frame(width: 42,height: 42) }.accessibilityLabel("移除本地文件")
            }
            Text("\(file.origin)  ·  \(file.bytes.count) B  ·  \(file.saved.formatted(date: .abbreviated,time: .omitted))")
                .font(.footnote).foregroundStyle(.secondary)
            Text("SHA-256  " + String(file.id.prefix(12))).font(.caption.monospaced()).foregroundStyle(.secondary)
            if let name = file.exported {
                Text("上次存卡  \(name)").font(.subheadline)
                if let date = file.checked {
                    Text("手动核对于 \(date.formatted())").font(.caption).foregroundStyle(.secondary)
                } else {
                    Button("已在机身载入，记录核对") { checking = file }
                }
            }
            Button { pending = file; pickingFolder = true } label: { Label("另存至存储卡", systemImage: "sdcard") }
                .buttonStyle(.bordered)
        }.padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 18)).disabled(working != nil)
    }

    private func presenting(_ value: Binding<SavedControl?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
    private func selected(_ result: Result<URL,Error>) -> URL? {
        do { return try result.get() }
        catch {
            if (error as NSError).code != NSUserCancelledError { message = error.localizedDescription }
            return nil
        }
    }
    private func run(_ action: @escaping @MainActor (Vault) async throws -> String?) {
        guard working == nil, let service = library.vault else { return }
        working = Task {
            defer { working = nil }
            do {
                let result = try await action(service)
                library.data = try await service.catalog()
                message = result
            } catch { message = Task.isCancelled ? "操作已取消。" : error.localizedDescription }
        }
    }
}
