import Foundation

/// 2014-2015 Samsung (H/J). Eşleşme HTTP :8080 (PIN), komutlar socket.io 0.9 :8000 üzerinden şifreli "callCommon".
/// Kimlik: anahtar (hex) + oturum numarası.
final class SifreliAdaptor: Adaptor {
    private let cihazKimlik: String
    private var ws: Kanal<String>?
    private var anahtar = Bayt()
    private var oturum = 0
    private var izleyici = YanitIzleyici()
    private var bekleyen: [Int] = [] // cevabı beklenen tuşlar, sırayla
    private var tusNo = 0

    private static let uyg = "12345"
    /// UE40H6200 '12345' kimliğini reddetti, '654321' ile tam cevap verdi (14 Eki 2026 ölçümü)
    private static let kullanici = "654321"
    private static let alan = "/com.samsung.companion"

    init(_ ag: Ag, _ ip: String, cihazKimlik: String) { self.cihazKimlik = cihazKimlik; super.init(ag, ip) }

    private func adres(_ adim: Int) -> String { "http://\(ip):8080/ws/pairing?step=\(adim)&app_id=\(Self.uyg)&device_id=\(cihazKimlik)" }

    private func istek(_ yontem: String, _ url: String, _ alanlar: [(String, String)]? = nil) async throws -> Yanit {
        // Eski TV'nin okuyucusu bilinmiyor: alan sırası denenmiş sürümle aynı kalsın diye gövde elle kurulur (değerler hex/rakam)
        let govde = alanlar.map { a in
            #"{"auth_Data":{"auth_type":"SPC""# + a.map { #","\#($0.0)":"\#($0.1.filter { $0.isLetter || $0.isNumber || $0 == "-" })""# }.joined() + "}}"
        }
        let y = try await ag.http(yontem, url, govde: govde)
        if !y.tamam { throw KumandaHatasi("Televizyon isteği kabul etmedi (\(y.durum))") }
        return y
    }
    private func authData(_ y: Yanit) -> Json {
        let a = jsonOku(y.govde)?["auth_data"]
        return a as? Json ?? (a as? String).flatMap(jsonOku) ?? [:]
    }
    private func metin(_ d: Any?) -> String { d as? String ?? (d as? NSNumber)?.stringValue ?? "" }

    override func koduGoster() async throws {
        _ = try await istek("POST", "http://\(ip):8080/ws/apps/CloudPINPage")
        _ = try await istek("GET", adres(0) + "&type=1")
    }

    override func koduGir(_ kod: String) async throws -> Kimlik {
        _ = try await istek("GET", adres(0) + "&type=1")
        let m = SifreliKripto.sunucuMerhaba(Self.kullanici, pin: kod)
        let a1 = authData(try await istek("POST", adres(1), [("GeneratorServerHello", m.hex)]))
        let merhaba = metin(a1["GeneratorClientHello"])
        // Yanlış ya da süresi dolmuş PIN'de TV kısa bir hata kodu döner (019A…)
        if merhaba.count < 328 { throw KumandaHatasi("PIN yanlış ya da süresi doldu") }
        let o = try SifreliKripto.istemciMerhabaCoz(Self.kullanici, anahtar: m.anahtar, hex: merhaba)
        let a2 = authData(try await istek("POST", adres(2), [("request_id", metin(a1["request_id"])), ("ServerAckMsg", SifreliKripto.sunucuOnay(o.skPrime))]))
        guard SifreliKripto.istemciOnayDogrula(metin(a2["ClientAckMsg"]), o.skPrime) else { throw KumandaHatasi("Televizyonun onayı doğrulanamadı") }
        _ = try? await ag.http("DELETE", "http://\(ip):8080/ws/apps/CloudPINPage/run", sure: 3)
        return ["anahtar": o.anahtar.hex, "oturum": metin(a2["session_id"])]
    }

    override func baglan(_ kimlik: Kimlik?, izinBekleniyor: @escaping @MainActor () -> Void) async throws -> Kimlik? {
        guard let kimlik, let a = kimlik["anahtar"]?.hexBayt, a.count == 16, let o = Int(kimlik["oturum"] ?? "") else { return nil }
        anahtar = a; oturum = o
        let y = try await istek("GET", "http://\(ip):8000/socket.io/1/?t=\(Int(Date().timeIntervalSince1970 * 1000))")
        guard let sid = y.govde.split(separator: ":").first else { throw KumandaHatasi("Televizyon oturum açmadı") }
        let k = try await ag.wsAc("ws://\(ip):8000/socket.io/1/websocket/\(sid)")
        ws = k
        // Önce TV "1::" der, ad alanına katılırız; TV onaylamadan gönderilen ilk komut kaybolabiliyor.
        try await sureli(10, "Televizyon komut kanalını açmadı") {
            for await m in k.gelen {
                if m == "1::" { k.gonder("1::" + Self.alan) } else if m.hasPrefix("1::" + Self.alan) { return } else if m.hasPrefix("2::") { k.gonder("2::") }
            }
            throw KumandaHatasi("Televizyon komut kanalını açmadı")
        }
        arkada { [weak self] in
            for await m in k.gelen { if m.hasPrefix("2::") { k.gonder("2::") } else if m.hasPrefix("5::") { self?.yanit(m) } }
            if Task.isCancelled { return }
            self?.ws = nil; self?.olay(.koptu)
        }
        return kimlik
    }

