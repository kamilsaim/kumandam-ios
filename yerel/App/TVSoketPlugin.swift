// Kumandam'ın televizyona çıktığı tek kapı: HTTP, WebSocket (TV'nin kendi imzalı
// sertifikası dahil), ham TCP, port yoklama ve telefonun yerel IP'si.
// Web tarafı: kumandam/js/tasima.js (window.Capacitor.registerPlugin('TVSoket')).
// MainViewController.capacitorDidLoad içinde kaydedilir.
//
// Kimlikleri (id) JS üretir; gelen mesajlar "ws" / "tcp" olaylarıyla iletilir.
// Tüm durum tek seri kuyrukta tutulur.
import Capacitor
import Foundation
import Network

@objc(TVSoketPlugin)
public class TVSoketPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "TVSoketPlugin"
    public let jsName = "TVSoket"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "http", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "portAcikMi", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "yerelIp", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "wsAc", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "wsGonder", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "wsKapat", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "tcpAc", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "tcpGonder", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "tcpKapat", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "tlsAc", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "tlsGonder", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "tlsKapat", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "udpGonder", returnType: CAPPluginReturnPromise),
    ]

    private let kuyruk = DispatchQueue(label: "com.kamilsaim.kumandam.tvsoket")
    private lazy var temsilci = OturumTemsilcisi(sahip: self)
    private lazy var oturum: URLSession = {
        let ayar = URLSessionConfiguration.ephemeral
        ayar.waitsForConnectivity = false
        let q = OperationQueue()
        q.underlyingQueue = kuyruk
        q.maxConcurrentOperationCount = 1
        return URLSession(configuration: ayar, delegate: temsilci, delegateQueue: q)
    }()

    // ws: id → görev; görev kimliği → id; açılmayı bekleyen çağrılar
    fileprivate var wsGorev: [String: URLSessionWebSocketTask] = [:]
    fileprivate var wsKimlik: [Int: String] = [:]
    fileprivate var wsBekleyen: [String: CAPPluginCall] = [:]
    private var tcpBaglanti: [String: NWConnection] = [:]
    private var akisOlayi: [String: String] = [:] // id → "tcp" | "tls"
    private var kimlikOnbellek: (Data, SecIdentity)?

    // MARK: HTTP

    @objc func http(_ call: CAPPluginCall) {
        guard let adres = call.getString("url"), let url = URL(string: adres) else {
            call.reject("Geçersiz adres")
            return
        }
        var istek = URLRequest(url: url)
        istek.httpMethod = call.getString("yontem") ?? "GET"
        istek.timeoutInterval = Double(call.getInt("zamanAsimi") ?? 5000) / 1000
        if let govde = call.getString("govde"), !govde.isEmpty {
            istek.httpBody = govde.data(using: .utf8)
            let tur = govde.hasPrefix("{") ? "application/json" : "text/plain; charset=utf-8"
            istek.setValue(tur, forHTTPHeaderField: "Content-Type")
        }
        oturum.dataTask(with: istek) { veri, yanit, hata in
            if let hata = hata {
                call.reject(hata.localizedDescription)
                return
            }
            call.resolve([
                "durum": (yanit as? HTTPURLResponse)?.statusCode ?? 0,
                "govde": String(data: veri ?? Data(), encoding: .utf8) ?? "",
            ])
        }.resume()
    }

    // MARK: Port yoklama

    @objc func portAcikMi(_ call: CAPPluginCall) {
        guard let host = call.getString("host"), let portNo = call.getInt("port"),
              let port = NWEndpoint.Port(rawValue: UInt16(clamping: portNo)) else {
            call.reject("Eksik bilgi")
            return
        }
        let zamanAsimi = Double(call.getInt("zamanAsimi") ?? 1500) / 1000
        let baglanti = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        var bitti = false
        let sonuc: (Bool) -> Void = { acik in
            // yalnız kuyrukta çağrılır
            if bitti { return }
            bitti = true
            baglanti.cancel()
            call.resolve(["acik": acik])
        }
        baglanti.stateUpdateHandler = { durum in
            switch durum {
            case .ready: sonuc(true)
            case .waiting:
                // İzin sorusu açıkken bağlantı bekleyebilir; hemen iptal etme.
                if baglanti.currentPath?.unsatisfiedReason == .localNetworkDenied {
                    guard !bitti else { return }
                    bitti = true
                    baglanti.cancel()
                    call.reject("YEREL_AG_IZNI: iPhone Ayarlar > Gizlilik ve Güvenlik > Yerel Ağ bölümünde Kumandam iznini açıp tekrar arayın.")
                }
            case .failed: sonuc(false)
            default: break
            }
        }
        baglanti.start(queue: kuyruk)
        kuyruk.asyncAfter(deadline: .now() + zamanAsimi) { sonuc(false) }
    }

    // MARK: UDP (Wake-on-LAN sihirli paketi)
    // Yayın adresine gönderim iOS'ta Apple'ın multicast iznini ister; izin yoksa sendto hata verir
    // ve JS tarafı TV'nin kendi IP'sine doğrudan gönderdiği paketle yetinir.

    @objc func udpGonder(_ call: CAPPluginCall) {
        guard let host = call.getString("host"), let portNo = call.getInt("port"),
              let b64 = call.getString("veri"), let veri = Data(base64Encoded: b64) else {
            call.reject("Eksik bilgi")
            return
        }
        kuyruk.async {
            let soket = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
            guard soket >= 0 else {
                call.reject("UDP soketi açılamadı")
                return
            }
            defer { close(soket) }
            var evet: Int32 = 1
            setsockopt(soket, SOL_SOCKET, SO_BROADCAST, &evet, socklen_t(MemoryLayout<Int32>.size))
            var adres = sockaddr_in()
            adres.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            adres.sin_family = sa_family_t(AF_INET)
            adres.sin_port = UInt16(clamping: portNo).bigEndian
            guard inet_pton(AF_INET, host, &adres.sin_addr) == 1 else {
                call.reject("Geçersiz adres")
                return
            }
            let giden = veri.withUnsafeBytes { tampon -> Int in
                withUnsafePointer(to: &adres) { p in
                    p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(soket, tampon.baseAddress, veri.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
            if giden < 0 {
                call.reject("UDP gönderilemedi (errno \(errno))")
            } else {
                call.resolve()
            }
        }
    }

    // MARK: Yerel IP (Wi-Fi, en0)

    @objc func yerelIp(_ call: CAPPluginCall) {
        var ip: String?
        var liste: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&liste) == 0, let ilk = liste {
            var p: UnsafeMutablePointer<ifaddrs>? = ilk
            while let a = p {
                let arayuz = a.pointee
                let aktif = (Int32(arayuz.ifa_flags) & IFF_UP) != 0
                if aktif, let addr = arayuz.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                    let arayuzAdi = String(cString: arayuz.ifa_name)
                    if arayuzAdi == "en0" || (ip == nil && arayuzAdi.hasPrefix("en")) {
                        var ad = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                        getnameinfo(addr, socklen_t(addr.pointee.sa_len),
                                    &ad, socklen_t(ad.count), nil, 0, NI_NUMERICHOST)
                        let bulunan = String(cString: ad)
                        if !bulunan.isEmpty {
                            ip = bulunan
                            if arayuzAdi == "en0" { break }
                        }
                    }
                }
                p = arayuz.ifa_next
            }
            freeifaddrs(liste)
        }
        call.resolve(["ip": ip ?? ""])
    }

    // MARK: WebSocket

    @objc func wsAc(_ call: CAPPluginCall) {
        guard let id = call.getString("id"), let adres = call.getString("url"), let url = URL(string: adres) else {
            call.reject("Eksik bilgi")
            return
        }
        kuyruk.async {
            let gorev = self.oturum.webSocketTask(with: url)
            self.wsGorev[id] = gorev
            self.wsKimlik[gorev.taskIdentifier] = id
            self.wsBekleyen[id] = call
            gorev.resume()
            self.wsDinle(id, gorev)
        }
    }

    private func wsDinle(_ id: String, _ gorev: URLSessionWebSocketTask) {
        gorev.receive { [weak self] sonuc in
            guard let self = self else { return }
            self.kuyruk.async {
                guard self.wsGorev[id] === gorev else { return }
                switch sonuc {
                case .success(let mesaj):
                    var metin = ""
                    switch mesaj {
                    case .string(let s): metin = s
                    case .data(let d): metin = String(data: d, encoding: .utf8) ?? ""
                    @unknown default: break
                    }
                    self.notifyListeners("ws", data: ["id": id, "tur": "mesaj", "metin": metin])
                    self.wsDinle(id, gorev)
                case .failure(let hata):
                    self.wsBitti(id, hata: hata.localizedDescription)
                }
            }
        }
    }

    /// Kuyrukta çağrılır.
    fileprivate func wsAcildi(_ gorevKimligi: Int) {
        guard let id = wsKimlik[gorevKimligi], let call = wsBekleyen.removeValue(forKey: id) else { return }
        call.resolve()
    }

    /// Kuyrukta çağrılır. Açılmadan biterse bekleyen çağrı reddedilir.
    fileprivate func wsBitti(_ id: String, hata: String?) {
        guard let gorev = wsGorev.removeValue(forKey: id) else { return }
        wsKimlik.removeValue(forKey: gorev.taskIdentifier)
        gorev.cancel(with: .goingAway, reason: nil)
        if let call = wsBekleyen.removeValue(forKey: id) {
            call.reject(hata ?? "Bağlantı açılamadı")
        } else {
            notifyListeners("ws", data: ["id": id, "tur": "kapandi", "hata": hata ?? ""])
        }
    }

    @objc func wsGonder(_ call: CAPPluginCall) {
        guard let id = call.getString("id"), let metin = call.getString("metin") else {
            call.reject("Eksik bilgi")
            return
        }
        kuyruk.async {
            guard let gorev = self.wsGorev[id] else {
                call.reject("Bağlantı kapalı")
                return
            }
            gorev.send(.string(metin)) { hata in
                if let hata = hata { call.reject(hata.localizedDescription) } else { call.resolve() }
            }
        }
    }

    @objc func wsKapat(_ call: CAPPluginCall) {
        let id = call.getString("id") ?? ""
        kuyruk.async {
            self.wsBitti(id, hata: nil)
            call.resolve()
        }
    }

    // MARK: TCP

    @objc func tcpAc(_ call: CAPPluginCall) {
        guard let id = call.getString("id"), let host = call.getString("host"), let portNo = call.getInt("port"),
              let port = NWEndpoint.Port(rawValue: UInt16(clamping: portNo)) else {
            call.reject("Eksik bilgi")
            return
        }
        let baglanti = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        var acildi = false
        let reddet: (String) -> Void = { [weak self] mesaj in
            guard let self = self, !acildi else { return }
            acildi = true
            self.tcpBaglanti.removeValue(forKey: id)
            baglanti.cancel()
            call.reject(mesaj)
        }
        baglanti.stateUpdateHandler = { [weak self] durum in
            guard let self = self else { return }
            switch durum {
            case .ready:
                if !acildi {
                    acildi = true
                    call.resolve()
                    self.tcpDinle(id, baglanti)
                }
            case .waiting(let hata):
                if acildi {
                    self.tcpBitti(id, hata: hata.localizedDescription)
                } else if baglanti.currentPath?.unsatisfiedReason == .localNetworkDenied {
                    reddet("YEREL_AG_IZNI: iPhone Ayarlar > Gizlilik ve Güvenlik > Yerel Ağ bölümünde Kumandam iznini açıp tekrar arayın.")
                }
            case .failed(let hata):
                if acildi {
                    self.tcpBitti(id, hata: hata.localizedDescription)
                } else {
                    reddet(hata.localizedDescription)
                }
            default: break
            }
        }
        kuyruk.async {
            self.tcpBaglanti[id] = baglanti
            baglanti.start(queue: self.kuyruk)
            self.kuyruk.asyncAfter(deadline: .now() + 10) {
                reddet("TCP bağlantısı zaman aşımına uğradı")
            }
        }
    }

    private func tcpDinle(_ id: String, _ baglanti: NWConnection) {
        let olay = akisOlayi[id] ?? "tcp"
        baglanti.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] veri, _, bitti, hata in
            guard let self = self else { return }
            if let veri = veri, !veri.isEmpty {
                self.notifyListeners(olay, data: ["id": id, "tur": "veri", "veri": veri.base64EncodedString()])
            }
            if bitti || hata != nil {
                self.tcpBitti(id, hata: hata?.localizedDescription)
            } else {
                self.tcpDinle(id, baglanti)
            }
        }
    }

    /// Kuyrukta çağrılır. TCP ve TLS bağlantıları için ortak; olay adı bağlantının türüdür.
    private func tcpBitti(_ id: String, hata: String?) {
        guard let baglanti = tcpBaglanti.removeValue(forKey: id) else { return }
        let olay = akisOlayi.removeValue(forKey: id) ?? "tcp"
        baglanti.cancel()
        notifyListeners(olay, data: ["id": id, "tur": "kapandi", "hata": hata ?? ""])
    }

    // MARK: TLS (istemci sertifikalı — Android TV)

    @objc func tlsAc(_ call: CAPPluginCall) {
        guard let id = call.getString("id"), let host = call.getString("host"), let portNo = call.getInt("port"),
              let port = NWEndpoint.Port(rawValue: UInt16(clamping: portNo)),
              let sertifika = Data(base64Encoded: call.getString("sertifika") ?? ""),
              let pkcs1 = Data(base64Encoded: call.getString("pkcs1") ?? "") else {
            call.reject("Eksik bilgi")
            return
        }
        kuyruk.async {
            let kimlik: SecIdentity
            do {
                kimlik = try self.istemciKimligi(sertifika: sertifika, pkcs1: pkcs1)
            } catch {
                call.reject("İstemci sertifikası hazırlanamadı: \(error.localizedDescription)")
                return
            }
            guard let secKimlik = sec_identity_create(kimlik) else {
                call.reject("İstemci sertifikası hazırlanamadı")
                return
            }
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secKimlik)
            var sunucuSertifika = Data()
            // TV kendi imzalı sertifika kullanır: kabul et, eşleşme sırrı için sertifikayı sakla
            sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, guven, tamam in
                let t = sec_trust_copy_ref(guven).takeRetainedValue()
                if let zincir = SecTrustCopyCertificateChain(t) as? [SecCertificate], let ilk = zincir.first {
                    sunucuSertifika = SecCertificateCopyData(ilk) as Data
                }
                tamam(true)
            }, self.kuyruk)

            let baglanti = NWConnection(host: NWEndpoint.Host(host), port: port,
                                        using: NWParameters(tls: tls, tcp: NWProtocolTCP.Options()))
            var acildi = false
            let reddet: (String) -> Void = { [weak self] mesaj in
                guard let self = self, !acildi else { return }
                acildi = true
                self.tcpBaglanti.removeValue(forKey: id)
                self.akisOlayi.removeValue(forKey: id)
                baglanti.cancel()
                call.reject(mesaj)
            }
            baglanti.stateUpdateHandler = { [weak self] durum in
                guard let self = self else { return }
                switch durum {
                case .ready:
                    if !acildi {
                        acildi = true
                        call.resolve(["sunucuSertifika": sunucuSertifika.base64EncodedString()])
                        self.tcpDinle(id, baglanti)
                    }
                case .waiting(let hata):
                    if acildi {
                        self.tcpBitti(id, hata: hata.localizedDescription)
                    } else if baglanti.currentPath?.unsatisfiedReason == .localNetworkDenied {
                        reddet("YEREL_AG_IZNI: iPhone Ayarlar > Gizlilik ve Güvenlik > Yerel Ağ bölümünde Kumandam iznini açıp tekrar arayın.")
                    }
                case .failed(let hata):
                    if acildi {
                        self.tcpBitti(id, hata: hata.localizedDescription)
                    } else {
                        reddet("TLS bağlantısı kurulamadı: \(hata.localizedDescription)")
                    }
                default: break
                }
            }
            self.tcpBaglanti[id] = baglanti
            self.akisOlayi[id] = "tls"
            baglanti.start(queue: self.kuyruk)
            self.kuyruk.asyncAfter(deadline: .now() + 10) {
                reddet("TLS bağlantısı zaman aşımına uğradı")
            }
        }
    }

    @objc func tlsGonder(_ call: CAPPluginCall) { tcpGonder(call) }
    @objc func tlsKapat(_ call: CAPPluginCall) { tcpKapat(call) }

    /// PKCS#1 özel anahtar + DER sertifikadan SecIdentity. iOS kimliği yalnız anahtarlık üzerinden
    /// kurabildiği için ikisi uygulamanın anahtarlığına eklenir (eskisi silinir). Kuyrukta çağrılır.
    private func istemciKimligi(sertifika: Data, pkcs1: Data) throws -> SecIdentity {
        if let (veri, kimlik) = kimlikOnbellek, veri == sertifika { return kimlik }
        let etiket = "com.kamilsaim.kumandam.istemci"
        let etiketVeri = Data(etiket.utf8)
        func hata(_ m: String, _ d: OSStatus = 0) -> NSError {
            NSError(domain: "TVSoket", code: Int(d), userInfo: [NSLocalizedDescriptionKey: "\(m) (\(d))"])
        }
        guard let sert = SecCertificateCreateWithData(nil, sertifika as CFData) else { throw hata("sertifika okunamadı") }
        var cfHata: Unmanaged<CFError>?
        guard let anahtar = SecKeyCreateWithData(pkcs1 as CFData, [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
        ] as CFDictionary, &cfHata) else {
            throw (cfHata?.takeRetainedValue() as Error?) ?? hata("anahtar okunamadı")
        }
        SecItemDelete([kSecClass as String: kSecClassKey, kSecAttrApplicationTag as String: etiketVeri] as CFDictionary)
        SecItemDelete([kSecClass as String: kSecClassCertificate, kSecAttrLabel as String: etiket] as CFDictionary)
        var durum = SecItemAdd([
            kSecClass as String: kSecClassKey,
            kSecValueRef as String: anahtar,
            kSecAttrApplicationTag as String: etiketVeri,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ] as CFDictionary, nil)
        guard durum == errSecSuccess || durum == errSecDuplicateItem else { throw hata("anahtar eklenemedi", durum) }
        durum = SecItemAdd([
            kSecClass as String: kSecClassCertificate,
            kSecValueRef as String: sert,
            kSecAttrLabel as String: etiket,
        ] as CFDictionary, nil)
        guard durum == errSecSuccess || durum == errSecDuplicateItem else { throw hata("sertifika eklenemedi", durum) }
        var sonuc: CFTypeRef?
        durum = SecItemCopyMatching([
            kSecClass as String: kSecClassIdentity,
            kSecAttrLabel as String: etiket,
            kSecReturnRef as String: true,
        ] as CFDictionary, &sonuc)
        guard durum == errSecSuccess, let s = sonuc, CFGetTypeID(s) == SecIdentityGetTypeID() else {
            throw hata("kimlik bulunamadı", durum)
        }
        let kimlik = s as! SecIdentity
        kimlikOnbellek = (sertifika, kimlik)
        return kimlik
    }

    @objc func tcpGonder(_ call: CAPPluginCall) {
        guard let id = call.getString("id"), let b64 = call.getString("veri"), let veri = Data(base64Encoded: b64) else {
            call.reject("Eksik bilgi")
            return
        }
        kuyruk.async {
            guard let baglanti = self.tcpBaglanti[id] else {
                call.reject("Bağlantı kapalı")
                return
            }
            baglanti.send(content: veri, completion: .contentProcessed { hata in
                if let hata = hata { call.reject(hata.localizedDescription) } else { call.resolve() }
            })
        }
    }

    @objc func tcpKapat(_ call: CAPPluginCall) {
        let id = call.getString("id") ?? ""
        kuyruk.async {
            self.tcpBitti(id, hata: nil)
            call.resolve()
        }
    }
}

