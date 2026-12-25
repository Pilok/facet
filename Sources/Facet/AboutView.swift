import SwiftUI

/// Who made Facet, its licence and the marks it names. Takes the place of the whole menu.
struct AboutView: View {
    @ObservedObject var layout: MenuLayout
    @Environment(\.paint) private var paint

    private static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("About Facet").font(.system(size: 14, weight: .medium)).tracking(-0.2).foregroundStyle(paint.device)
                Spacer()
                Button("Close") { layout.showsAbout = false }
                    .buttonStyle(ActionStyle(role: .secondary))
                    .keyboardShortcut(.cancelAction)
            }
            .frame(height: 50)

            HStack(spacing: 19) {
                Mark().frame(width: 71, height: 52)
                Text(verbatim: "Facet").font(.system(size: 54, weight: .semibold)).tracking(-2.4)
            }
            .accessibilityElement(children: .combine)
            .padding(.top, 20)
            Text("Your Opal C1 settings, in the menu bar.").font(.system(size: 15)).padding(.top, 14)
            Text("Version \(Self.version)").foregroundStyle(paint.device).padding(.top, 3)

            Rule().padding(.vertical, 18)
            Text("Developed by Benoit Rondeux (Pilok)").font(.system(size: 15, weight: .medium))
            Text("With the help of Codex for UX/UI and Claude for development.").foregroundStyle(paint.fog).padding(.top, 3)
            HStack(spacing: 18) {
                link("X", to: "https://x.com/Pilok")
                link("pilok.com", to: "http://www.pilok.com")
                link("GitHub", to: "https://github.com/Pilok/facet")
            }
            .padding(.top, 12)

            Rule().padding(.vertical, 18)
            VStack(alignment: .leading, spacing: 9) {
                Text("© 2026 Benoit Rondeux. Free and open source under the MIT License, without any warranty. Facet contains no third-party library.")
                Text("Facet is an independent project, not affiliated with, endorsed by or supported by Opal Camera Inc. Opal and Opal C1 are trademarks of their owner, named only to say which camera Facet works with.")
                Text("Mac and macOS are trademarks of Apple Inc. Other names belong to their owners.")
            }
            .font(.system(size: 12))
            .foregroundStyle(paint.fog)
            .padding(.bottom, 6)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func link(_ name: String, to address: String) -> some View {
        Link(destination: URL(string: address)!) {
            HStack(spacing: 4) {
                Text(verbatim: name).font(.system(size: 14, weight: .medium))
                Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(paint.value)
        .help(Text(verbatim: address))
    }
}
