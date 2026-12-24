import SwiftUI

struct KumandaEkrani: View {
    @EnvironmentObject private var m: KumandaModel
    @State private var sekme = 0

    private func bas(_ t: Tus) { if m.tus(t) { Titret.ver() } }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    ikonlu("Kaynak", "rectangle.and.arrow.up.right.and.arrow.down.left", .kaynak)
                    ikonlu("Ana ekran", "house.fill", .ev)
                    ikonlu("Menü", "line.3.horizontal", .menu)
                    if m.klavyeVar { ikonlu("Klavye", "keyboard") { Titret.ver(); m.pencere = .klavye } }
                }.frame(height: 52)
                uygulamalar
                YonDiski(bas: bas)
                HStack(spacing: 14) {
                    kolon("SES", "plus", "minus", "Sesi artır", "Sesi azalt", .sesArtir, .sesAzalt)
                    VStack(spacing: 10) {
                        HStack(spacing: 10) { ikonlu("Geri", "arrow.left", .geri); ikonlu("Çık", "rectangle.portrait.and.arrow.right", .cik) }
                        HStack(spacing: 10) {
                            ikonlu("Sessiz", m.sessiz ? "speaker.slash.fill" : "speaker.wave.2.fill", vurgu: m.sessiz) { bas(.sessiz) }
                            ikonlu("Kanallar", "list.bullet", .kanalListesi)
                        }
                    }
                    kolon("KANAL", "chevron.up", "chevron.down", "Sonraki kanal", "Önceki sıradaki kanal", .kanalIleri, .kanalGeri)
                }.frame(height: 140)
                Secici(adlar: ["Rakamlar", "Oynatma", "Dokunmatik"], secili: $sekme)
                switch sekme {
                case 0: rakamlar
                case 1: oynatma
                default: Dokunmatik(bas: bas)
                }
            }.padding(.horizontal, 18).padding(.top, 2).padding(.bottom, 10)
        }
        // Dokunmatik alanda parmak sayfayı kaydırmasın
        .scrollDisabled(sekme == 2)
        .opacity(m.durum == .bagli ? 1 : 0.55)
    }

    @ViewBuilder private var uygulamalar: some View {
        let l = m.tv.map { Uygulama.liste($0.nesil) } ?? []
        if !l.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(l) { u in
                        Button { Titret.ver(); m.uygulamaAc(u) } label: {
                            Text(u.etiket).font(.system(size: 14, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 18).frame(height: 38)
                                .background(Color(hex: u.renk), in: Capsule())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func ikonlu(_ ad: String, _ ikon: String, _ t: Tus) -> some View { ikonlu(ad, ikon) { bas(t) } }
    private func ikonlu(_ ad: String, _ ikon: String, vurgu: Bool = false, _ is_: @escaping () -> Void) -> some View {
        KTus(ad, renk: vurgu ? Renk.beyaz : Renk.tus, is_: is_) {
            VStack(spacing: 3) {
                Image(systemName: ikon).font(.system(size: 17, weight: .semibold)).frame(height: 21)
                Text(ad).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }.foregroundStyle(vurgu ? Renk.koyu : Renk.beyaz)
        }
    }

    /// Ses ve kanal için gerçek kumandadaki gibi iki uçlu dikey tuş.
    private func kolon(_ etiket: String, _ ust: String, _ alt: String, _ ustAd: String, _ altAd: String, _ ustTus: Tus, _ altTus: Tus) -> some View {
        VStack(spacing: 0) {
            Yarim(ad: ustAd, ikon: ust) { bas(ustTus) }
            Text(etiket).font(.system(size: 11, weight: .bold)).kerning(1).foregroundStyle(Renk.soluk).accessibilityHidden(true)
            Yarim(ad: altAd, ikon: alt) { bas(altTus) }
        }
        .frame(width: 68).background(Renk.tus).clipShape(Capsule()).overlay(Capsule().strokeBorder(Renk.kenar).allowsHitTesting(false))
    }

    private func metinTus(_ metin: String, _ t: Tus, boy: CGFloat = 15) -> some View {
        KTus(metin, is_: { bas(t) }) { Text(metin).font(.system(size: boy, weight: .semibold)).foregroundStyle(Renk.beyaz) }.frame(height: 45)
    }

    private var rakamlar: some View {
        VStack(spacing: 7) {
            ForEach(0..<3) { s in HStack(spacing: 8) { ForEach(1..<4) { k in metinTus("\(s * 3 + k)", Tus.rakamlar[s * 3 + k], boy: 22) } } }
            HStack(spacing: 8) { metinTus("Önceki", .oncekiKanal); metinTus("0", .r0, boy: 22); metinTus("Bilgi", .bilgi) }
        }
    }

    private var oynatma: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                oynat("Geri sar", "backward.fill", .geriSar, true)
                oynat("Oynat", "play.fill", .oynat); oynat("Duraklat", "pause.fill", .duraklat); oynat("Durdur", "stop.fill", .durdur)
                oynat("İleri sar", "forward.fill", .ileriSar, true)
            }.frame(height: 58)
            HStack(spacing: 8) {
                renkli("Kırmızı tuş", 0xD93A3F, .kirmizi); renkli("Yeşil tuş", 0x2B9A5B, .yesil); renkli("Sarı tuş", 0xE0A81E, .sari); renkli("Mavi tuş", 0x2F6FDB, .mavi)
            }.frame(height: 40)
            HStack(spacing: 8) { metinTus("Rehber", .rehber); metinTus("Araçlar", .araclar) }
        }
    }
    private func oynat(_ ad: String, _ ikon: String, _ t: Tus, _ tekrar: Bool = false) -> some View {
        KTus(ad, tekrar: tekrar, is_: { bas(t) }) { Image(systemName: ikon).font(.system(size: 20)).foregroundStyle(Renk.beyaz) }
    }
    private func renkli(_ ad: String, _ renk: UInt32, _ t: Tus) -> some View {
        KTus(ad: ad, sekil: Capsule(), renk: Color(hex: renk), is_: { bas(t) }) { Color.clear }
    }
}

