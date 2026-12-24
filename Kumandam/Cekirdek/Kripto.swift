import CommonCrypto
import CryptoKit
import Foundation

typealias Bayt = [UInt8]

extension String {
    /// Geçersiz hex ise nil.
    var hexBayt: Bayt? {
        let k = Array(utf8)
        guard k.count % 2 == 0 else { return nil }
        var s = Bayt(); s.reserveCapacity(k.count / 2)
        for i in stride(from: 0, to: k.count, by: 2) {
            guard let a = Character(UnicodeScalar(k[i])).hexDigitValue, let b = Character(UnicodeScalar(k[i + 1])).hexDigitValue else { return nil }
            s.append(UInt8(a * 16 + b))
        }
        return s
    }
    var bayt: Bayt { Array(utf8) }
    var b64: String { Data(utf8).base64EncodedString() }
}

extension Array where Element == UInt8 {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}

func u32(_ n: Int) -> Bayt { [UInt8(n >> 24 & 255), UInt8(n >> 16 & 255), UInt8(n >> 8 & 255), UInt8(n & 255)] }
func sha1(_ b: Bayt) -> Bayt { Array(Insecure.SHA1.hash(data: b)) }
func sha256(_ b: Bayt) -> Bayt { Array(SHA256.hash(data: b)) }

enum Aes {
    private static func sifre(_ islem: Int, _ secenek: Int, _ anahtar: Bayt, _ veri: Bayt) -> Bayt? {
        var cikti = Bayt(repeating: 0, count: veri.count + 16)
        var boy = 0
        let kapasite = cikti.count
        let sonuc = CCCrypt(CCOperation(islem), CCAlgorithm(kCCAlgorithmAES), CCOptions(secenek), anahtar, anahtar.count,
                            Bayt(repeating: 0, count: 16), veri, veri.count, &cikti, kapasite, &boy)
        return sonuc == kCCSuccess ? Array(cikti[0..<boy]) : nil
    }

    /// PKCS7 dolgulu ECB.
    static func ecbSifrele(_ a: Bayt, _ v: Bayt) -> Bayt { sifre(kCCEncrypt, kCCOptionECBMode | kCCOptionPKCS7Padding, a, v) ?? [] }
    static func ecbCoz(_ a: Bayt, _ v: Bayt) -> Bayt? { sifre(kCCDecrypt, kCCOptionECBMode | kCCOptionPKCS7Padding, a, v) }

    /// El sıkışmadaki dolgusuz veri. CBC'de IV sıfır.
    static func ecbDuzCoz(_ a: Bayt, _ v: Bayt) -> Bayt { sifre(kCCDecrypt, kCCOptionECBMode, a, v) ?? [] }
    static func cbcSifrele(_ a: Bayt, _ v: Bayt) -> Bayt { sifre(kCCEncrypt, 0, a, v) ?? [] }
    static func cbcCoz(_ a: Bayt, _ v: Bayt) -> Bayt { sifre(kCCDecrypt, 0, a, v) ?? [] }

    private static func xtime(_ x: Int) -> Int { ((x << 1) ^ (x & 0x80 != 0 ? 0x1b : 0)) & 255 }
    private static func carp(_ x: Int, _ y: Int) -> Int {
        var a = x, b = y, s = 0
        while b != 0 { if b & 1 != 0 { s ^= a }; a = xtime(a); b >>= 1 }
        return s
    }
    private static let sbox: [Int] = (0..<256).map { x in
        let ters = x == 0 ? 0 : (1...255).first { carp(x, $0) == 1 }!
        var s = ters
        for i in 1...4 { s ^= ((ters << i) | (ters >> (8 - i))) & 255 }
        return s ^ 0x63
    }

