import SwiftUI
import PhotoDomain
import ImageCore

struct Paint: View {
    @Binding var hex: String
    @State private var entry = ""
    @State private var edit = false
    @AppStorage("recent.colors") private var saved = ""
    private var recent: [String] { saved.split(separator: ",").compactMap { validHex(String($0)) } }
    private func choose(_ color: String) {
        hex = color
        saved = ([color] + recent.filter { $0 != color }).prefix(8).joined(separator: ",")
    }
    private let swatches = ["FFFFFF","FCFAF5","D8C6A7","FFCF51","80918C","35404D","16171A"]
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                if !recent.isEmpty {
                    Menu {
                        ForEach(recent, id: \.self) { code in
                            Button { choose(code) } label: {
                                Label { Text("#"+code) } icon: { Image(systemName: "circle.fill").foregroundStyle(Color(hex: code)) }
                            }
                        }
                    } label: { Image(systemName: "clock.arrow.circlepath").frame(width: 36, height: 44) }
                        .accessibilityLabel("最近颜色")
                }
                ColorPicker("自选颜色", selection: Binding(get: { Color(hex: hex) }, set: { choose($0.rgb) }),
                            supportsOpacity: false).labelsHidden().frame(width: 40, height: 44)
                ForEach(swatches, id: \.self) { color in
                    Button { choose(color) } label: {
                        Circle().fill(Color(hex: color)).frame(width: 30, height: 30)
                            .overlay(Circle().stroke(Color.white.opacity(0.28)))
                            .padding(3).overlay(Circle().stroke(Color.gold, lineWidth: hex == color ? 2 : 0))
                    }.accessibilityLabel("#"+color)
                }
                Button("#"+hex) { entry = hex; edit = true }.font(.system(.footnote, design: .monospaced))
            }.padding(2)
        }.scrollIndicators(.hidden)
        .alert("六位十六进制颜色", isPresented: $edit) {
            TextField("例如 FFCF51", text: $entry).textInputAutocapitalization(.characters)
            Button("应用") { if let h = validHex(entry) { choose(h) } }.disabled(validHex(entry) == nil)
            Button("取消", role: .cancel) {}
        }
    }
}
struct Adjustment: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 0.1
    var suffix = "%"
    let onEdit: (Bool) -> Void
    @State private var open = false
    @State private var text = ""
    private var number: Double? { Double(text.replacingOccurrences(of: ",", with: ".")) }
    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.subheadline).fixedSize()
            Slider(value: $value, in: range, step: step, onEditingChanged: onEdit)
            Button {
                text = String(format: "%.2f", value)
                open = true
            } label: {
                Text(value.formatted(.number.precision(.fractionLength(0...(step < 0.1 ? 2 : 1)))) + suffix)
                    .monospacedDigit().font(.subheadline.weight(.semibold)).frame(minWidth: 58, minHeight: 38)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .alert("调整\(title)", isPresented: $open) {
            TextField(title, text: $text).keyboardType(.numbersAndPunctuation)
            Button("应用") {
                if let n = number { value = min(range.upperBound, max(range.lowerBound,(n/step).rounded()*step)) }
            }.disabled(number.map { !range.contains($0) } ?? true)
            Button("取消", role: .cancel) {}
        } message: { Text("\(range.lowerBound.formatted()) 至 \(range.upperBound.formatted())\(suffix)") }
    }
}
struct BorderPanel: View {
    @Bindable var draft: Draft
    @State private var corners = false
    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 12) {
                Picker("背景", selection: Binding(get: { draft.frame.backdrop != nil },
                    set: { enabled in draft.change { $0.usePhotoBackground(enabled) } })) {
                    Text("纯色").tag(false)
                    Text("照片模糊").tag(true)
                }.pickerStyle(.segmented).accessibilityIdentifier("frame.background")
                Button { corners.toggle() } label: {
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 5, style: .circular)
                            .strokeBorder(lineWidth: 1.8).frame(width: 17, height: 16)
                        Text("圆角").font(.subheadline.weight(.medium))
                    }.fixedSize().padding(.horizontal, 9).frame(minHeight: 38)
                        .foregroundStyle(corners ? Color.black : Color.gold)
                        .background(corners ? Color.gold : Color.gold.opacity(draft.frame.photoCornerPercent > 0 ? 0.14 : 0),
                                    in: Capsule())
                }.accessibilityLabel("照片圆角").accessibilityIdentifier("frame.corners")
                    .accessibilityValue("\(draft.frame.photoCornerPercent.formatted())%")
                Menu {
                    if let motif = draft.frame.motif {
                        Button("移除「\(motif.catalog.name)」主题装饰", systemImage: "minus.circle") {
                            draft.change { $0.motif = nil }
                        }
                    }
                    Picker("边饰", selection: Binding(get: { draft.frame.trim },
                        set: { trim in draft.change { $0.trim = trim } })) {
                        Text("无").tag(FrameTrim?.none)
                        ForEach(FrameTrim.allCases, id: \.self) { trim in
                            Text(trim.name).tag(Optional(trim))
                        }
                    }
                } label: {
                    Label(draft.frame.trim?.name ?? "边饰", systemImage: "square.dashed")
                        .font(.subheadline.weight(.medium)).fixedSize().frame(minHeight: 34)
                }.accessibilityLabel("选择边饰")
            }
            if corners {
                cornerControls
            } else {
                bandControls
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("show-corners") { corners = true }
        }
        #endif
    }

    private var cornerControls: some View {
        let percent = draft.frame.photoCornerPercent
        return VStack(spacing: 14) {
            HStack {
                Text("照片圆角").font(.subheadline.bold())
                Spacer()
                Button("完成") { corners = false }.font(.subheadline.bold()).frame(minHeight: 36)
                    .accessibilityIdentifier("corners.done")
            }
            HStack(spacing: 8) {
                ForEach([0, 5, 12, 25, 50], id: \.self) { amount in
                    let active = percent == Double(amount)
                    Button {
                        draft.change { $0.photoCornerPercent = Double(amount) }
                    } label: {
                        VStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: CGFloat(amount) * 0.24, style: .circular)
                                .strokeBorder(lineWidth: 1.8).frame(width: 32, height: 24)
                            Text(amount == 0 ? "直角" : "\(amount)%").font(.caption.weight(.medium))
                        }.frame(maxWidth: .infinity, minHeight: 70)
                            .foregroundStyle(active ? Color.gold : Color.white)
                            .background(active ? Color.gold.opacity(0.12) : Color.white.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: 13))
                            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(active ? Color.gold : .clear))
                    }.buttonStyle(.plain)
                        .accessibilityIdentifier("corners.preset.\(amount)")
                        .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            Adjustment(title: "半径", value: Binding(
                get: { draft.frame.photoCornerPercent },
                set: { value in draft.change { $0.photoCornerPercent = value } }
            ), range: 0...50, onEdit: draft.editingChanged)
            Text("按照片短边的比例调整四角 · 点数值精调")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var bandControls: some View {
        if draft.frame.backdrop != nil {
            effect("模糊", \.strength, 1...100)
            effect("明暗", \.light, -90...90)
        }
        HStack(spacing: 12) {
            Picker("边框", selection: $draft.side) {
                ForEach(EdgeSide.allCases, id: \.self) { Text($0.name).tag($0) }
            }.pickerStyle(.segmented)
            Button { draft.change { $0.linked.toggle() } } label: {
                Image(systemName: "link").font(.headline).frame(width: 44, height: 38)
                    .foregroundStyle(draft.frame.linked ? Color.black : .white)
                    .background(draft.frame.linked ? Color.gold : .white.opacity(0.08), in: Capsule())
            }.accessibilityLabel("联动四边厚度")
        }
        Adjustment(title: draft.frame.linked ? "四边" : "厚度", value: Binding(
            get: { Double(draft.frame[draft.side].thickness)/100 },
            set: { v in draft.change { $0.setThickness(Int((v*100).rounded()), on: draft.side) } }
        ), range: 0...50, onEdit: draft.editingChanged)
        HStack {
            Toggle("启用", isOn: draft.band(\.enabled))
            Toggle("透明", isOn: draft.band(\.transparent))
            Spacer()
            Button("重置为 0%") {
                draft.change { $0.setThickness(0, on: draft.side) }
            }
        }.toggleStyle(.button).font(.subheadline)
        if draft.frame.backdrop == nil && !draft.frame[draft.side].transparent {
            Paint(hex: draft.band(\.hex))
        }
        if draft.layout.canvas == draft.layout.photo {
            Button("从内置模板开始") { draft.tool = 4 }.font(.subheadline.bold())
        }
        Text(draft.frame.backdrop == nil ? "以照片短边为准 · 0–50% · 点数值精调" : "模糊仅用于不透明边框，原图保持清晰。")
            .font(.caption).foregroundStyle(.secondary)
    }
    private func effect(_ title: String, _ key: WritableKeyPath<PhotoBackdrop, Double>,
                        _ range: ClosedRange<Double>) -> some View {
        Adjustment(title: title, value: Binding(
            get: { (draft.frame.backdrop ?? PhotoBackdrop())[keyPath: key] },
            set: { v in draft.change { $0.backdrop?[keyPath: key] = v } }
        ), range: range, step: 1, onEdit: draft.editingChanged)
    }
}

