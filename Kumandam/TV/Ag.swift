import Foundation
import Network
import Security

struct Yanit { let durum: Int; let govde: String; var tamam: Bool { (200...299).contains(durum) } }

/// Açık bağlantı: WebSocket (String) ya da ham TCP/TLS (Bayt). `gelen` bağlantı bitince kapanır.
final class Kanal<T>: @unchecked Sendable {
    let gelen: AsyncStream<T>
    fileprivate let akis: AsyncStream<T>.Continuation
    fileprivate var yolla: (T) -> Void = { _ in }
    fileprivate var sonlandir: () -> Void = {}
    /// TLS'te karşı tarafın sertifikası (DER).
    fileprivate(set) var sunucuSertifika = Data()
    private let kilit = NSLock()
    private var kapali = false

    fileprivate init() { let a = AsyncStream.makeStream(of: T.self); gelen = a.stream; akis = a.continuation }

    @discardableResult func gonder(_ m: T) -> Bool {
        kilit.lock(); let k = kapali; kilit.unlock()
        if k { return false }
        yolla(m); return true
    }
    func kapat() {
        kilit.lock(); let ilk = !kapali; kapali = true; kilit.unlock()
        if ilk { akis.finish(); sonlandir() }
    }
}

/// Bir kez dolan sonuç; bekleyen görev iptal edilirse CancellationError verir.
final class Soz<T>: @unchecked Sendable {
    private let kilit = NSLock()
    private var sonuc: Result<T, Error>?
    private var bekleyen: CheckedContinuation<T, Error>?

    func bitir(_ s: Result<T, Error>) {
        kilit.lock()
        if sonuc != nil { kilit.unlock(); return }
        sonuc = s
        let b = bekleyen; bekleyen = nil
        kilit.unlock()
        b?.resume(with: s)
    }
    func tamam(_ d: T) { bitir(.success(d)) }
    func hata(_ e: Error) { bitir(.failure(e)) }

    func bekle() async throws -> T {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                kilit.lock()
                if let s = sonuc { kilit.unlock(); c.resume(with: s) } else { bekleyen = c; kilit.unlock() }
            }
        } onCancel: { hata(CancellationError()) }
    }
}

/// Süre dolarsa `mesaj` hatası.
func sureli<T>(_ saniye: Double, _ mesaj: String, _ is_: @escaping @MainActor () async throws -> T) async throws -> T {
    let soz = Soz<T>()
    let gorev = Task { @MainActor in do { soz.tamam(try await is_()) } catch { soz.hata(error) } }
    let saat = Task { try await Task.sleep(nanoseconds: UInt64(saniye * 1e9)); soz.hata(KumandaHatasi(mesaj)) }
    defer { gorev.cancel(); saat.cancel() }
    return try await soz.bekle()
}

