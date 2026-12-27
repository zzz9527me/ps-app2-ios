import SwiftUI
import PhotoDomain
import ImageCore

enum FramePresets {
    static let groups = FrameMotif.allCases.reduce(into: [String]()) { result, motif in
        if result.last != motif.catalog.group { result.append(motif.catalog.group) }
    } + ["光影", "胶片", "画册", "经典"]

    static func chosenFrame(_ index: Int, for shot: Shot) -> Frame {
        let offset = index - originalCount
        if FrameMotif.allCases.indices.contains(offset) {
            return CollectionFrame.make(FrameMotif.allCases[offset], info: shot.info)
        }
        return originals(for: shot)[index].frame
    }
    private static let originalCount = 14
    static func choices(for shot: Shot) -> [Design] {
        let info = shot.info
        return originals(for: shot) + FrameMotif.allCases.map { motif in
            Design(name: motif.catalog.name, source: nil, frame: CollectionFrame.make(motif, info: info),
                   ratio: Double(info.width)/Double(info.height), category: motif.catalog.group)
        }
    }
    private static func originals(for shot: Shot) -> [Design] {
        let info = shot.info
        func design(_ name: String, _ frame: Frame, _ group: String = "经典") -> Design {
            Design(name: name, source: nil, frame: frame, ratio: Double(info.width)/Double(info.height), category: group)
        }
        var gallery = Frame()
        var cinema = Frame()
        for edge in EdgeSide.allCases {
            gallery.setThickness(650, on: edge)
            gallery[edge].hex = "FFFFFF"
            cinema.setThickness(edge == .top || edge == .bottom ? 820 : 0, on: edge)
            cinema[edge].hex = "16171A"
        }
        var label = Frame()
        for edge in EdgeSide.allCases { label.setThickness(edge == .bottom ? 1600 : 400, on: edge) }
        func captionLayer(_ field: PhotoField) -> Mark {
            var mark = Mark(kind: .text, body: "")
            mark.bind(field, info: info, fileName: shot.name)
            return mark
        }
        var title = captionLayer(.journalCamera)
        title.size = 3.7
        title.bold = true
        title.y = 33
        title.width = 94
        var caption = captionLayer(.journalExposure)
        caption.size = 2.5
        caption.width = 96
        caption.hex = "5A5754"
        caption.y = 70
        caption.tracking = 0.035
        label.layers = [title,caption]
        var print = Frame()
        for edge in EdgeSide.allCases {
            print[edge].hex = "E7DECF"
            print.setThickness(edge == .bottom ? 1500 : 500, on: edge)
        }
        var stamp = captionLayer(.journalDate)
        stamp.font = "Georgia"
        stamp.tracking = 0.15
        stamp.hex = "483F36"
        print.layers = [stamp]
        func paper(_ hex: String, inset: Int, bottom: Int? = nil, trim: FrameTrim? = nil,
                   blur: PhotoBackdrop? = nil, marks: [Mark] = []) -> Frame {
            var frame = Frame()
            for edge in EdgeSide.allCases {
                frame[edge].hex = hex
                frame.setThickness(edge == .bottom ? (bottom ?? inset) : inset, on: edge)
            }
            frame.linked = bottom == nil
            frame.backdrop = blur
            frame.trim = trim
            frame.layers = marks
            return frame
        }
        func line(_ text: String, _ font: String, _ size: Double, _ hex: String,
                  y: Double = 50, tracking: Double = 0) -> Mark {
            var item = Mark(kind: .text, body: text)
            item.font = font
            item.size = size
            item.hex = hex
            item.y = y
            item.width = 94
            item.tracking = tracking
            return item
        }
        func dateLine(_ field: PhotoField, _ size: Double, _ hex: String, y: Double, tracking: Double) -> Mark {
            var item = line("", "Menlo-Regular", size, hex, y: y, tracking: tracking)
            item.bind(field, info: info, fileName: shot.name)
            return item
        }
        let instant = paper("FFFCF5", inset: 540, bottom: 2180, trim: .stripe,
                            marks: [line("a good day", "SnellRoundhand-Bold", 6.2, "4D443F", y: 62)])
        let dusk = paper("21232A", inset: 1550, trim: .lift, blur: PhotoBackdrop(strength: 56, light: -23))
        let milk = paper("FFF9EF", inset: 1100, bottom: 2150, trim: .outline,
                         blur: PhotoBackdrop(strength: 82, light: 67),
                         marks: [line("S O F T   L I G H T", "Georgia", 3.6, "322D2A", y: 56)])
        var film = paper("1B1919", inset: 820, trim: .film)
        film.linked = false
        for edge in [EdgeSide.left, .right] { film.setThickness(290, on: edge) }
        let mail = paper("F8F0DC", inset: 680, bottom: 1730, trim: .post,
                         marks: [dateLine(.postcardDate, 2.8, "76564B", y: 43, tracking: 0.1)])
        var heart = Mark(kind: .icon, body: "♥︎")
        heart.size = 5.4
        heart.hex = "AB465D"
        let rose = paper("F8DEE0", inset: 450, bottom: 1370, marks: [heart])
        let gilded = paper("1B1B1D", inset: 850, bottom: 1700, trim: .gold,
                           marks: [line("COLLECTION", "Georgia", 3.3, "E2C598", tracking: 0.32)])
        let blue = paper("567184", inset: 1000, trim: .finder)
        let forest = paper("233E37", inset: 380, bottom: 2150, marks: [
            line("In the woods", "Georgia-Italic", 5.2, "F7EEDA", y: 36),
            dateLine(.diaryDate, 2.4, "B4CBAC", y: 72, tracking: 0.16)
        ])
        var spine = line("P H O T O    /    A R C H I V E", "HelveticaNeue-Bold", 2.8, "613925")
        spine.side = .right
        spine.rotation = 90
        var folio = paper("F5E6D1", inset: 480, marks: [spine])
        folio.linked = false
        folio.setThickness(1540, on: .right)
        folio[.left].hex = "B95937"
        return [
            design("拍摄手记", label), design("纯白留边", gallery), design("宽银幕", cinema), design("暖调印相", print),
            design("暮色柔焦", dusk, "光影"), design("奶油柔光", milk, "光影"), design("晴日拍立得", instant, "光影"),
            design("电影胶片", film, "胶片"), design("旅行信笺", mail, "胶片"), design("樱粉留影", rose, "胶片"),
            design("黑金典藏", gilded, "画册"), design("雾蓝取景", blue, "画册"),
            design("森林日记", forest, "画册"), design("侧栏画册", folio, "画册")
        ]
    }
}

