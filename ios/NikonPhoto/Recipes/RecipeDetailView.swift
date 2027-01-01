import SwiftUI
import CoreGraphics
import ImageCore
import PhotoDomain

private struct RecipePreviewPair: @unchecked Sendable {
    let original: CGImage?
    let rendered: CGImage?
}

struct RecipeDetailView: View {
    let recipe: TonalRecipe
    @Environment(RecipeCameraClient.self) private var camera
    @State private var original: CGImage?
    @State private var rendered: CGImage?
    @State private var showOriginal = false
    @State private var syncing = false
    private var spec: PictureControlSpec? { recipe.spec }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                preview
                introduction
                if let spec { parameters(spec) }
                syncCard
                Text("效果预览使用内置样片，并按机身写入的 256 点影调曲线逐通道映射，和上游桌面预览方法一致。锐化、中等锐化、清晰度与饱和度在相机内继续处理，因此预览主要反映影调变化，最终成片以相机 JPEG 为准。")
                    .font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
            }
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
            .page().padding(.top, 10)
        }
        .background(Color.night.ignoresSafeArea())
        .navigationTitle(recipe.name).navigationBarTitleDisplayMode(.inline)
        .task(id: recipe.id) {
            showOriginal = false
            original = nil; rendered = nil
            guard let url = Bundle.main.url(forResource: "Alpenglow", withExtension: "jpg"), let spec else { return }
            let pair = await Task.detached(priority: .userInitiated) { () -> RecipePreviewPair in
                guard let source = try? Studio.decode(url, limit: 1_200) else { return RecipePreviewPair(original: nil, rendered: nil) }
                return RecipePreviewPair(original: source, rendered: PictureControlPreviewRenderer.render(source, spec: spec))
            }.value
            guard !Task.isCancelled else { return }
            original = pair.original; rendered = pair.rendered
        }
        .sheet(isPresented: $syncing) { RecipeSyncView(recipe: recipe) }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("效果对比", selection: $showOriginal) {
                Text("原图").tag(true)
                Text("方案效果").tag(false)
            }.pickerStyle(.segmented).accessibilityIdentifier("recipe.detail.compare")
            GeometryReader { proxy in
                ZStack(alignment: .bottomLeading) {
                    Group {
                        if showOriginal, let original {
                            Image(decorative: original, scale: 1).resizable().scaledToFill()
                        } else if let rendered {
                            Image(decorative: rendered, scale: 1).resizable().scaledToFill()
                        } else {
                            LinearGradient(colors: [Color(hex: "263548"), Color(hex: "695175"), Color(hex: "E38F6E")],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                                .overlay(ProgressView().tint(.white))
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height).clipped()
                    Text(showOriginal ? "原图" : "套用 · \(recipe.name)")
                        .font(.caption.bold()).foregroundStyle(.black).lineLimit(1)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.white.opacity(0.88), in: Capsule())
                        .padding(12)
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
            }
            .aspectRatio(4 / 3, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.08)))
            .accessibilityIdentifier("recipe.detail.preview")
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(recipe.cat).font(.caption.bold()).foregroundStyle(Color.gold)
                    Spacer(minLength: 12)
                    if let name = spec?.name { Text("机身名 \(name)").font(.caption.monospaced()).foregroundStyle(.secondary) }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(recipe.cat).font(.caption.bold()).foregroundStyle(Color.gold)
                    if let name = spec?.name { Text("机身名 \(name)").font(.caption.monospaced()).foregroundStyle(.secondary) }
                }
            }
            Text(recipe.name).font(.title.bold())
            Text(recipe.desc).font(.subheadline).foregroundStyle(.secondary).lineSpacing(3)
        }
    }

    private func parameters(_ spec: PictureControlSpec) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            ViewThatFits(in: .horizontal) {
                HStack { Text("实际写入参数").font(.title3.bold()); Spacer(minLength: 8); Text("解码自 614 字节载荷").font(.caption).foregroundStyle(.secondary) }
                VStack(alignment: .leading, spacing: 3) { Text("实际写入参数").font(.title3.bold()); Text("解码自 614 字节载荷").font(.caption).foregroundStyle(.secondary) }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 10, alignment: .top)], spacing: 10) {
                parameter("锐化", signed(spec.sharpening))
                parameter("中等锐化", signed(spec.midRangeSharpening))
                parameter("清晰度", signed(spec.clarity))
                parameter("饱和度", signed(spec.saturation))
                if spec.quickSharpening != 0 { parameter("快速锐化", signed(spec.quickSharpening)) }
                if spec.toneCurve.isEmpty {
                    parameter("对比度", signed(spec.contrast))
                    parameter("亮度", signed(spec.brightness))
                } else {
                    parameter("对比度 / 亮度", "由曲线控制")
                }
            }
            if !spec.toneCurve.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ViewThatFits(in: .horizontal) {
                        HStack { Text("影调曲线").font(.headline); Spacer(minLength: 8); Text("256 点 LUT · 输入 → 输出").font(.caption).foregroundStyle(.secondary) }
                        VStack(alignment: .leading, spacing: 3) { Text("影调曲线").font(.headline); Text("256 点 LUT · 输入 → 输出").font(.caption).foregroundStyle(.secondary) }
                    }
                    ToneCurveChart(values: spec.toneCurve).frame(height: 174).clipped()
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 4) {
                        ForEach([0, 64, 128, 192, 255], id: \.self) { input in
                            VStack(spacing: 2) {
                                Text("\(input)").font(.caption2).foregroundStyle(.secondary)
                                Image(systemName: "arrow.down").font(.system(size: 8)).foregroundStyle(.secondary)
                                Text("\(spec.output(for: input))").font(.caption.monospacedDigit().bold()).foregroundStyle(Color.gold)
                            }.frame(maxWidth: .infinity).minimumScaleFactor(0.75)
                        }
                    }
                    Text("横轴为输入亮度，纵轴为曲线输出；数值为 0–255 的 8 位显示尺度。对比度与亮度由自定义曲线接管，机身参数区中的这两项不参与成像。")
                        .font(.caption).foregroundStyle(.secondary).lineSpacing(2)
                }
            }
        }.padding(18).background(Color.panel, in: RoundedRectangle(cornerRadius: 22))
    }

    private func parameter(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline.monospacedDigit()).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.75)
        }.padding(13).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
    }

    private func signed(_ value: Double) -> String {
        if abs(value) < 0.001 { return "0" }
        return String(format: "%+.2f", value)
    }

    private var syncCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: camera.device == nil ? "wifi" : "checkmark.circle.fill")
                    .foregroundStyle(camera.device == nil ? Color.gold : Color.green)
                Text(camera.device == nil ? "同步到实体相机" : "相机已连接，可直接继续同步")
                    .font(.headline)
                Spacer()
            }
            if let device = camera.device {
                Text("\(device.model) · 固件 \(device.firmware) · 关闭同步面板后连接仍会保持")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                Text("通过 Z50II 智能设备 AP 热点写入 C1–C9；连接成功后，查看其它方案时无需重复连接。")
                    .font(.footnote).foregroundStyle(.secondary).lineSpacing(3)
            }
            Button { syncing = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.down.on.square")
                    Text(camera.device == nil ? "连接相机并同步此方案" : "选择槽位并同步此方案")
                        .lineLimit(2).minimumScaleFactor(0.78).multilineTextAlignment(.center)
                }
            }.buttonStyle(Primary()).accessibilityIdentifier("recipe.detail.sync")
        }.padding(18).background(Color.panel, in: RoundedRectangle(cornerRadius: 22))
    }
}