/// Televizyona çıkan tek kapı. Yalnız yerel ağdaki adreslerle konuşur.
final class Ag: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    private let kuyruk = DispatchQueue(label: "com.kamilsaim.kumandam.ag")
    private var bekleyenWs: [Int: (Kanal<String>, Soz<Kanal<String>>)] = [:] // yalnız kuyrukta
    private lazy var oturum: URLSession = {
        let a = URLSessionConfiguration.ephemeral
        a.waitsForConnectivity = false
        let q = OperationQueue(); q.underlyingQueue = kuyruk; q.maxConcurrentOperationCount = 1
        return URLSession(configuration: a, delegate: self, delegateQueue: q)
    }()

    override init() { super.init(); _ = oturum }

    private func adres(_ url: String) throws -> URL {
        guard let u = URL(string: url), Kesif.yerelAgMi(u.host ?? "") else { throw KumandaHatasi("Adres yerel ağda değil") }
        return u
    }

    // MARK: HTTP

    func http(_ yontem: String, _ url: String, govde: String? = nil, sure: Double = 5) async throws -> Yanit {
        var i = URLRequest(url: try adres(url), timeoutInterval: sure)
        i.httpMethod = yontem
        if let govde {
            i.httpBody = Data(govde.utf8)
            i.setValue(govde.hasPrefix("{") ? "application/json" : "text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        } else if yontem == "POST" { i.httpBody = Data() }
        do {
            let (v, y) = try await oturum.data(for: i)
            return Yanit(durum: (y as? HTTPURLResponse)?.statusCode ?? 0, govde: String(decoding: v, as: UTF8.self))
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw KumandaHatasi("Televizyona ulaşılamadı")
        }
    }

    // MARK: WebSocket

    func wsAc(_ url: String, sure: Double = 8) async throws -> Kanal<String> {
        let gorev = oturum.webSocketTask(with: try adres(url))
        let k = Kanal<String>(), soz = Soz<Kanal<String>>()
        k.yolla = { [weak k] m in gorev.send(.string(m)) { if $0 != nil { k?.kapat() } } }
        k.sonlandir = { gorev.cancel(with: .normalClosure, reason: nil) }
        kuyruk.async { self.bekleyenWs[gorev.taskIdentifier] = (k, soz); gorev.resume() }
        Self.dinle(gorev, k)
        kuyruk.asyncAfter(deadline: .now() + sure) { soz.hata(KumandaHatasi("Televizyona bağlanılamadı")) }
        do { return try await soz.bekle() } catch { k.kapat(); throw error }
    }
    private static func dinle(_ g: URLSessionWebSocketTask, _ k: Kanal<String>) {
        g.receive { s in
            switch s {
            case .success(.string(let m)): k.akis.yield(m)
            case .success(.data(let d)): k.akis.yield(String(decoding: d, as: UTF8.self))
            case .success: break
            case .failure: k.kapat(); return
            }
            dinle(g, k)
        }
    }

    func urlSession(_ s: URLSession, webSocketTask t: URLSessionWebSocketTask, didOpenWithProtocol p: String?) {
        if let (k, soz) = bekleyenWs[t.taskIdentifier] { soz.tamam(k) }
    }
    func urlSession(_ s: URLSession, webSocketTask t: URLSessionWebSocketTask, didCloseWith c: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        bekleyenWs[t.taskIdentifier]?.0.kapat()
    }
    func urlSession(_ s: URLSession, task t: URLSessionTask, didCompleteWithError e: Error?) {
        guard let (k, soz) = bekleyenWs.removeValue(forKey: t.taskIdentifier) else { return }
        k.kapat(); soz.hata(KumandaHatasi("Televizyona bağlanılamadı"))
    }
    /// TV'ler kendi imzalı sertifika kullanır; bu oturum yalnız yerel adreslere bağlanır.
    func urlSession(_ s: URLSession, task: URLSessionTask, didReceive c: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        if c.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust, let g = c.protectionSpace.serverTrust, Kesif.yerelAgMi(c.protectionSpace.host) {
            completionHandler(.useCredential, URLCredential(trust: g))
        } else { completionHandler(.performDefaultHandling, nil) }
    }

    // MARK: TCP / TLS

    func tcpAc(_ host: String, _ port: Int) async throws -> Kanal<Bayt> { try await ac(host, port, NWParameters(tls: nil, tcp: tcp()), Kanal()) }

    func tlsAc(_ host: String, _ port: Int, _ sertifika: IstemciSertifikasi) async throws -> Kanal<Bayt> {
        guard let kimlik = sec_identity_create(try sertifika.kimlik()) else { throw KumandaHatasi("İstemci sertifikası hazırlanamadı") }
        let k = Kanal<Bayt>()
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, kimlik)
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, guven, tamam in
            let t = sec_trust_copy_ref(guven).takeRetainedValue()
            if let z = SecTrustCopyCertificateChain(t) as? [SecCertificate], let ilk = z.first { k.sunucuSertifika = SecCertificateCopyData(ilk) as Data }
            tamam(true)
        }, kuyruk)
        return try await ac(host, port, NWParameters(tls: tls, tcp: tcp()), k)
    }

    private func tcp() -> NWProtocolTCP.Options { let t = NWProtocolTCP.Options(); t.noDelay = true; return t }

    private func ac(_ host: String, _ port: Int, _ p: NWParameters, _ k: Kanal<Bayt>) async throws -> Kanal<Bayt> {
        guard Kesif.yerelAgMi(host), let kapi = NWEndpoint.Port(rawValue: UInt16(port)) else { throw KumandaHatasi("Adres yerel ağda değil") }
        let b = NWConnection(host: NWEndpoint.Host(host), port: kapi, using: p)
        let soz = Soz<Kanal<Bayt>>()
        k.yolla = { [weak k] m in b.send(content: Data(m), completion: .contentProcessed { if $0 != nil { k?.kapat() } }) }
        // Son gönderilen baytlar yazıldıktan sonra kapansın
        k.sonlandir = { b.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in b.cancel() }) }
        b.stateUpdateHandler = { d in
            switch d {
            case .ready: soz.tamam(k); Self.dinle(b, k)
            case .waiting:
                if b.currentPath?.unsatisfiedReason == .localNetworkDenied { soz.hata(KumandaHatasi.yerelAgIzni) } else { k.kapat(); b.cancel() }
            case .failed: k.kapat(); b.cancel(); soz.hata(KumandaHatasi("Televizyona bağlanılamadı"))
            case .cancelled: k.kapat(); soz.hata(KumandaHatasi("Televizyona bağlanılamadı")); b.stateUpdateHandler = nil
            default: break
            }
        }
        b.start(queue: kuyruk)
        kuyruk.asyncAfter(deadline: .now() + 8) { soz.hata(KumandaHatasi("Televizyona bağlanılamadı")) }
        do { return try await soz.bekle() } catch { k.kapat(); b.cancel(); throw error }
    }
    private static func dinle(_ b: NWConnection, _ k: Kanal<Bayt>) {
        b.receive(minimumIncompleteLength: 1, maximumLength: 65536) { v, _, bitti, hata in
            if let v, !v.isEmpty { k.akis.yield(Bayt(v)) }
            if bitti || hata != nil { k.kapat() } else { dinle(b, k) }
        }
    }

    // MARK: Port yoklama

    func acikPortlar(_ ip: String, _ portlar: [Int], sure: Double) async throws -> Set<Int> {
        try await withThrowingTaskGroup(of: Int?.self) { g in
            for p in portlar { g.addTask { try await self.portAcikMi(ip, p, sure) ? p : nil } }
            var s = Set<Int>()
            for try await p in g { if let p { s.insert(p) } }
            return s
        }
    }
    private func portAcikMi(_ ip: String, _ port: Int, _ sure: Double) async throws -> Bool {
        let b = NWConnection(host: NWEndpoint.Host(ip), port: NWEndpoint.Port(rawValue: UInt16(port))!, using: .tcp)
        let soz = Soz<Bool>()
        b.stateUpdateHandler = { d in
            switch d {
            case .ready: soz.tamam(true)
            // İzin sorusu açıkken bağlantı bekleyebilir; yalnız açık ret hatadır.
            case .waiting: if b.currentPath?.unsatisfiedReason == .localNetworkDenied { soz.hata(KumandaHatasi.yerelAgIzni) }
            case .failed: soz.tamam(false)
            default: break
            }
        }
        b.start(queue: kuyruk)
        kuyruk.asyncAfter(deadline: .now() + sure) { soz.tamam(false) }
        defer { b.stateUpdateHandler = nil; b.cancel() }
        return try await soz.bekle()
    }

    // MARK: UDP (Wake-on-LAN)

    /// Yayın adresine gönderim Apple'ın multicast iznini ister; izin yoksa false döner, TV'nin kendi IP'sine giden paket yeter.
    func udpGonder(_ host: String, _ port: UInt16, _ veri: Bayt) -> Bool {
        let s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard s >= 0 else { return false }
        defer { close(s) }
        var evet: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_BROADCAST, &evet, socklen_t(MemoryLayout<Int32>.size))
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET); a.sin_port = port.bigEndian
        guard inet_pton(AF_INET, host, &a.sin_addr) == 1 else { return false }
        return withUnsafePointer(to: &a) { p in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(s, veri, veri.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        } == veri.count
    }

    // MARK: Telefonun Wi-Fi IP'si

    func yerelIp() -> String? {
        var liste: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&liste) == 0 else { return nil }
        defer { freeifaddrs(liste) }
        var ip: String?
        var p = liste
        while let a = p?.pointee {
            p = a.ifa_next
            let ad = String(cString: a.ifa_name)
            guard ad.hasPrefix("en"), Int32(a.ifa_flags) & IFF_UP != 0, let adr = a.ifa_addr, adr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var m = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(adr, socklen_t(adr.pointee.sa_len), &m, socklen_t(m.count), nil, 0, NI_NUMERICHOST)
            let b = String(cString: m)
            if Kesif.yerelAgMi(b), ad == "en0" || ip == nil { ip = b }
        }
        return ip
    }
}