struct PresetStrip: View {
    let draft: Draft
    @State private var designs: [Design] = []
    @State private var showing = false
    @AppStorage("frame.favorites") private var favorites = ""
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("精选相框").font(.subheadline.bold())
                Spacer()
                Button {
                    showing = true
                } label: {
                    HStack(spacing: 4) {
                        Text("全部 \(designs.count)")
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }.font(.subheadline.weight(.medium)).frame(minHeight: 32)
                }.accessibilityIdentifier("presets.all")
            }
            HStack(alignment: .top, spacing: 8) {
                ForEach(featured) { design in
                    PresetButton(painter: draft.painter, design: design, height: 74) { draft.apply(design) }
                }
            }
        }
        .onAppear {
            guard designs.isEmpty else { return }
            designs = FramePresets.choices(for: draft.shot)
            for i in designs.indices { designs[i].frame.rawExposure = draft.frame.rawExposure }
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("show-library") { showing = true }
            #endif
        }
        .sheet(isPresented: $showing) {
            PresetLibrary(painter: draft.painter, designs: designs) { draft.apply(designs[$0]) }
        }
    }
    private var featured: [Design] {
        let ids = favorites.split(separator: ",").map(String.init) + ["shutter", "晴日拍立得", "dots"]
        var picks: [Design] = []
        for id in ids where picks.count < 3 {
            if let design = designs.first(where: { $0.presetKey == id }), !picks.contains(design) {
                picks.append(design)
            }
        }
        return picks
    }
}

extension Design {
    var presetKey: String { frame.motif?.rawValue ?? name }
    func matchesPreset(_ query: String) -> Bool {
        let text = name + " " + (category ?? "") + " " + (frame.motif?.catalog.keywords ?? "")
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedCaseInsensitiveContains(String($0)) }
    }
}

