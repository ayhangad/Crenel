# Geliştirme, test ve yayın

Bu belge Crenel'i derlemeyi, test etmeyi ve yayınlamayı anlatır. Ürün kapsamı için
[`PRODUCT.md`](PRODUCT.md), katman sınırları için [`../ARCHITECTURE.md`](../ARCHITECTURE.md),
tasarım dili için [`DESIGN.md`](DESIGN.md) okunur.

CI yoktur. Bütün testler yerelde çalıştırılır. Yayın yalnızca proje sahibinin onayıyla yapılır.

## Depo yapısı

| Klasör | İçerik |
| --- | --- |
| `macos/` | Mac uygulaması: `project.yml`, kaynak (`Crenel/`), testler, betikler, QA araçları |
| `docs/` | Ürün, tasarım ve geliştirme belgeleri, sürüm notları (`releases/`), medya |
| `website/` | Astro web sitesi (crenel.ayhan.fyi) |
| `promo/` | Remotion tanıtım videosu ve görselleri |

## Gereksinimler

- macOS 26+
- Güncel Xcode
- Metal Toolchain (SwiftUI shader'ları için): `xcodebuild -downloadComponent MetalToolchain`
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.45.4+: `brew install xcodegen`

## Projeyi üretme ve imza

```sh
cp macos/Config/Signing.local.xcconfig.example macos/Config/Signing.local.xcconfig
# DEVELOPMENT_TEAM değerini kendi takım kimliğinizle değiştirin
cd macos
xcodegen generate
```

- `macos/project.yml` Xcode projesinin tek kaynağıdır. `project.pbxproj` elle düzenlenmez;
  `project.yml` değişince `macos/` içinde `xcodegen generate` çalıştırılır.
- `Signing.local.xcconfig` git'e girmez. Takım kimliği depoya yazılmaz.
- Debug yapılandırması `gad.Crenel.dev` ("Crenel Dev") kimliğiyle derlenir. Ayrı TCC izni,
  ayrı `UserDefaults`, ayrı `Application Support/Crenel Dev` klasörü ve ayrı Keychain ön eki
  kullanır. Böylece geliştirme koşuları yayın sürümünün izinlerini bozmaz.
- Release kimliği `gad.Crenel`. Hardened Runtime açıktır. App Sandbox kapalıdır; dağıtım
  Developer ID ile doğrudan yapılır, Mac App Store yoktur.

## Build ve test

Depo kökünden:

```sh
xcodebuild \
  -project macos/Crenel.xcodeproj \
  -scheme Crenel \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  build test
```

Beklenti: bütün birim testleri geçer, yalnızca opt-in donanım testleri atlanır.

Arayüz görüntülerini almak için `touch /tmp/CrenelExportUIAudit` çalıştırıp testleri koşun.
Görüntüler `artifacts/ui-audit/` altına yazılır. Arayüz değişikliklerinde ilgili galeri
testleri (`*GalleryTests`) güncellenir.

### Opt-in testler ve betikler

`macos/` içinden çalıştırılır:

| Komut | Ne yapar |
| --- | --- |
| `Scripts/audio-integration-tests.sh` | Gerçek mikrofon ve sistem sesi yakalama testleri. `/tmp` işaretini her çıkışta kaldırır. |
| `Scripts/recovery-matrix-tests.sh` | Disk, kurtarma, kuyruk, yeniden deneme, cihaz kesintisi, drift ve canary testlerini tek koşuda toplar. Çıktı `artifacts/qa/recovery-<UTC>/`. |
| `Scripts/privacy-canary-audit.sh --help` | Kayıt çıktılarında 997 Hz ton, en kısa süre ve yasaklı transkript cümlesini denetler. JSON ve Markdown rapor üretir. |
| `Scripts/session-acceptance-collect.sh --help` | Gerçek Zoom/Meet koşularından sonra `meeting-session` OSLog kayıtlarını toplar ve `ready/confirmed → ended/confirmed` zincirini doğrular. |
| `Scripts/privacy-canary-audit-tests.sh`, `Scripts/session-acceptance-audit-tests.sh`, `Scripts/release-candidate-tests.zsh` | Denetim araçlarının ve yayın betiğinin kendi testleri. |

### Çevrimdışı tekrar araçları

`macos/QA/` altında izin ve donanım gerektirmeyen iki tekrar aracı vardır:

- `RecordingPauseReplay.mm`: gerçek ses geri çağrısını duraklatma senaryolarıyla çalıştırır.
  Derleme komutu dosyanın ilk satırlarındadır.
- `MeetDetectionReplay.swift`: Meet algılamasını tarayıcı, takvim ve ses cihazı açmadan
  çalıştırır.

  ```sh
  cd macos
  out=$(mktemp -d)
  xcrun swiftc -O Crenel/Domain/{Meeting,MeetingSession,MeetingLifecyclePrompt}.swift \
    Crenel/Services/Meeting/{AudioProcessMonitor,MeetingClientAdapter,MeetingSessionCoordinator}.swift \
    QA/MeetDetectionReplay.swift -o "$out/replay"
  "$out/replay"
  ```

## Gerçek cihaz kabulü

Otomatik testler izin, takvim hesabı, gerçek toplantı ve notarization kanıtının yerine
geçmez. Kayıt, algılama veya yayın davranışını değiştiren işlerden sonra ilgili kabul elle
yapılır. Gerçek kişi ve toplantı verisi kullanılmaz; her koşu için yeni, anlamsız bir test
cümlesi ve 997 Hz ton kullanılır.

### Kanıt klasörü

Her koşu `macos/QA/Evidence/<YYYY-AA-GG>/<vaka>/` altında saklanır. Bu klasör `.gitignore` içinde değildir; kanıtı commit etmeden önce gerçek veri olmadığını kontrol edin:

- `result.md`: vaka, `PASS | FAIL | BLOCKED`, tarih, cihaz, macOS, commit, istemci ve Crenel sürümü.
- `timeline.md`: katılma, kayıt başlangıcı, mute/unmute, cihaz değişimi, kapanış, işleme sonucu.
  Her satırda beklenen ve gözlenen.
- `metadata-redacted.json`: olay zamanları ve kaynakları. İçerik ve anahtar yok.
- `checksums.txt`: M4A, transkript ve Markdown için `shasum -a 256`.
- Denetim araçlarının JSON/Markdown çıktıları, gerekirse karartılmış ekran görüntüsü.

### Kabul listesi

| Alan | Ne denenir |
| --- | --- |
| Algılama | Zoom ve Meet: erken/geç katılım, takvimsiz görüşme, 60 sn sessizlik, kapanış sonrası açık kalan istemci, art arda ikinci çağrı, Erişilebilirlik izni kapalı. Her biri beş kez. Dolaylı bitiş sinyali yalnızca onay ister. |
| Uzun kayıt | 65+ dk görüşme; arada mute/unmute ve bir cihaz değişimi. Final M4A okunur, süre farkı en çok 2 sn, drift düzeltilmiş, clipping yok. Yeniden açılışta toplantı, transkript ve oynatma çalışır. |
| Gizlilik | Crenel'de mikrofon kapalıyken söylenen cümle ham mikrofon, final ses ve transkriptte yoktur. Toplantı dışı 997 Hz ton Zoom kaydında yoktur. Kontrol `privacy-canary-audit.sh` ile yapılır. |
| Kurtarma | Ağ kesintisi, 401, 429/5xx, düşük disk (yalnız test birimiyle), kayıt ve yükleme sırasında `kill -9`, uyku/kilit, USB/Bluetooth mikrofon çıkarma, Zoom yeniden başlatma. Ses kaybolmaz, iş aynı idempotency anahtarıyla sürer. |
| Kurulum | Temiz macOS hesabında ilk açılıştan ilk başarılı transkripte kadar. Fiziksel notch, notch'suz harici ekran, çoklu ekran, tam ekran, açık/koyu, Reduce Motion, Increase Contrast. |

Sistem diskini doldurmayın. Disk hatası önce birim testlerle, fiziksel koşu yalnızca
silinebilir bir test biriminde denenir.

## Yayın

Yayın imzalı DMG ve Sparkle 2 otomatik güncellemesiyle yapılır.

| Konu | Çözüm |
| --- | --- |
| İmza | Developer ID Application + Apple notarization |
| Güncelleme | Sparkle 2.10.1 (SPM). Appcast: `https://ayhangad.github.io/Crenel/appcast.xml` (`gh-pages`) |
| Dosyalar | GitHub Releases: `Crenel-<sürüm>.dmg`, `.sha256` ve sabit `Crenel.dmg` |
| Güncelleme davranışı | `SparkleAppUpdater` arka planda indirir, notch'ta ilerleme ve "Update ready · Restart" gösterir. Kayıt sürerken yeniden başlatmaz. |
| Applications'a taşıma | Release sürümü `/Applications` dışından açılırsa taşımayı önerir. DMG'den çalışan uygulama güncellenemez. |
| DMG | `macos/Scripts/dmg/background.swift` + `settings.py`, `dmgbuild==2.0.0` |
| Sürüm notları | `docs/releases/<sürüm>.md`. Hem appcast'e hem sitedeki `/releases` sayfasına girer. |

### Yayın makinesi kurulumu (bir kez)

1. Developer ID Application sertifikası (Xcode › Settings › Accounts). Kontrol:
   `security find-identity -v -p codesigning | grep 'Developer ID Application:'`
2. Notarization profili:
   `xcrun notarytool store-credentials Crenel-Notary --apple-id <apple id> --team-id <Team ID>`.
   Profil adı `CRENEL_NOTARY_PROFILE` ile değiştirilebilir.
3. Sparkle EdDSA anahtarı login Keychain'de (`https://sparkle-project.org` servisi, `gad.Crenel`
   hesabı). Özel anahtarın yedeği şifre yöneticisinde durur. Kaybolursa mevcut kurulumlar
   yeni güncellemeyi doğrulayamaz.
