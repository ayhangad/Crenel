# Crenel mimarisi

Bu belge Crenel macOS uygulamasının bugünkü yapısını ve uygulama sınırlarını anlatır.
Ürün kapsamı `docs/PRODUCT.md`, görsel yön `docs/design/MAC-DIRECTION.md`, tasarım
sistemi `docs/DESIGN.md`, build ve yayın adımları `docs/DEVELOPMENT.md` içindedir.
Yapılacak işler `docs/ROADMAP.md` içindedir.

iPhone uygulaması Crenel Pocket ayrı ve kapalı kaynak bir projedir; bu repoda kodu yoktur.

## Temel kararlar

- Uygulama macOS 26 ve üstünde çalışır. Swift ve SwiftUI, gerektiğinde AppKit ve Objective-C++.
- Notch ve masaüstü penceresi iki ayrı, tek başına kullanılabilen yüzeydir. İkisi aynı `AppState` ve servisleri paylaşır; biri diğerine bağımlı değildir.
- `LSUIElement` agent uygulamasıdır. Masaüstü penceresi açıkken activation policy `regular`,
  kapanınca `accessory` olur.
- App Sandbox kapalıdır. Dağıtım Developer ID imzalı, notarize edilmiş DMG ve Sparkle ile
  yapılır. Mac App Store hedeflenmez: sandbox dikte tetiğini, metin yazmayı, Claude Code /
  Codex süreçlerini, fn ayarını ve Sparkle'ı bozar.
- Hesap, sunucu ve analytics yoktur. Veri Mac'te kalır. Bulut servisine yalnız kullanıcının
  seçtiği sağlayıcıya, seçtiği iş için veri gider.
- Dış paketler Sparkle ve WhisperKit'tir (SpeakerKit aynı paketten gelir). Sürümleri
  `macos/project.yml` içinde sabittir.

## Proje üretimi ve kimlikler

- Xcode projesinin tek kaynağı `macos/project.yml` dosyasıdır. `project.pbxproj` elle
  düzenlenmez; değişiklikten sonra `macos/` içinde `xcodegen generate` çalıştırılır.
- Release kimliği `gad.Crenel`, Debug kimliği `gad.Crenel.dev` ("Crenel Dev").
  Apple Development ve Developer ID imzaları farklı designated requirement ürettiği için
  ayrı kimlik, yayın sürümünün TCC izinlerini korur. Debug ayrı `UserDefaults`, ayrı
  `Application Support/Crenel Dev` klasörü (`AppStorageLayout.defaultFolderName`) ve ayrı
  `gad.Crenel.dev.*` Keychain ön eki kullanır. `LegacyIdentityMigration` Debug'da atlanır.
- Hardened Runtime açıktır. Mikrofon için audio-input, EventKit için
  `com.apple.security.personal-information.calendars` entitlement'ı gerekir; yokken takvim
  izni penceresi hiç çıkmadan reddedilir.
- `crenel://meeting/<UUID>` URL şeması `AppDelegate.application(_:open:)` ile toplantıyı açar.
- Geliştirme dili İngilizcedir. Arayüz metinleri kodda İngilizce yazılır, diğer diller String
  Catalog ile gelir. Tarih ve sayı biçimleri `AppLanguage.locale` kullanır. Kullanıcı girdisini
  tanıyan kod (görev ayrıştırıcı, dikte komutları, özet kalıpları) Türkçe ve İngilizce tanır.

## Katmanlar

```text
macos/Crenel/
  App/              AppDelegate, AppState ve koordinatörler
                    (SetupCoordinator, PermissionGuide, TaskCoordinator, DictationCoordinator,
                    DeletionCoordinator)
  Domain/           Saf modeller ve durum makineleri: Meeting, MeetingSession,
                    MeetingFlowState, RecordingTimeline, Transcript, Tasks/, Dictation/, Agent/
  Features/
    Notch/          Notch motoru (Engine/), kapalı ve açık yüzeyler, kayıt ve işleme
    Desktop/        Masaüstü penceresi sayfaları
    Meetings/       Toplantı listesi ve detay bölümleri
    Tasks/          Görev satırı, hızlı giriş, düzenleme kartı
    Agent/          Sohbet modeli ve görünümleri
    Setup/          Notch'taki ilk kurulum
    Settings/       Ayarlar sayfaları
    Design/System/  Hud tasarım sistemi bileşenleri
    Shared/         CrenelActions
  Services/         Audio, Calendar, Dictation, Meeting, Transcription, Summary, Agent, Library,
                    Update, System, Install
  Infrastructure/   Persistence (dosya repository'leri, Reminders), Security (Keychain),
                    Logging
macos/CrenelTests/  Birim ve sentetik ekran testleri
macos/Scripts/      Test, denetim ve yayın betikleri
macos/Tools/        Gizlilik ve oturum denetim araçları
macos/QA/           Replay araçları ve export ayarları
```

Klasör ihtiyaç olunca açılır; boş katman oluşturulmaz.

## Bağımlılık kuralları

- View'lar dosya sistemi, EventKit, Core Audio, Keychain veya ağ çağırmaz.
- Aksiyonlar view init'ine closure olarak geçmez; kökte `.environment(\.crenelActions, …)`
  ile verilir.