struct PresetLibrary: View {
    let painter: Painter
    let designs: [Design]
    let choose: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @AppStorage("frame.favorites") private var favorites = ""
    @State private var query = ""
    @State private var filter = "全部"
    private var starred: [String] { favorites.split(separator: ",").map(String.init) }
    private var indices: [Int] {
        // Keep stable indices for batch selection while presenting the new collections first.
        let order = designs.indices.filter { designs[$0].frame.motif != nil }
                  + designs.indices.filter { designs[$0].frame.motif == nil }
        return order.filter { index in
            let item = designs[index]
            let inGroup = filter == "全部" || filter == item.category ||
                (filter == "收藏" && starred.contains(item.presetKey))
            return inGroup && item.matchesPreset(query)
        }
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索名称或风格，如 胶片、色卡", text: $query)
                        .accessibilityIdentifier("preset.search").autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .accessibilityLabel("清空搜索")
                    }
                }.padding(11).background(Color.panel).tile(13).padding(.horizontal, 16)
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(["全部","收藏"] + FramePresets.groups, id: \.self) { group in
                            Button {
                                filter = group
                            } label: {
                                HStack(spacing: 4) {
                                    if group == "收藏" { Image(systemName: "heart.fill") }
                                    Text(group)
                                }
                                .font(.subheadline.weight(.medium)).padding(.horizontal, 15).frame(height: 34)
                                .foregroundStyle(filter == group ? Color.black : .white)
                                .background(filter == group ? Color.gold : Color.panel, in: Capsule())
                            }.accessibilityIdentifier("presets.group."+group)
                        }
                    }.padding(.horizontal, 16).padding(.vertical, 5)
                }.scrollIndicators(.hidden).fixedSize(horizontal: false, vertical: true)
                let matches = indices
                if matches.isEmpty {
                    ContentUnavailableView(filter == "收藏" && starred.isEmpty ? "还没有收藏" : "没有匹配的相框",
                        systemImage: "square.grid.2x2",
                        description: Text(filter == "收藏" && starred.isEmpty ? "点按爱心，常用相框会显示在编辑器首页。" : "试试选择全部或更换搜索词。"))
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 148, maximum: 240), spacing: 12)], spacing: 14) {
                            ForEach(matches, id: \.self) { index in
                                let design = designs[index]
                                PresetButton(painter: painter, design: design, height: 124,
                                             starred: starred.contains(design.presetKey),
                                             toggle: { toggle(design.presetKey) }) {
                                    dismiss()
                                    choose(index)
                                }
                            }
                        }.padding(.horizontal,16).padding(.bottom,20)
                    }.scrollDismissesKeyboard(.immediately).id(filter)
                }
            }
            .background(Color.night.ignoresSafeArea())
            .navigationTitle("内置相框 · \(designs.count)").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("关闭") { dismiss() } }
        }
    }
    private func toggle(_ key: String) {
        var list = starred
        if list.contains(key) { list.removeAll { $0 == key } }
        else { list.insert(key, at: 0) }
        favorites = list.joined(separator: ",")
    }
}

struct PresetButton: View {
    let painter: Painter
    let design: Design
    let height: CGFloat
    var starred: Bool?
    var toggle: (() -> Void)?
    let choose: () -> Void
    @State private var image: CGImage?
    @State private var failed = false
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Button(action: choose) {
                VStack(spacing: 4) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.055))
                        if let image {
                            Image(decorative: image, scale: 1).resizable().scaledToFit().padding(5)
                        } else if failed {
                            Image(systemName: "photo.badge.exclamationmark")
                        } else { ProgressView() }
                    }.frame(maxWidth: .infinity).frame(height: height)
                    Text(design.name).font(starred == nil ? .caption.weight(.medium) : .subheadline.weight(.medium))
                        .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: starred == nil ? 18 : 38,
                               alignment: starred == nil ? .center : .leading)
                        .padding(.leading, starred == nil ? 0 : 10)
                        .padding(.trailing, starred == nil ? 0 : 40)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier((starred == nil ? "preset." : "catalog.") + design.name)
            if let starred, let toggle {
                Button(action: toggle) {
                    Image(systemName: starred ? "heart.fill" : "heart")
                        .foregroundStyle(starred ? Color.gold : .secondary).frame(width: 44,height: 42)
                }.accessibilityLabel((starred ? "取消收藏" : "收藏") + design.name)
                    .accessibilityIdentifier("favorite."+design.name)
            }
        }.background(starred == nil ? Color.clear : Color.panel).tile(12)
        .task(id: design.frame) {
            failed = false
            image = nil
            do {
                let preview = try await painter.draw(design.frame, maxPixels: starred == nil ? 330 : 530)
                if !Task.isCancelled { image = preview.image }
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}