private struct ToneCurveChart: View {
    let values: [UInt8]

    var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 10
            let width = max(1, size.width - inset * 2), height = max(1, size.height - inset * 2)
            for index in 0...4 {
                let t = CGFloat(index) / 4
                var vertical = Path(); vertical.move(to: CGPoint(x: inset + width * t, y: inset)); vertical.addLine(to: CGPoint(x: inset + width * t, y: inset + height))
                var horizontal = Path(); horizontal.move(to: CGPoint(x: inset, y: inset + height * t)); horizontal.addLine(to: CGPoint(x: inset + width, y: inset + height * t))
                context.stroke(vertical, with: .color(.white.opacity(0.07)), lineWidth: 1)
                context.stroke(horizontal, with: .color(.white.opacity(0.07)), lineWidth: 1)
            }
            var identity = Path(); identity.move(to: CGPoint(x: inset, y: inset + height)); identity.addLine(to: CGPoint(x: inset + width, y: inset))
            context.stroke(identity, with: .color(.white.opacity(0.18)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            guard values.count == 256 else { return }
            var curve = Path()
            for index in 0..<256 {
                let point = CGPoint(x: inset + width * CGFloat(index) / 255, y: inset + height * (1 - CGFloat(values[index]) / 255))
                if index == 0 { curve.move(to: point) } else { curve.addLine(to: point) }
            }
            context.stroke(curve, with: .color(Color.gold), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 14))
    }
}