- Domain katmanı AppKit'ten ve ağ istemcilerinden bağımsızdır.
- UI durumu `AppState` üzerinden gözlenir; iş servislerde yapılır. Yüksek frekanslı kayıt ve
  dikte telemetrisi ayrı `AppState.LiveTelemetry` (`@Observable`) nesnesindedir.
- Uzun işler iptal edilebilir `async` operasyonlardır.
- Sağlayıcı response modelleri servis sınırından çıkmaz; hatalar normalize kodlara çevrilir.
- API anahtarları yalnız Keychain'de, `ThisDeviceOnly` sınıfında durur.
- Algılama belirsizliği UI'da kesin duruma yükseltilmez.

## Notch

`Features/Notch/Engine/CrenelNotchController` ekranın üst ortasında kenarlıksız,
etkinleşmeyen tek bir `CrenelNotchPanel` açar (`.statusBar` seviyesi, tüm Space'ler).
`CrenelNotchRootView` tek bir `CrenelNotchShape` çizer: üstte dışa kıvrılan, altta yuvarlak,
iki yarıçap da animasyonlu. Şekil o anki içeriğin boyutunu alır ve yay animasyonuyla büyür
ya da küçülür; kompakt ile açık hal arasındaki geçiş notch'un biçim değiştirmesi gibi okunur.
API: `expand(on:)`, `compact(on:)`, `hide()`, `isHovering`.

- Fare yalnız görünen şeklin içinde alınır. Hover bölgesi şekil ve kamera yuvasıdır;
  notch'suz ekranda üst ortada 200 pt.
- Kompakt içerik `NotchFlankLayout` ile kamera yuvasının iki yanına eşit genişlikte yerleşir.
  Söylenecek bir şey yoksa şekil donanım notch'u boyutundadır.
- Açık panel 496 pt hedef genişlik, 24 pt alt yarıçap kullanır. İstem, dikte ve sonuç
  şeritleri 440 pt'dir. `NotchPanelLayout` ekrana sığmak için genişliği ve kaydırma alanını
  sınırlar.
- Kamera bandında arama, sabitleme, pencereye taşıma ve daraltma vardır. Alt sırada Today,
  Meetings ve Tasks sekmeleri durur. Eski enum adlarında `.meetings` Today'e, `.recordings`
  Meetings'e karşılık gelir.
- Notch'tan masaüstüne geçişte toplantı kimliği ve Notes / Transcript / Details seçimi taşınır.
- Kayıt iptali, silme ve işlemeyi durdurma onayı notch içindeki `CancelConfirmationSurface`
  satırıdır. Etkinleşmeyen panelde SwiftUI `alert` güvenilir çalışmaz.
- Kayıt sırasında kapalı notch'un sağ kulağında `NotchScreenshotButton` görünür. Paneli açan
  dokunuş katmanı düğme çerçevelerini `NotchEarTapShape` (even-odd) ile dışarıda bırakır.

Kapalı notch önceliği (`NotchStatusResolver.compactStatus`, `NotchClosedState`):
dikte > toplantı akışı (kayıt, işleme, tamamlandı, hata, hatırlatma) > yakın ya da süren
takvim öğesi > üzerinde çalışılan görev > sakin takvim öğesi > açık görev sayısı > boş.

Hazır notun şeridi `AppState.foldResult()` ile `.readyQuiet` kulağına iner ve not açılana kadar
kalır; sakin takvim öğesinin ve görevin önünde, yaklaşan etkinliğin arkasındadır.

Video izlerken `NotchClosedResolver` bekleyebilen durumları `.tucked` yapar. `VideoWatchMonitor`
ayar açıkken 2 saniyede bir macOS'un ekranı açık tutan uygulama listesine (IOKit power
assertions) bakar; izin gerekmez, sayfa ya da pencere içeriği okunmaz. Yalnız öndeki uygulamanın
kaydı sayılır, görüşme ve ekran paylaşımı kayıtları `VideoWatchPolicy` ile elenir.

Takvim geri sayımı `NotchAgendaStatus.resolve` ile 12 saatlik ufukta hesaplanır. Süren öğe
varken sıradaki öğe başlamadan 10 dk önce devralır; çakışan süren öğelerden en son başlayan
gösterilir.

Performans:
- Sekmeler bir kez kurulur ve panel açık kaldıkça bellekte tutulur (`PanelTabVisibility`).
  Seçili olmayan sekme yüksekliksiz, görünmez ve tıklanamaz olur. Diğer sekmeler açılıştan
  1.1 sn sonra kurulur.
- Gizli sekmedeki döngüler ve kısayollar `HudVisibility` ile durur. Seçili sekme ayrı
  `PanelNavigation` (`@Observable`) nesnesindedir; sekme değişimi yalnız bandı ve kabı çizer.
- Debug build'de `gad.Crenel.debug.tabCycle` dağıtık bildirimi sekmeleri sırayla değiştirir
  ve her geçişi signpost olarak işaretler.

- `NotchRoute.task` ve `.deleteMeeting` sekmelerin üstündeki sayfalardır; `MeetingBriefState.tool`
  toplantı içindeki araç sayfasını tutar. Paylaşılan görünümler notch'ta olduklarını `hudRelief`
  ile anlar. `.holdsNotchOpen` kaydedilmemiş değişikliği `CrenelActions.holdNotchOpen` ile bildirir,
  `NotchHoverController` bu sürede paneli kapatmaz.
