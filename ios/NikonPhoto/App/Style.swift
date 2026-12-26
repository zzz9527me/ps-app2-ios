import SwiftUI
import ImageCore

extension Color {
    static let gold = Color(hex: "FFCF51")
    static let night = Color(hex: "101114")
    static let panel = Color(hex: "1D1F24")
    init(hex: String) {
        let n = Int(hex, radix: 16) ?? 0
        self.init(.sRGB, red: Double(n >> 16)/255, green: Double(n >> 8 & 255)/255, blue: Double(n & 255)/255)
    }
    var rgb: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return [r,g,b].map { String(format: "%02X", Int((min(1,max(0,$0))*255).rounded())) }.joined()
    }
}
struct Primary: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth: .infinity, minHeight: 54)
            .background(Color.gold, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .foregroundStyle(Color.black).opacity(!enabled ? 0.4 : configuration.isPressed ? 0.72 : 1)
    }
}
struct SectionTitle: View {
    var title: String
    var count: Int?
    init(_ title: String, _ count: Int? = nil) { self.title = title; self.count = count }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.bold())
            if let count { Text("\(count)").monospacedDigit().foregroundStyle(.secondary) }
            Spacer()
        }
    }
}
struct Header<Actions: View>: View {
    let tag, title: String
    @ViewBuilder var actions: () -> Actions
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Capsule().fill(Color.gold).frame(width: 17, height: 3)
                    Text(tag).font(.system(size: 11, weight: .bold, design: .monospaced)).tracking(2).foregroundStyle(Color.gold)
                }
                Text(title).font(.largeTitle.bold())
            }
            Spacer()
            actions()
        }.padding(.top, 16)
    }
}
struct RoundIcon: View {
    let symbol: String
    init(_ symbol: String) { self.symbol = symbol }
    var body: some View {
        Image(systemName: symbol).font(.title3).frame(width: 44, height: 44)
            .background(Color.white.opacity(0.09), in: Circle()).foregroundStyle(.white)
    }
}
struct ActionRow: View {
    var symbol, title, detail: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color.gold)
                .frame(width: 48, height: 48).background(Color.gold.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline).foregroundStyle(.white)
                Text(detail).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
        }.padding(16).background(Color.panel, in: RoundedRectangle(cornerRadius: 21))
    }
}
struct Thumb: View {
    let url: URL
    var limit = 600
    var fill = true
    @State private var image: CGImage?
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let image {
                    Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
                } else { Color.panel.overlay(Image(systemName: "photo").foregroundStyle(.secondary)) }
            }.frame(width: proxy.size.width, height: proxy.size.height).clipped()
        }
        .task(id: url) {
            let url = url, limit = limit
            let decoded = await Task.detached(priority: .userInitiated) { try? Studio.decode(url, limit: limit) }.value
            if !Task.isCancelled { image = decoded }
        }
    }
}
extension View {
    func message(_ text: Binding<String?>) -> some View {
        alert("提示", isPresented: Binding(get: { text.wrappedValue != nil }, set: { if !$0 { text.wrappedValue = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: { Text(text.wrappedValue ?? "") }
    }
    func page() -> some View {
        padding(.horizontal, 20).padding(.bottom, 30)
    }
    func tile(_ radius: CGFloat = 20) -> some View {
        clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}