4. `gh auth status` açık olmalı.
5. Site yeniden dağıtımı için `CRENEL_DOKPLOY_URL`, `CRENEL_DOKPLOY_API_KEY`,
   `CRENEL_DOKPLOY_APP_ID` ortam değişkenleri ya da `~/.config/crenel/release.env`
   (yol `CRENEL_RELEASE_ENV` ile değişir). Bu değerler depoya yazılmaz.

### Yayın hattı

```sh
macos/Scripts/release-candidate.sh <sürüm> --unsigned   # imzasız yerel DMG, yalnız görsel kontrol
macos/Scripts/release-candidate.sh <sürüm>              # imzalı, notarize edilmiş aday + yerel appcast
macos/Scripts/release-candidate.sh <sürüm> --publish    # GitHub Release + appcast + Dokploy
```

Betik sırasıyla şunları yapar:

1. Ön kontroller: `xcodegen`, tam git geçmişi, Developer ID kimliği, notary profili, EdDSA
   anahtarı, `--publish` için temiz çalışma ağacı ve `docs/releases/<sürüm>.md`.
2. `xcodebuild test`, archive ve export. `ExportOptions.plist` geçici üretilir, Team ID
   dinamik yazılır (`macos/QA/ExportOptions.plist` şablondur). `CFBundleVersion`
   `git rev-list --count HEAD` ile artar.
