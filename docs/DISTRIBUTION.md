# Crenel dağıtım rehberi: imza, otomatik güncelleme, DMG

Durum: yayında (v1.0'dan beri canlı; güncel sürüm v1.8). Bu belge Crenel'in Developer ID
imzalama, Apple notarization, DMG paketleme, Sparkle 2 otomatik güncelleme ve GitHub
Releases / Dokploy yayın hattını anlatır.

## Mimari ve kararlar

| Konu | Uygulanan çözüm |
| --- | --- |
| Depo | Public GitHub monorepo: `ayhangad/Crenel` (`macos/`, `docs/`, `website/`, `promo/`). |
| Paket kimliği | Release: `gad.Crenel` ("Crenel"). Debug: `gad.Crenel.dev` ("Crenel Dev", ayrı TCC ve defaults). |
| Dağıtım | Developer ID Application imzası + Apple notarization, doğrudan indirme (Mac App Store yok). |
| Güncelleme | Sparkle 2.10.1 (SPM, sabit sürüm). DMG'ler GitHub Releases'ta (`Crenel-<version>.dmg`, `.sha256` ve sabit `Crenel.dmg`), appcast GitHub Pages'te (`https://ayhangad.github.io/Crenel/appcast.xml`). |
| Güncelleme davranışı | `SparkleAppUpdater` özel `SPUUserDriver` ile güncellemeyi arka planda indirir, notch'ta ilerleme gösterir ve hazır olunca "Update ready · Restart" şeridi sunar. Kayıt sürerken asla yeniden başlatmaz. |
| Applications'a taşıma | `ApplicationsMover` (yalnız Release) uygulama `/Applications` dışından açıldığında (DMG, App Translocation vb.) Applications'a taşımayı önerir. |
| DMG tasarımı | `macos/Scripts/dmg/background.swift` + `settings.py` ile `dmgbuild==2.0.0` (APFS/ULFO). Sürüm numarası arka plana otomatik basılır. |

## Neden Applications'a taşıma önerisi?

DMG'yi açıp ikona çift tıklayan kullanıcıda uygulama `/Volumes/Crenel/` içinden çalışır:

1. Sparkle salt okunur diskteki uygulamayı güncelleyemez.
2. DMG çıkarılınca uygulama kaybolur.

## Ön koşullar (yeni yayın makinesi kurulumu)

1. **Developer ID Application sertifikası:** Xcode › Settings › Accounts › Manage Certificates
   üzerinden oluşturulur. Kontrol:
   `security find-identity -v -p codesigning | grep 'Developer ID Application:'`.
2. **Notarization profili:**
   ```sh
   xcrun notarytool store-credentials Crenel-Notary --apple-id <apple id> --team-id <Team ID>
   xcrun notarytool history --keychain-profile Crenel-Notary
   ```
   Profil adı `CRENEL_NOTARY_PROFILE` ortam değişkeniyle değiştirilebilir.
3. **Sparkle EdDSA anahtarı:** Login Keychain'de `https://sparkle-project.org` servisi,
   `gad.Crenel` hesabı altında tutulur (`SUPublicEDKey`:
   `D+TpR15F20jV5kLgiS2GKnKEItB6icPnz7WbIm8Nu9M=`). Özel anahtar yedeği güvenli şifre
   yöneticisinde saklanmalıdır; kaybolursa mevcut kurulumlar yeni güncellemeyi doğrulayamaz.
4. **GitHub CLI (`gh`):** `--publish` için `gh auth status` oturumu açık olmalıdır.
5. **Web sitesi yeniden dağıtımı (isteğe bağlı):** `CRENEL_DOKPLOY_URL`,
   `CRENEL_DOKPLOY_API_KEY` ve `CRENEL_DOKPLOY_APP_ID` ortam değişkenleriyle ya da
   `~/.config/crenel/release.env` yerel dosyasıyla verilir (`CRENEL_RELEASE_ENV` ile yolu
   değiştirilebilir).

## Canlı yayın hattı (`macos/Scripts/release-candidate.sh`)

```sh
# Yerel imzasız DMG (hızlı görsel kontrol, dağıtım için değil)
macos/Scripts/release-candidate.sh <sürüm> --unsigned

# İmzalı + notarized release candidate ve yerel appcast
macos/Scripts/release-candidate.sh <sürüm>

# Tam yayın: GitHub Release + gh-pages appcast + eski DMG temizliği + Dokploy redeploy
macos/Scripts/release-candidate.sh <sürüm> --publish
```

Adımlar:

1. **Ön kontroller:** `xcodegen`, tam git geçmişi (`--is-shallow-repository` reddi),
   Developer ID kimliği ve Team ID çıkarımı, `notarytool` profili, Sparkle EdDSA anahtarı,
   `xcodegen generate` sonrası temiz çalışma ağacı (`--publish`), `docs/releases/<sürüm>.md`
   sürüm notları.
2. **Test ve arşiv:** `xcodebuild test` (`CODE_SIGNING_ALLOWED=NO`), geçici
   `ExportOptions.plist` üretimi (Team ID dinamik yazılır; `macos/QA/ExportOptions.plist`
   şablondur), `xcodebuild archive` (Developer ID + `--timestamp`), `xcodebuild -exportArchive`,
   `Sparkle.framework` ve Hardened Runtime doğrulaması.
3. **Uygulama notarization:** Uygulama `.zip` ile notarize edilir, DMG'ye girmeden önce
   `stapler staple` ve `spctl --assess` ile doğrulanır.
4. **DMG üretimi ve notarization:** `background.swift` arka planı çizer, `dmgbuild 2.0.0`
   DMG'yi üretir; DMG imzalanır, notarize edilir, damgalanır ve damgalama sonrası SHA-256
   özeti alınır.
5. **Appcast:** Sparkle `generate_appcast` (SHA-256 doğrulamalı 2.10.1 araç seti) yalnızca
   en yeni sürümü ve gömülü sürüm notlarını içeren `appcast.xml` dosyasını üretir.
6. **Yayın (`--publish`):**
   - Taslak GitHub Release açılır; `Crenel-<sürüm>.dmg`, `.sha256` ve sabit `Crenel.dmg`
     yüklenip yayınlanır (yarıda kalırsa güvenli şekilde devam ettirilebilir).
   - `appcast.xml` ve `.nojekyll`, `gh-pages` dalına itilir.
   - Önceki sürümlerin eski DMG dosyaları GitHub Releases'tan temizlenir (sürüm notları
     kalır).
   - Dokploy API ile web sitesi yeniden dağıtılır ve ana sayfada yeni sürüm görünene dek
     beklenir.