- Açık panelden çıkan menü ayrı penceredir ve panelin dışına taşar. `CrenelNotchMenuHold` menü
  açıkken ve kapandıktan sonraki 2 saniyede paneli açık tutar.
- `NotchScroller` sayfaların kaldığı yeri tutar. Transkriptin satırları tembel kurulduğu için yer,
  piksel yerine satır kimliğiyle saklanır. `TranscriptReading.swift` arama, konuşulan satır ve hız
  mantığını notch ile masaüstü için ortak tutar. Liste, önceki konuşulan satır hâlâ görünüyorsa
  sesi izler (`TranscriptFollow.moves`).
- `MeetingPreparation` tekrar eden toplantının önceki kaydını bulur. `AppDelegate.offerLastTime`
  her takvim yenilemesinde bakar ve etkinlik başına bir kez `last.time` bildirimi gösterir.

## Masaüstü penceresi

- Açılışta yalnız notch başlar; pencere kendiliğinden geri yüklenmez.
- `DesktopWindowController` kullanıcı aksiyonuyla tek, yeniden kullanılan bir NSWindow açar.
  1060 × 746 pt açılır, en az 1030 × 680 pt'dir. 232 pt kenar çubuğu gizlenebilir.
- Sayfalar Today, Meetings, Tasks, Dictation ve Settings'tir. Settings kendi bölüm çubuğuyla
  sayfa alanında açılır, seçili bölüm `DesktopNavigation.settingsCategory`'dedir. Ayrı bir
  Settings scene'i ya da sheet'i yoktur. Arama ve görev kartı açık sayfanın üstünde sheet'tir.
- Her sheet'in içeriği `closesOnClickOutside` alır: arkadaki pencereye tıklanınca kapanır ve
  uygulamanın kapanmasını engellemez.
- Pencere koyu temayla başlar; açık tema `driveLight` tercihidir. Notch ve toplantı
  göstergesi her zaman koyudur.
- `DesktopWindowHost` ve `AgentWindowHost` pencere kapanınca içeriği unmount eder;
  zamanlayıcılar ve mikrofon seviye testi durur. Pencereyi kapatmak kaydı ve işlemeyi
  durdurmaz. Ses oynatma detaydan çıkınca ya da pencere kapanınca duraklar.
- `DriveAgenda`, `DriveDial`, `LiveRecordingSurface`, `DriveTaskList` ve `TaskRowView` notch
  ile masaüstünde aynı veriyi kullanır.

## Kurulum ve izinler

`SetupCoordinator` izinleri tek modelde okur (`SetupCapability`): takvim, hatırlatıcılar,
mikrofon, bildirimler, sistem sesi, erişilebilirlik, girdi izleme.

- `request` hiç sorulmamış izinde sistem penceresini, reddedilmiş izinde ilgili Sistem
  Ayarları bölmesini açar. `requestAll` pencereleri sırayla gösterir.
- Sistem Ayarları'ndan dönüşte izin kısa süreli yoklamayla yakalanır. `onGranted` izni
  özelliğe bağlar: takvim `MeetingMonitor.requestAccess`, hatırlatıcılar
  `TaskCoordinator.activate(preferReminders: true)`.
- `EKEventStore.authorizationStatus(for:)` süreç boyunca eski değeri tutabildiği için bütün
  okumalar `EventKitAccess.status(for:)` üzerinden yapılır. EventKit store'ları erişimi ilk
  gördükleri anda yeniden kurulur.
- Sistem sesi izni için preflight API yoktur. UI durumu `verificationRequired` olarak taşır.
  "Allow" aksiyonu tap içeren geçici aggregate device'ı kısa süre çalıştırır; TCC istemi o
  anda oluşur, probe dosyası hemen silinir. Ret sonrası `Privacy_AudioCapture` paneli açılır.
- macOS eski kararı tutarsa Ayarlar'dan kontrollü yeniden başlatma yapılır
  (`ApplicationRelauncher`); yardımcı süreç aynı bundle yolunu yeni instance olarak açar.
- `PermissionGuide` tek bir izni gerektiği anda ister. macOS sorabiliyorsa notch küçülür ve
  sistem penceresi çıkar. Soramıyorsa notch nedenini gösterir (`AccessSurface`), Sistem
  Ayarları'nı açar ve izni yoklar. Yeni istek eskisinin yerini alır, eskisi "hayır" döner.
- İlk kurulum `SetupModel` ve `SetupSurface` ile notch'ta çalışır. Model dışarıya yalnız
  `SetupModel.Actions` closure'larıyla erişir. Hesap eklenmesi beklenirken takvim 2 saniyede
  bir okunur, en çok 10 dakika sürer.
- Bitmeyen adımlar (`SetupPart`) `crenel.setupLeft` anahtarıyla saklanır ve `AppState.setupLeft`
  üzerinden Today'de gösterilir. `AppDelegate.dropFinishedSetupParts` izni sonradan verilenleri
  listeden çıkarır.
