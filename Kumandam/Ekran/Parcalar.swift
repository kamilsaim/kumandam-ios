import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32, _ a: Double = 1) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: a) }
}

/// Renkler logodan: arduvaz gövde, beyaz kumanda.
enum Renk {
    static let tus = Color(hex: 0x2C3448)
    static let tusBasili = Color(hex: 0x465170)
    static let kenar = Color.white.opacity(0.12)
    static let beyaz = Color(hex: 0xF6F7FA)
    static let beyazGolge = Color(hex: 0xD3D8E3)
    static let koyu = Color(hex: 0x232A3C)
    static let soluk = Color(hex: 0xAEB8CC)
    static let kirmizi = Color(hex: 0xE5484D)
    static let yesil = Color(hex: 0x3DD68C)
    static let sari = Color(hex: 0xF5C451)
    static let pencere = Color(hex: 0x262E41)
    static let zemin = LinearGradient(colors: [Color(hex: 0x38405A), Color(hex: 0x1F2636), Color(hex: 0x151A26)], startPoint: .top, endPoint: .bottom)
}

@MainActor enum Titret {
    private static let g = UIImpactFeedbackGenerator(style: .light)
    static func ver() { g.impactOccurred(); g.prepare() }
}

/// Dokununca hemen çalışan alan; `tekrar` ise basılı tutunca 400 ms sonra 150 ms'de bir yineler.
/// UIControl: kaydırma görünümü içinde bile dokunuş gecikmez, bırakma olayı hiç kaçmaz.
struct BasTut: UIViewRepresentable {
    let ad: String
    var tekrar = false
    var basili: (Bool) -> Void = { _ in }
    let is_: () -> Void

    func makeUIView(context: Context) -> Kontrol { Kontrol() }
    func updateUIView(_ v: Kontrol, context: Context) {
        v.is_ = is_; v.basili = basili; v.tekrar = tekrar
        v.accessibilityLabel = ad
    }

    final class Kontrol: UIControl {
        var is_: () -> Void = {}
        var basili: (Bool) -> Void = { _ in }
        var tekrar = false
        private var saat: Task<Void, Never>?

        init() {
            super.init(frame: .zero)
            isAccessibilityElement = true; accessibilityTraits = .button
            addTarget(self, action: #selector(bas), for: .touchDown)
            addTarget(self, action: #selector(birak), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        }
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { birak(); return }
            var u = superview
            while let s = u { if let k = s as? UIScrollView { k.delaysContentTouches = false; break }; u = s.superview }
        }
        override func accessibilityActivate() -> Bool { is_(); return true }

        @objc private func bas() {
            basili(true); is_()
            guard tekrar else { return }
            saat?.cancel()
            saat = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 400_000_000)
                while !Task.isCancelled, let self { self.is_(); try? await Task.sleep(nanoseconds: 150_000_000) }
            }
        }
        @objc private func birak() { saat?.cancel(); saat = nil; basili(false) }
    }
}

/// Kumanda tuşu.
struct KTus<Sekil: InsettableShape, Icerik: View>: View {
    let ad: String
    var tekrar = false
    let sekil: Sekil
    var renk = Renk.tus
    let is_: () -> Void
    @ViewBuilder let icerik: Icerik
    @State private var basili = false

    var body: some View {
        icerik.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(basili ? Renk.tusBasili : renk, in: sekil)
            .overlay(sekil.strokeBorder(Renk.kenar))
            .accessibilityHidden(true)
            .overlay(BasTut(ad: ad, tekrar: tekrar, basili: { basili = $0 }, is_: is_))
    }
}
extension KTus where Sekil == RoundedRectangle {
    init(_ ad: String, tekrar: Bool = false, renk: Color = Renk.tus, is_: @escaping () -> Void, @ViewBuilder icerik: () -> Icerik) {
        self.init(ad: ad, tekrar: tekrar, sekil: RoundedRectangle(cornerRadius: 16, style: .continuous), renk: renk, is_: is_, icerik: icerik)
    }
}

struct Dugme: View {
    enum Tur { case ana, yan, tehlike }
    let metin: String
    var tur = Tur.ana
    let is_: () -> Void
    init(_ metin: String, _ tur: Tur = .ana, _ is_: @escaping () -> Void) { self.metin = metin; self.tur = tur; self.is_ = is_ }

    var body: some View { Button(action: is_) { DugmeYuzu(metin: metin, tur: tur) }.buttonStyle(.plain) }
}
struct DugmeYuzu: View {
    let metin: String
    var tur = Dugme.Tur.ana
    var body: some View {
        Text(metin).font(.system(size: 16, weight: .semibold)).multilineTextAlignment(.center)
            .foregroundStyle(tur == .tehlike ? Color(hex: 0xFF8A8D) : tur == .ana ? Renk.koyu : Renk.beyaz)
            .frame(maxWidth: .infinity, minHeight: 50).padding(.horizontal, 18)
            .background(tur == .tehlike ? Renk.kirmizi.opacity(0.2) : tur == .ana ? Renk.beyaz : Renk.tus, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(Rectangle())
    }
}

struct Baslik: View {
    let metin: String
    var boy: CGFloat = 20
    init(_ metin: String, _ boy: CGFloat = 20) { self.metin = metin; self.boy = boy }
    var body: some View {
        Text(metin).font(.system(size: boy, weight: .bold)).foregroundStyle(Renk.beyaz).frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
}
struct Yazi: View {
    let metin: String
    var boy: CGFloat = 15
    init(_ metin: String, _ boy: CGFloat = 15) { self.metin = metin; self.boy = boy }
    var body: some View {
        Text(metin).font(.system(size: boy)).lineSpacing(3).foregroundStyle(Renk.soluk).frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct Girdi: View {
    let ad: String
    let ipucu: String
    @Binding var deger: String
    var tur = UIKeyboardType.default
    var odakli = false
    let bitti: () -> Void
    @FocusState private var odak: Bool

    var body: some View {
        TextField("", text: $deger, prompt: Text(ipucu).foregroundColor(Renk.soluk))
            .font(.system(size: 18)).foregroundStyle(Renk.beyaz).keyboardType(tur).submitLabel(.done).autocorrectionDisabled()
            .focused($odak).onSubmit(bitti).accessibilityLabel(ad)
            .padding(16).background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Renk.kenar))
            .onAppear { if odakli { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { odak = true } } }
    }
}

struct Secici: View {
    let adlar: [String]
    @Binding var secili: Int
    var body: some View {
        HStack(spacing: 0) {
            ForEach(adlar.indices, id: \.self) { i in
                Button { secili = i } label: {
                    Text(adlar[i]).font(.system(size: 14, weight: .semibold)).foregroundStyle(i == secili ? Renk.beyaz : Renk.soluk)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(i == secili ? Renk.tusBasili : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous)).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(i == secili ? .isSelected : [])
            }
        }.padding(4).background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
