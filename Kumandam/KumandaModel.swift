import SwiftUI

enum Ekran { case tarama, eslesme, kumanda }
enum Durum: String { case yok, baglaniyor, bagli, kopuk }

/// Alttan açılan pencereler.
enum Pencere: Identifiable {
    case hakkinda, duzenle(Televizyon), paylas(String), al, iceAktar(Televizyon, Kimlik), dustu, klavye
    var id: String {
        switch self {
        case .hakkinda: return "hakkinda"; case .duzenle: return "duzenle"; case .paylas: return "paylas"; case .al: return "al"
        case .iceAktar: return "iceAktar"; case .dustu: return "dustu"; case .klavye: return "klavye"
        }
    }
}

/// Telefonda kalan kayıtlar.
private struct Depo {
    private let p = UserDefaults.standard
    var tvler: [Televizyon] {
        get { p.data(forKey: "tvler").flatMap { try? JSONDecoder().decode([Televizyon].self, from: $0) } ?? [] }
        nonmutating set { p.set(try? JSONEncoder().encode(newValue), forKey: "tvler") }
    }
    var son: String? { get { p.string(forKey: "son") } nonmutating set { p.set(newValue, forKey: "son") } }
    func kimlik(_ a: String) -> Kimlik? { p.dictionary(forKey: "kimlik." + a) as? Kimlik }
    func kimlikYaz(_ a: String, _ k: Kimlik?) { if let k { p.set(k, forKey: "kimlik." + a) } else { p.removeObject(forKey: "kimlik." + a) } }
    var cihaz: String {
        if let c = p.string(forKey: "cihaz") { return c }
        let y = UUID().uuidString.lowercased(); p.set(y, forKey: "cihaz"); return y
    }
    var sertifika: IstemciSertifikasi? {
        get { if let a = p.data(forKey: "sertAnahtar"), let d = p.data(forKey: "sert") { return IstemciSertifikasi(pkcs1: a, der: d) } else { return nil } }
        nonmutating set { p.set(newValue?.pkcs1, forKey: "sertAnahtar"); p.set(newValue?.der, forKey: "sert") }
    }
}

@MainActor
final class KumandaModel: ObservableObject {
    static let ortak = KumandaModel()
    static let surum = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""

    let ag = Ag()
    private let depo = Depo()
    private var adaptor: Adaptor?
    private var baglantiIsi: Task<Void, Never>?
    private var taramaIsi: Task<Void, Never>?
    private var bildirimIsi: Task<Void, Never>?
    private var gucBasildi = Date.distantPast
    private var arkaplanda: Date?
    private var agIzniYok = false
    private var gunluk: [String] = []

    @Published private(set) var ekran = Ekran.tarama
    @Published private(set) var durum = Durum.yok
    @Published private(set) var tv: Televizyon?
    @Published private(set) var kayitli: [Televizyon] = []
    @Published private(set) var gorulen: Set<String> = []
    @Published private(set) var yeniler: [Televizyon] = []
    @Published private(set) var taraniyor = false
    @Published private(set) var taramaMesaji = ""
    @Published private(set) var izinBekleniyor = false
    @Published private(set) var eslesmeHatasi = ""
    @Published private(set) var mesgul = false
    @Published private(set) var bildirim = ""
    @Published private(set) var sessiz = false
    @Published var pencere: Pencere?

    var klavyeVar: Bool { durum == .bagli && adaptor?.klavye == true }
    var fareVar: Bool { durum == .bagli && adaptor?.fare == true }
    var kodUzunlugu: Int { tv?.nesil == .androidtv ? 6 : 4 }

    private init() {
        kayitli = depo.tvler
        kaydet("Kumandam \(Self.surum) açıldı")
        tv = kayitli.first { $0.anahtar == depo.son }
        if tv != nil { ekran = .kumanda; baglan() } else { tara() }
    }