    /// Samsung'un "key transform"u: aynı anahtar takvimiyle 3 turluk AES (sistem AES'inde yok).
    static func donusum3(_ anahtar: Bayt, _ blok: Bayt) -> Bayt {
        let tur = 3
        var w = [Int](repeating: 0, count: (tur + 1) * 16)
        for i in 0..<16 { w[i] = Int(anahtar[i]) }
        var rcon = 1
        for i in stride(from: 16, to: w.count, by: 4) {
            var t = [w[i - 4], w[i - 3], w[i - 2], w[i - 1]]
            if i % 16 == 0 {
                t = [sbox[t[1]] ^ rcon, sbox[t[2]], sbox[t[3]], sbox[t[0]]]
                rcon = xtime(rcon)
            }
            for j in 0..<4 { w[i + j] = w[i - 16 + j] ^ t[j] }
        }
        var d = (0..<16).map { Int(blok[$0]) ^ w[$0] }
        for r in 1...tur {
            let t = d
            for c in 0..<4 { for s in 0..<4 { d[c * 4 + s] = sbox[t[((c + s) % 4) * 4 + s]] } }
            if r < tur {
                for c in stride(from: 0, to: 16, by: 4) {
                    let a = Array(d[c..<(c + 4)])
                    let hepsi = a[0] ^ a[1] ^ a[2] ^ a[3]
                    for k in 0..<4 { d[c + k] = a[k] ^ hepsi ^ xtime(a[k] ^ a[(k + 1) % 4]) }
                }
            }
            for i in 0..<16 { d[i] ^= w[r * 16 + i] }
        }
        return d.map { UInt8($0) }
    }
}

/// taban^us mod m (m tek sayı). Montgomery çarpımı; büyük uçlu bayt dizileri.
func modUs(_ taban: Bayt, _ us: Bayt, _ m: Bayt) -> Bayt {
    let n = (m.count + 3) / 4
    func uzuv(_ b: Bayt) -> [UInt32] {
        var s = [UInt32](repeating: 0, count: n)
        for (i, x) in b.reversed().enumerated() where i / 4 < n { s[i / 4] |= UInt32(x) << UInt32(8 * (i % 4)) }
        return s
    }
    let N = uzuv(m)
    // n0 = -N[0]^-1 mod 2^32 (Newton)
    var ters: UInt32 = 1
    for _ in 0..<5 { ters = ters &* (2 &- N[0] &* ters) }
    let n0 = 0 &- ters

    func cikar(_ t: [UInt32]) -> [UInt32] { // t (n+1 uzuv) >= N ise t - N
        var f = [UInt32](repeating: 0, count: n)
        var odunc: Int64 = 0
        for i in 0..<n {
            let x = Int64(t[i]) - Int64(N[i]) + odunc
            f[i] = UInt32(truncatingIfNeeded: x); odunc = x < 0 ? -1 : 0
        }
        return Int64(t[n]) + odunc >= 0 ? f : Array(t[0..<n])
    }
    func mont(_ a: [UInt32], _ b: [UInt32]) -> [UInt32] {
        var t = [UInt32](repeating: 0, count: n + 2)
        for i in 0..<n {
            var c: UInt64 = 0
            for j in 0..<n { let s = UInt64(a[j]) * UInt64(b[i]) + UInt64(t[j]) + c; t[j] = UInt32(truncatingIfNeeded: s); c = s >> 32 }
            var s = UInt64(t[n]) + c
            t[n] = UInt32(truncatingIfNeeded: s); t[n + 1] = UInt32(s >> 32)
            let k = t[0] &* n0
            c = (UInt64(k) * UInt64(N[0]) + UInt64(t[0])) >> 32
            for j in 1..<n { let x = UInt64(k) * UInt64(N[j]) + UInt64(t[j]) + c; t[j - 1] = UInt32(truncatingIfNeeded: x); c = x >> 32 }
            s = UInt64(t[n]) + c
            t[n - 1] = UInt32(truncatingIfNeeded: s); t[n] = t[n + 1] &+ UInt32(s >> 32)
        }
        return cikar(Array(t[0...n]))
    }
    // R^2 mod N: 1'i 64n kez ikiye katla
    var r2 = [UInt32](repeating: 0, count: n); r2[0] = 1
    for _ in 0..<(64 * n) {
        var t = [UInt32](repeating: 0, count: n + 1); var c: UInt32 = 0
        for i in 0..<n { t[i] = r2[i] << 1 | c; c = r2[i] >> 31 }
        t[n] = c
        r2 = cikar(t)
    }
    var bir = [UInt32](repeating: 0, count: n); bir[0] = 1
    let x = mont(uzuv(taban), r2)
    var s = mont(bir, r2)
    for b in us { for i in (0..<8).reversed() { s = mont(s, s); if b >> UInt8(i) & 1 == 1 { s = mont(s, x) } } }
    s = mont(s, bir)
    return s.reversed().flatMap { u32(Int($0)) }
}
