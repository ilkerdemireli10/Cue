import SwiftUI
import UIKit

/// First launch: welcome → your language → optional second language → offer the hands-on tour.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    var onFinish: (_ startTour: Bool) -> Void

    @State private var page = 0
    @State private var primary = VoiceLanguage.deviceDefault.id
    @State private var secondary = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if page > 0 {
                    Button { withAnimation { page -= 1 } } label: { Label("Back", systemImage: "chevron.left") }
                }
                Spacer()
                pageDots
                Spacer()
                Button("Skip") { save(); onFinish(false) }
            }
            .padding(.horizontal, 20).padding(.top, 12)

            Group {
                switch page {
                case 0: welcome
                case 1: languagePage
                case 2: secondPage
                default: tourPage
                }
            }
            .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
            .frame(maxWidth: 560, maxHeight: .infinity)
        }
        .tint(.orange)
        .interactiveDismissDisabled()
        #if DEBUG
        .onAppear {
            // Screenshot hooks: -cueOnboardingPage N, -cueSecond tr-TR
            let a = ProcessInfo.processInfo.arguments
            if let i = a.firstIndex(of: "-cueOnboardingPage"), i + 1 < a.count, let n = Int(a[i + 1]) { page = n }
            if let i = a.firstIndex(of: "-cueSecond"), i + 1 < a.count { secondary = a[i + 1] }
        }
        #endif
    }

    private var pageDots: some View {
        HStack(spacing: 6) {
            ForEach(0..<4) { i in
                Circle().fill(i == page ? Color.primary : Color.secondary.opacity(0.35))
                    .frame(width: i == page ? 9 : 7, height: i == page ? 9 : 7)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(page + 1) of 4")
    }

    // MARK: Pages

    private var welcome: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "text.alignleft")
                .font(.system(size: 54, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 112, height: 112)
                .background(LinearGradient(colors: [.orange, .red], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .accessibilityHidden(true)
            Text("Welcome to Cue").font(.largeTitle.bold())
            VStack(alignment: .leading, spacing: 14) {
                feature("text.line.first.and.arrowtriangle.forward", "Read your script while it scrolls")
                feature("waveform", "Or let it follow your voice")
                feature("video", "Record yourself — no watermark")
                if UIDevice.current.userInterfaceIdiom == .phone {
                    feature("applewatch", "Control it from your Apple Watch")
                }
            }
            .padding(.horizontal, 8)
            Spacer()
            primaryButton("Get started") { withAnimation { page = 1 } }
        }
        .padding(24)
    }

    private var languagePage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Which language will you speak?").font(.title.bold())
            Text("Cue listens in this language when it follows your voice. You can change it any time.")
                .foregroundStyle(.secondary)
            languageList(selection: $primary, excluding: nil, includeNone: false)
            primaryButton("Continue") {
                if secondary == primary { secondary = "" }
                withAnimation { page = 2 }
            }
        }
        .padding(24)
    }

    private var secondPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Do you also record in another language?").font(.title.bold())
            Text("Pick a second language and switch between the two with one tap while you read.")
                .foregroundStyle(.secondary)
            languageList(selection: $secondary, excluding: primary, includeNone: true)
            primaryButton("Continue") { withAnimation { page = 3 } }
        }
        .padding(24)
    }

    private var tourPage: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "hand.point.up.left.fill")
                .font(.system(size: 64)).foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Let's try it together").font(.largeTitle.bold()).multilineTextAlignment(.center)
            Text("An arrow will point at each button. Do what it says and the tour moves on. It takes about a minute.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Spacer()
            primaryButton("Start the tour") { save(); onFinish(true) }
            Button("Not now") { save(); onFinish(false) }.padding(.top, 4)
        }
        .padding(24)
    }

    // MARK: Pieces

    private func languageList(selection: Binding<String>, excluding: String?, includeNone: Bool) -> some View {
        ScrollView {
            VStack(spacing: 8) {
                if includeNone {
                    row(title: String(localized: "No, just \(VoiceLanguage.find(primary)?.name ?? String(localized: "one language"))"), subtitle: nil,
                        selected: selection.wrappedValue.isEmpty) { selection.wrappedValue = "" }
                }
                ForEach(VoiceLanguage.all.filter { $0.id != excluding }) { lang in
                    row(title: lang.name, subtitle: lang.native == lang.name ? nil : lang.native,
                        selected: selection.wrappedValue == lang.id) { selection.wrappedValue = lang.id }
                }
            }
            .padding(.vertical, 6)
        }
    }

    /// Selected rows get a checkmark and a thick outline — not colour alone.
    private func row(title: String, subtitle: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(selected ? .bold : .regular))
                    if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Color.orange : Color.secondary)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? Color.primary : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func feature(_ symbol: String, _ text: LocalizedStringKey) -> some View {
        Label { Text(text).font(.title3) } icon: {
            Image(systemName: symbol).foregroundStyle(.orange).frame(width: 30)
        }
    }

    private func primaryButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private func save() {
        model.settings.voiceLocale = primary
        model.settings.secondaryVoiceLocale = secondary == primary ? "" : secondary
        model.addLanguageSamples()
        model.hasOnboarded = true
    }
}
