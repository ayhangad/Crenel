# Crenel

Crenel, notch içinden kontrol edilen, açık kaynak, minimal bir macOS Apple yardımcısıdır.
Adı, sur dişleri arasındaki çentikten (*crenel*) gelir. Dört şeyi tek yüzeyde toplar:

- **Takvim:** Apple Takvim’deki (iCloud, Google, Exchange hesapları dahil) toplantı ve
  etkinlikler notch’ta görünür. Notch kapalıyken sağ tarafta sıradaki etkinliğe kalan
  süre ya da süren etkinliğin bitmesine kalan süre yazar. Mailden gelen davetler
  “Yanıt bekliyor” olarak işaretlenir.
- **Akıllı dikte:** Fn (🌐) tuşunu basılı tutup konuşun; metin imlecin olduğu uygulamaya
  yazılır. Ses cihazda yazıya çevrilir ve diske yazılmaz. Agent (cihazdaki Apple modeli
  ya da kendi OpenAI/Anthropic anahtarınız) metni temizler; seçili metni sesli komutla
  düzenler; “görev ekle …” ile görev oluşturur.
- **Görevler:** Tek satır yazıp Enter’a basın. “yarın 15te”, “next Monday”, “her pazartesi”,
  “acil” gibi ifadeler yazarken öneri olarak çıkar, Tab ile eklenir. Görevler Apple
  Hatırlatıcılar’daki “Crenel” listesinde saklanır ve iPhone/Watch’ta da görünür.
- **Toplantı kaydı:** Zoom için sürece özel ses, Meet ve diğer görüşmeler için Mac'in
  sistem sesi + mikrofon kaydedilir. Duraklatma/devam, ekran görüntüsü, kesinti geçmişi,
  yeniden adlandırma/birleştirme desteklenir. Transkripsiyon (varsayılan cihazda Apple
  Speech; isteğe bağlı ElevenLabs veya Deepgram) ile özet ve Agent sohbet penceresi
  (varsayılan Apple Foundation Models; isteğe bağlı OpenAI, Anthropic, Claude Code veya
  Codex) üretilir. Kayıtlar yerelde kalır.

Güncel kapsam ve ilerleme [`PRODUCT_PLAN.md`](../PRODUCT_PLAN.md) içindeki
“2026-11-16 — Crenel” bölümündedir.

## Depo yapısı

Bu depo bir monorepo'dur:

| Klasör | İçerik |
| --- | --- |
| `macos/` | macOS uygulaması: `project.yml`, kaynak (`Crenel/`), testler, betikler, QA |
| `docs/` | Tasarım dili ve prototip |
| `website/` | Crenel web sitesi (Astro; ayrıntı `website/README.md`) |

## Masaüstü çalışma alanı

Uygulama ilk açıldığında notch çalışır. Notch’taki pencere düğmesi veya menü çubuğundaki
**Crenel** menüsüyle masaüstünü açın. Pencere kapatıldığında notch ve varsa kayıt çalışmayı
sürdürür. Ayarlar bu pencerenin içindedir: **Genel, Dikte, Görevler, Yapay zekâ, Takvim,
Kayıt, Veri**.

## İzinler

Tüm izinler ilk açılışta tek bir kurulum ekranında listelenir; **Hepsini aç** sistem
pencerelerini sırayla gösterir. Takvim veya Hatırlatıcılar izni geldiği anda ilgili özellik
kendiliğinden bağlanır; modülleri ayrıca ayarlamak gerekmez. Daha önce reddedilen izin için
satır doğrudan Sistem Ayarları’ndaki ilgili bölmeyi açar.

| İzin | Neden | Vermezseniz |
|---|---|---|
| Takvim | Etkinlikleri ve geri sayımı göstermek | Takvim bölümü boş kalır |
| Hatırlatıcılar | Görevleri senkronlamak | Görevler yalnız bu Mac’te tutulur |
| Mikrofon | Dikte ve toplantı kaydı | Dikte ve kayıt çalışmaz |
| Girdi İzleme | Dikte kısayolunu (Fn) dinlemek | Kısayol çalışmaz |
| Erişilebilirlik | Metni imlece yazmak, toplantı mute durumunu okumak | Dikte metni panoya kopyalanır |
| Ses yakalama | Toplantının sistem sesini kaydetmek | Toplantı sesi kaydedilmez |
| Ekran Kaydı | Kayıt sırasında ekran görüntüsü almak | Ekran görüntüsü alınmaz |
| Bildirimler | Yaklaşan toplantı bildirimlerini göstermek | macOS bildirimleri gelmez |

## Belgeler