    private func kaydet(_ m: String) {
        let b = DateFormatter(); b.locale = Locale(identifier: "en_US_POSIX"); b.dateFormat = "HH:mm:ss"
        gunluk.append(b.string(from: Date()) + " " + m)
        if gunluk.count > 200 { gunluk.removeFirst() }
    }
    func bildir(_ m: String) {
        bildirim = m; kaydet("Bildirim: " + m)
        UIAccessibility.post(notification: .announcement, argument: m)
        bildirimIsi?.cancel()
        bildirimIsi = Task { try? await Task.sleep(nanoseconds: 3_500_000_000); if !Task.isCancelled { bildirim = "" } }
    }
    private func mesaj(_ e: Error, _ yoksa: String = "İşlem tamamlanamadı") -> String { (e as? KumandaHatasi)?.mesaj ?? yoksa }

    // MARK: Tarama

    private func birak() {
        baglantiIsi?.cancel(); adaptor?.kapat(); adaptor = nil; durum = .yok; mesgul = false
        if case .dustu? = pencere { pencere = nil }
    }
    private func kayitlariYaz(_ l: [Televizyon]) { kayitli = l; depo.tvler = l }

    func listeyeGit() { if durum != .bagli { birak() }; tara() }
    func kumandayaDon() { if tv != nil, durum == .bagli { taramaIsi?.cancel(); taraniyor = false; ekran = .kumanda } }

    func tara() {
        ekran = .tarama
        taramaIsi?.cancel()
        gorulen = []; yeniler = []; taraniyor = true; agIzniYok = false; taramaMesaji = "Ağdaki televizyonlar aranıyor…"
        taramaIsi = Task {
            let ip = ag.yerelIp()
            kaydet("Tarama başladı, yerel IP: \(ip ?? "yok")")
            guard let ip else { taraniyor = false; taramaMesaji = "Telefon Wi-Fi ağına bağlı değil."; return }
            do {
                try await Kesif.tara(ag, yerelIp: ip) { b in
                    if Task.isCancelled { return }
                    if let k = Kayitlar.bul(self.kayitli, b) { self.gorulduIsle(k, b) } else { self.yeniler.append(b) }
                }
            } catch {
                if Task.isCancelled { return }
                taraniyor = false; agIzniYok = true; taramaMesaji = mesaj(error); kaydet("Tarama durdu: " + taramaMesaji); return
            }
            if Task.isCancelled { return }
            for b in yeniler {
                if let k = Kayitlar.tasinan(kayitli, gorulen: gorulen, yeniler: yeniler, b) { gorulduIsle(k, b); yeniler.removeAll { $0 == b } }
            }
            kaydet("Tarama bitti: \(gorulen.count) kayıtlı, yeni: " + yeniler.map { "\($0.nesil.rawValue)@\($0.ip)" }.joined(separator: ", "))
            taraniyor = false
            taramaMesaji = !yeniler.isEmpty ? "Bağlanmak istediğin televizyona dokun."
                : !gorulen.isEmpty ? "Ağda yeni televizyon yok."
                : !kayitli.isEmpty ? "Açık televizyon bulunamadı. Kayıtlı televizyonuna dokunursan yine de denerim."
                : "Televizyon bulunamadı. Televizyon açık ve telefonla aynı Wi-Fi ağında olmalı."
        }
    }

    private func gorulduIsle(_ kayit: Televizyon, _ bulunan: Televizyon) {
        let g = Kayitlar.guncelle(kayit, bulunan)
        kayitlariYaz(kayitli.map { $0.anahtar == g.anahtar ? g : $0 })
        if tv?.anahtar == g.anahtar { tv = g }
        gorulen.insert(g.anahtar)
    }

