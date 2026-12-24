import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI

struct PencereIci: View {
    @EnvironmentObject private var m: KumandaModel
    let p: Pencere
    @State private var boy: CGFloat = 300

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                switch p {
                case .hakkinda: Hakkinda()
                case .duzenle(let t): Duzenle(t: t)
                case .paylas(let metin): Paylas(metin: metin)
                case .al: Al()
                case .klavye: Klavye()
                case .iceAktar(let t, let k):
                    Baslik("\(t.gorunenAd) eklensin mi?")
                    Yazi("Başka bir telefonun eşleşmesi bu telefona alınacak (\(t.ip)).")
                    Dugme("Ekle ve bağlan") { m.iceAktarOnay(t, k) }
                    Dugme("Vazgeç", .yan) { m.pencere = nil }
                case .dustu:
                    Baslik("Televizyon bu telefonu tanımıyor")
                    Yazi("Başka bir telefon PIN ile eşleşince televizyon bu telefonun eşleşmesini silmiş olabilir. İkiniz de kullanmak istiyorsanız eşleşmeyi o telefondan alın.")
                    Dugme("Eşleşmeyi öbür telefondan al") { m.pencere = .al }
                    Dugme("PIN ile yeniden eşleş", .yan) { m.yenidenEsles() }
                }
            }
            .padding(.horizontal, 22).padding(.top, 30).padding(.bottom, 16)
            .background(GeometryReader { g in Color.clear.onAppear { boy = g.size.height }.onChange(of: g.size.height) { boy = $0 } })
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Renk.pencere.ignoresSafeArea())
        .presentationDetents([.height(boy), .large]).presentationDragIndicator(.visible).preferredColorScheme(.dark)
    }
}

private struct Duzenle: View {
    @EnvironmentObject private var m: KumandaModel
    let t: Televizyon
    @State private var ad = ""
    @State private var emin = false

    private func kaydet() { m.adVer(t, ad); m.pencere = nil }
    var body: some View {
        Baslik("Televizyonu düzenle").onAppear { ad = t.takmaAd }
        Yazi("\(t.ad) · \(t.ip)", 13)
        Girdi(ad: "Televizyonun adı", ipucu: "Ad (ör. Salon)", deger: $ad, bitti: kaydet)
        Dugme("Kaydet", .ana, kaydet)
        if let metin = m.paylasimMetni(t) { Dugme("Başka telefona ekle", .yan) { m.pencere = .paylas(metin) } }
        Dugme(emin ? "Emin misin? Sil" : "Listeden sil", .tehlike) { if emin { m.sil(t); m.pencere = nil } else { emin = true } }
    }
}

private struct Paylas: View {
    let metin: String
    var body: some View {
        Baslik("Başka telefona ekle")
        Yazi("Öbür telefonda Kumandam'ı aç, \"Eşleşmeyi başka telefondan al\"a dokun ve bu kodu okut. İkiniz de aynı anda kumanda edebilirsiniz.")
        if let q = qrCiz(metin) {
            Image(uiImage: q).interpolation(.none).resizable().frame(width: 224, height: 224).padding(18)
                .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous)).accessibilityLabel("Eşleşme QR kodu")
        }
        ShareLink(item: metin) { DugmeYuzu(metin: "Kodu metin olarak gönder", tur: .yan) }.buttonStyle(.plain)
        Yazi("Bu kodu alan kişi evindeki ağdayken televizyonunu kumanda edebilir; yalnız evdekilerle paylaş.", 13)
    }
}

func qrCiz(_ metin: String) -> UIImage? {
    let f = CIFilter.qrCodeGenerator()
    f.message = Data(metin.utf8); f.correctionLevel = "L"
    return f.outputImage.flatMap { CIContext().createCGImage($0, from: $0.extent) }.map { UIImage(cgImage: $0) }
}

private struct Al: View {
    @EnvironmentObject private var m: KumandaModel
    @State private var kamera = false
    @State private var izinYok = false

    var body: some View {
        Baslik("Eşleşmeyi başka telefondan al")
        Yazi("Bağlı olan telefonda: televizyonun adına dokun → kalem → \"Başka telefona ekle\". Çıkan kodu burada okut.")
        if kamera {
            KodOkuyucu { m.iceAktar($0) }.frame(height: 280).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)).accessibilityLabel("QR kod kamerası")
        } else {
            Dugme("QR kodu okut") {
                AVCaptureDevice.requestAccess(for: .video) { izin in DispatchQueue.main.async { kamera = izin; izinYok = !izin } }
            }
        }
        if izinYok { Yazi("Kamera izni kapalı. Ayarlar > Kumandam'dan açabilir ya da kodu metin olarak yapıştırabilirsin.", 13) }
        Dugme("Kopyaladığım kodu yapıştır", .yan) { m.iceAktar(UIPasteboard.general.string) }
    }
}

