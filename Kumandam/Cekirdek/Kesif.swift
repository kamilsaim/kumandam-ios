import Foundation

/// Ağdaki televizyonları bulur ve türünü anlar. Telefonun /24 ağı taranır; SSDP kullanılmaz (Apple'ın özel iznini ister).
enum Kesif {
    private static let portlar = [8001, 8002, 55000, 8080, 8000, 6466, 3001, 3000, 8060, 8008]

    static func yerelAgMi(_ host: String) -> Bool {
        let p = host.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) ?? -1 }
        guard p.count == 4, p.allSatisfy({ (0...255).contains($0) }) else { return false }
        return p[0] == 10 || (p[0] == 192 && p[1] == 168) || (p[0] == 172 && (16...31).contains(p[1]))
    }

    /// "192,168,1,5" ya da boşluklu yazımı düzeltir; geçerli yerel IPv4 değilse nil.
    static func ipDuzelt(_ metin: String) -> String? {
        let ip = metin.split { ".,".contains($0) || $0.isWhitespace }.map { Int($0).map(String.init) ?? "?" }.joined(separator: ".")
        return yerelAgMi(ip) ? ip : nil
    }

    /// Samsung `:8001/api/v2/` cevabı → televizyon.
    static func samsungOku(_ ip: String, _ govde: String, sifreliPortlar: Bool) -> Televizyon? {
        guard let api = jsonOku(govde), let d = api["device"] as? Json else { return nil }
        func ilk(_ s: Any?...) -> String { s.lazy.compactMap { $0 as? String }.first { !$0.isEmpty } ?? "" }
        guard ilk(api["type"], d["type"]).lowercased().contains("samsung") else { return nil }
        let m = ilk(d["model"])
        let yil = m.dropFirst(2).first == "_" ? Int(m.prefix(2)) : nil
        let nesil: Nesil
        if ilk(d["OS"]) == "Tizen" || (yil ?? 0) >= 16 { nesil = .tizen }
        else if yil == 14 || yil == 15 { nesil = .sifreli }
        else if yil != nil { return nil }
        else { nesil = sifreliPortlar ? .sifreli : .tizen } // yıl öneki olmayan bölgesel modeller
        var ad = ilk(d["name"], api["name"], "Samsung TV")
        if ad.hasPrefix("[TV]") { ad = ad.dropFirst(4).trimmingCharacters(in: .whitespaces) }
        return Televizyon(ip: ip, nesil: nesil, ad: ad, model: ilk(d["modelName"], d["model"]), duid: ilk(d["duid"], d["id"], api["id"], "\(nesil.rawValue)-\(ip)"),
                          tokenGerekli: "\(d["TokenAuthSupport"] ?? "")" == "true", mac: ilk(d["wifiMac"]))
    }

    private static func xml(_ govde: String, _ ad: String) -> String {
        guard let a = govde.range(of: "<\(ad)>", options: .caseInsensitive),
              let b = govde.range(of: "</\(ad)>", options: .caseInsensitive, range: a.upperBound..<govde.endIndex) else { return "" }
        return govde[a.upperBound..<b.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func getir(_ ag: Ag, _ url: String, _ z: Double) async -> String? {
        guard let y = try? await ag.http("GET", url, sure: z), y.durum == 200 else { return nil }
        return y.govde
    }

    /// Tek adresi yoklar; desteklenen TV değilse nil. Yalnız yerel ağ izni kapalıysa hata verir.
    static func yokla(_ ag: Ag, _ ip: String, sure z: Double = 2) async throws -> Televizyon? {
        let acik = try await ag.acikPortlar(ip, portlar, sure: z)
        if acik.isEmpty { return nil }
        let hj = acik.contains(8080) && acik.contains(8000)
        if acik.contains(8001), let g = await getir(ag, "http://\(ip):8001/api/v2/", z), let t = samsungOku(ip, g, sifreliPortlar: hj) { return t }
        // H/J açılırken 8001 bir süre cevap vermiyor (evde ölçüldü); eşleşme portları açıksa yine bulunur.
        if acik.contains(8002), !hj { return Televizyon(ip: ip, nesil: .tizen, ad: "Samsung TV", duid: "tizen-\(ip)", tokenGerekli: true) }
        if acik.contains(55000) { return Televizyon(ip: ip, nesil: .eski, ad: "Samsung TV", duid: "eski-\(ip)") }
        if hj { return Televizyon(ip: ip, nesil: .sifreli, ad: "Samsung TV", duid: "sifreli-\(ip)") }
        if acik.contains(6466) {
            let x = acik.contains(8008) ? await getir(ag, "http://\(ip):8008/ssdp/device-desc.xml", z) ?? "" : ""
            let ad = xml(x, "friendlyName")
            return Televizyon(ip: ip, nesil: .androidtv, ad: ad.isEmpty ? "Android TV" : ad,
                              model: "\(xml(x, "manufacturer")) \(xml(x, "modelName"))".trimmingCharacters(in: .whitespaces), duid: "androidtv-\(ip)")
        }
        if acik.contains(8060), let x = await getir(ag, "http://\(ip):8060/query/device-info", z), x.lowercased().contains("<device-info>") {
            func ilk(_ a: String...) -> String { a.first { !$0.isEmpty } ?? "" }
            return Televizyon(ip: ip, nesil: .roku, ad: ilk(xml(x, "friendly-device-name"), xml(x, "user-device-name"), "Roku"), model: xml(x, "model-name"),
                              duid: ilk(xml(x, "serial-number"), "roku-\(ip)"), mac: ilk(xml(x, "ethernet-mac"), xml(x, "wifi-mac")))
        }
        // 3000 başka cihazlarda da açık olabiliyor: gerçekten WebSocket konuşuyorsa LG say.
        for (port, sema) in [(3001, "wss"), (3000, "ws")] where acik.contains(port) {
            if let ws = try? await ag.wsAc("\(sema)://\(ip):\(port)", sure: z) {
                ws.kapat()
                return Televizyon(ip: ip, nesil: .lg, ad: "LG TV", model: "webOS", duid: "lg-\(ip)")
            }
        }
        return nil
    }

    @MainActor
    static func tara(_ ag: Ag, yerelIp: String, bulundu: @escaping @MainActor (Televizyon) -> Void) async throws {
        let onek = yerelIp.split(separator: ".").dropLast().joined(separator: ".")
        var adresler = (1...254).map { "\(onek).\($0)" }.filter { $0 != yerelIp }.makeIterator()
        try await withThrowingTaskGroup(of: Televizyon?.self) { g in
            for _ in 0..<40 { if let ip = adresler.next() { g.addTask { try await yokla(ag, ip) } } }
            while let t = try await g.next() {
                if let t { bulundu(t) }
                if let ip = adresler.next() { g.addTask { try await yokla(ag, ip) } }
            }
        }
    }

    private static let taniTablosu = [
        80: "", 443: "", 1925: "Philips", 1926: "Philips", 3000: "LG", 3001: "LG", 6466: "Android TV", 6467: "Android TV",
        7345: "", 8000: "Samsung", 8001: "Samsung", 8002: "Samsung", 8008: "Chromecast", 8009: "Chromecast", 8060: "Roku",
        8080: "", 9080: "", 10002: "Sharp", 36669: "Hisense", 55000: "Samsung/Panasonic", 56789: "Vestel", 56790: "Vestel",
    ]
    /// Tanınmayan cihazda açık portlar ve olası marka.
    static func tani(_ ag: Ag, _ ip: String) async throws -> (portlar: [Int], marka: [String]) {
        let acik = try await ag.acikPortlar(ip, Array(taniTablosu.keys), sure: 3).sorted()
        var marka: [String] = []
        for p in acik { if let m = taniTablosu[p], !m.isEmpty, !marka.contains(m) { marka.append(m) } }
        return (acik, marka)
    }
}