struct MarkPanel: View {
    @Bindable var draft: Draft
    let kind: Mark.Kind
    @State private var text = ""
    @State private var creating = false
    @State private var writing = false
    @State private var style: LetterStyle?
    @State private var group = 0
    @AppStorage("icons.favorites") private var saved = ""
    private let names = ["星光","相机","几何","旅行","符号","收藏"]
    private let groups = [["★","✦","✧","✴︎","☆","✶"],CameraEmblem.allCases.map(\.rawValue),["●","◉","◎","▲","◆","■","❖","✚"],
                          ["☀︎","☾","✈︎","☁︎","☂︎","☃︎"],["♥︎","♬","∞","©︎","®︎","✿","✎"]]
    private var favorites: [String] { saved.split(separator: ",").map(String.init) }
    private var icons: [String] { group == groups.count ? favorites : groups[group] }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if kind == .text { textActions } else {
                iconActions.onAppear { if draft.mark?.emblem != nil { group = 1 } }
            }
            if let m = draft.mark, m.kind == kind {
                HStack {
                    if kind == .text {
                        Button { creating = false; text = m.body; writing = true } label: {
                            Label(m.displayName, systemImage: "pencil").lineLimit(1).truncationMode(.middle)
                        }.accessibilityIdentifier("layer.editText")
                        fieldMenu(m)
                    }
                    if let emblem = m.emblem {
                        Text(emblem.label).fontWeight(.semibold)
                    }
                    Spacer()
                    Button("复制") {
                        var copy = draft.freePosition(m)
                        copy.id = UUID()
                        copy.x = copy.x <= 90 ? copy.x+5 : copy.x-5
                        copy.approved = false
                        draft.change { $0.layers.append(copy) }; draft.select(copy.id)
                    }
                    Button("删除", role: .destructive) {
                        draft.change { $0.layers.removeAll { $0.id == m.id } }; draft.selected = nil
                    }
                }.font(.subheadline).frame(minHeight: 38)
                LayerPlacement(draft: draft, mark: m)
                adjust("大小", \.size, 0.5...50)
                if kind == .icon {
                    let rect = draft.layout.band(m.side)
                    Text("边内可用 \(Int(rect.width)) × \(Int(rect.height)) px · 须完整放入")
                        .foregroundStyle(.secondary).font(.caption)
                }
                Paint(hex: draft.binding(\.hex, m.hex))
                if kind == .text { typography }
                Adjustment(title: "水平", value: draft.positionBinding(\.x), range: 0...100, onEdit: draft.editingChanged)
                Adjustment(title: "垂直", value: draft.positionBinding(\.y), range: 0...100, onEdit: draft.editingChanged)
                adjust("旋转", \.rotation, -180...180, step: 1, suffix: "°")
                adjust("不透明度", \.opacity, 0...1, step: 0.01, suffix: "")
            } else {
                Text("新增到\(draft.side.name)边，点按或拖动画布上的元素可继续调整。")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.top, 10)
            }
        }
        .sheet(isPresented: $writing) {
            NavigationStack {
                TextEditor(text: $text).font(.title3).padding().navigationTitle("编辑文字").navigationBarTitleDisplayMode(.inline)
                    .safeAreaInset(edge: .bottom) {
                        if !creating, draft.mark?.photoField != nil {
                            Text("改写内容后将转为固定文字，不再随照片更新。")
                                .font(.footnote).foregroundStyle(.secondary).padding()
                        }
                    }
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("取消") { writing = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("完成") {
                                if creating {
                                    let source: PhotoField? = style == .date ? .date : style == .exposure ? .exposure : nil
                                    let follow = source?.value(in: draft.shot.info, fileName: draft.shot.name) == text
                                    draft.add(.text, body: text, field: follow ? source : nil)
                                    if let style { draft.modify { style.apply(to: &$0) } }
                                } else { draft.modify { $0.editText(text) } }
                                writing = false
                            }.disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.count > 500)
                        }
                    }
            }.presentationDetents([.medium, .large])
        }
    }
    private func fieldMenu(_ mark: Mark) -> some View {
        Menu {
            Section("随照片更新，缺失时隐藏") {
                ForEach(PhotoField.insertable, id: \.self) { field in
                    Button(field.title) {
                        draft.modify { $0.bind(field, info: draft.shot.info, fileName: draft.shot.name) }
                    }
                }
            }
            if mark.photoField != nil {
                Button("转为固定文字", systemImage: "textformat") {
                    draft.modify { $0.photoField = nil }
                }.disabled(mark.isMissingPhotoInfo)
            }
        } label: {
            Label(mark.photoField?.title ?? "固定", systemImage: mark.photoField == nil ? "textformat" : "arrow.triangle.2.circlepath")
                .font(.caption.weight(.medium)).lineLimit(1).fixedSize()
                .padding(.horizontal, 9).frame(height: 32)
                .background(Color.white.opacity(0.08), in: Capsule())
        }.accessibilityIdentifier("photo.source")
            .accessibilityValue(mark.photoField?.title ?? "固定")
    }
    private var textActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button("新增文字", systemImage: "plus") {
                    creating = true; style = nil; text = ""; writing = true
                }.buttonStyle(.bordered)
                Spacer()
                Menu("插入信息", systemImage: "camera") {
                    Section("随照片更新，缺失时隐藏") {
                        ForEach(PhotoField.insertable, id: \.self) { field in
                            Button(field.title) { draft.add(.text, body: "", field: field) }
                        }
                    }
                }.accessibilityIdentifier("photo.insert")
            }.font(.subheadline)
            HStack(spacing: 7) {
                ForEach(LetterStyle.allCases, id: \.rawValue) { preset in
                    Button {
                        if draft.mark?.kind == .text { draft.modify { preset.apply(to: &$0) } }
                        else {
                            creating = true
                            style = preset
                            let info = draft.shot.info
                            switch preset {
                            case .date: text = String(info.date.prefix(10))
                            case .exposure: text = info.exposure
                            default: text = ""
                            }
                            writing = true
                        }
                    } label: {
                        Text(preset.rawValue)
                            .font(preset == .title ? .subheadline.bold() : preset == .exposure ?
                                   .system(size: 13, design: .monospaced) : .system(size: 15, design: .serif))
                            .italic(preset == .signature).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(Color.white.opacity(0.08)).tile(10)
                    }.foregroundStyle(.white).accessibilityIdentifier("style."+preset.rawValue)
                }
            }
        }
    }
    private var iconActions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("图标分类", selection: $group) {
                ForEach(names.indices, id: \.self) { i in Text(names[i]).tag(i) }
            }.pickerStyle(.segmented)
            if icons.isEmpty {
                Text("轻点图标右上角的心形即可收藏。").font(.footnote).foregroundStyle(.secondary)
            } else if group == 1 {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 4), spacing: 8) {
                    ForEach(icons, id: \.self) { icon in tile(icon) }
                }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(icons, id: \.self) { icon in
                            tile(icon).frame(width: CameraEmblem(rawValue: icon) == nil ? 65 : 94)
                        }
                    }
                }.scrollIndicators(.hidden)
            }
        }
    }
    private func tile(_ icon: String) -> some View {
        let emblem = CameraEmblem(rawValue: icon)
        let label = emblem?.label ?? icon
        let highlighted = draft.mark?.kind == .icon && draft.mark?.body == icon
        return ZStack(alignment: .topTrailing) {
            Button { draft.add(.icon, body: icon) } label: {
                Group {
                    if let emblem { EmblemSample(emblem: emblem).padding(.horizontal, 7) }
                    else { Text(icon).font(.system(size: 26)).foregroundStyle(.white) }
                }
                .padding(.top, emblem == nil ? 8 : 16)
                .frame(maxWidth: .infinity).frame(height: 68)
                .background(Color.white.opacity(0.08)).tile(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.gold, lineWidth: highlighted ? 1.4 : 0))
            }.accessibilityLabel(label).accessibilityIdentifier("icon."+icon)
            Button {
                var items = favorites
                if items.contains(icon) { items.removeAll { $0 == icon } }
                else { items.append(icon) }
                saved = items.joined(separator: ",")
            } label: {
                Image(systemName: favorites.contains(icon) ? "heart.fill" : "heart")
                    .font(.system(size: 12, weight: .medium)).frame(width: 30,height: 28)
            }.accessibilityLabel("收藏图标 "+label)
                .accessibilityValue(favorites.contains(icon) ? "已收藏" : "未收藏")
                .accessibilityIdentifier("star."+icon)
        }
    }
    private var typography: some View {
        VStack {
            HStack {
                Picker("字体", selection: draft.binding(\.font, "HelveticaNeue")) {
                    Text("无衬线").tag("HelveticaNeue"); Text("衬线").tag("Georgia"); Text("等宽").tag("Menlo-Regular")
                }
                Toggle("粗体", isOn: draft.binding(\.bold, false))
                Toggle("斜体", isOn: draft.binding(\.italic, false))
            }.toggleStyle(.button)
            HStack {
                Text("段落").font(.subheadline)
                Picker("段落对齐", selection: draft.binding(\.alignment, 1)) {
                    Text("左对齐").tag(0); Text("居中").tag(1); Text("右对齐").tag(2)
                }.pickerStyle(.segmented)
            }
            adjust("框宽", \.width, 1...100)
            adjust("字距", \.tracking, -0.1...1, step: 0.01, suffix: "em")
            adjust("行距", \.leading, 0...2, step: 0.01, suffix: "em")
        }
    }
    private func adjust(_ title: String, _ path: WritableKeyPath<Mark, Double>, _ range: ClosedRange<Double>,
                        step: Double = 0.1, suffix: String = "%") -> some View {
        Adjustment(title: title, value: draft.binding(path, range.lowerBound), range: range,
                   step: step, suffix: suffix, onEdit: draft.editingChanged)
    }
}

private struct EmblemSample: View {
    let emblem: CameraEmblem
    @State private var image: CGImage?
    var body: some View {
        Color.clear.frame(height: 21).overlay {
            if let image { Image(decorative: image, scale: 1).resizable().scaledToFit() }
        }.task(id: emblem) {
            let value = emblem
            image = await Task.detached { Studio.emblemPreview(value) }.value
        }
    }
}