/// QR kod kamerası; ilk okunan kodu bir kez bildirir.
private struct KodOkuyucu: UIViewRepresentable {
    let okundu: (String) -> Void
    func makeUIView(context: Context) -> Goruntu { Goruntu(okundu) }
    func updateUIView(_ v: Goruntu, context: Context) {}
    static func dismantleUIView(_ v: Goruntu, coordinator: ()) { v.durdur() }

    final class Goruntu: UIView, AVCaptureMetadataOutputObjectsDelegate {
        private let oturum = AVCaptureSession()
        private let kuyruk = DispatchQueue(label: "com.kamilsaim.kumandam.kamera")
        private var okundu: ((String) -> Void)?
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        init(_ okundu: @escaping (String) -> Void) {
            self.okundu = okundu
            super.init(frame: .zero)
            backgroundColor = .black
            guard let k = AVCaptureDevice.default(for: .video), let g = try? AVCaptureDeviceInput(device: k), oturum.canAddInput(g) else { return }
            oturum.addInput(g)
            let c = AVCaptureMetadataOutput()
            guard oturum.canAddOutput(c) else { return }
            oturum.addOutput(c)
            c.setMetadataObjectsDelegate(self, queue: .main)
            c.metadataObjectTypes = [.qr]
            if let l = layer as? AVCaptureVideoPreviewLayer { l.session = oturum; l.videoGravity = .resizeAspectFill }
            kuyruk.async { [oturum] in oturum.startRunning() }
        }
        required init?(coder: NSCoder) { fatalError() }
        func durdur() { kuyruk.async { [oturum] in oturum.stopRunning() } }

        func metadataOutput(_ o: AVCaptureMetadataOutput, didOutput l: [AVMetadataObject], from c: AVCaptureConnection) {
            guard let s = (l.first as? AVMetadataMachineReadableCodeObject)?.stringValue, let o = okundu else { return }
            okundu = nil; durdur(); o(s)
        }
    }
}

private struct Klavye: View {
    @EnvironmentObject private var m: KumandaModel
    @State private var metin = ""
    var body: some View {
        Baslik("Televizyona yaz")
        Girdi(ad: "Televizyona gönderilecek yazı", ipucu: "Yazını gir", deger: $metin, odakli: true) { m.yaz(metin) }
        Dugme("Gönder") { m.yaz(metin) }
    }
}

private struct Hakkinda: View {
    @EnvironmentObject private var m: KumandaModel
    var body: some View {
        Group {
            Baslik("Kumandam", 22)
            Yazi("Sürüm \(KumandaModel.surum) · reklamsız ve ücretsiz", 13)
            Baslik("Nasıl kullanılır?", 16)
            Yazi("Telefonun ve televizyonun aynı Wi-Fi ağında olsun. Uygulama televizyonu kendisi bulur; dokun, ilk seferde televizyondaki kodu gir ya da izin ver. Yön, ses ve kanal tuşlarını basılı tutabilirsin.")
            Baslik("Evde iki telefon", 16)
            Yazi("2014–2015 Samsung'larda ikinci telefona PIN girmek birincinin eşleşmesini silebilir. Bağlı telefonda televizyonun adına, sonra kaleme dokun; \"Başka telefona ekle\" ile çıkan kodu öbür telefona okut.")
        }
        Group {
            Baslik("Hangi televizyonlar?", 16)
            Yazi("Samsung Smart TV (2010 ve sonrası), Android TV / Google TV, LG webOS ve Roku.")
            Baslik("Gizlilik", 16)
            Yazi("Reklam ve üyelik yok. Uygulama bilgi toplamaz; yalnızca evindeki televizyonla, kendi ağın üzerinden konuşur. Kamera yalnız eşleşme kodunu okutursan açılır.")
            Yazi("Kumandam, televizyon üreticilerinden bağımsız bir uygulamadır.", 13)
            ShareLink(item: m.rapor()) { DugmeYuzu(metin: "Sorun bildir", tur: .yan) }.buttonStyle(.plain)
        }
    }
}