private struct Yarim: View {
    let ad: String
    let ikon: String
    let is_: () -> Void
    @State private var basili = false
    var body: some View {
        Image(systemName: ikon).font(.system(size: 22, weight: .semibold)).foregroundStyle(Renk.beyaz).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(basili ? Renk.tusBasili : .clear).accessibilityHidden(true)
            .overlay(BasTut(ad: ad, tekrar: true, basili: { basili = $0 }, is_: is_))
    }
}

/// Logodaki beyaz kumanda: beyaz disk, ortada koyu OK.
private struct YonDiski: View {
    let bas: (Tus) -> Void
    @State private var yon = -1 // 0 yukarı, 1 sağ, 2 aşağı, 3 sol
    @State private var okBasili = false

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [.white, Renk.beyazGolge], startPoint: .top, endPoint: .bottom)).shadow(color: .black.opacity(0.35), radius: 14, y: 8)
            if yon >= 0 { Dilim().fill(Renk.tus.opacity(0.2)).rotationEffect(.degrees(Double(yon) * 90)) }
            ForEach(0..<4) { i in
                Image(systemName: "chevron.up").font(.system(size: 24, weight: .bold)).foregroundStyle(Renk.koyu).offset(y: -80).rotationEffect(.degrees(Double(i) * 90))
            }.accessibilityHidden(true)
            alan("Yukarı", 0, .yukari).frame(width: 116, height: 64).offset(y: -79)
            alan("Aşağı", 2, .asagi).frame(width: 116, height: 64).offset(y: 79)
            alan("Sol", 3, .sol).frame(width: 64, height: 116).offset(x: -79)
            alan("Sağ", 1, .sag).frame(width: 64, height: 116).offset(x: 79)
            Circle().fill(LinearGradient(colors: okBasili ? [Renk.tusBasili, Renk.tusBasili] : [Renk.tusBasili, Renk.koyu], startPoint: .top, endPoint: .bottom))
                .overlay(Text("OK").font(.system(size: 22, weight: .bold)).foregroundStyle(Renk.beyaz)).shadow(color: .black.opacity(0.3), radius: 5, y: 3)
                .accessibilityHidden(true)
                .overlay(BasTut(ad: "OK", basili: { okBasili = $0 }) { bas(.ok) }.clipShape(Circle())).frame(width: 94, height: 94)
        }.frame(width: 222, height: 222)
    }
    private func alan(_ ad: String, _ i: Int, _ t: Tus) -> some View { BasTut(ad: ad, tekrar: true, basili: { yon = $0 ? i : -1 }) { bas(t) } }

    private struct Dilim: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path(); let o = CGPoint(x: r.midX, y: r.midY)
            p.move(to: o); p.addArc(center: o, radius: r.width / 2, startAngle: .degrees(-135), endAngle: .degrees(-45), clockwise: false); p.closeSubpath()
            return p
        }
    }
}

