import Foundation

/// 2014-2015 Samsung (H/J) SmartView PIN el sıkışması ve komut şifrelemesi.
/// Kaynak: github.com/McKael/smartcrypto (MIT, Copyright (c) 2018 Mikael Berthe).
///
/// Akış: sunucuMerhaba (PIN) → TV ClientHello → istemciMerhabaCoz (oturum anahtarı) → sunucuOnay →
/// TV ClientAck → istemciOnayDogrula. Sonra her komut oturum anahtarıyla AES-ECB şifrelenir.
enum SifreliKripto {
    private static let wb = "abbb120c09e7114243d1fa0102163b27".hexBayt!
    private static let donusum = "6c9474469ddf7578f3e5ad8a4c703d99".hexBayt!
    private static let acik = (
        "2cb12bb2cbf7cec713c0fff7b59ae68a96784ae517f41d259a45d20556177c0ffe951ca60ec03a990c9412619d1bee30" +
        "adc7773088c5721664cffcedacf6d251cb4b76e2fd7aef09b3ae9f9496ac8d94ed2b262eee37291c8b237e880cc7c021" +
        "fb1be0881f3d0bffa4234d3b8e6a61530c00473ce169c025f47fcc001d9b8051").hexBayt!
    private static let ozel = (
        "2fd6334713816fae018cdee4656c5033a8d6b00e8eaea07b3624999242e96247112dcd019c4191f4643c3ce1605002b2" +
        "e506e7f1d1ef8d9b8044e46d37c0d5263216a87cd783aa185490436c4a0cb2c524e15bc1bfeae703bcbc4b74a0540202" +
        "e8d79cadaae85c6f9c218bc1107d1f5b4b9bd87160e782f4e436eeb17485ab4d").hexBayt!
    private static let asal = (
        "b361eb0ab01c3439f2c16ffda7b05e3e320701ebee3e249123c3586765fd5bf6c1dfa88bb6bb5da3fde74737cd88b6a2" +
        "6c5ca31d81d18e3515533d08df619317063224cf0943a2f29a5fe60c1c31ddf28334ed76a6478a1122fb24c4a94c8711" +
        "617ddfe90cf02e643cd82d4748d6d4a7ca2f47d88563aa2baf6482e124acd7dd").hexBayt!

    private static func buyuk(_ b: Bayt) -> String { b.hex.uppercased() }

    static func sunucuMerhaba(_ kullanici: String, pin: String) -> (hex: String, anahtar: Bayt) {
        let kimlik = kullanici.bayt
        let anahtar = Array(sha1(pin.bayt)[0..<16])
        let takas = Array(Aes.ecbSifrele(wb, Aes.cbcSifrele(anahtar, acik))[0..<128])
        let veri = u32(kimlik.count) + kimlik + takas
        return (buyuk([1, 2, 0, 0, 0, 0, 0] + u32(veri.count) + veri + Bayt(repeating: 0, count: 5)), anahtar)
    }

    static func istemciMerhabaCoz(_ kullanici: String, anahtar: Bayt, hex: String) throws -> (skPrime: Bayt, anahtar: Bayt) {
        let kimlik = kullanici.bayt
        var i = 15 + kimlik.count
        guard let v = hex.hexBayt, v.count >= i + 128 + 20 + 5, Array(v[0..<7]) == [1, 1, 0, 0, 0, 0, 0] else { throw KumandaHatasi("TV beklenmedik cevap verdi") }
        guard Array(v[11..<i]) == u32(kimlik.count) + kimlik else { throw KumandaHatasi("TV farklı bir kimlik döndü") }
        let gx = Aes.cbcCoz(anahtar, Aes.ecbDuzCoz(wb, Array(v[i..<(i + 128)])))
        i += 128
        let sir = Bayt(modUs(gx, ozel, asal).drop { $0 == 0 }) // başta sıfır bayt olmadan
        guard sha1(kimlik + sir) == Array(v[i..<(i + 20)]) else { throw KumandaHatasi("PIN yanlış") }
        let skPrime = sha1(kimlik + kimlik + gx + acik + sir)
        return (skPrime, Aes.donusum3(donusum, Array(sha1(skPrime + [0])[0..<16])))
    }

    static func sunucuOnay(_ skPrime: Bayt) -> String { "0103000000000000000014" + buyuk(sha1(skPrime + [1])) + "0000000000" }

    static func istemciOnayDogrula(_ onay: String, _ skPrime: Bayt) -> Bool {
        onay.count >= 72 && onay.dropFirst(22).uppercased() == buyuk(sha1(skPrime + [2])) + "0000000000"
    }

    /// TV şifreli baytları JSON sayı dizisi olarak bekler.
    static func komutSifrele(_ anahtar: Bayt, _ json: String) -> String {
        "[" + Aes.ecbSifrele(anahtar, json.bayt).map(String.init).joined(separator: ", ") + "]"
    }
}
