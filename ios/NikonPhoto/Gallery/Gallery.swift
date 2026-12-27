import SwiftUI
import ImageCore
import PhotoDomain

struct Gallery: View {
    @Environment(Library.self) private var library
    @State private var pageIndex = 0
    @State private var favorites = false
    @State private var oldest = false
    @State private var large = true
    @State private var error: String?
    @State private var removing: Design?
    @State private var busy = false

    @State private var batch: BatchPlan?
    @State private var exporting = false
    @State private var search = ""
    @State private var format = ""
    @State private var searching = false

    private var photos: [Shot] {
        let shots = library.data.shots.filter { shot in
            (!favorites || shot.favorite) && (format.isEmpty || format == shot.info.format) &&
            (search.isEmpty || [shot.name,shot.info.camera,shot.info.lens,shot.info.date].joined(separator: " ").localizedCaseInsensitiveContains(search))
        }
        return oldest ? Array(shots.reversed()) : shots
    }
    private var projects: [Design] { library.data.designs.filter { $0.source != nil } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Header(tag: "PHOTO LIBRARY", title: "照片库") {
                    if !library.data.shots.isEmpty {
                        if pageIndex == 0 {
                            Button { searching.toggle(); if !searching { search = "" } } label: {
                                RoundIcon(searching ? "xmark" : "magnifyingglass")
                            }.accessibilityLabel("搜索照片")
                        }
                        Menu {
                            Picker("格式", selection: $format) {
                                Text("全部格式").tag("")
                                ForEach(Vault.trial ? ["JPEG","HEIF","PNG","NEF"] : ["JPEG","HEIF","PNG"], id: \.self) { Text($0).tag($0) }
                            }
                            Toggle("仅看收藏", isOn: $favorites)
                            Toggle("最早导入在前", isOn: $oldest)
                            Toggle("大缩略图", isOn: $large)
                        } label: { RoundIcon("slider.horizontal.3") }.accessibilityLabel("显示设置")
                    }
                    Button { library.tab = 1 } label: { RoundIcon("plus") }.accessibilityLabel("导入照片")
                }
                if library.data.shots.isEmpty && projects.isEmpty && library.data.recoveries.isEmpty && library.data.batches.isEmpty { welcome }
                else {
                    Picker("内容", selection: $pageIndex) {
                        Text("照片  \(photos.count)").tag(0)
                        Text("相框项目  \(projects.count)").tag(1)
                    }.pickerStyle(.segmented)
                    if pageIndex == 1 && !projects.isEmpty {
                        HStack {
                            Text("已保存的项目").foregroundStyle(.secondary)
                            Spacer()
                            Button { exporting = true } label: {
                                Label("批量导出", systemImage: "square.and.arrow.down")
                            }.accessibilityIdentifier("projects.export")
                        }.font(.subheadline.weight(.semibold))
                    }
                    progressCards
                    if pageIndex == 0 {
                        if searching {
                            TextField("搜索文件名、机型、镜头或日期", text: $search)
                                .padding(14).background(Color.panel).tile(14)
                        }
                        if !photos.isEmpty || favorites || !format.isEmpty {
                            HStack {
                                if favorites || !format.isEmpty {
                                    Button { format = ""; favorites = false } label: {
                                        Label([favorites ? "收藏" : "", format].filter { !$0.isEmpty }.joined(separator: " · "), systemImage: "xmark.circle.fill")
                                    }
                                } else { Text("已导入").foregroundStyle(.secondary) }
                                Spacer()
                                Button { batch = BatchPlan() } label: {
                                    Label("批量套框", systemImage: "rectangle.stack.badge.plus")
                                }.disabled(photos.isEmpty).accessibilityIdentifier("batch.open")
                            }.font(.subheadline.weight(.semibold))
                        }
                        grid
                    } else { projectList }
                }
            }.page()
        }
        .background(Color.night.ignoresSafeArea())
        .sheet(isPresented: $exporting) { BatchExportView(catalog: library.data) }
        .sheet(item: $batch) { item in BatchView(plan: item, photos: photos) }
        #if DEBUG && targetEnvironment(simulator)
        .onChange(of: photos.isEmpty, initial: true) { _, empty in
            if ProcessInfo.processInfo.arguments.contains("show-batch") && !empty { batch = BatchPlan() }
        }
        .onChange(of: projects.isEmpty, initial: true) { _, empty in
            guard !empty else { return }
            let args = ProcessInfo.processInfo.arguments
            if args.contains("show-projects") || args.contains("show-exports") { pageIndex = 1 }
            if args.contains("show-exports") { exporting = true }
        }
        #endif
        .message($error)
        .alert("删除项目「\(removing?.name ?? "")」？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
               presenting: removing) { design in
            Button("删除项目", role: .destructive) { Task {
                do { try await library.update { try await $0.delete(design) } }
                catch { self.error = error.localizedDescription }
            } }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("同时删除这个项目的自动草稿。照片和已导出的文件会保留。") }
    }
    @ViewBuilder private var progressCards: some View {
        if !library.data.recoveries.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle("未完成的设计", library.data.recoveries.count)
                ForEach(library.data.recoveries) { item in
                    Button { library.recoveryPrompt = item } label: {
                        HStack(spacing: 12) {
                            if let shot = library.data.shots.first(where: { $0.id == item.source }) {
                                Thumb(url: shot.thumb).frame(width: 58, height: 58).tile(10)
                            }
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.name).font(.headline).lineLimit(1)
                                Text(item.updated.formatted(date: .abbreviated, time: .standard))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("查看草稿").font(.footnote.bold()).foregroundStyle(Color.gold)
                        }.padding(12).background(Color.panel).tile(16)
                    }.buttonStyle(.plain).accessibilityIdentifier("draft.open")
                }
            }
        }
        ForEach(library.data.batches) { plan in
            Button { batch = plan } label: {
                ActionRow(symbol: "rectangle.stack", title: plan.name,
                          detail: "批量套框 · 已创建 \(plan.count(.created)) / \(plan.rows.count)  ·  查看结果")
            }.buttonStyle(.plain)
        }
    }
    private var welcome: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(spacing: 0) {
                if let url = Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg") {
                    Thumb(url: url, limit: 1440).aspectRatio(1.38, contentMode: .fit)
                }
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("暮色山湖").font(.headline)
                        Text("ALPENGLOW").tracking(2.8).font(.system(size: 10, weight: .medium, design: .serif))
                    }
                    Spacer()
                    Image(systemName: "mountain.2.fill").font(.title2)
                }.foregroundStyle(Color.night).padding(.horizontal, 8).padding(.top, 16).padding(.bottom, 6)
            }
            .padding(13).background(Color(hex: "F3EFE6"), in: RoundedRectangle(cornerRadius: 9))
            .shadow(color: .black.opacity(0.3), radius: 14, y: 8)
            .frame(maxWidth: 480)
            VStack(alignment: .leading, spacing: 9) {
                Text("library.empty").font(.title2.bold()).accessibilityIdentifier("library.empty")
                Text("导入照片，为它加上相框和落款。原片始终保留。")
                    .font(.subheadline).foregroundStyle(.secondary).lineSpacing(4)
            }
            VStack(spacing: 8) {
                Button { library.tab = 1 } label: { Label("导入照片", systemImage: "plus") }.buttonStyle(Primary())
                Button {
                    busy = true
                    Task {
                        defer { busy = false }
                        do { try await library.sample() } catch { self.error = error.localizedDescription }
                    }
                } label: {
                    Label("用示例试试", systemImage: "wand.and.stars").font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 46)
                }.accessibilityIdentifier("try.sample").disabled(busy)
            }
        }.frame(maxWidth: .infinity)
    }
    @ViewBuilder private var grid: some View {
        if photos.isEmpty {
            if favorites || !format.isEmpty || !search.isEmpty {
                ContentUnavailableView("没有匹配的照片", systemImage: "magnifyingglass")
            }
            else { welcome }
        } else if photos.count == 1, let shot = photos.first, large {
            VStack(alignment: .leading, spacing: 16) {
                NavigationLink { ShotDetail(shot: shot) } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Thumb(url: shot.original, limit: 1300)
                            .aspectRatio(max(0.85, min(1.6, CGFloat(shot.info.width)/CGFloat(shot.info.height))), contentMode: .fit)
                        HStack {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(shot.name).font(.headline).lineLimit(1)
                                Text("\(shot.info.format)   ·   \(shot.info.dimensions) px")
                                    .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if shot.favorite { Image(systemName: "heart.fill").foregroundStyle(Color.gold) }
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }.padding(16)
                    }.background(Color.panel).tile(18)
                }.buttonStyle(.plain).accessibilityIdentifier("gallery.photo")
                Button { library.open(shot) } label: {
                    Label("设计相框", systemImage: "rectangle.inset.filled")
                }.buttonStyle(Primary())
                Button { library.tab = 1 } label: {
                    Label("继续导入", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44)
                }.font(.subheadline.bold())
            }
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: large ? 2 : 3), spacing: 10) {
                ForEach(photos) { shot in
                    NavigationLink {
                        ShotDetail(shot: shot)
                    } label: {
                        Thumb(url: shot.thumb).aspectRatio(large ? 0.86 : 1, contentMode: .fit)
                            .overlay(alignment: .bottomLeading) {
                                HStack {
                                    Text(shot.info.format).font(.system(size: 10, weight: .bold, design: .monospaced)).tracking(1)
                                    Spacer()
                                    if shot.favorite { Image(systemName: "heart.fill").font(.footnote) }
                                }.padding(11).padding(.top, 20)
                                .background(LinearGradient(colors: [.clear,.black.opacity(0.72)], startPoint: .top, endPoint: .bottom))
                            }.tile(14).accessibilityLabel(shot.name)
                    }.buttonStyle(.plain)
                }
            }
        }
    }
    @ViewBuilder private var projectList: some View {
        if projects.isEmpty {
            ContentUnavailableView("还没有项目", systemImage: "rectangle.inset.filled",
                description: Text("打开照片，编辑相框后轻点保存。"))
        }
        ForEach(projects) { project in
            let shot = library.data.shots.first { $0.id == project.source }
            HStack {
                Button {
                    if let shot { library.open(shot, project: project) }
                    else { error = "请重新导入同一份原文件，即可重新关联这个项目。" }
                } label: {
                    HStack(spacing: 12) {
                        Thumb(url: project.preview, fill: false).frame(width: 78, height: 72).id(project.updated)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(project.name).lineLimit(2).font(.headline)
                            Text(shot?.name ?? "原片缺失 · 请重新导入").foregroundStyle(.secondary).font(.caption).lineLimit(1)
                        }
                        Spacer()
                    }
                }.buttonStyle(.plain)
                Button(role: .destructive) { removing = project } label: { Image(systemName: "trash").frame(width: 44, height: 44) }
            }
        }
    }
}