3. Uygulama notarize edilir, staple ve `spctl --assess` ile doğrulanır.
4. DMG üretilir, imzalanır, notarize edilir, damgalanır, SHA-256 alınır.
5. Sparkle `generate_appcast` yalnız en yeni sürümü içeren `appcast.xml` üretir.
6. `--publish`: GitHub Release yayınlanır, appcast `gh-pages`'e itilir, eski DMG'ler
   silinir (notlar kalır), Dokploy ile site yeniden dağıtılır.

Yayın sonrası salt okunur kontrol:

```sh
python3 macos/Scripts/release-availability-test.py <sürüm>
```

Dosyaları, `/releases/latest` yönlendirmesini, `Crenel.dmg` indirmesini ve appcast'teki
imzalı kaydı doğrular.

Yayın sırası: sürüm notunu yaz, testleri yerelde koştur, imzalı adayı üret ve dene,
onay al, sonra `--publish`.

## Web sitesi

```sh
cd website
npm install
npm run dev      # yerel geliştirme
npm run build    # üretim derlemesi
```

Site crenel.ayhan.fyi adresinde, Dokploy (host.gad.works) üzerinde çalışır. `main`'e her
push otomatik dağıtılır. Sürüm zaman çizelgesi `docs/releases` dosyalarından üretilir.
Testler: `npm test`. Pocket sayfalarını yerelde görmek için `npm run preview:pocket`. Ayrıntı: [`../website/README.md`](../website/README.md).

## Tanıtım videosu

X için hazırlanan sessiz tasarım döngüsünü `promo/` içinde Node 24 ve FFmpeg ile üret.

```sh
npm ci
npm run render:loop       # out/crenel-redesign.mp4
npm run render:blueprint  # out/crenel-blueprint.mp4
```

