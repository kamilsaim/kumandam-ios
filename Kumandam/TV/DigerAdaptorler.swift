import Foundation

/// Android TV / Google TV ("Android TV Remote" v2): eşleşme :6467, kumanda :6466, TLS + istemci sertifikası.
/// Akış github.com/tronikos/androidtvremote2 (Apache-2.0) ile aynı. Gerçek TV'de denenmedi.
final class AndroidTvAdaptor: Adaptor {
    private let sertifika: @MainActor () async throws -> IstemciSertifikasi
    private var eslesme: Kanal<Bayt>?
    private var kanal: Kanal<Bayt>?
    private var asama = Soz<Void>()
    private var imeSayac = 0
    private var imeAlan = 0
    override var klavye: Bool { true }
    private static let ozellik = 1 | 2 | 4 | 32 | 64 | 512 // PING KEY IME POWER VOLUME APP_LINK

    init(_ ag: Ag, _ ip: String, sertifika: @escaping @MainActor () async throws -> IstemciSertifikasi) { self.sertifika = sertifika; super.init(ag, ip) }

    private func dis(_ alan: Int, _ ic: Mesaj) -> Bayt { Mesaj((1, .sayi(2)), (2, .sayi(200)), (alan, .ic(ic))).cerceve }

    private func dinle(_ k: Kanal<Bayt>, _ isle: @escaping @MainActor (Cozulmus) throws -> Void, bitti: @escaping @MainActor () -> Void) {
        arkada {
            var o = CerceveOkuyucu()
            do { for await b in k.gelen { for m in try o.ekle(b) { try isle(Cozulmus(m)) } } } catch { k.kapat() }
            if !Task.isCancelled { bitti() }
        }
    }
    private func asamaBekle() async throws { let a = asama; try await sureli(15, "Televizyon cevap vermedi") { try await a.bekle() } }

    override func koduGoster() async throws {
        eslesme?.kapat(); eslesme = nil
        let k = try await ag.tlsAc(ip, 6467, try await sertifika())
        eslesme = k
        asama = Soz()
        let secenek = Mesaj.Deger.ic(Mesaj((1, .sayi(3)), (2, .sayi(6))))
        dinle(k, { [weak self] m in
            guard let self else { return }
            if m.sayi(2) != 200 {
                self.asama.hata(KumandaHatasi(m.sayi(2) == 402 ? "Kod yanlış" : "Televizyon eşleşmeyi reddetti (\(m.sayi(2) ?? 0))"))
            } else if m.var_(11) { k.gonder(self.dis(20, Mesaj((1, secenek), (3, .sayi(1)))))
            } else if m.var_(20) { k.gonder(self.dis(30, Mesaj((1, secenek), (2, .sayi(1)))))
            } else if m.var_(31) || m.var_(41) { self.asama.tamam(()) } // TV kodu gösterdi / sırrı onayladı
        }, bitti: { [weak self] in
            guard let self, self.eslesme === k else { return }
            self.eslesme = nil; self.asama.hata(KumandaHatasi("Televizyon eşleşme bağlantısını kapattı"))
        })
        k.gonder(dis(10, Mesaj((1, .metin("atvremote")), (2, .metin("Kumandam")))))
        try await asamaBekle()
    }

    override func koduGir(_ kod: String) async throws -> Kimlik {
        guard let k = eslesme else { try await koduGoster(); throw KumandaHatasi("Kodun süresi doldu; televizyondaki yeni kodu gir") }
        let sir = try eslesmeSirri(istemci: try await sertifika().der, sunucu: k.sunucuSertifika, kod: kod)
        asama = Soz()
        k.gonder(dis(40, Mesaj((1, .bayt(sir)))))
        try await asamaBekle()
        eslesme = nil
        k.kapat()
        return ["eslesti": "1"]
    }

    override func baglan(_ kimlik: Kimlik?, izinBekleniyor: @escaping @MainActor () -> Void) async throws -> Kimlik? {
        guard let kimlik, kimlik["eslesti"] != nil else { return nil }
        let k = try await ag.tlsAc(ip, 6466, try await sertifika())
        kanal = k
        let hazir = Soz<Void>()
        var acik = false
        dinle(k, { [weak self] m in try self?.isle(m, k, hazir) }, bitti: { [weak self] in
            self?.kanal = nil
            if acik { self?.olay(.koptu) } else { hazir.hata(KumandaHatasi("Televizyon bağlantıyı kapattı")) }
        })
        // remote_start gelmezse (TV beklemedeyken) 4 sn sonra yine hazır say
        _ = try? await sureli(4, "") { try await hazir.bekle() }
        try Task.checkCancellation()
        acik = true
        if kanal == nil { throw KumandaHatasi("Televizyon bağlantıyı kapattı") }
        return kimlik
    }

