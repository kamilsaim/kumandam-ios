#!/bin/bash
# Kumandam iOS — tek komutla kurulum (Mac'te ya da GitHub Actions bulut Mac'inde):
#     bash kurulum.sh
# CI=true iken Xcode açılmaz, hata olursa derleme durur.
# Tekrar çalıştırmak güvenlidir: ios/ klasörü varsa yeniden oluşturmaz.
set -e
cd "$(dirname "$0")"

uyari() { echo "    UYARI: $1"; [ -z "$CI" ] || exit 1; }

echo "==> 1/7 Arayüz (www/) — github.com/kamilsaim/kumandam"
# Bulutta iş akışı www/'yi zaten çeker; Mac'te yoksa burada çekilir.
if [ ! -f www/index.html ]; then
  rm -rf www
  git clone --depth 1 https://github.com/kamilsaim/kumandam.git www
fi
rm -rf www/.git www/test www/deneme www/package.json www/.gitignore www/.gitattributes www/README.md
[ -f www/js/uygulama.js ] || uyari "www/js/uygulama.js yok"

echo "==> 2/7 Paketler kuruluyor (npm install)"
npm install

if [ ! -d ios ]; then
  echo "==> 3/7 iOS projesi oluşturuluyor (npx cap add ios)"
  npx cap add ios
else
  echo "==> 3/7 iOS projesi zaten var, atlanıyor"
fi

echo "==> 4/7 İkon ve açılış ekranı (resources/)"
npx capacitor-assets generate --ios \
  --iconBackgroundColor '#0B0F17' --iconBackgroundColorDark '#0B0F17' \
  --splashBackgroundColor '#0B0F17' --splashBackgroundColorDark '#0B0F17'

echo "==> 5/7 Info.plist ayarları (ad, yerel ağ izni, dikey ekran)"
PLIST="ios/App/App/Info.plist"
plutil -replace CFBundleDisplayName -string "Kumandam" "$PLIST"
# Televizyonu ağda bulup kumanda edebilmek için (iOS 14+ yerel ağ izni)
plutil -replace NSLocalNetworkUsageDescription -string "Aynı Wi-Fi ağındaki televizyonunu bulup kumanda edebilmek için kullanılır." "$PLIST"
# TV'ler yerel IP'de düz HTTP/WS konuşur
plutil -replace NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$PLIST"
plutil -replace ITSAppUsesNonExemptEncryption -bool NO "$PLIST"
plutil -replace UISupportedInterfaceOrientations -json '["UIInterfaceOrientationPortrait"]' "$PLIST"
plutil -replace UIStatusBarStyle -string "UIStatusBarStyleLightContent" "$PLIST"

# Yalnızca iPhone: iPad seçili olursa App Store 13" iPad ekran görüntüsü de ister.
perl -pi -e 's/TARGETED_DEVICE_FAMILY = "1,2";/TARGETED_DEVICE_FAMILY = 1;/g' ios/App/App.xcodeproj/project.pbxproj
grep -q 'TARGETED_DEVICE_FAMILY = "1,2"' ios/App/App.xcodeproj/project.pbxproj && uyari "iPad hâlâ seçili"

echo "==> 6/7 Eklentiler iOS projesine işleniyor (npx cap sync ios)"
npx cap sync ios

echo "==> 7/7 Kumandam yerel kodu: TVSoket eklentisi (yerel/)"
STORYBOARD="ios/App/App/Base.lproj/Main.storyboard"
perl -pi -e 's/customClass="CAPBridgeViewController" customModule="Capacitor"/customClass="MainViewController" customModule="App" customModuleProvider="target"/' "$STORYBOARD"
grep -q 'customClass="MainViewController"' "$STORYBOARD" || uyari "Main.storyboard çevrilemedi"
# Capacitor 8 şablonunda kök ekranı SceneDelegate kurar — asıl değişiklik burası
SCENE="ios/App/App/SceneDelegate.swift"
if [ -f "$SCENE" ]; then
  perl -pi -e 's/rootViewController = CAPBridgeViewController\(\)/rootViewController = MainViewController()/' "$SCENE"
  grep -q 'rootViewController = MainViewController()' "$SCENE" || uyari "SceneDelegate.swift çevrilemedi — TVSoket eklentisi kaydolmaz"
fi
bundle exec ruby yerel/hedef-ekle.rb

echo ""
if [ -n "$CI" ]; then
  echo "TAMAM. iOS projesi hazır (bulut derlemesi devam ediyor)."
else
  echo "TAMAM. Xcode açılıyor."
  npx cap open ios
fi
