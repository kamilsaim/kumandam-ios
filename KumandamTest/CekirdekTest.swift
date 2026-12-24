import XCTest
@testable import Kumandam

/// Android sürümündeki CekirdekTest ile aynı vektörler (github.com/McKael/smartcrypto, MIT).
final class CekirdekTest: XCTestCase {
    private let hello = "010100000000000000009E000000063635343332314E71727C54C92CE0DD2D599883D27D2C819BB78F3CECEA7703E155FA199988A7A50A2D647501C0D9E1C86ACD272AC1DA0099096D50BD1F13AFEDBE0BB4BC54AE9C6E2558E552ED544EB6E8837D4CBF2460B6C869956992D20E630BF31B0B36C20C318AF2B9BC1E1AB3991E4D4E6BC13765353E89045AC627501A5761EBF8982DD7BE3CDCA12D893AAE18429FAB01150A1274B56B0000000000"

    func testSamsungElSikisma() throws {
        let m = SifreliKripto.sunucuMerhaba("654321", pin: "1234")
        XCTAssertEqual(m.anahtar.hex, "7110eda4d09e062aa5e4a390b0a572ac")
        XCTAssertEqual(m.hex, "010200000000000000008A00000006363534333231C0DEE54ED567F0310A5185DBCDCB0C3E8753B342409786699D343060AB8200AFCE6BB581E3B60779FE88F1B1BD7C39A0B14898B34F8DFA058E9D377E7050E97D51E18937F04A936B76E00CACBD95B4F5353D8A716B7AB76EC85FC0D3E75CD242E909698ED6F4BA8A3EA5FF33A232400D07CB659F496AA631B5DF86253DECE96A0000000000")
        let o = try SifreliKripto.istemciMerhabaCoz("654321", anahtar: "0c08e787853fcfccc69614c4cfb4059e".hexBayt!, hex: hello)
        XCTAssertEqual(o.skPrime.hex, "0817b063a0609dd37285c0d188a9e347f6ede809")
        XCTAssertEqual(o.anahtar.hex, "0dc8ef22369da598815f5fa40eb174a9")
        XCTAssertThrowsError(try SifreliKripto.istemciMerhabaCoz("654321", anahtar: "0c08e787853fcfccc69614c4cfb4059f".hexBayt!, hex: hello))
    }

    func testModUs() {
        XCTAssertEqual(modUs([4], [13], [0x01, 0xf1]).hex, "000001bd") // 4^13 mod 497 = 445
        let n: UInt64 = 0xffff_fffb, x = UInt64(0xff_ffff) % n // tek uzuvlu modül, ayrıca hesaplanır
        XCTAssertEqual(modUs([0xff, 0xff, 0xff], [2], [0xff, 0xff, 0xff, 0xfb]).hex, String(format: "%08llx", x * x % n))
    }

    func testSamsungOnay() {
        let sk1 = "0817b063a0609dd37285c0d188a9e347f6ede809".hexBayt!, sk2 = "c28727fe3c9f81a4db9b335a08e75b8a1b817652".hexBayt!
        XCTAssertEqual(SifreliKripto.sunucuOnay(sk2), "0103000000000000000014A415F89EF3EAA64F34F06A1A908CA9B75358034A0000000000")
        XCTAssertTrue(SifreliKripto.istemciOnayDogrula("01040000000000000000144B5B9260A1372B211EE9DE07531D5E1D967ECE320000000000", sk1))
        XCTAssertFalse(SifreliKripto.istemciOnayDogrula("010400000000000000001409A8CA739EF03F47C883B0A2D1BF701FB9FF56660000000000", sk2))
    }

    func testProtobuf() throws {
        let m = Mesaj((1, .sayi(2)), (2, .sayi(200)), (10, .ic(Mesaj((1, .metin("atvremote")), (2, .metin("Kumandam"))))))
        XCTAssertEqual(m.bayt.hex, "080210c80152150a09" + "atvremote".bayt.hex + "1208" + "Kumandam".bayt.hex)
        let a = Mesaj((1, .sayi(1))).cerceve, b = Mesaj((2, .metin(String(repeating: "x", count: 200)))).cerceve
        var o = CerceveOkuyucu()
        XCTAssertEqual(try o.ekle(a + b[0..<1]).count, 1)
        XCTAssertEqual(try Cozulmus(o.ekle(Array(b[1...]))[0]).metin(2).count, 200)
        XCTAssertThrowsError(try Cozulmus([0x12, 0x7f, 1])) // boyu yalan söyleyen mesaj
    }

    func testSertifika() throws {
        let s = try IstemciSertifikasi.uret(), tv = try IstemciSertifikasi.uret(ad: "TV")
        let c = try XCTUnwrap(SecCertificateCreateWithData(nil, s.der as CFData))
        XCTAssertEqual(SecCertificateCopySubjectSummary(c) as String?, "Kumandam")
        var g: SecTrust?
        SecTrustCreateWithCertificates(c, SecPolicyCreateBasicX509(), &g)
        SecTrustSetAnchorCertificates(g!, [c] as CFArray)
        XCTAssertTrue(SecTrustEvaluateWithError(g!, nil)) // imzası kendini doğruluyor
        XCTAssertEqual((0..<256).filter { (try? eslesmeSirri(istemci: s.der, sunucu: tv.der, kod: String(format: "%02XC0DE", $0))) != nil }.count, 1)
    }