struct ShotDetail: View {
    let shot: Shot
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var confirm = false
    @State private var error: String?
    private var current: Shot { library.data.shots.first { $0.id == shot.id } ?? shot }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Thumb(url: shot.original, limit: 2200, fill: false)
                    .aspectRatio(CGFloat(shot.info.width)/CGFloat(shot.info.height), contentMode: .fit)
                    .frame(maxHeight: 530).tile(12)
                HStack {
                    Text(shot.name).font(.headline).lineLimit(2)
                    Spacer()
                    Button {
                        var changed = current
                        changed.favorite.toggle()
                        Task {
                            do { try await library.update { try await $0.save(changed) } }
                            catch { self.error = error.localizedDescription }
                        }
                    } label: { RoundIcon(current.favorite ? "heart.fill" : "heart") }.accessibilityLabel("收藏")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(shot.info.format)   ·   \(shot.info.dimensions)   ·   \(ByteCountFormatter.string(fromByteCount: Int64(shot.bytes), countStyle: .file))")
                    let details = [shot.info.camera, shot.info.lens, shot.info.exposure, shot.info.date,
                                   shot.info.profile == "未标记" ? "色彩配置未标记，请核对预览颜色" : shot.info.profile]
                    ForEach(details.indices, id: \.self) { i in
                        let value = details[i]
                        if !value.isEmpty { Text(value) }
                    }
                }.foregroundStyle(.secondary).font(.subheadline)
                Button { library.open(current) } label: {
                    Label("设计相框", systemImage: "rectangle.inset.filled")
                }.buttonStyle(Primary()).accessibilityIdentifier("create.frame")
                ForEach(library.data.designs.filter { $0.source == shot.id }) { design in
                    Button { library.open(current, project: design) } label: {
                        ActionRow(symbol: "pencil", title: design.name, detail: "继续编辑 · \(design.updated.formatted())")
                    }.buttonStyle(.plain)
                }
                if !current.albumCopy {
                    Button("将原片副本存入系统相册") {
                        Task {
                            do { try await library.saveCopy(current); error = "已存入系统相册。" }
                            catch { self.error = error.localizedDescription }
                        }
                    }.frame(maxWidth: .infinity, minHeight: 44)
                }
            }.page()
        }
        .navigationTitle("照片详情").navigationBarTitleDisplayMode(.inline)
        .background(Color.night.ignoresSafeArea())
        .toolbar { Button("移除", systemImage: "trash", role: .destructive) { confirm = true } }
        .message($error)
        .alert("从 App 移除「\(shot.name)」？", isPresented: $confirm) {
            Button("移除副本", role: .destructive) {
                Task {
                    do { try await library.update { try await $0.delete(shot) }; dismiss() }
                    catch { self.error = error.localizedDescription }
                }
            }
            Button("取消", role: .cancel) {}
        } message: { Text("外部原片和系统相册不受影响。保留项目，重新导入相同文件后可继续编辑。") }
    }
}
