/// Kumandadaki tuşlar; her TV ailesindeki karşılığı `tusKodu` verir.
enum Tus: Hashable, CaseIterable {
    case guc, kaynak, ev, menu, geri, cik, bilgi, rehber, araclar
    case yukari, asagi, sol, sag, ok
    case sesArtir, sesAzalt, sessiz, kanalIleri, kanalGeri, kanalListesi, oncekiKanal
    case geriSar, oynat, duraklat, durdur, ileriSar
    case kirmizi, yesil, sari, mavi
    case r0, r1, r2, r3, r4, r5, r6, r7, r8, r9

    static let rakamlar: [Tus] = [.r0, .r1, .r2, .r3, .r4, .r5, .r6, .r7, .r8, .r9]
}

enum Nesil: String, Codable, CaseIterable {
    case eski, sifreli, tizen, androidtv, lg, roku
    var marka: String {
        switch self { case .eski, .sifreli, .tizen: return "Samsung"; case .androidtv: return "Android TV"; case .lg: return "LG"; case .roku: return "Roku" }
    }
}

private func rakamlar(_ onek: String) -> [Tus: String] {
    Dictionary(uniqueKeysWithValues: Tus.rakamlar.enumerated().map { ($1, onek + String($0)) })
}

private let samsung: [Tus: String] = ([
    .guc: "KEY_POWEROFF", .kaynak: "KEY_SOURCE", .ev: "KEY_CONTENTS", .menu: "KEY_MENU",
    .geri: "KEY_RETURN", .cik: "KEY_EXIT", .bilgi: "KEY_INFO", .rehber: "KEY_GUIDE", .araclar: "KEY_TOOLS",
    .yukari: "KEY_UP", .asagi: "KEY_DOWN", .sol: "KEY_LEFT", .sag: "KEY_RIGHT", .ok: "KEY_ENTER",
    .sesArtir: "KEY_VOLUP", .sesAzalt: "KEY_VOLDOWN", .sessiz: "KEY_MUTE",
    .kanalIleri: "KEY_CHUP", .kanalGeri: "KEY_CHDOWN", .kanalListesi: "KEY_CH_LIST", .oncekiKanal: "KEY_PRECH",
    .geriSar: "KEY_REWIND", .oynat: "KEY_PLAY", .duraklat: "KEY_PAUSE", .durdur: "KEY_STOP", .ileriSar: "KEY_FF",
    .kirmizi: "KEY_RED", .yesil: "KEY_GREEN", .sari: "KEY_YELLOW", .mavi: "KEY_CYAN",
] as [Tus: String]).merging(rakamlar("KEY_")) { a, _ in a }

/// android.view.KeyEvent kodları
private let androidtv: [Tus: String] = [
    .guc: "26", .kaynak: "178", .ev: "3", .menu: "82", .geri: "4", .cik: "4", .bilgi: "165",
    .rehber: "172", .araclar: "176", .yukari: "19", .asagi: "20", .sol: "21", .sag: "22", .ok: "23",
    .sesArtir: "24", .sesAzalt: "25", .sessiz: "164", .kanalIleri: "166", .kanalGeri: "167",
    .kanalListesi: "172", .oncekiKanal: "229", .geriSar: "89", .oynat: "126", .duraklat: "127",
    .durdur: "86", .ileriSar: "90", .kirmizi: "183", .yesil: "184", .sari: "185", .mavi: "186",
    .r0: "7", .r1: "8", .r2: "9", .r3: "10", .r4: "11", .r5: "12", .r6: "13", .r7: "14", .r8: "15", .r9: "16",
]

private let lg: [Tus: String] = ([
    .guc: "ssap://system/turnOff", .kaynak: "uygulama:com.webos.app.inputpicker", .ev: "HOME", .menu: "MENU",
    .geri: "BACK", .cik: "EXIT", .bilgi: "INFO", .rehber: "GUIDE", .araclar: "MENU",
    .yukari: "UP", .asagi: "DOWN", .sol: "LEFT", .sag: "RIGHT", .ok: "ENTER",
    .sesArtir: "VOLUMEUP", .sesAzalt: "VOLUMEDOWN", .sessiz: "MUTE",
    .kanalIleri: "CHANNELUP", .kanalGeri: "CHANNELDOWN", .kanalListesi: "LIST", .oncekiKanal: "BACK",
    .geriSar: "REWIND", .oynat: "PLAY", .duraklat: "PAUSE", .durdur: "STOP", .ileriSar: "FASTFORWARD",
    .kirmizi: "RED", .yesil: "GREEN", .sari: "YELLOW", .mavi: "BLUE",
] as [Tus: String]).merging(rakamlar("")) { a, _ in a }

private let roku: [Tus: String] = ([
    .guc: "PowerOff", .kaynak: "InputTuner", .ev: "Home", .menu: "Info", .geri: "Back", .cik: "Home",
    .bilgi: "Info", .rehber: "Info", .araclar: "Info",
    .yukari: "Up", .asagi: "Down", .sol: "Left", .sag: "Right", .ok: "Select",
    .sesArtir: "VolumeUp", .sesAzalt: "VolumeDown", .sessiz: "VolumeMute",
    .kanalIleri: "ChannelUp", .kanalGeri: "ChannelDown", .kanalListesi: "Info", .oncekiKanal: "InstantReplay",
    .geriSar: "Rev", .oynat: "Play", .duraklat: "Play", .durdur: "Back", .ileriSar: "Fwd",
] as [Tus: String]).merging(rakamlar("Lit_")) { a, _ in a }

private let tablolar: [Nesil: [Tus: String]] = [
    .eski: samsung, .sifreli: samsung,
    // Tizen'de KEY_POWEROFF bazı modellerde çalışmaz; KEY_POWER aç/kapa yapar.
    .tizen: samsung.merging([.guc: "KEY_POWER", .ev: "KEY_HOME"]) { _, b in b },
    .androidtv: androidtv, .lg: lg, .roku: roku,
]

func tusKodu(_ t: Tus, _ n: Nesil) throws -> String {
    guard let k = tablolar[n]?[t] else { throw KumandaHatasi("Bu televizyonda bu tuş yok") }
    return k
}