- Kurulum sahneleri üç katmandır: `SetupPicture` verilen andaki şekilleri hesaplayan değer
  tipidir, `SetupWords` yazıları bir `Canvas`'a çizer, `SetupStage.metal` içindeki
  `crenelSetupStage` ikisini tek `layerEffect` geçişinde ışığa çevirir. Yazı katmanının renk
  kanalları mürekkeptir (yeşil: beyaz, mavi: amber, kırmızı: soluk). `SetupField` sahne
  durduğunda, notch gizliyken ve Reduce Motion açıkken kare üretmez.

## Takvim

- Tek kaynak EventKit'tir. Google ve Exchange hesapları macOS İnternet Hesapları üzerinden
  gelir. Eski Google OAuth token'ı "Delete all data" akışında `LegacyGoogleCalendarCleanup`
  ile silinir. Crenel e-posta içeriğine erişmez.
- `EventKitMeetingProvider` iptal edilmemiş ve reddedilmemiş etkinlikleri `Meeting` olarak
  döndürür: `kind` (`onlineMeeting`, `meeting`, `event`), `isAllDay`, `responseStatus`,
  `isSuggestion` (Siri önerileri), takvim adı ve rengi, `eventIdentifier`.
- Kayıt teklifi, hatırlatma ve "Join" bildirimi yalnız `isReminderCandidate` öğeler içindir.
- Sorgu son 1 saat ile sonraki 24 saati kapsar. `MeetingURLMatcher` şemasız linkleri,
  encoding'i ve bilinen Google / Outlook yönlendirmelerini çözer; yinelenen kopyalar tek
  toplantıya iner.
- Join önce bağlantıyı macOS'a iletir; başarıda hatırlatma kalkar.

## Dikte

- Tetik `CGEventTap` ile dinlenir (Input Monitoring): fn, sağ ⌥ ya da sağ ⌘; basılı tut ya da
  aç-kapa; Esc iptal.
- fn seçiliyken 🌐 sistem ayarı `SystemFnUsageSettingStore` ile HIToolbox
  `TISGetFnUsageType` / `TISUpdateFnUsageType` (çalışma anında `dlsym`) üzerinden canlı
  değiştirilir ve geri yüklenir. Fonksiyon yoksa CFPreferences'a düşer.
- Ses `AVAudioEngine` ile bellekte kalır, diske yazılmaz. `SpeechAnalyzer` ile
  `SpeechTranscriber`, yoksa `DictationTranscriber` cihazda çalışır; model `AssetInventory`
  ile indirilir. Türkçe yalnız `DictationTranscriber` ile desteklenir.
- Metin önce Accessibility ile odaktaki alana yazılır. Olmazsa pano + ⌘V kullanılır ve pano
  geri yüklenir; odakta alan yoksa metin panoda kalır. `TextInsertionService` gerçek `v` / `z`
  tuş kodlarını aktif klavye düzeninden (`UCKeyTranslate`) çözer. Şifre alanlarına yazılmaz,
  şifre yöneticilerinin gizli pano kayıtları saklanmaz. Geçmiş yalnız bellekte (son 20).
- Toplantı kaydı sürerken dikte başlarsa toplantı mikrofonu kapanır, dikte bitince açılır.
  Dikte sesi kayda girmez.
- `DictationRefiner` önce deterministik temizlik ve niyet tespiti yapar ("görev ekle …"
  görev olur), sonra seçili modelle temizler. Süre bütçesi cihazda 2.5 sn, bulutta 4 sn.
  Bütçe aşılırsa, çıktı uzun ya da alakasızsa deterministik sonuca düşülür. Komut modunda
  seçili metin veri, sözlü komut talimattır; komut başarısızsa seçili metin değişmez.

## Toplantı algılama

Takvim etkinliği yalnız planlanmış bağlamdır. `MeetingSessionCoordinator` yerel kanıt toplar:

- EventKit toplantı kimliği, URL ve zaman aralığı
- Crenel "Join" aksiyonunun açtığı URL ve ardından görülen süreç
- `AudioProcessMonitor`: Core Audio process nesnelerinin bundle ID / PID ve
  `isRunningInput` / `isRunningOutput` değerleri. Okuma hatası `nil`, boş liste `[]` taşır.
- `MeetingClientAdapter`: Zoom Workplace ve Google Meet / Chrome için Accessibility ile
  pencere, çağrı kontrolleri ve mute durumu. Ağaç derinlik ve node sınırıyla bellekte taranır.
  Başlık, URL ve kontrol metni loglanmaz, domain'e taşınmaz. Meet sekme eşleştirmesi adres
  yolunun bellekte tutulan özetini kullanır.

`MeetingSession` durumları `scheduled`, `candidate`, `ready`, `recording`, `endSuspected`,
`ended`; güven seviyeleri `unknown`, `probable`, `confirmed`. Kurallar deterministiktir ve
fixture ile test edilir. Takvim saati, sürecin açık olması ya da uzun sessizlik tek başına
`confirmed` üretmez. Algılama kaydı habersiz başlatmaz; `confirmed` başlangıç kayıt teklifini
gösterir. Diğer istemciler elle kayda düşer.

`BrowserBridgeCleanup` eski sürümlerin Chrome native-host manifestini ve socket dizinini
açılışta siler. Chrome uzantısı ve IPC köprüsü kaldırılmıştır.

## Kayıt