`src/DesignLoop.tsx`, 1.8.1 sürümündeki `website/public/media/panel-today.webp` ile yeni Mac galerisindeki `next/today.png` üst şeridini ve `today/o-today.png` takvimini kullanır. Açık çentiğin görselleri `public/loop/`, kompakt hali `public/redesign/c-meeting-later.webp` altındadır. İmleç ve sürüm seçici videoya aittir. Çentik kapalıyken ilk sürüme dönülür.

Studio'da önizlemek için `DesignLoop` kompozisyonunu aç. `src/DesignLoop.tsx` içinde `tabsAt`, `cardAt`, `todayAt` ve `upcomingAt` her bölümün başlangıç karesini belirler. Sekmeler ve kart değişirken alttaki takvim sabit kalır. Davet ve sonraki günler ayrı adımlarda güncellenir.

`src/LoopElements.tsx` sekmeleri ve `TodaySurface.swift` içindeki kompakt `DriveDial` ölçüleriyle yeni kadranı çizer. Uygulama, toplantıya en fazla 60 dakika kaldığında bu kadranı gösterir. Videoda `meetingMinutes` değeri 33'tür. İki kadran, zaman cetvelindeki 13.57 işareti ve kapalı çentik bu değeri paylaşır. Rakamların segmentleri `src/design/hud.tsx` dosyasından gelir. `src/LoopAgenda.tsx` etkinlik başlığı, saat ve konum için ayrı geçişler kullanır.

`scripts/render-loop.sh`, hareket bulanıklığı için `DesignLoopShutter` kompozisyonundan kare başına dört örnek alır. FFmpeg bu örnekleri harmanladıktan sonra 1320 × 1500 çözünürlükte, 60 fps hızında 9,5 saniyelik sessiz MP4 üretir.

`src/Blueprint.tsx` aynı görselleri altı katman halinde ayırır. Ölçü çizgileri çentiğin nokta cinsinden boyutlarını izler. Çıktı 1200 × 1200, 60 fps ve 350 karedir.

Masaüstü döngüsü için `promo/` içinde [storyboard-animation](https://github.com/moguzbulbul/storyboard-animation/tree/35bbaa64f59e5809326998386d0b0b8fecdf6480) paketinin dizinini `SKILL_DIR` olarak ayarla. Python 3 ortamında paketin `requirements.txt` bağımlılıklarını yükle. Araçlar mevcut dosyaların üzerine yazmaz. Her çalıştırmada yeni çıktı adları seç.

```sh
mkdir -p out
python3 "$SKILL_DIR/scripts/motion.py" scripts/storyboard_scene.py out/crenel-storyboard.mp4 --seconds 6 --width 1600 --height 1200 --fps 60 --crf 15
python3 "$SKILL_DIR/scripts/audit.py" out/crenel-storyboard.mp4 out/storyboard-proof.jpg --times 0 1.2 2.05 2.18 2.4 3.34 4.5 5.8 6
```

Ayrı 34 saniyelik sürüm videosu için Node 24, FFmpeg ve Playwright Chromium kullanılır. İşlemler depo kökünden başlar.

```sh
(cd website && npm ci && npx playwright install chromium)
cd promo
npm ci
npm run render:update   # out/crenel-redesigned.mp4 ve out/crenel-redesigned.png
```

Remotion Studio’da düzenlemek için ilk çalıştırmada `npm run prepare:update`, ardından `npm run studio` çalıştır ve `CrenelUpdate` kompozisyonunu seç. Sahne geçişleri `src/update/timing.ts`, başlıklar ve masaüstü `Film.tsx`, çentik içeriği `Panel.tsx` içindedir. Film 30 fps, 1920 × 1080 ve 34 saniyedir. FFmpeg proje müziğini son aşamada ekler.

`promo/public/redesign/` altında Mac uygulamasının örnek verilerle alınmış ekranları bulunur. Bunlar `macos/artifacts/ui-audit/` içindeki `next`, `notch-shell` ve `desktop` galerilerinden aynı adla kayıpsız WebP’ye çevrilmiştir. Filmdeki bazı örnek metinler ve sayaçlar ayrıca canlandırılır. Önceki arayüz için özgün `TodayPanel`, `MeetingEars` ve `desktop-today.png` kullanılır.

`prepare:update`, sitenin duvar kâğıdını ve kayıt panelini, `crenel-next.html` içindeki sayacı ve sitenin WebGL ışıklarını `promo/public/update/` altına hazırlar. Bu klasör yeniden üretilebilir. Eski tanıtım filmi, GIF ve poster için `npm run render` kullanılabilir. README'deki görseller `docs/media/` altındadır.
