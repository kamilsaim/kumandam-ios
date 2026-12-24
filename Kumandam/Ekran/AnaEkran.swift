import SwiftUI

struct AnaEkran: View {
    @EnvironmentObject private var m: KumandaModel

    var body: some View {
        ZStack(alignment: .bottom) {
            Renk.zemin.ignoresSafeArea()
            VStack(spacing: 0) {
                ustCubuk
                switch m.ekran {
                case .tarama: TaramaEkrani()
                case .eslesme: EslesmeEkrani()
                case .kumanda: KumandaEkrani()
                }
            }.frame(maxWidth: 460)
            if !m.bildirim.isEmpty {
                Text(m.bildirim).font(.system(size: 15)).foregroundStyle(Renk.koyu).multilineTextAlignment(.center)
                    .padding(.horizontal, 18).padding(.vertical, 12).background(Renk.beyaz, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(20).transition(.opacity).allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: m.bildirim).animation(.easeOut(duration: 0.2), value: m.ekran)
        .sheet(item: $m.pencere) { PencereIci(p: $0).environmentObject(m) }
    }

    private var ustCubuk: some View {
        HStack(spacing: 10) {
            if m.ekran == .kumanda {
                Button { m.listeyeGit() } label: {
                    HStack(spacing: 10) {
                        Circle().fill(m.durum == .bagli ? Renk.yesil : m.durum == .baglaniyor ? Renk.sari : Renk.kirmizi).frame(width: 10, height: 10)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(m.tv?.gorunenAd ?? "").font(.system(size: 17, weight: .bold)).foregroundStyle(Renk.beyaz).lineLimit(1)
                            Text(m.durum == .bagli ? "Bağlı" : m.durum == .baglaniyor ? "Bağlanıyor…" : "Bağlı değil").font(.system(size: 12)).foregroundStyle(Renk.soluk)
                        }
                        Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Renk.soluk)
                    }.frame(minHeight: 48).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityHint("Televizyonu değiştir")
                Spacer(minLength: 0)
            } else {
                if m.ekran == .tarama, m.durum == .bagli {
                    Button { m.kumandayaDon() } label: { Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).foregroundStyle(Renk.beyaz).frame(width: 34, height: 48).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Kumandaya dön")
                }
                Baslik("Kumandam", 22)
            }
            Button { m.pencere = .hakkinda } label: { Image(systemName: "info.circle.fill").font(.system(size: 22)).foregroundStyle(Renk.soluk).frame(width: 48, height: 48).contentShape(Rectangle()) }
                .buttonStyle(.plain).accessibilityLabel("Hakkında")
            if m.ekran == .kumanda {
                KTus(ad: "Aç / Kapat", sekil: Circle(), renk: Renk.kirmizi, is_: { if m.tus(.guc) { Titret.ver() } }) {
                    Image(systemName: "power").font(.system(size: 20, weight: .bold)).foregroundStyle(.white)
                }.frame(width: 50, height: 50)
            }
        }.frame(height: 52).padding(.horizontal, 18).padding(.vertical, 5)
    }
}

private struct Govde<Icerik: View>: View {
    @ViewBuilder let icerik: Icerik
    var body: some View { ScrollView { VStack(spacing: 12) { icerik }.padding(.horizontal, 18).padding(.vertical, 12) }.scrollDismissesKeyboard(.interactively) }
}

private struct TaramaEkrani: View {
    @EnvironmentObject private var m: KumandaModel
    @State private var elle = false
    @State private var ip = ""

    var body: some View {
        Govde {
            if !m.kayitli.isEmpty {
                Baslik("Televizyonlarım")
                ForEach(m.kayitli, id: \.anahtar) { t in satir(t, agda: m.gorulen.contains(t.anahtar), duzenlenir: true) }
                Spacer().frame(height: 4)
            }
            HStack { Baslik(m.kayitli.isEmpty ? "Televizyonunu bul" : "Yeni televizyon ekle"); if m.taraniyor { ProgressView().tint(Renk.beyaz) } }
            Yazi(m.taramaMesaji)
            ForEach(m.yeniler, id: \.anahtar) { t in satir(t, agda: false, duzenlenir: false) }
            if !m.taraniyor { Dugme("Tekrar ara") { m.tara() } }
            Dugme("Eşleşmeyi başka telefondan al", .yan) { m.pencere = .al }
            if elle {
                Girdi(ad: "Televizyonun IP adresi", ipucu: "192.168.1.50", deger: $ip, tur: .decimalPad, odakli: true) { m.elleBaglan(ip) }
                    .onChange(of: ip) { y in // Türkçe ondalık klavyede nokta yerine virgül var
                        let d = y.map { ",".contains($0) || $0.isWhitespace ? "." : $0 }.filter { $0.isASCII && $0.isNumber || $0 == "." }
                        if String(d) != y { ip = String(d) }
                    }
                Dugme("Bu adrese bağlan") { m.elleBaglan(ip) }
            } else { Dugme("IP adresini elle gir", .yan) { elle = true } }
            Yazi("Telefon ile televizyon aynı Wi-Fi ağında olmalı.", 13)
        }
    }

