# Kumandam — iOS (yerel)

Telefonu televizyon kumandasına çevirir. Swift + SwiftUI (iOS 16+). Android sürümü: `kumandam-android` (aynı özellikler, aynı eşleşme kodu biçimi).

- `Kumandam/Cekirdek` şifreleme, protokol tabloları, keşif, kayıtlar
- `Kumandam/TV` ağ katmanı ve TV aileleri: Samsung H/J, Tizen, 2010–13; Android TV; LG webOS; Roku
- `Kumandam/Ekran` arayüz
- `KumandamTest` birim testler ve `deneme/sahte-tv.mjs`'ye karşı uçtan uca deneme

## Derleme (bulut Mac)

    gh workflow run ios-testflight.yml -R kamilsaim/kumandam-ios -f surum=2.0
    gh workflow run ios-testflight.yml -R kamilsaim/kumandam-ios -f yukle=false   # yalnız deneme

Xcode projesi `project.yml`'den üretilir (`xcodegen generate`). Eski Capacitor sürümü: `capacitor-son` etiketi.

## Lisans notları
Samsung H/J kriptosu McKael/smartcrypto (MIT), LG akışı hobbyquaker/lgtv2 (MIT), Android TV akışı tronikos/androidtvremote2 (Apache-2.0).