- İki iz yakalanır: mikrofon (`MicrophoneCaptureSource`) ve sistem sesi
  (`CoreAudioTapRecorder`, Objective-C++ realtime callback, 48 kHz AAC). Eşleşen Zoom süreci
  için yalnız o sürecin çıkışı private `CATapDescription` ile alınır. Meet dahil diğer
  kayıtlar Mac'in tüm çıkışını alır.
- Mikrofon örnekleri yazılmadan önce 48 kHz mono float PCM'e normalize edilir (24 kHz
  Bluetooth girişleri ve kayıt ortası format değişimi dahil).
- Mikrofon cihaz keşfi ana actor dışında yapılır; yalnız `.microphone` türü taranır. Tercih
  `uniqueID` olarak saklanır, `nil` sistem varsayılanıdır. Seçili cihaz yoksa varsayılana,
  o da yoksa ilk girişe düşülür ve notch bunu gösterir. Kayıt sırasında cihaz kopar ve yedek
  yoksa sistem sesi kaydı sürer, mikrofon "bağlı değil" olur.
- Sistem sesi çıkışı ya da örnekleme hızı değişirse veya yaklaşık 3 sn kare gelmezse aynı
  kapsamda en fazla iki yeniden bağlantı denenir. Parçalar kayıt sonunda ortak saate göre
  hizalanır; kayıp süre sessizlik kalır.
- `FramePulse` veri ilerlemesini izler; 3 sn veri gelmeyen kaynak için uyarı verir. Tek kaynak
  hiç veri üretmediyse sağlıklı kanal saklanır.
- Kalıcı kesinti, yazma hatası ve düşük disk alanı korumalı duruşa gider. Yarım kalan
  birleştirme parçaları Recovery altında korunur; `RecordingRecoveryService` tek izli kayıtları
  da kurtarır.
- Duraklatma oturumu değiştirmez. Ses verisi sıfırlanır, sayaç ve ekran görüntüsü zaman
  ekseni korunur. Duraklamada ekran görüntüsü kapalıdır.
- `RecordingTimeline` kullanıcı arası, mikrofon ve sistem sesi kesintilerini ayrı tutar ve
  normal bitişte `capture.json` ile `metadata.json` içine yazar.
- Ekran görüntüsü `ScreenCaptureKitScreenshotter` ile Crenel pencereleri hariç her ekranı
  PNG olarak alır (`MeetingScreenshotStore`). İzin yoksa kayıt etkilenmez.

- `start(includesSystemAudio: false)` yalnız mikrofonla başlar; `joinSystemAudio()` tap'i sonradan
  ekler ve başlangıcını zaman çizelgesine yazar. Tap açılamazsa mikrofon kaydı etkilenmez.
- Canlı transkript kaydın kopyasından beslenir: kaynaklar `LiveAudioProviding` ile tampon verir,
  tap tarafında kilitsiz halka tampon vardır. `LiveTranscription` kaynak başına bir yerel tanıyıcı
  çalıştırır. Dolu kuyruk satır kaybettirir, ses kaybettirmez. Çöken tanıyıcı en çok beş kez
  yenilenir. Satırlar `LiveTranscriptFeed` içinde bellektedir ve kayıtla birlikte silinir.

### Mikrofon kapısı

- `MeetingMicrophoneGate` durumları `open`, `closed`, `unknown`. Her kayıt `open` başlar;
  dikte basılıyken kapalıdır.
- Kullanıcının elle kapatması ya da istemcinin kesin mute sinyali `closed`, doğrulanmış
  unmute `open` üretir. Kullanıcının Crenel'de kapattığı mikrofonu otomatik sinyal açamaz.
  Okunamayan durum son tercihi korur. `isRunningInput` tek başına kapıyı açamaz.
- `closed` ve `unknown` aralıklarında PCM encode öncesi sıfırlanır; frame sayısı ve zaman
  damgası korunur. Kısa fade click'i önler.
- Kimliği belirsiz görüşme mikrofonu açamaz. Diğer katılımcıların rızası kullanıcıya aittir.

### Kayıt bitişi

- Dolaylı bitiş sinyalleri (Meet ve serbest kayıtta olası bitiş, ses sürecinin üç sorgu
  boyunca bulunamaması) yalnız onay sorar.
- Olası bitiş için art arda 5 sorguda (`quietPollsBeforeEnd`) hem görüşme arayüzü hem ses
  yok olmalıdır ve kayıt sırasında görüşme en az bir kez görülmüş ya da mikrofonu kullanmış
  olmalıdır. Chrome sesi `<bundle>.helper` süreciyle çaldığı için kayıt sırasında ses
  etkinliği ana süreç ve helper süreçlerinden birlikte okunur.
- Görüşme sürerken durdurulan kayıttan sonra oturum kimliği korunur, bu yüzden kayıt teklifi
  tekrarlanmaz. 5 sorgu boyunca kaybolan görüşmeden sonraki görüşme yeni kimlik alır.
- `RecordingStopGuard` düğmeyle gelen Stop'u ilk 1 sn'de yok sayar. Menü, uyku ve oturum
  kapanışı bu kurala girmez.
- Takvim penceresinin bitmesi, erişim hatası ve ekranın uyuması kaydı bitirmez.
- Başlangıçta doğrulanan ve kaydedilen Zoom süreci için NSWorkspace sonlandırma bildirimi
  5 sn'lik iptal edilebilir sayaç başlatır. Sayaç sonunda kayıt, oturum ve ses etkinliği
  yeniden kontrol edilir.