    func testIpVeSamsungTanima() {
        XCTAssertEqual(Kesif.ipDuzelt("192,168,001,050"), "192.168.1.50")
        for k in ["8.8.8.8", "192.168.1", "192.168.1.300", ""] { XCTAssertNil(Kesif.ipDuzelt(k)) }
        func oku(_ m: String, _ hj: Bool = false) -> Televizyon? {
            Kesif.samsungOku("192.168.1.2", #"{"type":"Samsung SmartTV","device":{"name":"[TV]Salon","model":"\#(m)","duid":"u"}}"#, sifreliPortlar: hj)
        }
        XCTAssertEqual(oku("14_X14")?.nesil, .sifreli); XCTAssertEqual(oku("14_X14")?.ad, "Salon")
        XCTAssertEqual(oku("17_K")?.nesil, .tizen); XCTAssertNil(oku("13_F")); XCTAssertEqual(oku("X", true)?.nesil, .sifreli)
    }

    func testKayitlar() {
        let salon = Televizyon(ip: "192.168.1.5", nesil: .androidtv, ad: "Vestel", model: "V1", duid: "androidtv-192.168.1.5", mac: "aa:bb:cc:dd:ee:ff", takmaAd: "Salon")
        let yeniIp = Televizyon(ip: "192.168.1.9", nesil: .androidtv, ad: "Vestel", model: "V1", duid: "androidtv-192.168.1.9")
        let t = Kayitlar.tasinan([salon], gorulen: [], yeniler: [yeniIp], yeniIp)!
        let g = Kayitlar.guncelle(t, yeniIp)
        XCTAssertEqual(g.anahtar, salon.anahtar); XCTAssertEqual(g.ip, "192.168.1.9"); XCTAssertEqual(g.takmaAd, "Salon"); XCTAssertEqual(g.mac, salon.mac)
        XCTAssertEqual(Kayitlar.bul([g], yeniIp), g)
        XCTAssertNil(Kayitlar.tasinan([salon], gorulen: [salon.anahtar], yeniler: [yeniIp], yeniIp))
        let hj = Televizyon(ip: "192.168.1.7", nesil: .sifreli, ad: "Oda TV", model: "UE40H6200", duid: "uuid:1")
        let kimliksiz = Televizyon(ip: "192.168.1.7", nesil: .sifreli, ad: "Samsung TV", duid: "sifreli-192.168.1.7")
        XCTAssertEqual(Kayitlar.bul([hj], kimliksiz), hj); XCTAssertEqual(Kayitlar.guncelle(hj, kimliksiz), hj)
    }

    func testEslesmePaylasimi() {
        let tv = Televizyon(ip: "192.168.1.7", nesil: .sifreli, ad: "Oda çğş", model: "UE40", duid: "uuid:1")
        let k = ["anahtar": "0dc8ef22369da598815f5fa40eb174a9", "oturum": "3"]
        let s = EslesmePaylas.oku("Al: " + EslesmePaylas.yaz(tv, k) + "\n")
        XCTAssertEqual(s?.tv, tv); XCTAssertEqual(s?.kimlik, k)
        // Android sürümünün ürettiği bağlantı
        let android = "kumandam://esles?d=" + #"{"v":1,"ip":"192.168.1.7","ad":"Oda","m":"UE40","id":"uuid:1","k":"0dc8ef22369da598815f5fa40eb174a9","o":"3"}"#.b64.replacingOccurrences(of: "=", with: "")
        XCTAssertEqual(EslesmePaylas.oku(android)?.kimlik, k)
        var dis = tv; dis.ip = "8.8.8.8"
        XCTAssertNil(EslesmePaylas.oku(EslesmePaylas.yaz(dis, k))); XCTAssertNil(EslesmePaylas.oku("https://example.com")); XCTAssertNil(EslesmePaylas.oku(EslesmePaylas.onek + "bozuk"))
        XCTAssertNotNil(qrCiz(EslesmePaylas.yaz(tv, k)))
    }

    func testIzleyiciUyandirEskiTuslar() {
        var y = YanitIzleyici()
        y.reddedildi(); y.basarili(); y.reddedildi(); XCTAssertFalse(y.dustu); y.reddedildi(); XCTAssertTrue(y.dustu)
        let p = Uyandir.paket(Uyandir.macBayt("AA:BB:CC:DD:EE:FF")!)
        XCTAssertEqual(p.count, 102); XCTAssertEqual(Array(p[0..<12]).hex, "ffffffffffffaabbccddeeff"); XCTAssertNil(Uyandir.macBayt("00:00:00:00:00:00"))
        let izinli = "0004006162636404006400010000".hexBayt!
        XCTAssertEqual(EskiAdaptor.cevapDurumu(izinli)?.0, .izinli); XCTAssertEqual(EskiAdaptor.cevapDurumu(izinli)?.1, 13); XCTAssertNil(EskiAdaptor.cevapDurumu(Array(izinli[0..<10])))
        for n in Nesil.allCases { for t in Tus.allCases where !(n == .roku && [.kirmizi, .yesil, .sari, .mavi].contains(t)) { XCTAssertNoThrow(try tusKodu(t, n), "\(n) \(t)") } }
    }
}