    /// Tuş cevabı: anahtarla çözülünce {"result":"1"} başarı demek. Çözülemiyorsa ya da başka sonuçsa ret.
    private func yanit(_ m: String) {
        if !bekleyen.isEmpty { bekleyen.removeFirst() }
        var tamam = false
        if let r = m.range(of: ":{"), let args = jsonOku(String(m[m.index(after: r.lowerBound)...]))?["args"] {
            let d = args as? [Int] ?? (args as? String).flatMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [Int] } ?? []
            if let acik = Aes.ecbCoz(anahtar, d.map { UInt8(truncatingIfNeeded: $0) }) {
                tamam = metin(jsonOku(String(decoding: acik, as: UTF8.self))?["result"]) == "1"
            }
        }
        if tamam { izleyici.basarili() } else { izleyici.reddedildi() }
        denetle()
    }
    private func denetle() { if izleyici.dustu { olay(.eslesmeDustu) } }

    override func tus(_ kod: String) throws {
        guard let k = ws else { throw bagliDegil }
        let json = #"{"method":"POST","body":{"plugin":"RemoteControl","param1":"uuid:\#(Self.uyg)","param2":"Click","param3":"\#(kod)","param4":false,"api":"SendRemoteKey","version":"1.000"}}"#
        let cerceve = #"{"name":"callCommon","args":[{"Session_Id":\#(oturum),"body":"\#(SifreliKripto.komutSifrele(anahtar, json))"}]}"#
        guard k.gonder("5::\(Self.alan):\(cerceve)") else { throw bagliDegil }
        if kod == "KEY_POWEROFF" { return } // kapanırken cevap vermeyebilir
        tusNo += 1
        let no = tusNo
        bekleyen.append(no)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, self.ws != nil, let i = self.bekleyen.firstIndex(of: no) else { return }
            self.bekleyen.remove(at: i); self.izleyici.cevapsizKaldi(); self.denetle()
        }
    }

    override func kanallariKapat() { ws?.kapat(); ws = nil }
}

/// 2016+ Samsung Tizen: WebSocket :8001, 2018+ :8002 (TV "İzin ver" sorar, token verir). Gerçek TV'de denenmedi.
final class TizenAdaptor: Adaptor {
    private let tokenGerekli: Bool
    private var ws: Kanal<String>?
    override var klavye: Bool { true }
    override var fare: Bool { true }

    init(_ ag: Ag, _ ip: String, tokenGerekli: Bool) { self.tokenGerekli = tokenGerekli; super.init(ag, ip) }

    override func baglan(_ kimlik: Kimlik?, izinBekleniyor: @escaping @MainActor () -> Void) async throws -> Kimlik? {
        var token = kimlik?["token"] ?? ""
        let soru = tokenGerekli && token.isEmpty
        let yol = "/api/v2/channels/samsung.remote.control?name=" + "Kumandam".b64.kacisli
        let k = try await ag.wsAc(tokenGerekli ? "wss://\(ip):8002\(yol)" + (token.isEmpty ? "" : "&token=\(token.kacisli)") : "ws://\(ip):8001\(yol)")
        ws = k
        if soru { izinBekleniyor() }
        let yeni: String = try await sureli(soru ? 60 : 10, "Televizyon cevap vermedi") {
            for await m in k.gelen {
                guard let v = jsonOku(m) else { continue }
                switch v["event"] as? String {
                case "ms.channel.connect":
                    let t = (v["data"] as? Json)?["token"]
                    return t as? String ?? (t as? NSNumber)?.stringValue ?? ""
                case "ms.channel.unauthorized": throw KumandaHatasi("Televizyon bağlantıya izin vermedi", izin: true)
                case "ms.channel.timeOut": throw KumandaHatasi("Televizyondaki izin sorusunun süresi doldu", izin: true)
                default: break
                }
            }
            throw KumandaHatasi("Televizyon bağlantıyı kapattı")
        }
        if !yeni.isEmpty { token = yeni }
        arkada { [weak self] in
            for await m in k.gelen where m.contains("ms.remote.imeStart") { self?.olay(.klavyeAcildi) }
            if Task.isCancelled { return }
            self?.ws = nil; self?.olay(.koptu)
        }
        return ["token": token]
    }

