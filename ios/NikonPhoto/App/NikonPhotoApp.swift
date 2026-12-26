import SwiftUI
import PhotoDomain
import ImageCore

@main
struct NikonPhotoApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                VStack(spacing: 16) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text("library.empty")
                        .font(.title2.bold())
                        .accessibilityIdentifier("library.empty")
                }
                .multilineTextAlignment(.center)
                .padding()
                .navigationTitle("library.title")
            }
        }
    }
}