    private func isle(_ m: Cozulmus, _ k: Kanal<Bayt>, _ hazir: Soz<Void>) throws {
        if m.var_(1) {
            let o = (try m.ic(1)?.sayi(1) ?? Self.ozellik) & Self.ozellik
            let cihaz = Mesaj((3, .sayi(1)), (4, .metin("1")), (5, .metin("atvremote")), (6, .metin("1.0.0")))
            k.gonder(Mesaj((1, .ic(Mesaj((1, .sayi(o)), (2, .ic(cihaz)))))).cerceve)
        } else if m.var_(2) {
            k.gonder(Mesaj((2, .ic(Mesaj((1, .sayi(Self.ozellik)))))).cerceve)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { hazir.tamam(()) }
        } else if m.var_(8) { k.gonder(Mesaj((9, .ic(Mesaj((1, .sayi(try m.ic(8)?.sayi(1) ?? 0)))))).cerceve)
        } else if m.var_(40) { hazir.tamam(())
        } else if let i = try m.ic(21) { imeSayac = i.sayi(1) ?? 0; imeAlan = i.sayi(2) ?? 0
        } else if m.var_(22) { olay(.klavyeAcildi) }
    }

    private func gonder(_ m: Mesaj) throws { guard kanal?.gonder(m.cerceve) == true else { throw bagliDegil } }
    override func tus(_ kod: String) throws { try gonder(Mesaj((10, .ic(Mesaj((1, .sayi(Int(kod) ?? 0)), (2, .sayi(3))))))) }
    override func yaz(_ metin: String) async throws {
        let n = Mesaj.Deger.sayi(metin.utf16.count - 1)
        let alan = Mesaj((1, .sayi(1)), (2, .ic(Mesaj((1, n), (2, n), (3, .metin(metin))))))
        try gonder(Mesaj((21, .ic(Mesaj((1, .sayi(imeSayac)), (2, .sayi(imeAlan)), (3, .ic(alan)))))))
    }
    override func uygulamaAc(_ deger: String) async throws { try gonder(Mesaj((90, .ic(Mesaj((1, .metin(deger))))))) }
    override func kanallariKapat() { kanal?.kapat(); eslesme?.kapat(); kanal = nil; eslesme = nil }
}

/// LG webOS (SSAP): wss :3001, olmazsa ws :3000. İlk bağlantıda TV izin sorar, client-key verir.
/// Yön/OK/rakam ayrı "pointer" soketinden gider. Akış github.com/hobbyquaker/lgtv2 (MIT). Gerçek TV'de denenmedi.
final class LgAdaptor: Adaptor {
    private var ana: Kanal<String>?
    private var isaretci: Kanal<String>?
    private var bekleyen: [String: Soz<Json>] = [:]
    private var sayac = 0
    override var klavye: Bool { true }
    override var fare: Bool { true }

    override func baglan(_ kimlik: Kimlik?, izinBekleniyor: @escaping @MainActor () -> Void) async throws -> Kimlik? {
        let k: Kanal<String>
        do { k = try await ag.wsAc("wss://\(ip):3001") } catch { try Task.checkCancellation(); k = try await ag.wsAc("ws://\(ip):3000") }
        ana = k
        let anahtar = try await sureli(60, "Televizyon cevap vermedi") { try await Self.kaydol(k, kimlik?["anahtar"] ?? "", izinBekleniyor) }
        arkada { [weak self] in
            for await m in k.gelen {
                guard let self, let v = jsonOku(m), let b = self.bekleyen.removeValue(forKey: v["id"] as? String ?? "") else { continue }
                let yuk = v["payload"] as? Json ?? [:]
                if v["type"] as? String == "error" || yuk["returnValue"] as? Bool == false { b.hata(KumandaHatasi("Televizyon bu isteği kabul etmedi")) } else { b.tamam(yuk) }
            }
            if Task.isCancelled { return }
            self?.kanallariKapat(); self?.olay(.koptu)
        }
        let yol = try await istek("ssap://com.webos.service.networkinput/getPointerInputSocket")["socketPath"] as? String ?? ""
        let p = try await ag.wsAc(yol)
        isaretci = p
        arkada { [weak self] in
            for await _ in p.gelen {}
            if !Task.isCancelled, let self, self.isaretci === p { self.kanallariKapat() }
        }
        return ["anahtar": anahtar]
    }