    private func gonder(_ p: Json) throws {
        guard ws?.gonder(jsonYaz(["method": "ms.remote.control", "params": p] as Json)) == true else { throw bagliDegil }
    }
    override func tus(_ kod: String) throws { try gonder(["Cmd": "Click", "DataOfCmd": kod, "Option": "false", "TypeOfRemote": "SendRemoteKey"]) }
    override func yaz(_ metin: String) async throws {
        try gonder(["Cmd": metin.b64, "DataOfCmd": "base64", "TypeOfRemote": "SendInputString"])
        try gonder(["TypeOfRemote": "SendInputEnd"])
    }
    override func fareOynat(_ dx: Double, _ dy: Double) throws {
        try gonder(["Cmd": "Move", "TypeOfRemote": "ProcessMouseDevice",
                    "Position": ["x": Int(dx), "y": Int(dy), "Time": String(Int(Date().timeIntervalSince1970 * 1000))] as Json])
    }
    override func fareTikla() throws { try gonder(["Cmd": "LeftClick", "TypeOfRemote": "ProcessMouseDevice"]) }
    override func kanallariKapat() { ws?.kapat(); ws = nil }
}

/// 2010-2013 Samsung (C/D/E/F): ham TCP :55000. Gerçek TV'de denenmedi.
final class EskiAdaptor: Adaptor {
    private let cihazKimlik: String
    private var kanal: Kanal<Bayt>?

    init(_ ag: Ag, _ ip: String, cihazKimlik: String) { self.cihazKimlik = cihazKimlik; super.init(ag, ip) }

    override func baglan(_ kimlik: Kimlik?, izinBekleniyor: @escaping @MainActor () -> Void) async throws -> Kimlik? {
        let k = try await ag.tcpAc(ip, 55000)
        kanal = k
        k.gonder(Self.kimlikPaketi(ag.yerelIp() ?? "", cihazKimlik))
        try await sureli(60, "Televizyon cevap vermedi") {
            var tampon = Bayt()
            for await b in k.gelen {
                tampon += b
                while let (durum, boy) = Self.cevapDurumu(tampon) {
                    tampon.removeFirst(boy)
                    switch durum {
                    case .izinli: return
                    case .bekliyor: izinBekleniyor()
                    case .ret: throw KumandaHatasi("Televizyon bağlantıya izin vermedi", izin: true)
                    case .sure: throw KumandaHatasi("Televizyondaki izin sorusunun süresi doldu", izin: true)
                    case .diger: break
                    }
                }
            }
            throw KumandaHatasi("Televizyon bağlantıyı kapattı")
        }
        arkada { [weak self] in
            for await _ in k.gelen {}
            if Task.isCancelled { return }
            self?.kanal = nil; self?.olay(.koptu)
        }
        return kimlik ?? [:]
    }

    override func tus(_ kod: String) throws { guard kanal?.gonder(Self.tusPaketi(kod)) == true else { throw bagliDegil } }
    override func kanallariKapat() { kanal?.kapat(); kanal = nil }

    enum Cevap { case izinli, bekliyor, ret, sure, diger }

    nonisolated private static func uzunluklu(_ b: Bayt) -> Bayt { [UInt8(b.count & 255), UInt8(b.count >> 8)] + b }
    nonisolated private static func paket(_ yuk: Bayt) -> Bayt { [0] + uzunluklu("iphone..iapp.samsung".bayt) + uzunluklu(yuk) }
    nonisolated static func kimlikPaketi(_ yerelIp: String, _ kimlik: String) -> Bayt {
        paket([0x64, 0] + [yerelIp, kimlik, "Kumandam"].flatMap { uzunluklu($0.b64.bayt) })
    }
    nonisolated static func tusPaketi(_ kod: String) -> Bayt { paket([0, 0, 0] + uzunluklu(kod.b64.bayt)) }

    /// [tür][ad uzunluk+ad][yük uzunluk+yük] → durum ve paket boyu; paket eksikse nil.
    nonisolated static func cevapDurumu(_ b: Bayt) -> (Cevap, Int)? {
        func u16(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
        guard b.count >= 3 else { return nil }
        let i = 3 + u16(1)
        guard b.count >= i + 2 else { return nil }
        let son = i + 2 + u16(i)
        guard b.count >= son else { return nil }
        let y = Array(b[(i + 2)..<son])
        if y.count >= 3, y[0] == 0x64 { return (y[2] == 1 ? .izinli : .ret, son) }
        return (y.first == 0x0a ? .bekliyor : y.first == 0x65 ? .sure : .diger, son)
    }
}