- Gerçek sistem uykusu ya da kullanıcı oturumunun kapanması kaydı korumalı biçimde bitirir.
- Kayıt hazırlığı ya da henüz kalıcı olmayan kayıt yalnız açık onayla iptal edilir; geçici
  parçalar silinir. İşleme iptali birleşik sesi silmez, işi tekrar denenebilir bırakır.

Akış durum makinesi:

```text
idle -> upcomingMeeting -> preparingRecording -> recording -> finalizingAudio
     -> uploading -> transcribing -> summarizing -> completed
```

Her aşama `cancelled` ya da `failed(retryable:)` durumuna geçebilir. Akış UI penceresinin
açık olmasına bağlı değildir. Today'de tek bir Record vardır; işlemedeki önceki toplantı
kuyrukta sürerken yeni kayıt başlatılabilir.

## İşleme

- Bitmiş kayıt `ProcessingQueue/queue.json` içindeki sürümlü, atomik kuyruğa kararlı bir
  idempotency anahtarıyla bir kez eklenir. Actor claim öncesi işi bellekte rezerve eder.
  Açılışta yarım `running` işler `queued` olur; bozuk kuyruk Recovery'de korunur.
- Sıra: önce `transcript.json`, sonra özet, sonra `meeting.md`, en son tamamlandı durumu.
  Force-quit sonrası aynı anahtarla güvenle yeniden işlenir. Özet hatası transkripti silmez;
  `summaryNeedsAttention` ayrı bir durumdur.
- Başarıdan sonra ayrı ham parçalar silinir, birleşik M4A kalır. "Delete audio after
  transcript" açıksa birleşik ses de silinir.

### Silme

`DeletionCoordinator` toplantıyı ya da görevi `AppState` içinde gizler, disk ve Hatırlatıcılar'a
geri alma süresi (6 sn) dolunca dokunur. Undo bu yüzden hiçbir şeyi yeniden kurmaz. Yeni bir silme
bekleyeni tamamlar, çıkış da bekleyen silmeyi bitirir. Toplantı `moveToTrash` ile Çöp Sepeti'ne
gider. Protokolde bunun varsayılan uygulaması yoktur: Swift async çağrıda deponun kendi metodu
yerine async varsayılanı seçer.

### Transkripsiyon

`MeetingTranscriptionRouter` tercihe göre seçer:

- `LocalMeetingTranscriptionService`: SpeechAnalyzer, cihazda. Dil boşsa Mac dili.
- `WhisperTranscriptionService`: WhisperKit `large-v3-v20240930_turbo`, cihazda.
  `SpeechModelStore` modeli indirir, duraklatır ve sürdürür. İşaret dosyası model bir kez
  yüklendikten sonra yazılır, yarım indirme kullanılmaz. Yüksek sessizlik ve düşük güven puanı
  birlikteyse bölüm atılır.
- `ElevenLabsTranscriptionService`: `POST /v1/speech-to-text`, `scribe_v2`, `diarize=true`,
  kelime zamanları. Multipart gövde geçici dosyaya parça parça yazılır; upload ilerlemesi
  `TranscriptionProgressBridge` ile `.uploading(progress:)` durumuna bağlanır. Anahtar ses
  yüklemeden tek kullanımlık realtime token istenerek doğrulanır.
- `DeepgramTranscriptionService`: `POST /v1/listen`, `nova-3`, `diarize`, `utterances`,
  `smart_format`. Ses doğrudan gövde olarak gider. Dil boşsa `detect_language=true`. Anahtar
  `GET /v1/auth/token` ile doğrulanır.

Küçük isteğe bağlı indirmeleri (toplantı, canlı transkript ve dikte dili, konuşmacı modeli)
`LocalModelStore` yönetir. `refresh()` yalnız bakar, `download(_:)` yalnız düğmeden çağrılır.
Tanıyıcılar ve `LocalMeetingTranscriptionService` indirme başlatmaz. Seçili yerel motor hazır
değilse kuyruk bekler (`needsModel`), model gelince ya da motor değişince sürer.

Uzak sağlayıcılarda konuşmacı kimliği sıfırdan başlayan `speaker_N` biçimindedir. Yerel iki motorda
`SpeakerKitSeparator` sistem sesi izini ayırır ve `SpeakerAttribution` kelimeleri seslere dağıtır
(`local_system_N`, birden başlar); mikrofon izi her zaman kullanıcıdır. Transport ve HTTP hataları
normalize kategorilere çevrilir; retry yalnız geçici hatalarda, aynı idempotency anahtarıyla
yapılır. Yeniden transkripsiyon yeni metin üretilene kadar eskisini korur.

### Özet

- `MeetingSummaryRouter` tercihe göre OpenAI servisini ya da agent sağlayıcısını
  (`AgentMeetingSummaryService`) seçer: Apple Foundation Models, Anthropic API, Claude Code,
  Codex. Agent yolu sessizce OpenAI'ye düşmez.
- Çıktı JSON şeması ve yerel segment, konuşmacı ve tarih doğrulamasından geçer. Transkript
  veri olarak sınırlandırılır; model araç kullanamaz ve transkriptteki talimatları yürütmez.