## Yayın sonrası doğrulama

```sh
python3 macos/Scripts/release-availability-test.py <sürüm>
```

Bu betik sürüm etiketindeki `Crenel-<sürüm>.dmg`, `.sha256`, `Crenel.dmg` dosyalarını,
`/releases/latest` yönlendirmesini, `/releases/latest/download/Crenel.dmg` HTTP 200
yanıtını ve `appcast.xml` içindeki EdDSA imzalı kaydı salt-okunur olarak doğrular.

## Teknik notlar

- **Sparkle 2.10.1:** `Info.plist` anahtarları `SUFeedURL`, `SUPublicEDKey`,
  `SUEnableAutomaticChecks = true`, `SUAutomaticallyUpdate = false` (indirmeyi özel sürücü
  yönetir), `SUVerifyUpdateBeforeExtraction = true`. `CFBundleVersion` her yayında
  `git rev-list --count HEAD` ile monoton artar.
- **DMG (`dmgbuild==2.0.0`):** `.DS_Store` doğrudan yazıldığı için Finder/AppleScript
  gerektirmez ve başsız ortamda çalışır. `background.swift` 1100 pt yüksekliğinde arka plan
  ve etiket altı açık zemin çizerek macOS 26/27 açık ve koyu modlarında okunurluğu korur.
- **Sürüm notları:** `docs/releases/<sürüm>.md` hem Sparkle appcast'ine hem `website/`
  içindeki `/releases` sayfasına kaynaklık eder.