    private func satir(_ t: Televizyon, agda: Bool, duzenlenir: Bool) -> some View {
        HStack(spacing: 0) {
            Button { m.sec(t) } label: {
                HStack(spacing: 14) {
                    Image(systemName: "tv").font(.system(size: 19, weight: .semibold)).foregroundStyle(Renk.koyu).frame(width: 46, height: 46).background(Renk.beyaz, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t.gorunenAd).font(.system(size: 17, weight: .semibold)).foregroundStyle(Renk.beyaz).lineLimit(1)
                        Text((agda ? "Açık · " : "") + (t.model.isEmpty ? t.nesil.marka : t.model) + " · " + t.ip).font(.system(size: 13)).foregroundStyle(agda ? Renk.yesil : Renk.soluk).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }.padding(.leading, 14).padding(.vertical, 12).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if duzenlenir {
                Button { m.pencere = .duzenle(t) } label: { Image(systemName: "pencil").font(.system(size: 18, weight: .semibold)).foregroundStyle(Renk.soluk).frame(width: 52, height: 52).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("\(t.gorunenAd) düzenle")
            }
        }.background(Renk.tus, in: RoundedRectangle(cornerRadius: 20, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Renk.kenar).allowsHitTesting(false))
    }
}

private struct EslesmeEkrani: View {
    @EnvironmentObject private var m: KumandaModel
    @State private var kod = ""
    @FocusState private var odak: Bool

    var body: some View {
        let n = m.kodUzunlugu
        Govde {
            Baslik("\(m.tv?.gorunenAd ?? "Televizyon") ile eşleş", 22)
            if m.izinBekleniyor {
                Yazi("Televizyonda çıkan soruya kendi kumandasıyla \"İzin ver\" de.")
                ProgressView().controlSize(.large).tint(Renk.beyaz).padding()
            } else {
                Yazi(n == 6 ? "Televizyon ekranındaki 6 haneli kodu gir (rakam ve A–F harfleri)." : "Televizyon ekranındaki 4 haneli PIN'i gir.")
                kutular(n)
                if m.mesgul { ProgressView().tint(Renk.beyaz) }
            }
            if !m.eslesmeHatasi.isEmpty {
                Text(m.eslesmeHatasi).font(.system(size: 15, weight: .bold)).foregroundStyle(Color(hex: 0xFF9A9C)).frame(maxWidth: .infinity, alignment: .leading)
            }
            if !m.izinBekleniyor { Dugme("Kodu yeniden göster", .yan) { m.koduYenile() }.disabled(m.mesgul).opacity(m.mesgul ? 0.5 : 1) }
            if m.tv?.nesil == .sifreli {
                Dugme("Eşleşmeyi başka telefondan al", .yan) { m.pencere = .al }
                Yazi("Evde bu televizyona bağlı başka bir telefon varsa PIN girme: bu televizyon PIN girilince öbür telefonun eşleşmesini silebiliyor. Eşleşmeyi o telefondan al.", 13)
            }
            Dugme("Başka televizyon seç", .yan) { m.listeyeGit() }
        }
        .onChange(of: m.eslesmeHatasi) { h in if !h.isEmpty { kod = ""; UIAccessibility.post(notification: .announcement, argument: h) } }
    }

    private func kutular(_ n: Int) -> some View {
        let h = Array(kod)
        return HStack(spacing: 8) {
            ForEach(0..<n, id: \.self) { i in
                Text(i < h.count ? String(h[i]) : "").font(.system(size: 28, weight: .bold)).foregroundStyle(Renk.koyu).frame(maxWidth: .infinity).frame(height: 66)
                    .background(i < h.count ? Renk.beyaz : Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(i == h.count ? Renk.beyaz : Renk.kenar, lineWidth: i == h.count ? 2 : 1))
            }
        }
        .accessibilityHidden(true)
        .overlay(
            TextField("", text: $kod).keyboardType(n == 6 ? .asciiCapable : .numberPad).textInputAutocapitalization(.characters).autocorrectionDisabled()
                .focused($odak).foregroundStyle(.clear).tint(.clear).frame(maxHeight: .infinity).contentShape(Rectangle()).accessibilityLabel("Eşleşme kodu")
        )
        .onTapGesture { odak = true }
        .onAppear { odak = true }
        .onChange(of: kod) { y in
            let d = String(y.uppercased().filter { $0.isASCII && ($0.isNumber || (n == 6 && $0.isHexDigit)) }.prefix(n))
            if d != y { kod = d } else if d.count == n, !m.mesgul { m.koduGir(d) }
        }
    }
}
