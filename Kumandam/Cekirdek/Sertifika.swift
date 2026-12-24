import Foundation
import Security

/// Android TV eşleşmesi için cihaz başına bir kez üretilen kendinden imzalı istemci sertifikası.
struct IstemciSertifikasi {
    let pkcs1: Data
    let der: Data

    private static func der(_ etiket: UInt8, _ icerik: Bayt) -> Bayt {
        let n = icerik.count
        let boy: Bayt = n < 0x80 ? [UInt8(n)] : n < 0x100 ? [0x81, UInt8(n)] : [0x82, UInt8(n >> 8), UInt8(n & 255)]
        return [etiket] + boy + icerik
    }
    private static func sira(_ p: Bayt...) -> Bayt { der(0x30, p.flatMap { $0 }) }

    static func uret(ad: String = "Kumandam") throws -> IstemciSertifikasi {
        let hata = KumandaHatasi("İstemci sertifikası hazırlanamadı")
        guard let ozel = SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048] as CFDictionary, nil),
              let acik = SecKeyCopyPublicKey(ozel),
              let ozelVeri = SecKeyCopyExternalRepresentation(ozel, nil) as Data?,
              let acikVeri = SecKeyCopyExternalRepresentation(acik, nil) as Data? else { throw hata }
        let bicim = DateFormatter()
        bicim.locale = Locale(identifier: "en_US_POSIX"); bicim.timeZone = TimeZone(identifier: "UTC"); bicim.dateFormat = "yyMMddHHmmss'Z'"
        func zaman(_ gun: Double) -> Bayt { der(0x17, bicim.string(from: Date(timeIntervalSinceNow: gun * 86400)).bayt) }
        let isim = sira(der(0x31, sira(der(0x06, [0x55, 4, 3]), der(0x0c, ad.bayt)))) // CN
        let rsa: Bayt = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 1]
        let alg = sira(der(0x06, rsa + [11]), [5, 0]) // sha256WithRSAEncryption
        let seri: Bayt = [UInt8.random(in: 1...127)] + (0..<7).map { _ in UInt8.random(in: 0...255) }
        let anahtar = sira(sira(der(0x06, rsa + [1]), [5, 0]), der(0x03, [0] + Bayt(acikVeri)))
        let ca = sira(der(0x06, [0x55, 29, 19]), der(0x04, sira([1, 1, 0xff])))
        let tbs = sira(
            der(0xa0, der(0x02, [2])),
            der(0x02, seri),
            alg, isim, sira(zaman(-1), zaman(20 * 365)), isim,
            anahtar, der(0xa3, sira(ca)) // CA:TRUE
        )
        guard let imza = SecKeyCreateSignature(ozel, .rsaSignatureMessagePKCS1v15SHA256, Data(tbs) as CFData, nil) as Data? else { throw hata }
        return IstemciSertifikasi(pkcs1: ozelVeri, der: Data(sira(tbs, alg, der(0x03, [0] + Bayt(imza)))))
    }

    /// iOS kimliği yalnız anahtarlık üzerinden kurabildiği için ikisi uygulamanın anahtarlığına eklenir (eskisi silinir).
    func kimlik() throws -> SecIdentity {
        let etiket = "com.kamilsaim.kumandam.istemci"
        let hata = KumandaHatasi("İstemci sertifikası hazırlanamadı")
        guard let sert = SecCertificateCreateWithData(nil, der as CFData),
              let anahtar = SecKeyCreateWithData(pkcs1 as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary, nil)
        else { throw hata }
        SecItemDelete([kSecClass: kSecClassKey, kSecAttrApplicationTag: Data(etiket.utf8)] as CFDictionary)
        SecItemDelete([kSecClass: kSecClassCertificate, kSecAttrLabel: etiket] as CFDictionary)
        let eklendi: (OSStatus) -> Bool = { $0 == errSecSuccess || $0 == errSecDuplicateItem }
        guard eklendi(SecItemAdd([kSecClass: kSecClassKey, kSecValueRef: anahtar, kSecAttrApplicationTag: Data(etiket.utf8),
                                  kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly] as CFDictionary, nil)),
              eklendi(SecItemAdd([kSecClass: kSecClassCertificate, kSecValueRef: sert, kSecAttrLabel: etiket] as CFDictionary, nil)) else { throw hata }
        var sonuc: CFTypeRef?
        guard SecItemCopyMatching([kSecClass: kSecClassIdentity, kSecReturnRef: true, kSecMatchLimit: kSecMatchLimitAll] as CFDictionary, &sonuc) == errSecSuccess,
              let liste = sonuc as? [SecIdentity] else { throw hata }
        for k in liste {
            var s: SecCertificate?
            if SecIdentityCopyCertificate(k, &s) == errSecSuccess, let s, SecCertificateCopyData(s) as Data == der { return k }
        }
        throw hata
    }
}

/// Eşleşme sırrı: SHA-256(istemci n, e, sunucu n, e, kod[2:]); ilk baytı kod[0:2] olmalı.
func eslesmeSirri(istemci: Data, sunucu: Data, kod: String) throws -> Bayt {
    /// Sertifikadaki RSA açık anahtarı: PKCS#1 SEQUENCE { n, e } → n ve e, baştaki sıfırlar olmadan.
    func parca(_ der: Data) throws -> Bayt {
        guard let s = SecCertificateCreateWithData(nil, der as CFData), let a = SecCertificateCopyKey(s),
              let v = SecKeyCopyExternalRepresentation(a, nil) as Data? else { throw KumandaHatasi("TV sertifikası desteklenmiyor") }
        let b = Bayt(v)
        var i = 0
        func baslik(_ etiket: UInt8) throws -> Int {
            guard i + 2 <= b.count, b[i] == etiket else { throw KumandaHatasi("TV sertifikası desteklenmiyor") }
            var n = Int(b[i + 1]); i += 2
            if n >= 0x80 {
                let k = n & 0x7f; n = 0
                guard k <= 3, i + k <= b.count else { throw KumandaHatasi("TV sertifikası desteklenmiyor") }
                for _ in 0..<k { n = n << 8 | Int(b[i]); i += 1 }
            }
            guard i + n <= b.count else { throw KumandaHatasi("TV sertifikası desteklenmiyor") }
            return n
        }
        _ = try baslik(0x30)
        var o = Bayt()
        for _ in 0..<2 { let n = try baslik(0x02); o += b[i..<(i + n)].drop { $0 == 0 }; i += n }
        return o
    }
    guard kod.count == 6, let k = kod.hexBayt else { throw KumandaHatasi("Kod yanlış") }
    let ozet = sha256(try parca(istemci) + parca(sunucu) + k[1...])
    guard ozet[0] == k[0] else { throw KumandaHatasi("Kod yanlış") }
    return ozet
}
