# Kumandam iOS kabuğu

Kumandam'ın iPhone uygulaması (**Kumandam TV**). Capacitor kabuğu; arayüz derleme sırasında
[kamilsaim/kumandam](https://github.com/kamilsaim/kumandam) reposundan `www/` içine gömülür.

| | |
|---|---|
| Paket kimliği | `com.kamilsaim.kumandam` |
| App Store adı | Kumandam TV (ana ekranda: Kumandam) |
| Takım | `NBTXFU47EV` |

## TestFlight'a derleme

GitHub → Actions → **iOS - TestFlight** → Run workflow:
- `surum`: App Store'da görünen sürüm (örn. `1.0`)
- `arayuz`: `kumandam` reposunun dalı/etiketi (varsayılan `main`)

İş akışı: arayüzü çek → `npm test` → `kurulum.sh` → sürüm/derleme numarası → imzala → TestFlight.
Derleme numarası `çalıştırma no × 10 + deneme no`. Süre yaklaşık 4 dakika.

Secret'lar (Settings → Secrets and variables → Actions): `ASC_KEY_ID`, `ASC_ISSUER_ID`,
`ASC_KEY_P8_BASE64`, `DIST_CERT_P12_BASE64`, `DIST_CERT_PASSWORD`.
Değerleri PowerShell borusuyla verme (sona satır sonu ekler, base64 bozulur); Bash'te
`gh secret set AD --body "..."` ya da `base64 -w0 dosya | gh secret set AD`.

## Yerel kod

- `yerel/App/TVSoketPlugin.swift` — TV'ye tek kapı: HTTP, WebSocket (yerel ağda TV'nin kendi imzalı
  sertifikasını kabul eder), TCP, port yoklama, yerel IP. JS tarafı: `kumandam/js/tasima.js`.
- `yerel/App/MainViewController.swift` — eklentiyi kaydeder.
- `yerel/hedef-ekle.rb` — Swift dosyalarını Xcode projesine ekler (`kurulum.sh` çağırır).

## kurulum.sh

Mac'te ya da bulutta (`CI=true`): `www/` yoksa arayüzü klonlar, `npm install`, `npx cap add ios`,
ikon/açılış ekranı (`resources/`), Info.plist (yerel ağ izni, `NSAllowsLocalNetworking`, yalnız
iPhone, dikey), `cap sync`, eklentiyi bağlar.