    func elleBaglan(_ metin: String) {
        guard let ip = Kesif.ipDuzelt(metin) else { taramaMesaji = "Adres 192.168.1.50 biçiminde, ev ağından bir adres olmalı."; return }
        taramaIsi?.cancel()
        taraniyor = true; taramaMesaji = "\(ip) yoklanıyor…"
        taramaIsi = Task {
            do {
                if let b = try await Kesif.yokla(ag, ip, sure: 4) { if !Task.isCancelled { taraniyor = false; sec(b) }; return }
                let t = try await Kesif.tani(ag, ip)
                if Task.isCancelled { return }
                taraniyor = false
                kaydet("Elle IP \(ip) tanınmadı, açık portlar: \(t.portlar)")
                if t.portlar.isEmpty { taramaMesaji = "\(ip) adresine ulaşılamadı. Televizyon açık mı, adres doğru mu?"; return }
                let portlar = t.portlar.map { String($0) }.joined(separator: ", "), marka = t.marka.joined(separator: ", ")
                let olasi = marka.isEmpty ? "" : " (olası: \(marka))"
                taramaMesaji = "\(ip) adresinde desteklenen bir televizyon yok. Açık portlar: \(portlar)\(olasi). \"Sorun bildir\" ile gönderirsen destek eklenebilir."
            } catch { if !Task.isCancelled { taraniyor = false; taramaMesaji = mesaj(error) } }
        }
    }

    // MARK: Bağlantı

    func sec(_ secilen: Televizyon) {
        taramaIsi?.cancel(); taraniyor = false
        let hedef = Kayitlar.bul(kayitli, secilen).map { $0 == secilen ? $0 : Kayitlar.guncelle($0, secilen) } ?? secilen
        if durum == .bagli, tv?.anahtar == hedef.anahtar { ekran = .kumanda; return }
        tv = hedef; sessiz = false
        ekran = .kumanda
        baglan()
    }

    private func sertifika() async throws -> IstemciSertifikasi {
        if let s = depo.sertifika { return s }
        let y = try await Task.detached { try IstemciSertifikasi.uret() }.value
        depo.sertifika = y
        return y
    }

    private func adaptorKur(_ t: Televizyon) -> Adaptor {
        switch t.nesil {
        case .sifreli: return SifreliAdaptor(ag, t.ip, cihazKimlik: depo.cihaz)
        case .tizen: return TizenAdaptor(ag, t.ip, tokenGerekli: t.tokenGerekli)
        case .eski: return EskiAdaptor(ag, t.ip, cihazKimlik: depo.cihaz)
        case .androidtv: return AndroidTvAdaptor(ag, t.ip) { [weak self] in
            guard let self else { throw CancellationError() }
            return try await self.sertifika()
        }
        case .lg: return LgAdaptor(ag, t.ip)
        case .roku: return RokuAdaptor(ag, t.ip)
        }
    }

    func baglan(bekle: Double = 0) {
        guard let t = tv else { return }
        birak()
        durum = .baglaniyor
        baglantiIsi = Task {
            if bekle > 0 { try? await Task.sleep(nanoseconds: UInt64(bekle * 1e9)) }
            for deneme in 0...4 {
                if Task.isCancelled { return }
                durum = .baglaniyor
                adaptor?.kapat()
                let a = adaptorKur(t)
                adaptor = a
                a.olay = { [weak self, weak a] o in if let self, let a, self.adaptor === a { self.olay(o) } }
                kaydet("Bağlanılıyor: \(t.nesil.rawValue) \(t.model) @\(t.ip)")
                do {
                    let k = try await a.baglan(depo.kimlik(t.anahtar)) { [weak self] in
                        self?.izinBekleniyor = true; self?.eslesmeHatasi = ""; self?.ekran = .eslesme
                    }
                    if Task.isCancelled { return }
                    guard let k else { await kodIste(a); return }
                    depo.kimlikYaz(t.anahtar, k)
                    bagliOldu(t, a)
                    return
                } catch {
                    if Task.isCancelled { return }
                    let m = mesaj(error, "Televizyona bağlanılamadı"), izin = (error as? KumandaHatasi)?.izin == true
                    kaydet("Bağlantı hatası: " + m)
                    a.kapat()
                    durum = .kopuk
                    if izin { depo.kimlikYaz(t.anahtar, nil) }
                    if izin || ekran == .eslesme {
                        izinBekleniyor = false; mesgul = false; eslesmeHatasi = m; ekran = .eslesme
                        return
                    }
                    if deneme == 4 {
                        bildir((error as? KumandaHatasi) == KumandaHatasi.yerelAgIzni ? m
                               : Uyandir.macBayt(t.mac) != nil ? "Televizyona ulaşılamadı. Kapalıysa güç tuşuyla açmayı dene." : "Televizyona ulaşılamadı. Açık mı?")
                    }
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000 << UInt64(deneme))
            }
        }
    }

