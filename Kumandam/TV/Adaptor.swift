import Foundation

enum Olay {
    case koptu, klavyeAcildi
    /// TV tuşları kabul etmiyor: eşleşme düşmüş.
    case eslesmeDustu
    case hata(String)
}

/// Bir TV ailesiyle konuşan kod.
@MainActor
class Adaptor {
    let ag: Ag
    let ip: String
    var olay: (Olay) -> Void = { _ in }
    private var gorevler: [Task<Void, Never>] = []
    var klavye: Bool { false }
    var fare: Bool { false }

    init(_ ag: Ag, _ ip: String) { self.ag = ag; self.ip = ip }

    /// Kod girilmesi gerekiyorsa nil, bağlandıysa saklanacak kimlik döner.
    func baglan(_ kimlik: Kimlik?, izinBekleniyor: @escaping @MainActor () -> Void) async throws -> Kimlik? { nil }
    func koduGoster() async throws {}
    func koduGir(_ kod: String) async throws -> Kimlik { throw KumandaHatasi("Kod gerekmiyor") }
    func tus(_ kod: String) throws {}
    func yaz(_ metin: String) async throws {}
    func fareOynat(_ dx: Double, _ dy: Double) throws {}
    func fareTikla() throws {}
    func uygulamaAc(_ deger: String) async throws {}
    func macBul() async throws -> String { "" }
    func kanallariKapat() {}

    final func kapat() { olay = { _ in }; gorevler.forEach { $0.cancel() }; gorevler = []; kanallariKapat() }
    @discardableResult final func arkada(_ is_: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let g = Task { @MainActor in await is_() }
        gorevler.removeAll { $0.isCancelled }
        gorevler.append(g)
        return g
    }
    final var bagliDegil: KumandaHatasi { KumandaHatasi("Televizyon bağlı değil") }
}

extension CharacterSet {
    static let sorgu = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
}
extension String { var kacisli: String { addingPercentEncoding(withAllowedCharacters: .sorgu) ?? "" } }
