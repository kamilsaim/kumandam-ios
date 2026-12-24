import Foundation

/// Kullanıcıya gösterilebilen hata. `izin`: TV açıkça reddetti, kayıtlı eşleşme artık geçersiz.
struct KumandaHatasi: Error, Equatable {
    let mesaj: String
    let izin: Bool
    init(_ mesaj: String, izin: Bool = false) { self.mesaj = mesaj; self.izin = izin }
    static let yerelAgIzni = KumandaHatasi("Yerel ağ izni kapalı. Ayarlar > Gizlilik ve Güvenlik > Yerel Ağ bölümünde Kumandam'ı aç.")
}

typealias Kimlik = [String: String]
typealias Json = [String: Any]

func jsonOku(_ metin: String) -> Json? { (try? JSONSerialization.jsonObject(with: Data(metin.utf8))) as? Json }
func jsonYaz(_ o: Any) -> String {
    (try? JSONSerialization.data(withJSONObject: o, options: [.withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
}

struct Televizyon: Codable, Equatable {
    var ip: String
    var nesil: Nesil
    var ad: String
    var model = ""
    var duid = ""
    var tokenGerekli = false
    var mac = ""
    var takmaAd = ""

    var anahtar: String { duid.isEmpty ? ip : duid }
    var gorunenAd: String { !takmaAd.isEmpty ? takmaAd : !ad.isEmpty ? ad : "Televizyon" }
    /// Kimliği IP'den türetilmiş (TV kendi kimliğini söylemiyor): modem yeni IP verirse değişir.
    var ipyeBagli: Bool { duid.hasSuffix("-" + ip) }
}

/// Kayıtlı TV listesi işlemleri.
enum Kayitlar {
    /// Aynı TV'nin kaydı. Kimliği IP'ye bağlı TV'de aynı IP ve tür yeter (ör. Samsung açılırken kimliğini söylemeyebilir).
    static func bul(_ liste: [Televizyon], _ tv: Televizyon) -> Televizyon? {
        liste.first { $0.anahtar == tv.anahtar } ?? liste.first { $0.ip == tv.ip && $0.nesil == tv.nesil && ($0.ipyeBagli || tv.ipyeBagli) }
    }

    /// Taramada görülen TV'nin güncel bilgisini kayda işler; anahtar, takma ad ve MAC korunur.
    static func guncelle(_ kayit: Televizyon, _ bulunan: Televizyon) -> Televizyon {
        var t = bulunan
        t.duid = kayit.anahtar; t.takmaAd = kayit.takmaAd
        if t.mac.isEmpty { t.mac = kayit.mac }
        if bulunan.ipyeBagli { t.ad = kayit.ad }
        if t.model.isEmpty { t.model = kayit.model }
        return t
    }

    /// Son kullanılan başa gelir.
    static func basaAl(_ liste: [Televizyon], _ tv: Televizyon) -> [Televizyon] { [tv] + liste.filter { $0.anahtar != tv.anahtar } }

    /// IP'si değişmiş TV: taramada görülmeyen, aynı tür ve adda tek kayıt varsa o TV sayılır
    /// (Android TV ve LG kendi kimliğini söylemez).
    static func tasinan(_ liste: [Televizyon], gorulen: Set<String>, yeniler: [Televizyon], _ tv: Televizyon) -> Televizyon? {
        guard tv.ipyeBagli else { return nil }
        let ayni = { (x: Televizyon) in x.nesil == tv.nesil && x.ad == tv.ad && x.model == tv.model }
        let aday = liste.filter { !gorulen.contains($0.anahtar) && ayni($0) }
        return aday.count == 1 && yeniler.filter(ayni).count == 1 ? aday[0] : nil
    }
}

/// Samsung H/J eşleşmesini ikinci telefona aktarma bağlantısı (QR kod). Android sürümüyle aynı biçim.
/// TV her uygulama için son eşleşmeyi tutuyor; ikinci telefon PIN ile eşleşirse birincisi düşüyor.
/// Aynı anahtarı iki telefon paylaşınca ikisi de çalışır.
enum EslesmePaylas {
    static let onek = "kumandam://esles?d="

    static func yaz(_ tv: Televizyon, _ k: Kimlik) -> String {
        let o: Json = ["v": 1, "ip": tv.ip, "ad": tv.gorunenAd, "m": tv.model, "id": tv.anahtar, "k": k["anahtar"] ?? "", "o": k["oturum"] ?? ""]
        return onek + jsonYaz(o).b64.replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func oku(_ metin: String) -> (tv: Televizyon, kimlik: Kimlik)? {
        guard let r = metin.range(of: onek) else { return nil }
        var s = metin[r.upperBound...].prefix { !$0.isWhitespace }.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        s = s.replacingOccurrences(of: "=", with: "")
        s += String(repeating: "=", count: (4 - s.count % 4) % 4)
        guard let v = Data(base64Encoded: s), let o = jsonOku(String(decoding: v, as: UTF8.self)),
              o["v"] as? Int == 1, let ip = o["ip"] as? String, Kesif.yerelAgMi(ip),
              let k = o["k"] as? String, k.count == 32, k.hexBayt != nil,
              let oturum = (o["o"] as? String) ?? (o["o"] as? Int).map(String.init), let n = Int(oturum), n >= 0 else { return nil }
        func metin(_ a: String, _ n: Int) -> String { String((o[a] as? String ?? "").prefix(n)) }
        let ad = metin("ad", 40)
        return (Televizyon(ip: ip, nesil: .sifreli, ad: ad.isEmpty ? "Samsung TV" : ad, model: metin("m", 40), duid: metin("id", 100)),
                ["anahtar": k.lowercased(), "oturum": oturum])
    }
}

/// TV'nin tuş cevaplarını izler: peş peşe ret ya da cevapsızlık, eşleşmenin düştüğünü gösterir.
struct YanitIzleyici {
    private var ret = 0
    private var cevapsiz = 0
    var dustu: Bool { ret >= 2 || cevapsiz >= 3 }
    mutating func basarili() { ret = 0; cevapsiz = 0 }
    mutating func reddedildi() { ret += 1; cevapsiz = 0 }
    mutating func cevapsizKaldi() { cevapsiz += 1 }
}

/// Uygulama kısayolları.
struct Uygulama: Identifiable {
    let etiket: String
    let renk: UInt32
    let tizen: [String]
    let dial: String?
    let androidtv: String
    let lg: String
    let roku: String
    var id: String { etiket }

    static let hepsi = [
        Uygulama(etiket: "YouTube", renk: 0xE62117, tizen: ["111299001912"], dial: "YouTube", androidtv: "https://www.youtube.com", lg: "youtube.leanback.v4", roku: "837"),
        Uygulama(etiket: "Netflix", renk: 0xB20710, tizen: ["3201907018807", "11101200001"], dial: "Netflix", androidtv: "https://www.netflix.com/title", lg: "netflix", roku: "12"),
        Uygulama(etiket: "Prime Video", renk: 0x1A7FD6, tizen: ["3201910019365", "3201512006785"], dial: nil, androidtv: "https://app.primevideo.com", lg: "amazon", roku: "13"),
        Uygulama(etiket: "Disney+", renk: 0x113CCF, tizen: ["3201901017640"], dial: nil, androidtv: "https://www.disneyplus.com", lg: "com.disney.disneyplus-prod", roku: "291097"),
        Uygulama(etiket: "Spotify", renk: 0x158A3E, tizen: ["3201606009684"], dial: nil, androidtv: "spotify://", lg: "spotify-beehive", roku: "22297"),
    ]
    static func liste(_ n: Nesil) -> [Uygulama] { hepsi.filter { $0.adaptorDegeri(n) != nil || !$0.httpAdresleri(n, "").isEmpty } }

    /// Samsung'da uygulama HTTP ile açılır (sırayla denenir), diğerlerinde adaptörle.
    func httpAdresleri(_ n: Nesil, _ ip: String) -> [String] {
        let d = dial.map { ["http://\(ip):8080/ws/apps/\($0)"] } ?? []
        switch n {
        case .tizen: return tizen.map { "http://\(ip):8001/api/v2/applications/\($0)" } + d
        case .sifreli: return d
        default: return []
        }
    }
    func adaptorDegeri(_ n: Nesil) -> String? {
        switch n { case .androidtv: return androidtv; case .lg: return lg; case .roku: return roku; default: return nil }
    }
}

/// Kapalı TV'yi ağdan açma (Wake-on-LAN).
enum Uyandir {
    static func macBayt(_ mac: String) -> Bayt? {
        let h = mac.filter(\.isHexDigit)
        return h.count != 12 || h.allSatisfy { $0 == "0" } ? nil : h.hexBayt
    }
    static func paket(_ mac: Bayt) -> Bayt { Bayt(repeating: 0xff, count: 6) + (0..<16).flatMap { _ in mac } }
    static func hedefler(_ tvIp: String, _ yerelIp: String?) -> [String] {
        [tvIp, "255.255.255.255", (yerelIp ?? tvIp).split(separator: ".").dropLast().joined(separator: ".") + ".255"]
    }
}