    private func bagliOldu(_ t: Televizyon, _ a: Adaptor) {
        durum = .bagli; mesgul = false; izinBekleniyor = false
        if ekran != .tarama { ekran = .kumanda }
        kayitlariYaz(Kayitlar.basaAl(kayitli, t)); depo.son = t.anahtar
        kaydet("Bağlandı")
        if Uyandir.macBayt(t.mac) == nil {
            Task {
                guard let mac = try? await a.macBul(), Uyandir.macBayt(mac) != nil, var y = tv, y.anahtar == t.anahtar else { return }
                y.mac = mac; tv = y
                kayitlariYaz(kayitli.map { $0.anahtar == y.anahtar ? y : $0 })
            }
        }
    }

    private func olay(_ o: Olay) {
        switch o {
        case .koptu:
            kaydet("Bağlantı koptu")
            if Date().timeIntervalSince(gucBasildi) < 15 { birak(); durum = .kopuk; bildir("Televizyon kapandı") } else { baglan(bekle: 0.5) }
        case .klavyeAcildi: if ekran == .kumanda, pencere == nil { pencere = .klavye }
        case .eslesmeDustu: if pencere == nil { kaydet("TV tuşları kabul etmiyor: eşleşme düşmüş"); pencere = .dustu }
        case .hata(let m): bildir(m)
        }
    }

    // MARK: Eşleşme

    private func kodIste(_ a: Adaptor) async {
        ekran = .eslesme; izinBekleniyor = false; eslesmeHatasi = ""; mesgul = true
        do { try await a.koduGoster() } catch { if adaptor === a { eslesmeHatasi = mesaj(error) } }
        if adaptor === a { mesgul = false }
    }
    func koduYenile() {
        guard let a = adaptor, durum != .kopuk else { baglan(); return }
        if !mesgul { Task { await kodIste(a) } }
    }
    func koduGir(_ kod: String) {
        guard let a = adaptor, let t = tv, !mesgul else { return }
        mesgul = true; eslesmeHatasi = ""
        Task {
            do {
                let k = try await a.koduGir(kod)
                guard adaptor === a else { return }
                depo.kimlikYaz(t.anahtar, k)
                kaydet("Eşleşti")
                baglan()
            } catch {
                guard adaptor === a else { return }
                mesgul = false
                eslesmeHatasi = mesaj(error, "Eşleşme tamamlanamadı")
                kaydet("Eşleşme hatası: " + eslesmeHatasi)
            }
        }
    }
    func yenidenEsles() { guard let t = tv else { return }; depo.kimlikYaz(t.anahtar, nil); pencere = nil; baglan() }

    func paylasimMetni(_ t: Televizyon) -> String? { t.nesil == .sifreli ? depo.kimlik(t.anahtar).map { EslesmePaylas.yaz(t, $0) } : nil }
    func iceAktar(_ metin: String?) {
        if let s = metin.flatMap(EslesmePaylas.oku) { pencere = .iceAktar(s.tv, s.kimlik) } else { pencere = nil; bildir("Bu kod bir Kumandam eşleşmesi değil") }
    }
    func iceAktarOnay(_ t: Televizyon, _ k: Kimlik) {
        pencere = nil
        birak()
        depo.kimlikYaz(Kayitlar.bul(kayitli, t)?.anahtar ?? t.anahtar, k)
        sec(t)
    }

    // MARK: Tuşlar