- Aksiyon maddeleri yalnız kaydı yapan kişiye aittir (`MeetingOwner`). Başka kişiye açıkça
  atanmış maddeler ayıklanır, sahibi belirsiz olanlar kalır.

### Çıktı

- Her toplantı `Meetings/<UUID>/` altında birleşik ses, `metadata.json`, `transcript.json`,
  `meeting.md`, `screenshots/` ve `chats/` taşır.
- `meeting.md` metadata, notlar, kararlar, aksiyonlar ve konuşmacı / zaman damgalı tam
  transkripti içerir. Ekran görüntüleri çekildiği andaki bölümün altına göreli yolla bağlanır.
- Düz metin ve PDF dışa aktarma `MeetingPlainTextFormatter` ve `MeetingPDFRenderer` ile yapılır.
- Takvim bağlantısı, başlık değişikliği ve birleştirme metadata ile Markdown'a işlenir.
  Birleştirme ayrı kimlikte yeni kayıt oluşturur ve kuyruğa alınır.

- `NotesFolder` notun kopyasını seçilen klasöre yazar. `notes-folder.json` dosya yolunu ve özetini
  tutar; özeti değişmiş dosya kullanıcınındır ve bir daha yazılmaz.

## Toplantı kitaplığı

`Services/Library/` bitmiş toplantıları yalnız okur.

- `MeetingLibrary` notları ve transkripti yaklaşık 700 karakterlik, zamanlı parçalara böler ve BM25
  ile sıralar. Türkçe ekler için sözcüklerin baş kısmı karşılaştırılır. Dizin dosyası yoktur, her
  aramada dosyalar okunur.
- `MeetingQuestionService` eşleşen parçaları numaralayıp seçili sağlayıcıya gönderir (geniş bağlamda
  48.000, cihazdaki modelde 5.000 karakter). Parçalar kaçışlanır ve veri sayılır. Cevaptaki `[n]`
  işaretleri kaynağa çevrilir, listede olmayan numara atılır.
- `MeetingSpeakers` konuşmacı etiketlerini ve davetten gelen isim önerilerini üretir.
- `AgentAccess` MCP sunucusunu açar ve kapatır. `AgentAccessServer` `127.0.0.1:47318` adresini
  `NWListener` ile dinler: bağlantı başına tek istek, 1 MB gövde, 15 sn okuma, 16 bağlantı sınırı.
- `AgentAccessHandler` ağdan bağımsızdır. `POST /mcp` üzerinde JSON-RPC konuşur, oturum tutmaz.
  Host, Origin ve bearer token denetlenir. Araçlar: `list_meetings`, `search_meetings`,
  `get_meeting`, `get_transcript`. Yazan araç yoktur. Araç çağrısı kapalı notch'taki okuma
  işaretini 4 sn yakar.

## Agent

- `AgentWorkspaceModel` toplantı başına sohbetleri tutar; her sohbet
  `Meetings/<id>/chats/<sohbet>.json` dosyasıdır (`AgentChatStore`). Masaüstü detayında yan
  panel, notch'ta tek görünüm, ayrıca bağımsız Agent penceresi olarak açılır.
- Notları açmak modele istek göndermez. Süreç kullanıcı mesaj gönderince başlar.
- Claude Code: `-p --output-format stream-json`, ilk turda `--session-id`, sonra `--resume`.
  Sohbette yalnız `Read,Glob,Grep`; özette araçsız. Her durumda `--setting-sources ""`,
  `--strict-mcp-config`, oturum kaydı kapalı, ayrı geçici çalışma klasörü.
- Codex: `exec --json`, sonra `exec resume`. Kullanıcı ayarı ve kuralları kapalı
  (`--ignore-user-config`, `--ignore-rules`), salt okunur sandbox, web araması kapalı.
  `CodexSafety.disabledFeatures` ve `chatDisabledFeatures` araç özelliklerini kapatır. İlk
  istekten önce Codex ≥ 0.170 ve `code_mode_host` / `shell_tool` değerlerinin `false` olduğu
  doğrulanır; doğrulanamazsa metin gönderilmez (`AgentError.toolUnsafe`).
- `AgentModelCatalog`: Claude Code takma adları ailenin en yenisine gider; Codex listesi
  `codex debug models` ile okunur.
- "Open in Terminal" (`MeetingAgentLauncher`) kullanıcının kendi etkileşimli agent'ını
  `Meetings/` kökünde açar. İlk istem transkript taşımaz, dosya yollarını söyler.
- HTTP istemcileri paylaşılan `.ephemeral` `URLSession` kullanır.

## Görevler

- `TaskStatus`: `open`, `inProgress`, `blocked`, `completed`. Eski `backlog` / `todo`
  değerleri `open` olarak okunur. Durum görev halkasından seçilir; birden fazla görev aynı
  anda devam edebilir.
- `TaskRepositoryRouter` tercihe ve izne göre Apple Hatırlatıcılar ya da yerel JSON seçer.
  İzin yoksa yerelde çalışır.
- Hatırlatıcılar'da "Crenel" listesi kullanılır. Başlık, not, tarih, öncelik (1/5/9), tekrar,
  tamamlandı ve alarm orada durur. Görev kimliği, çalışılıyor, bloke, sıralama, arşiv ve
  toplantı kaynağı `Tasks/reminders-sidecar.json` yan dosyasındadır. Toplantı kaynağı ayrıca
  `crenel://meeting/<id>` olarak yazılır. Dışarıda oluşturulan hatırlatıcı kimliğinden
  türetilen kararlı UUID alır.