    private static func kaydol(_ k: Kanal<String>, _ anahtar: String, _ izinBekleniyor: @MainActor () -> Void) async throws -> String {
        func gonder(imzali: Bool) {
            guard let u = Bundle.main.url(forResource: "lg_eslesme", withExtension: "json"), let d = try? Data(contentsOf: u),
                  var e = jsonOku(String(decoding: d, as: UTF8.self)) else { return }
            if !imzali, var m = e["manifest"] as? Json {
                m["signed"] = nil; m["appVersion"] = "1.0"
                m["permissions"] = (m["permissions"] as? [String] ?? []) + ["CONTROL_INPUT_TEXT", "CONTROL_MOUSE_AND_KEYBOARD"]
                e["manifest"] = m
            }
            if !anahtar.isEmpty { e["client-key"] = anahtar }
            k.gonder(jsonYaz(["type": "register", "id": "kayit", "payload": e] as Json))
        }
        gonder(imzali: true)
        var imzali = true
        for await m in k.gelen {
            guard let v = jsonOku(m), v["id"] as? String == "kayit" else { continue }
            let yuk = v["payload"] as? Json
            switch v["type"] as? String {
            case "registered":
                let y = yuk?["client-key"] as? String ?? ""
                return y.isEmpty ? anahtar : y
            case "response": if yuk?["pairingType"] as? String == "PROMPT" { izinBekleniyor() }
            case "error":
                guard imzali, (v["error"] as? String ?? "").lowercased().contains("blacklisted certificate") else {
                    throw KumandaHatasi("Televizyon bağlantıya izin vermedi", izin: true)
                }
                imzali = false; gonder(imzali: false)
            default: break
            }
        }
        throw KumandaHatasi("Televizyon bağlantıyı kapattı")
    }

    private func istek(_ uri: String, _ yuk: Json? = nil) async throws -> Json {
        guard let k = ana else { throw bagliDegil }
        sayac += 1
        let id = "i\(sayac)", b = Soz<Json>()
        bekleyen[id] = b
        defer { bekleyen[id] = nil }
        var o: Json = ["type": "request", "id": id, "uri": uri]
        if let yuk { o["payload"] = yuk }
        k.gonder(jsonYaz(o))
        return try await sureli(6, "Televizyon cevap vermedi") { try await b.bekle() }
    }

    private func sessizce(_ is_: @escaping @MainActor () async throws -> Void) {
        arkada { [weak self] in do { try await is_() } catch { if let h = error as? KumandaHatasi { self?.olay(.hata(h.mesaj)) } } }
    }
    private func isaret(_ m: String) throws { guard isaretci?.gonder(m) == true else { throw bagliDegil } }

    override func tus(_ kod: String) throws {
        if ana == nil { throw bagliDegil }
        if kod.hasPrefix("ssap://") { sessizce { [weak self] in _ = try await self?.istek(kod) } }
        else if kod.hasPrefix("uygulama:") { sessizce { [weak self] in try await self?.uygulamaAc(String(kod.dropFirst(9))) } }
        else { try isaret("type:button\nname:\(kod)\n\n") }
    }
    override func yaz(_ metin: String) async throws {
        _ = try await istek("ssap://com.webos.service.ime/insertText", ["text": metin, "replace": 0])
        _ = try await istek("ssap://com.webos.service.ime/sendEnterKey")
    }
    override func fareOynat(_ dx: Double, _ dy: Double) throws { try isaret("type:move\ndx:\(Int(dx))\ndy:\(Int(dy))\ndown:0\n\n") }
    override func fareTikla() throws { try isaret("type:click\n\n") }
    override func uygulamaAc(_ deger: String) async throws { _ = try await istek("ssap://system.launcher/launch", ["id": deger]) }
    override func macBul() async throws -> String {
        let c = try await istek("ssap://com.webos.service.connectionmanager/getinfo")
        return ["wiredInfo", "wifiInfo"].lazy.compactMap { (c[$0] as? Json)?["macAddress"] as? String }.first { !$0.isEmpty } ?? ""
    }
    override func kanallariKapat() {
        bekleyen.values.forEach { $0.hata(KumandaHatasi("Bağlantı kapandı")) }
        bekleyen = [:]
        let (a, i) = (ana, isaretci)
        ana = nil; isaretci = nil
        i?.kapat(); a?.kapat()
    }
}

/// Roku (External Control Protocol, HTTP :8060). Eşleşme yok. Gerçek cihazda denenmedi.
final class RokuAdaptor: Adaptor {
    override var klavye: Bool { true }

    private func gonder(_ yol: String) async throws {
        if !(try await ag.http("POST", "http://\(ip):8060/\(yol)", sure: 4)).tamam { throw KumandaHatasi("Roku bu isteği kabul etmedi") }
    }
    override func baglan(_ kimlik: Kimlik?, izinBekleniyor: @escaping @MainActor () -> Void) async throws -> Kimlik? {
        if try await ag.http("GET", "http://\(ip):8060/query/device-info", sure: 4).durum != 200 { throw KumandaHatasi("Roku cevap vermedi") }
        return [:]
    }
    override func tus(_ kod: String) throws {
        arkada { [weak self] in do { try await self?.gonder("keypress/\(kod)") } catch { if !Task.isCancelled { self?.olay(.koptu) } } }
    }
    override func yaz(_ metin: String) async throws { for h in metin { try await gonder("keypress/Lit_" + String(h).kacisli) } }
    override func uygulamaAc(_ deger: String) async throws { try await gonder("launch/\(deger)") }
}