/// URLSession olayları (kuyrukta çalışır): WebSocket açılış/kapanış ve
/// yalnız yerel ağ adreslerinde TV'nin kendi imzalı sertifikasını kabul.
private final class OturumTemsilcisi: NSObject, URLSessionWebSocketDelegate {
    weak var sahip: TVSoketPlugin?

    init(sahip: TVSoketPlugin) {
        self.sahip = sahip
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didOpenWithProtocol protocol: String?) {
        sahip?.wsAcildi(webSocketTask.taskIdentifier)
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask,
                    didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        guard let sahip = sahip, let id = sahip.wsKimlik[webSocketTask.taskIdentifier] else { return }
        sahip.wsBitti(id, hata: nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let sahip = sahip, let id = sahip.wsKimlik[task.taskIdentifier] else { return }
        sahip.wsBitti(id, hata: error?.localizedDescription)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let alan = challenge.protectionSpace
        if alan.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let guven = alan.serverTrust, OturumTemsilcisi.yerelAgMi(alan.host) {
            completionHandler(.useCredential, URLCredential(trust: guven))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }

    static func yerelAgMi(_ host: String) -> Bool {
        let p = host.split(separator: ".").compactMap { Int($0) }
        guard p.count == 4 else { return false }
        return p[0] == 10 || (p[0] == 192 && p[1] == 168) || (p[0] == 172 && (16...31).contains(p[1]))
    }
}
