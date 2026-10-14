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
            case .failed, .waiting: sonuc(false)
            default: break
            }
        }
        baglanti.start(queue: kuyruk)
        kuyruk.asyncAfter(deadline: .now() + zamanAsimi) { sonuc(false) }
    }

    // MARK: Yerel IP (Wi-Fi, en0)

    @objc func yerelIp(_ call: CAPPluginCall) {
        var ip: String?
        var liste: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&liste) == 0, let ilk = liste {
            var p: UnsafeMutablePointer<ifaddrs>? = ilk
            while let a = p {
                let arayuz = a.pointee
                if arayuz.ifa_addr.pointee.sa_family == UInt8(AF_INET), String(cString: arayuz.ifa_name) == "en0" {
                    var ad = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    getnameinfo(arayuz.ifa_addr, socklen_t(arayuz.ifa_addr.pointee.sa_len),
                                &ad, socklen_t(ad.count), nil, 0, NI_NUMERICHOST)
                    ip = String(cString: ad)
                    break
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
        baglanti.stateUpdateHandler = { [weak self] durum in
            guard let self = self else { return }
            switch durum {
            case .ready:
                if !acildi {
                    acildi = true
                    call.resolve()
                    self.tcpDinle(id, baglanti)
                }
            case .failed(let hata), .waiting(let hata):
                if acildi {
                    self.tcpBitti(id, hata: hata.localizedDescription)
                } else {
                    acildi = true // tek sefer reddet
                    self.tcpBaglanti.removeValue(forKey: id)
                    baglanti.cancel()
                    call.reject(hata.localizedDescription)
                }
            default: break
            }
        }
        kuyruk.async {
            self.tcpBaglanti[id] = baglanti
            baglanti.start(queue: self.kuyruk)
        }
    }

    private func tcpDinle(_ id: String, _ baglanti: NWConnection) {
        baglanti.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] veri, _, bitti, hata in
            guard let self = self else { return }
            if let veri = veri, !veri.isEmpty {
                self.notifyListeners("tcp", data: ["id": id, "tur": "veri", "veri": veri.base64EncodedString()])
            }
            if bitti || hata != nil {
                self.tcpBitti(id, hata: hata?.localizedDescription)
            } else {
                self.tcpDinle(id, baglanti)
            }
        }
    }

    /// Kuyrukta çağrılır.
    private func tcpBitti(_ id: String, hata: String?) {
        guard let baglanti = tcpBaglanti.removeValue(forKey: id) else { return }
        baglanti.cancel()
        notifyListeners("tcp", data: ["id": id, "tur": "kapandi", "hata": hata ?? ""])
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