- `EKEventStoreChanged` 250 ms birleştirilerek yeniden yükler. Yazma ve silme FIFO sıralıdır;
  bozuk yan dosya yedeklenir.
- `TaskInputParser` kurallı ve yereldir (Türkçe / İngilizce). Öneriler Tab ile kabul edilir.
- Tamamlanan görev gün sonuna kadar listede kalır, sonra Archived'a geçer. Tekrarlayan görev
  tamamlanınca geçmiş kaydı oluşur ve sonraki tarihe ilerler.

## Veri ve gizlilik

- Veritabanı yoktur. Her şey `Application Support/Crenel` altında dosyadır; formatlar şema
  sürümü taşır. Eski belgeler migration gerektirmeden okunur; daha yeni şema karantinaya
  alınmaz.
- Özel klasörler `0700`, dosyalar atomik `0600` yazılır (`AppStorageLayout`).
- Saklama süresi 7, 30, 90 gün ya da süresizdir. `MeetingRetentionCleanupService` açılışta ve
  24 saatte bir çalışır, düzenlenen ve işlenen toplantıları atlar.
- Keychain servisleri: ElevenLabs, Deepgram (`gad.Crenel.deepgram-api-key`), OpenAI,
  Anthropic, MCP erişim anahtarı (`gad.Crenel.agent-access-token`). "Delete all data" tümünü siler.
- Loglar sabit operasyon kodu, hata tipi, faz ve sayaç taşır. Başlık, URL, PID, takvim
  kimliği, transkript ve ses loglanmaz. `meeting-session` kategorisi yalnız rastgele oturum
  UUID'si ve normalize değerler taşır.
- Sorun raporu (`IssueReport`) sabit bir izin listesinden oluşur: son 12 olay kodu. Seri
  numarası, ses, dosya yolu, takvim bilgisi yoktur. Yalnız kullanıcı seçimiyle panoya ya da
  paylaşma menüsüne gider.

## Güncelleme

`AppUpdateCoordinator` ve `SparkleAppUpdater` Sparkle 2 ile çalışır. Feed
`SUFeedURL` olarak `macos/project.yml` içindedir. Yayın akışı `docs/DEVELOPMENT.md`'dedir.
AppKit, sheet açıkken başka bir process'ten gelen quit isteğini reddeder ve Sparkle Crenel'i
böyle kapatır. Bu yüzden Restart önce açık sheet'lerin
`preventsApplicationTerminationWhenModal` değerini kapatır. Crenel 12 saniye sonra hâlâ
açıksa aşama yeniden `ready` olur.

## Tasarım sistemi

Bileşenler `Features/Design/System/` altındadır. `HudTokens` renkleri, yazı tipini, ölçüleri
ve hareket eğrilerini tanımlar; `Hud.Layout` boşluk ve hiza ölçülerini verir. Ekranlar sabit
sayı yazmaz. Diğer dosyalar: `HudIcons`, `HudLamps`, `HudButtons`, `HudComponents`,
`HudSegmentDigits`, `HudGauge`, `HudInstruments`, `HudScales`. `CrenelTokens`,
`CrenelComponents` ve `CrenelIcons` eski çağrı yerleri için durur ve değerlerini `Hud`'dan
alır. Ayrıntı `docs/DESIGN.md`'de, görsel kaynak `docs/design/crenel-drive.html` ve
`docs/design/crenel-drive-native.md` dosyalarındadır. Notch hareketi `NotchMotion` ve
`CrenelShaders.metal` içindedir, kaynağı `docs/design/crenel-next.html` dosyasıdır. Kurulum
sahnelerinin shader'ı `Features/Setup/SetupStage.metal` dosyasındadır.

Hareket kuralları: Reduce Motion canlı izlenir ve açıkken hareket sade geçişe döner. Ses
seviyesi animasyonu yalnız seviye değişimine bağlıdır. Gizli yüzeylerde `TimelineView` ve VU
döngüleri durur.

## Testler

- Domain durum geçişleri, repository'ler, ayrıştırıcılar ve algılama kuralları birim testi
  ve fixture ile korunur. Sentetik ekran matrisi `NotchPresentationTests` ve
  `DesktopWorkspaceTests` içindedir.
- Gerçek mikrofon ve sistem sesi testleri opt-in'dir:
  `macos/Scripts/audio-integration-tests.sh`. Normal koşuda TCC istemi oluşmasın diye atlanır.
- `macos/Scripts/recovery-matrix-tests.sh` disk, kurtarma, kuyruk, retry, cihaz kesintisi ve
  gizlilik canary testlerini tek koşuda toplar.
- Gizlilik canary testi mute aralığında söylenen benzersiz ifadeyi ham mikrofon, birleşik
  M4A ve transkriptte arar. Bu test geçmeden bir istemci adapter'ı desteklenen sayılmaz.
- `macos/QA/MeetDetectionReplay.swift` ve `RecordingPauseReplay.mm` gerçek akışları
  donanımsız tekrar eder.
- CI yoktur. Testler yerelde çalıştırılır.