- [Ürün geliştirme planı](../PRODUCT_PLAN.md)
- [Mimari rehber](../ARCHITECTURE.md)
- [Ortak geliştirme kuralları](../AGENTS.md)
- [Katkı rehberi](../CONTRIBUTING.md)
- [Hibrit sürüm kurulumu ve kabul kontrolleri](../macos/QA/HYBRID_SETUP.md)
- [V1 release doğrulama runbook'u](../macos/QA/V1_RELEASE_RUNBOOK.md)
- [İlk araştırma notları](../project-overview.md)

## Gereksinimler

- macOS 26+
- Güncel Xcode
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.45.4+
- Metal Toolchain (SwiftUI shader'ları için): `xcodebuild -downloadComponent MetalToolchain`

Homebrew ile XcodeGen kurulumu:

```sh
brew install xcodegen
```

## Projeyi üretme

```sh
cd macos
xcodegen generate
open Crenel.xcodeproj
```

`macos/project.yml` Xcode projesinin tek yapılandırma kaynağıdır.
`macos/Crenel.xcodeproj/project.pbxproj` elle düzenlenmemelidir.
İmza takımı depoda tutulmaz: `macos/Config/Signing.local.xcconfig.example` dosyasını
`macos/Config/Signing.local.xcconfig` olarak kopyalayıp kendi takım kimliğinizi yazın (ayrıntı:
[CONTRIBUTING.md](../CONTRIBUTING.md)). Debug uygulaması bu takımın Apple Development
sertifikasıyla kararlı biçimde imzalanır. Hardened Runtime açıktır; `macos/Crenel/Crenel.entitlements`
içinde yalnızca gerekli iki entitlement tanımlıdır: `com.apple.security.device.audio-input`
(mikrofon) ve `com.apple.security.personal-information.calendars` (Takvim/Hatırlatıcılar).

Notch paneli fiziksel notch bulunan ekranı otomatik algılar. Menü çubuğundan açma ve
toplantı hatırlatmaları imlecin bulunduğu ekranda gösterilir; notch olmayan ekranda aynı
içerik floating panel olarak açılır. Genişletilmiş paneldeki pin düğmesi paneli hover
sonrasında da açık tutar.

## Takvim: Apple Takvim, Google ve mail davetleri

Crenel takvimleri yalnızca Apple’ın EventKit altyapısıyla okur; ayrı Google girişi yoktur.
Gmail gelen kutusunu da okumaz.

1. Google, Exchange veya Outlook takvimleri için Sistem Ayarları › İnternet Hesapları’nda
   hesabı ekleyip **Takvimler**’i açın. iCloud takvimleri kendiliğinden gelir.
2. Crenel’de takvim iznini verin. Ayarlar › Takvim kaynak türlerini ve takvim sayısını gösterir;
   Google kaynağı görünmüyorsa **Hesapları Aç** düğmesi İnternet Hesapları’nı açar.
3. Mailden gelen davetler: Gmail davetleri Google Calendar’ın “Davetleri takvime ekle” ayarı
   açıksa takvime düşer; iCloud/Exchange davetleri Takvim’e yanıt bekleyen davet olarak gelir.
   Crenel bunları “Yanıt bekliyor” diye işaretler. Apple Mail’in bulduğu etkinlikler (Siri
   önerileri) soluk ve “Mail’den öneri” olarak gösterilir.

Linkli toplantılar (Zoom, Google Meet, Microsoft Teams), katılımcılı toplantılar ve kişisel
etkinlikler ayrı simgelerle gösterilir. Kayıt teklifi ve “katıl” bildirimleri yalnız
toplantılar içindir; kişisel etkinlikler ve tüm gün etkinlikleri yalnız listede ve geri
sayımda görünür. Reddedilen ve iptal edilen etkinlikler gizlenir.

İzlenecek takvimleri Ayarlar’da seçip kaydedebilirsiniz. Bildirim iznini ayrıca açınca
seçtiğiniz süre ve bir dakika önce macOS bildirimi gelir; bildirimin katıl/ertele
aksiyonları vardır. Uygulama yaklaşan etkinlikleri yenilemek için çalışıyor olmalıdır.

## Doğrulama

```sh
xcodebuild \
  -project macos/Crenel.xcodeproj \
  -scheme Crenel \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  build test
```

Gerçek privacy canary çıktılarını 997 Hz, minimum süre ve yasaklı transcript cümlesi için
denetlemek üzere `macos/Scripts/privacy-canary-audit.sh --help` kullanılabilir. Araç 65+ dakikalık
dosyaları belleğe bütünüyle almadan parça parça okur ve JSON + Markdown kanıtı üretir.

Gerçek Zoom/Meet session başlangıç–bitiş koşularından sonra privacy-safe OSLog kanıtını
toplayıp beşli `ready/confirmed → ended/confirmed` zincirini doğrulamak için
`macos/Scripts/session-acceptance-collect.sh --help` kullanılabilir.

## Yerel kayıt prototipi

`Kaydı Başlat` ilk kullanımda mikrofon ile Ekran ve Sistem Sesi Kaydı izinlerini
ister. Menü çubuğundaki `Ayarlar…` ekranı iki iznin güncel durumunu gösterir ve reddedilen
izin için hem isteği yeniden çalıştırır hem ilgili Sistem Ayarları bölümünü açar. Sistem
ayarından uygulamaya dönüldüğünde izin birkaç saniye yeniden kontrol edilir. macOS çalışan
proseste eski TCC kararını tutarsa Ayarlar'daki yeniden başlat düğmesi yeni izni etkinleştirir.
Önceki ad-hoc Debug build'inden geçerken macOS yeni kararlı imzayı farklı uygulama olarak
görebilir; bu durumda sistem sesi iznini bir kez yeniden verip uygulamayı yeniden başlatın.
Kayıt sürerken dosyalar `Temporary` altında tutulur. Başarıyla tamamlanan her toplantı,
iki ayrı ham M4A kaynak dosyası, ortak timeline'a birleştirilmiş okunabilir adlı M4A ve
sürümlü `metadata.json` ile kalıcı arşive atomik olarak taşınır:

```text
~/Library/Application Support/Crenel/Meetings/<session-id>/   (klasör adı geçiş sürecinde korunuyor)
```

Yarım kalan yazımlar ve bozuk metadata kayıtları veri kaybını önlemek için `Recovery`
klasörüne alınır. Uygulama dışından arşiv dosyalarını değiştirmek desteklenmez; değişen
veya eksilen toplantılar güvenli biçimde arşiv listesinden çıkarılıp kurtarmaya taşınır.
Uygulama yeniden açıldığında yarım kalan kayıtlar otomatik taranır: geçerli ham sesler
yeniden finalize edilir, tamamlanmış kayıtlar arşive alınır ve okunamayan kaynaklar
silinmeden `Recovery` altında korunur. Uzun kayıtlardaki clock drift, pitch'i koruyan sınırlı
time-pitch düzeltmesiyle normalize edilir; sıcak miksler offline soft limiter'dan geçer.

Görevler `Tasks/tasks.json` içinde aktif/arşiv durumu ve şema sürümüyle atomik olarak
saklanır. Bozuk görev belgesi veri kaybını önlemek için silinmeden `Recovery` klasörüne
taşınır; uygulama dışından bu dosyayı değiştirmek desteklenmez. Notch içinden görev
ekleme, düzenleme, tamamlama, arşivden geri alma ve onaylı silme kullanılabilir. Aktif ve
arşivlenmiş görevler tek belgede bulunduğu için durum geçişi tek atomik yazımdır; V1'de
manuel sıralama yerine kararlı oluşturulma sırası kullanılır.

Hassas olmayan uygulama tercihleri sürümlü bir belge olarak UserDefaults'ta tutulur.
ElevenLabs, Deepgram, OpenAI ve Anthropic API anahtarları tercih modelinin parçası değildir;
ayrı Keychain service'lerinde saklanır. Eski provider-scoped `elevenLabs` hesabı ilk
erişimde save-first olarak tek `elevenlabs-api-key` hesabına kayıpsız migrate edilir.
Claude Code ve Codex sağlayıcıları API anahtarı saklamadan bu Mac'teki mevcut CLI oturumunu
kullanır. Keychain öğesi `ThisDeviceOnly` erişilebilirlik
sınıfını kullanır ve Mac kilitliyken okunamaz. Anahtar değeri hata metinlerine eklenmez.
Ham `localizedDescription`, uzak servis response metni,
toplantı başlığı ve transkript tanılama kayıtlarına gönderilmez; loglar yalnızca sabit
operasyon kodu, hata tipi, akış fazı ve hassas olmayan sayaçları içerir. Uygulamada şu an
bir analytics SDK'sı bulunmaz.

Toplantı saklama politikası varsayılan olarak süresizdir. Pozitif bir gün sayısı seçilmişse
uygulama açılışta ve ardından 24 saatte bir toplantı bitiş zamanlarını kontrol eder; süresi
dolan toplantı klasörünü tüm bağlı dosyalarıyla siler. Tek bir kaydın silinememesi diğer
süresi dolmuş kayıtların temizlenmesini engellemez. Saklama süresi Ayarlar'dan 7/30/90 gün
veya süresiz olarak seçilebilir.

## Transkripsiyon, özet ve işleme kuyruğu

Crenel toplantılar için canlı transkript üretmez (dikte ise canlı ve cihaz üzerindedir).
Kayıt durdurulduktan ve birleşik M4A güvenle saklandıktan sonra arka plan kuyruğu sesi
seçili transkripsiyon sağlayıcısına iletir:

- **Apple Speech (varsayılan):** Cihaz üzerinde yerel `SpeechAnalyzer` ile transkripsiyon;
  ses Mac'ten çıkmaz.
- **ElevenLabs:** `scribe_v2`, konuşmacı ayrımı ve kelime zaman damgaları. API anahtarı ses
  yüklemeyen `/v1/single-use-token/realtime_scribe` isteğiyle doğrulanır.
- **Deepgram:** `nova-3` ve konuşmacı ayrımı; ayrı Keychain anahtarıyla doğrulanır.

Kayıt sırasında ağ gerekmez; upload/transkripsiyon hatasında ses korunur ve toplantı tekrar
işlenebilir. Duraklatma iki ses kanalını birlikte sessize alır; kesinti ve duraklatma
aralıkları zaman çizelgesine (`Timeline`) kaydedilir.

Finalize edilen toplantılar `ProcessingQueue/queue.json` dosyasına atomik olarak eklenir.
Her toplantının idempotency anahtarı yeniden denemelerde korunur; aynı kayıt paralel iki
kez claim edilemez. Uygulama yeniden açıldığında yarım kalan işler bekleme durumuna döner,
bozuk kuyruk silinmeden Recovery alanına taşınır ve başarısız iş notch listesinden tekrar
denenebilir. Arka plan worker'ı işi claim eder, aynı idempotency anahtarıyla sınırlı retry
uygular ve başarılı normalize sonucu toplantı klasöründeki sürümlü `transcript.json`
dosyasına atomik yazar. Sonuç güvenle yazıldıktan sonra ayrı mikrofon/sistem ham parçaları
silinir; dinleme ve dışa aktarım için birleşik M4A korunur (Ayarlar › Recording › "Delete
audio after transcript" açıksa birleşik ses de transkriptten sonra silinir). Multipart upload
gövdesi istek sonunda silinir, force-quit artıkları sonraki uygulama açılışında temizlenir.

Transkript önce diske yazılır, ardından seçili özet sağlayıcısı çağrılır:

- **Apple Foundation Models (varsayılan):** Cihaz üzerinde yerel özet.
- **OpenAI API / Anthropic API:** Keychain'deki anahtarla bulut özeti (OpenAI'da `store:false`
  kullanılır). Aynı anahtarlar isteğe bağlı olarak dikte temizliğinde de kullanılabilir.
- **Claude Code / Codex:** Bu Mac'teki mevcut CLI oturumuyla, araç/hook/kullanıcı ayarları
  kapalı yalıtılmış modda yalnızca toplantı özeti ve Agent sohbet penceresi için çalışır
  (dikte temizliğinde kullanılmaz).

Uzun transkriptin bütün parçaları işlenir ve bölüm özetleri birleştirilir. Aksiyon maddeleri
yalnızca kaydı yapan kullanıcıya yöneltilenlerle sınırlandırılır ve yerel doğrulamadan geçer.
Özet sağlayıcısı kullanılamazsa veya istek başarısızsa transkript ve ses korunur; yeniden
deneme mevcut transkripti kullanır ve sesi yeniden yüklemez.

## Toplantı sonucu ve Agent penceresi

Notch içindeki bir geçmiş toplantıya tıklamak panel içinde genişleyen detay görünümünü açar
(veya masaüstü penceresinde gösterir). Birleşik M4A oynatılabilir; konuşmacı ayrımlı
transcript segmentleri `LazyVStack` ile gösterilir ve zaman damgası oynatıcıyı ilgili noktaya
taşır. Kayıt sırasında alınan ekran görüntüleri `screenshots/` altında saklanır ve
transkriptte ilgili anın altında görünür.

Toplantı klasöründeki `meeting.md` kopyalanabilir veya Markdown, PDF ya da düz metin olarak
dışa aktarılabilir. **Edit recording** ile başlık düzenlenebilir, sonradan takvim etkinliği
bağlanabilir veya birden fazla kayıt orijinalleri korunarak zaman sırasıyla birleştirilebilir.
**Agent** penceresi seçili toplantının transkripti ve paylaşılan ekran görüntüleri üzerinde
Claude Code veya Codex ile salt-okunur sohbet (`chats/<id>.json`) açar. Ayarlar › Recording ›
**Report a problem** toplantı içeriği ve ham günlük içermeyen tanılama özetini önizleyip
kullanıcı onayıyla paylaşmaya olanak tanır.

Konuşmacılar detay ekranından adlandırılabilir. Adlar transkripte, Markdown’a ve bağlı
görevlere yansır. “Görevlere ekle” aynı aksiyonu ikinci kez oluşturmaz. AI çıktısı kullanıcı
tarafından kontrol edilmelidir; kaynak bağlantısı doğrulama için sunulur.

## Lisans

MIT — ayrıntılar için [LICENSE](../LICENSE).
