import XCTest
@testable import Kumandam

/// Uygulamanın kendisini deneme/sahte-tv.mjs'ye karşı uçtan uca dener ve ekran görüntüsü alır.
/// Sahte TV'ler bu makinede açık değilse atlanır (bulutta iş akışı açar).
@MainActor
final class SahteTvTest: XCTestCase {
    private let m = KumandaModel.ortak
    private var ip = ""

    override func setUp() async throws {
        continueAfterFailure = false
        ip = m.ag.yerelIp() ?? ""
        let basla = Date()
        while Date().timeIntervalSince(basla) < 60 {
            if (try? await m.ag.http("GET", "http://\(ip):8001/durum", sure: 10)) != nil {
                print("SAHTE-TV ulaşıldı: \(Int(Date().timeIntervalSince(basla))) sn, tarama sürüyor: \(m.taraniyor)"); return
            }
            print("SAHTE-TV cevap yok: \(Int(Date().timeIntervalSince(basla))) sn, tarama sürüyor: \(m.taraniyor)")
        }
        // Bulutta sahte TV şart: atlanan deneme yeşil görünmesin
        if ProcessInfo.processInfo.environment["SAHTE_TV_SART"] != nil { throw KumandaHatasi("sahte TV'ye ulaşılamadı: \(ip)") }
        throw XCTSkip("sahte TV yok")
    }

    private func bekle(_ ne: String, _ sn: Double = 15, _ kosul: () async -> Bool) async throws {
        let son = Date().addingTimeInterval(sn)
        while !(await kosul()) {
            if Date() > son { goruntu("hata"); XCTFail("\(ne) olmadı\n\(m.rapor())"); return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
    }
    private func hj() async -> Json { jsonOku((try? await m.ag.http("GET", "http://\(ip):8001/durum"))?.govde ?? "") ?? [:] }
    private func goruntu(_ ad: String) {
        guard let w = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first else { return }
        let r = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }
        try? FileManager.default.createDirectory(atPath: "/tmp/kumandam-ekran", withIntermediateDirectories: true)
        try? r.pngData()?.write(to: URL(fileURLWithPath: "/tmp/kumandam-ekran/\(ad).png"))
    }
    private func dur(_ sn: Double = 1) async throws { try await Task.sleep(nanoseconds: UInt64(sn * 1e9)) }

    func test1Samsung() async throws {
        try await dur(); goruntu("1-tarama")
        m.elleBaglan(ip) // tarama telefonun kendi adresini atlar; sahte TV aynı makinede
        try await bekle("PIN ekranı") { m.ekran == .eslesme && !m.mesgul }
        m.koduGir("0000")
        try await bekle("yanlış PIN uyarısı") { m.eslesmeHatasi.hasPrefix("PIN yanlış") }
        try await dur(); goruntu("2-pin")
        let d = await hj(), pin = try XCTUnwrap(d["pin"] as? String)
        m.koduGir(pin)
        try await bekle("bağlantı") { m.durum == .bagli && m.ekran == .kumanda }
        for t in [Tus.yukari, .ok, .sesArtir] { XCTAssertTrue(m.tus(t)) }
        try await bekle("tuşlar") { await self.hj()["tuslar"] as? [String] == ["KEY_UP", "KEY_ENTER", "KEY_VOLUP"] }
        try await dur(); goruntu("3-kumanda")
        m.uygulamaAc(Uygulama.hepsi[0])
        try await bekle("YouTube") { (await self.hj()["uygulama"] as? [String])?.last == "YouTube" }

        let bizimki = try XCTUnwrap(m.paylasimMetni(try XCTUnwrap(m.tv)))
        m.pencere = .paylas(bizimki); try await dur(1.5); goruntu("4-paylas"); m.pencere = nil; try await dur()

        // İkinci telefon PIN ile eşleşir: bizim eşleşme düşer, uygulama bunu söylemeli
        _ = try await m.ag.http("POST", "http://\(ip):8001/baska-telefon")
        m.tus(.ok); m.tus(.ok)
        try await bekle("eşleşme düştü penceresi") { if case .dustu? = m.pencere { return true } else { return false } }
        try await dur(1.5); goruntu("5-dustu")
        // Öbür telefonun eşleşmesi aktarılınca yeniden çalışır
        let y = await hj()
        let k = try XCTUnwrap(y["anahtar"] as? String), no = try XCTUnwrap(y["eslesmeSayisi"] as? Int)
        m.iceAktar(EslesmePaylas.yaz(try XCTUnwrap(m.tv), ["anahtar": k, "oturum": String(no)]))
        guard case .iceAktar(let t, let kimlik)? = m.pencere else { return XCTFail("aktarma penceresi yok") }
        m.iceAktarOnay(t, kimlik)
        try await bekle("aktarılan eşleşmeyle bağlantı") { m.durum == .bagli }
        m.tus(.menu)
        try await bekle("aktarılan eşleşmeyle tuş") { (await self.hj()["tuslar"] as? [String])?.last == "KEY_MENU" }
    }

    func test2DigerTvler() async throws {
        m.sec(Televizyon(ip: ip, nesil: .androidtv, ad: "Android TV", duid: "atv"))
        try await bekle("kod ekranı", 25) { m.ekran == .eslesme && !m.mesgul }
        XCTAssertEqual(m.eslesmeHatasi, "")
        try await dur(); goruntu("6-kod")
        m.koduGir(try await m.ag.http("GET", "http://\(ip):6468/").govde)
        try await bekle("Android TV") { m.durum == .bagli }
        XCTAssertTrue(m.tus(.yukari)); m.yaz("merhaba")
        try await dur(); goruntu("7-androidtv")

        m.sec(Televizyon(ip: ip, nesil: .lg, ad: "LG TV", duid: "lg"))
        try await bekle("LG", 20) { m.durum == .bagli && m.tv?.nesil == .lg }
        XCTAssertTrue(m.tus(.ok))
        m.sec(Televizyon(ip: ip, nesil: .tizen, ad: "Tizen TV", duid: "tizen", tokenGerekli: true))
        try await bekle("Tizen", 20) { m.durum == .bagli && m.tv?.nesil == .tizen }
        XCTAssertTrue(m.tus(.ok)); m.fareOynat(5, 5)
        m.sec(Televizyon(ip: ip, nesil: .roku, ad: "Roku", duid: "roku"))
        try await bekle("Roku") { m.durum == .bagli && m.tv?.nesil == .roku }
        XCTAssertTrue(m.tus(.ok))
        try await dur(2)
        m.listeyeGit(); try await dur(); goruntu("8-liste")
        m.pencere = .hakkinda; try await dur(1.5); goruntu("9-hakkinda"); m.pencere = nil
    }
}