private struct Dokunmatik: View {
    @EnvironmentObject private var m: KumandaModel
    let bas: (Tus) -> Void
    @State private var mod = 0

    var body: some View {
        let fare = mod == 1 && m.fareVar
        VStack(spacing: 10) {
            if m.fareVar { Secici(adlar: ["Yön", "Fare"], secili: $mod) }
            Text(fare ? "Sürükle: imleç\nDokun: tıkla" : "Kaydır: yön\nDokun: OK\nBasılı tut: geri").font(.system(size: 15)).lineSpacing(4)
                .multilineTextAlignment(.center).foregroundStyle(Renk.soluk).frame(maxWidth: .infinity).frame(height: 201)
                .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Renk.kenar))
                .overlay(DokunAlani(fare: fare, bas: bas, oynat: { m.fareOynat($0, $1) }, tikla: { m.fareTikla(); Titret.ver() }))
        }
    }
}

private struct DokunAlani: UIViewRepresentable {
    let fare: Bool
    let bas: (Tus) -> Void
    let oynat: (Double, Double) -> Void
    let tikla: () -> Void

    func makeUIView(context: Context) -> Alan { Alan() }
    func updateUIView(_ v: Alan, context: Context) { v.a = self; v.accessibilityLabel = fare ? "Fare alanı" : "Dokunmatik alan" }

    final class Alan: UIControl {
        var a: DokunAlani?
        private var ilk = CGPoint.zero
        private var hareket = false
        private var uzun = false
        private var saat: Task<Void, Never>?

        init() { super.init(frame: .zero); isAccessibilityElement = true; accessibilityTraits = .allowsDirectInteraction }
        required init?(coder: NSCoder) { fatalError() }

        override func beginTracking(_ t: UITouch, with e: UIEvent?) -> Bool {
            ilk = t.location(in: self); hareket = false; uzun = false
            saat?.cancel()
            if a?.fare == false {
                saat = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 600_000_000)
                    guard !Task.isCancelled, let self, !self.hareket else { return }
                    self.uzun = true; self.a?.bas(.geri)
                }
            }
            return true
        }
        override func continueTracking(_ t: UITouch, with e: UIEvent?) -> Bool {
            let p = t.location(in: self), x = p.x - ilk.x, y = p.y - ilk.y
            if a?.fare == true {
                if abs(x) + abs(y) > 1 { hareket = true; a?.oynat(x * 2.5, y * 2.5); ilk = p }
            } else if !uzun, max(abs(x), abs(y)) >= 40 {
                hareket = true; ilk = p
                a?.bas(abs(x) > abs(y) ? (x > 0 ? .sag : .sol) : (y > 0 ? .asagi : .yukari))
            }
            return true
        }
        override func endTracking(_ t: UITouch?, with e: UIEvent?) {
            saat?.cancel()
            if !hareket, !uzun { if a?.fare == true { a?.tikla() } else { a?.bas(.ok) } }
        }
        override func cancelTracking(with e: UIEvent?) { saat?.cancel() }
    }
}