    /// Tuş gittiyse true (titreşim için).
    @discardableResult func tus(_ t: Tus) -> Bool {
        guard let u = tv else { return false }
        guard durum == .bagli, let a = adaptor else {
            if t == .guc, let mac = Uyandir.macBayt(u.mac) { uyandir(u, mac); return true }
            if durum == .kopuk { bildir("Yeniden bağlanılıyor…"); baglan() } else { bildir("Bağlanıyor, bir saniye…") }
            return false
        }
        do {
            if t == .guc { gucBasildi = Date() }
            try a.tus(tusKodu(t, u.nesil))
            if t == .sessiz { sessiz.toggle() } else if t == .sesArtir || t == .sesAzalt { sessiz = false }
            return true
        } catch { bildir(mesaj(error)); return false }
    }
    func fareOynat(_ dx: Double, _ dy: Double) { if fareVar { try? adaptor?.fareOynat(dx, dy) } }
    func fareTikla() { if fareVar { try? adaptor?.fareTikla() } }

    private func arkada(_ is_: @escaping @MainActor (Adaptor) async throws -> Void) {
        guard let a = adaptor, durum == .bagli else { bildir("Televizyon bağlı değil"); return }
        Task { do { try await is_(a) } catch { bildir(mesaj(error)) } }
    }
    func yaz(_ metin: String) { if !metin.isEmpty { arkada { a in try await a.yaz(metin); self.pencere = nil } } }
    func uygulamaAc(_ u: Uygulama) {
        guard let t = tv else { return }
        arkada { [ag] a in
            if let d = u.adaptorDegeri(t.nesil) { try await a.uygulamaAc(d) } else {
                var acildi = false
                for adres in u.httpAdresleri(t.nesil, t.ip) where !acildi { acildi = (try? await ag.http("POST", adres, sure: 6))?.tamam == true }
                if !acildi { throw KumandaHatasi("\(u.etiket) açılamadı. Televizyonda yüklü mü?") }
            }
            self.bildir("\(u.etiket) açılıyor…")
        }
    }

    private func uyandir(_ t: Televizyon, _ mac: Bayt) {
        bildir("Televizyon açılıyor…")
        let giden = Uyandir.hedefler(t.ip, ag.yerelIp()).filter { ag.udpGonder($0, 9, Uyandir.paket(mac)) }.count
        kaydet("Uyandırma paketi \(giden) adrese gitti")
        baglan(bekle: 4)
    }

    // MARK: Kayıtlı TV

    func adVer(_ t: Televizyon, _ ad: String) {
        var y = t; y.takmaAd = String(ad.trimmingCharacters(in: .whitespaces).prefix(40))
        kayitlariYaz(kayitli.map { $0.anahtar == t.anahtar ? y : $0 })
        if tv?.anahtar == t.anahtar { tv = y }
    }
    func sil(_ t: Televizyon) {
        kayitlariYaz(kayitli.filter { $0.anahtar != t.anahtar })
        depo.kimlikYaz(t.anahtar, nil)
        if tv?.anahtar == t.anahtar { birak(); tv = nil; depo.son = nil }
    }

    func rapor() -> String {
        let t = tv.map { "TV: \($0.ad) · \($0.model) · tür \($0.nesil.rawValue) · \($0.ip)" } ?? "TV: seçilmedi"
        let bas: [String] = ["Kumandam \(Self.surum) — sorun kaydı", "Telefon: \(UIDevice.current.model) · iOS \(UIDevice.current.systemVersion)",
          t,
          "Durum: \(durum.rawValue) · kayıtlı TV: \(kayitli.count)", "", "Ne oldu? (buraya yaz)", "", "--- Son olaylar ---"]
        return (bas + gunluk).joined(separator: "\n")
    }

    // MARK: Ön / arka plan

    func onPlanda() {
        let sure = arkaplanda.map { Date().timeIntervalSince($0) } ?? 0
        arkaplanda = nil
        if ekran == .tarama, agIzniYok { tara(); return } // izin sorusu yeni yanıtlandı ya da Ayarlar'dan dönüldü
        // iOS arka planda bağlantıyı sessizce kesebiliyor; uzun aradan sonra tazelenir.
        if tv != nil, ekran == .kumanda, durum == .kopuk || (durum == .bagli && sure > 20) { baglan() }
    }
    func arkaPlanda() { arkaplanda = Date() }
}
