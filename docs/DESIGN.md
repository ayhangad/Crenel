# Crenel tasarım dili

Bu belge Mac uygulamasının tasarım sistemini anlatır.

- Ürün ve yön kararları: [design/MAC-DIRECTION.md](design/MAC-DIRECTION.md)
- Etkileşimli görsel referans: [design/crenel-drive.html](design/crenel-drive.html)
- Kod: `macos/Crenel/Features/Design/System/` (`Hud*` dosyaları). API listesi aynı klasördeki `README.md` dosyasında.

Değerler koddan alınmıştır. Belge ile kod çelişirse kod geçerlidir ve belge düzeltilir. `Crenel*` ile başlayan tasarım dosyaları eskidir. Yeni kodda `Hud` kullanılır.

## Fikir

Notch ve masaüstü penceresi iki ayrı, tek başına kullanılabilen deneyimdir. Yeni efekt katmanı yalnız notch içindir; masaüstü Drive tasarımıyla kalır. İskelet bugünün macOS ürünüdür: sistem fontu, cümle düzeni, bol boşluk, tek birincil eylem, tuş ipuçları.

Karakteri gösterge panelinden gelen birkaç ayrıntı verir: segment rakamlar, tikli kadran, lambalar, durum şekilleri. Bunlar süs değildir, her biri bir veri taşır. Kamera çevresi ve ana gösterge her görünümde koyu kalır.

## İlkeler

1. Her yüzeyde bir kahraman sayı olur. Geri sayım, geçen süre ya da sayaç segment rakamla yazılır. Geri kalan her şey sistem fontudur.
2. Durumu şekil söyler, renk yalnızca şiddeti söyler. Renk ayırt edilemese de durum anlaşılmalıdır. Lamba sakin durumlar içindir: hazır, bağlı, canlı, seçili.
3. Renkli durum metni yoktur. Lamba ya da şekil artı sade bir kelime kullanılır (`HudStatusWord`).
4. Büyük harf ve açılmış harf aralığı yoktur. Büyük boyutlarda aralık daralır. Rakamlar tabulardır (`.monospacedDigit()`).
5. Satırlar arasında süs çizgisi yoktur. Gruplar boşluk ve etiketle ayrılır.
6. Hiçbir şey zıplamaz. Satır yüksekliği ve metin konumu hover'da değişmez. Bir listede tek bir hover zemini satırlar arasında kayar.
7. Eylemler sağ kenarda biter. Bilgi solda, eylem sağdadır. Birincil buton en sağdadır.
8. Bütün döngüler ve efektler "Hareketi Azalt" ayarına uyar.

## Renk

Renkler `Hud.Ink` ve `Hud.Layer` içindedir. Her renk koyu ve açık görünüm için iki değer taşır (`Color(drive:light:)`). Kamera çevresi ve kadran koyu değerde sabittir.

| Token | Koyu | Açık | Kullanım |
| --- | --- | --- | --- |
| `ink1` | `#f5f5f5` | `#202124` | başlık, birincil metin |
| `ink2` | `#b2b3b6` | `#585c61` | değer, ikincil metin |
| `ink3` | `#999a9e` | `#656970` | meta, bölüm etiketi |
| `ink4` | `#909196` | `#656970` | sayaç, pasif öğe, micro |
| `ink5` | `#393a3c` | `#cfd1d4` | hayalet, ayraç izi |
| `signal` | `#ffb45c` | `#9c5103` | amber: seni bekliyor, seçili gezinme |
| `live` | `#ff7970` | `#bd3429` | kırmızı: canlı kayıt, hata, bloke |
| `ok` | `#88d9b3` | `#127351` | yeşil: hazır, bağlı, eklendi |
| `danger` | `#ff7970` | `#bd3429` | silme butonunun mürekkebi |
| `mark` | `#14f0d4` | `#14f0d4` | Crenel işaretinin turkuazı |

Katmanlar:

| Token | Koyu | Açık |
| --- | --- | --- |
| `Layer.sidebar` | `#212226` | `#eef0f2` |
| `Layer.window` | `#1b1c1e` | `#fbfbfb` |
| `Layer.sheet` | `#252628` | `#ffffff` |
| `Layer.wellTop` / `wellBottom` | `#161719` / `#191a1c` | `#ebedef` / `#f1f3f5` |
| `Layer.ring` | beyaz %7.5 | koyu %7.5 |

Yüzey dolguları zeminin üstünde düşük opaklıklı katmandır: hover %6.7, alan %5.1, odaklı alan %9, sessiz buton %7, seçili %10, ölçer izi %8. Masaüstü katmanlarında `.hudSurface(Hud.Layer.…)` çağrılır. İkonlardaki oyuklar bu renkle çizilir.

## Tipografi

Sistem fontu kullanılır (`Hud.font`). Stil `.hud(_:)` ile uygulanır. Bu fonksiyon fontu, harf aralığını, satır aralığını ve varsayılan rengi birlikte verir.

| Stil | Boyut / ağırlık | Renk | Kullanım |
| --- | --- | --- | --- |
| `page` | 30 / semibold, −0.039 em | ink1 | masaüstü sayfa kahramanı |
| `hero` | 18 / semibold, −0.014 em | ink1 | odaktaki etkinlik, detay başlığı |
| `title` | 15 / semibold, −0.006 em | ink1 | kart ve sonuç başlığı |
| `body` | 14 / medium | ink1 | satır başlığı |
| `read` | 14 / regular, satır 1.6 | ink1 | özet, transkript |
| `label` | 13 / medium | ink1 | sekme, buton, grup başlığı |
| `section` | 13 / medium | ink3 | bölüm etiketi ("Today · 3") |
| `meta` | 13 / regular | ink3 | ikinci satır |
| `unit` | 11 / medium | ink3 | segment sayının birimi ("min", "%") |
| `micro` | 10.5 / medium | ink4 | ölçek etiketi |

Hiyerarşi ağırlıktan çok tonla kurulur: başlık ink1, değer ink2, meta ink3, sayaç ink4.

## Ölçü modeli

Her ölçü görünen boşluktur, yani bir mürekkep kenarından ötekine. Kod: `Hud.Layout`, `hudTrim` / `hudTrimmed`, `HudRowKind`, `hudRow(_:)`, `hudTileOutset()`, `HudGroupHeader`.

- Metin büyük harf yüksekliğinden taban çizgisine kırpılır (`hudTrimmed`). Satır kutusu harfin üstünde ve altında 0.295 em ekler, kırpma bunu çıkarır.
- İkon çizgisi her yerde aynıdır: 24'lük grid'de 1.75 (`HudGlyphArt.weight`). 16 pt'nin altındaki ikonlar da 16 pt'deki kalınlıkla çizilir. İkona özel kalınlık, gölge ya da kabartma yoktur.
- İkon boyu satırda ve araçta 16, düğmede 14, okta ve mini düğmede 12, çip çarpısında 10'dur. Liste satırında ikonla yazı arası 10'dur.
- Liste satırının yazısı sayfa kenarında durur, hover zemini iki yanda yazıdan 10 pt taşar, köşesi 12'dir (`DriveRowStyle`). Kendi iç boşluğu olan kenar çubuğu ve menü satırları hap biçimindedir (`contained`).
- Çerçevesiz düğmenin yazısı ya da ikonu sayfa kenarına oturur, düğmenin kutusu değil. Hover'da satırın içindeki hiçbir şey yer değiştirmez.
- 16 pt ikonun mürekkebi 13 pt'dir ve kutunun 1.5 pt içinden başlar. Yerleşim mürekkebe göre yapılır.
- Ritim: başlık ile meta 7, gruptaki bloklar 16, öğeden öğeye 20, etiketten ilk öğeye 20, son öğeden sonraki etikete 28, kenardan içeriğe 20.
- Açıklamalı liste satırlarında başlık ve ikon aynı 16 pt satırı paylaşır. İkonun gövdesi başlığın büyük harf yüksekliğine ortalanır. Hover sırasında konum ve açı sabit kalır. Açıklama başlık metninin altında başlar.
- İkonlu satır (`.icon`) her yönde 10 pay alır. Görev satırı 33 pt'dir (10 + 13 + 10).
- Karolu satırda (`.tile`) karo 56 × 36, köşe 6'dır. Zemin karoyu üst, sol ve altta 4 ile sarar. Satırlar arası 4, karodan karoya 12.
- Liste kapları içerik kenarının 10 dışında durur, satırlar kendi 10'unu ekler. Zemin kenardan taşar, mürekkep kenarda kalır.
- Alan 34 pt yüksekliğindedir.

Satır ölçüleri (`Hud.Row`): iki satırlı 50, tek satırlı 48, görev 33, ayar satırı en az 50, grup başlığı 28, saat sütunu 42.

Prototipte notch ve masaüstü kendi aralık değişkenlerini taşır (`--row-height`, `--row-pad`, `--section-space`). Yeni bir ekranı prototipten taşırken önce bu değerler okunur, sonra en yakın `Hud.Layout` değeri kullanılır.

## Köşeler

`Hud.Radius`: lamba 2, tuş kapağı 4, xs ve çip 6, hap 7, alan 8, büyük kontrol 9, satır ve hover zemini 12, kuyu 12, konsol 13, sayfa ve ayar grubu 14, panel 16.

Butonlar tam yuvarlaktır (yarıçap yüksekliğin yarısı). Yarıçap iç içe hesap uğruna büyütülmez.

## Durum dili

### Lambalar

`HudLamp`: 8 × 4 çubuk ya da 7 × 7 nokta.

| Lamba | Anlamı |
| --- | --- |
| amber | seni bekliyor: yaklaşan toplantı, davet, öncelik, uyarı |
| kırmızı | canlı kayıt, hata, bloke |
| yeşil (`ok`) | hazır, bağlı, eklendi |
| beyaz | etkin, seçili, o an çalışan |
| sönük (`dim`) | yanık ama sakin, parıltısız |
| kapalı | yok, sırada |

Yanan lambanın açık tonlu bir çekirdeği vardır ve iki katmanlı ışık yayar (`hudGlow`: sıkı parıltı ve geniş sızma). Döngüler: kayıt lambası 1.4 sn'de nabız atar, bekleyen lamba 1.1 sn'de yanıp söner.

### Durum şekilleri

`HudStatusShape`. Boylar: satırda 12, kulakta 14, hata kuyusunda 24 (`HudStatusWell`, 44 pt kuyu).

| Şekil | Anlamı | Renk |
| --- | --- | --- |
| üçgen, içi oyulmuş `!` (`err`) | bozuldu, başarısız | kırmızı |
| elmas, içi oyulmuş `!` (`warn`) | senden bir şey bekliyor | amber, gecikmişse kırmızı |
| sekizgen, içi oyulmuş çubuk (`off`) | sistem izni kapalı | amber, kaydı engelliyorsa kırmızı |
| koşan üç hücre (`busy`) | çalışıyor | amber |
| kum saati (`wait`) | sırada | ink3 |
| kare (`stop`) | durduruldu | ink3 |

Durum kelimesi `HudStatusWord` ile yazılır: `.ok`, `.dim`, `.warn`, `.err`, `.off()`, `.off(blocking: true)`.

### Uyarı ikonları

`HudTelltale` bir sistemi gösterir: mikrofon, hoparlör, takvim. Parantezli hali "sistem ya da izin sorunu" demektir. Sağ alttaki rozet (`!` ya da `×`) glife yüzey renginde bir boşlukla kesilir. Kaçırılmaması gereken durumlar için `HudTelltaleTile` kullanılır, bugün tek kullanımı işleme hatasıdır.

## Butonlar ve eylem yerleşimi

`HudButton` ve `HudButtonStyle`.

| Tür | Görünüş | Kullanım |
| --- | --- | --- |
| primary | dolu açık tuş (koyu görünümde `#f3f3f5`, açıkta `#262729`) | yüzeyde en fazla bir tane, her zaman tuş kapağıyla |
| secondary | alan dolgusu ve ince halka | diğer bütün eylemler |
| danger | secondary gövdesi, kırmızı mürekkep | silme, kaldırma |
| ghost | yalnız metin | liste içi üçüncül gezinme |
| icon | çıplak ikon, açıkken altında lamba | bant ve araç çubuğu |
| iconFramed | secondary gövdeli ikon | "daha fazla", kopyala |

- Boylar: large 36, regular 33, small 26, mini 22. İkon butonları 28, küçükte 26 pt karedir.
- Basınca 0.5 pt iner. Devre dışı buton %40 opaklıktadır.
- Tuş kapağı (`HudKeycap`) kısayolu buton içinde küçük bir tuş olarak basar: 16 pt, küçük butonda 15 pt, yarıçap 4. Kısayolun kendisi `.keyboardShortcut` ile ayrıca bağlanır.

Yerleşim kuralları:

1. Eylem satırı (`HudActions`): solda durum notu (lamba + meta), sağda butonlar.
2. Soldan sağa sıra: danger, secondary, primary. Danger birincilin hemen yanında durmaz.
3. Vazgeçme `esc`, birincil `↩` taşır. Diğerleri kendi tuşunu taşır (`⌘J`, `⌘R`, `⌘Z`, `⇧⌘C`). Kaydı ya da işlemeyi durduran buton `⌘.` taşır.
4. Açık notch'ta Esc önce paneldeki `esc` butonuna gider. Yoksa notch'u kapatır.
5. Tek eylemli boş durumda düzeltme butonu satırın sağ ucunda ve dikeyde ortadadır.
6. Konsol (`HudConsole`, 44 pt): toplantı yaklaşınca kahramanın altında açılır. Solda lambalı durum, sağda Record `⌘R` ve Join `⌘J`.

Bağlam menüleri ve uyarılar yerel macOS denetimidir, stillenmez.

## Göstergeler

Ekranlarda kullanılanlar:

| Bileşen | Nerede |
| --- | --- |
| `HudSegmentDigits` | kulaktaki süre ve saat (13 pt), kayıt süresi (30–38 pt), Today kadranı, oynatıcı konumu, ayar okumaları |
| `DriveDial` (`TodaySurface.swift`) | Today kahramanı: 240 pt, 60 tik, toplantıya kalan dakika amber yanar, ölçek 30 ya da 60 dakika |
| `HudFuse` | kapalı notch'un alt kenarındaki 1.5 pt çizgi (şeritte amber, dururken soluk gri), kalan payı gösterir |
| `HudLadder`, `HudVUMeter` | kulak ve kayıt yüzeyindeki ses seviyesi |
| `HudWaveform`, `HudTunerScale` | toplantı oynatıcısı |
| `HudTalkBar`, `HudLane` | konuşma süresi ve konuşmacı şeridi |
| `HudLEDStack` | haftalık kayıt süresi |
| `HudCapacityScale` | Ayarlar, mikrofon seviyesi testi |
| `HudCells`, `HudBusy` | işleme adımları ve süren iş |

Segment rakam değiştiğinde yalnız segmentler değişir, yerleşim kaymaz. Baştaki boş basamaklar hayalet "8" olarak görünür (`cells:`).

`HudGauge`, `HudSchematic`, `HudDayRuler`, `HudRamp`, `HudDotMatrix`, `HudCapsules`, `HudAnnunciator`, `HudChartRecorder` ve `HudStations` kitaplıkta durur ama bugün ekranlarda kullanılmıyor. Efekt katmanında başlangıç noktası olarak kullanılabilirler.

## Notch

### Boylar

| Boy | Ölçü | Üst / alt yarıçap | Ne zaman |
| --- | --- | --- | --- |
| Kompakt | iki kulak + 186 pt kamera boşluğu, yükseklik 32 | 6 / 10 | süreklilik bilgisi |
| Şerit | genişlik 440, kulakların altında 38 pt satır | 9 / 18 | istem, canlı dikte, sonuç |
| Açık | genişlik 496 | 14 / 24 | panel |

- Kulaklar: sol kulak ne olduğunu söyler (ikon + başlık, en fazla 118 pt). Sağ kulak sayıyı söyler (segment + birim). Yapacak bir şey yokken bile kulaklar sıradaki etkinliği, açık görev sayısını ya da dikte tuşunu gösterir. Hiçbiri yoksa notch donanım boyutuna iner. Kapalı notch göz çekmez: sayaç, yazı, ikon ve alt çizgi soluk gridir (`Ink.ear`, `Ink.earDim`), ışıma yoktur. Renk yalnız kayıt lambası gibi durum ışıklarında ve bir şey soran şeritte kalır. Uzun başlık üç noktayla kesilmez, kameranın altına giriyormuş gibi yumuşakça söner.
- Şerit paneli kendiliğinden açmaz. Bir cümle, bir meta ve en fazla iki buton taşır. Sonuç şeridi 8 sn, "eklendi" şeridi 3 sn sonra kapanır.
- Açık panel: üstte 32 pt kamera bandı (solda marka, sağda pencere ve sabitleme). Altında 34 pt sekme satırı: Today, Meetings, Tasks. Record butonu Today ve Meetings sekmelerinde durur. Dikte kısayolla doğrudan çalışır. Ayrıntılı ayarlar ana penceredir.
- İmleç kompakt notch'a girince şekil 14 × 4 pt büyür, 0.18 sn sonra açılır.

### Notch'ta ilk kurulum

İlk kurulum notch'un içinde akar (`SetupSurface`). İzin gerekçeleri aynı düzeni kullanır (`AccessSurface`). Notch sayfaları `NotchPage`, `NotchHeading`, `NotchSection`, `NotchLine` ve `NotchControls` ile kurulur. Kaynak [crenel-next.html](design/crenel-next.html), kurallar [MAC-DIRECTION](design/MAC-DIRECTION.md) bölüm 3 ve 4'tedir.

Kurulumun her adımında üstte bir sahne (496 × 212 pt), altta o adımın denetimleri durur. Sahnelerin dili karşılama animasyonundan (`NotchHero`) gelir:

- Şekiller damla ve kapsüldür, yaklaşınca birbirine karışır. Keskin köşe ve düz dikdörtgen kullanılmaz.
- Işık alttan gelir. Şekillerin çevresinde ince halkalar, arasında bağ çizgileri, arkada huzmeler vardır.
- Yazılar küçüktür (12 ile 13 pt arası), şekillerle aynı ışıktan çizilir. Arkalarına maske ya da koyu zemin konmaz.
- Amber yalnızca sıradaki ya da bekleyen şeyi gösterir. Boş günde amber yoktur.
- Sahne değişirken şekiller bir sonrakine akar. Oynayan sahne son karesinde durur, karşılamadaki sahneler döner.

## Hareket

Arayüz üç şekilde hareket eder. Hangisinin kullanılacağını olan iş belirler. Değerler `Hud.Motion` içindedir, hiçbir görünüm kendi eğrisini yazmaz (`MotionTests` kaynakta arar).

| Ne oluyor | Kural |
| --- | --- |
| Ekrandaki bir şey yer ya da boyut değiştiriyor (`move`, `.hudMove(value)`) | tek yay: 0.36 sn, sönüm 0.88. Notch'un şekli, sekme zemini, açılan satır, liste, anahtar ve ilerleme çizgisi aynı yayla başlar ve aynı anda durur |
| Bir şey beliriyor ya da gidiyor (`.transition(.hudFade)`) | bulunduğu yerde 0.2 sn'de belirir, 0.1 sn'de gider |
| Pencerede sayfa, ayar bölümü ya da toplantı sekmesi değişiyor (`HudPages`), notch'ta sekme değişiyor | eskisi ve yenisi aynı yerde 0.22 sn'de birbirine geçer, ekran arada kararmaz |
| Notch'ta başka bir sayfa açılıyor (`.hudPage(id)`) | eski sayfa hemen gider, yenisi yerinde 0.2 sn'de belirir. %30'dan başlar, arada boş kare kalmaz |
| İmleç geliyor ya da basıyor (`touch`, `.hudTouch`) | 0.14 sn. Buton, hap ve karolar basınca %3 küçülür; tam genişlikte satırlar yalnız aydınlanır |

Hiçbir şey yandan, yukarıdan ya da silinerek gelmez. Notch açılırken içerik kameranın altında ortada durur, şekil onun üzerinde büyür. Bölümler sırayla girmez. Hareketi Azalt açıkken yalnız belirme kalır.

Işıklar, göstergeler ve döngüler arayüz hareketi sayılmaz, kendi sürelerini korur. Kontak: gösterge 0.42 sn'de tama tarar, 0.52 sn'de değerine iner. Döngü periyotları: nabız 1.4, nefes 1.8, yanıp sönme 1.1, meşgul 1.05, imleç 1, tarayıcı 1.6 sn. VU tepe hücresi 0.7 sn asılı kalır.

Kontak panel kapalıdan açılınca bir kez olur, sekme değişiminde olmaz. Masaüstünde sayfa değişince bir kez olur.

- Notch'tan açılan hiçbir şey notch'un dışına çıkmaz. Düzenleme bir sayfadır, kısa seçimler hap olarak sayfada durur, silme sorusu butonların yerine gelir (`HudConfirm`). Sheet, popover ve alert yalnız masaüstünde kullanılır. HTML tasarımdaki popup'lar örnektir.

## Masaüstü penceresi

Varsayılan boyut 1060 × 746, köşe 12. Açık ve koyu görünüm kenar çubuğundaki düğmeyle ve Settings › General altından seçilir.

- Kenar çubuğu (232 pt): marka, arama (`⌘K`), Today, Meetings, Tasks, Dictation, son üç toplantı. Altta sistem şeridi ya da kayıt sürerken kayıt kartı, en altta Settings ve görünüm düğmesi. Seçili öğenin ikonu dolu hale geçer ve amber yanar. Seçim zemini tektir ve yeni seçime kayar (`hudPlate`); ayar rayı ve segmentler de böyledir.
- Sistem şeridi altı ikondur: Calendar, Reminders, Microphone, Call audio, Mute sync, Keyboard. Açık olan yeşil, kullanıcı bekleyen amber yanar. Tıklayınca durum paneli açılır, her satır kendi ayar sayfasına gider.
- Araç çubuğu 60 pt. Toplantı listesi 300 pt, detay rayı 232 pt, ayar rayı 200 pt.
- Settings bir sayfadır, popup değildir. Güncelleme satırı General'ın en altında, Permissions'tan sonradır.
- Boş gün kartının sabit yüksekliği yoktur, içeriği kadardır.
- Notch'ta olmayan işler burada durur: uzun okuma, transkript ve konuşmacı düzenleme, Agent sohbeti, ayrıntılı ayarlar, geçmiş ve arama.

Prototipte ayrı tasarımı olmayan durumların listesi: [design/crenel-drive-native.md](design/crenel-drive-native.md).

## Erişilebilirlik

- `hudLoop`, `HudBusy`, `HudScanner`, `HudCaret`, kontak ve lamba yanışı "Hareketi Azalt" açıkken durur ya da sade geçişe döner.
- Göstergeler VoiceOver için tek öğe olur ve okunur bir etiket taşır ("33 minutes left").
- Notch önizleme profilleri görünüm, klavye ve VoiceOver odağını ayrı ayrı denetler (`NotchPreviewProfile`). Artırılmış kontrast ve açık görünüm de bu profillerdedir.
- Küçük görünen kontrolün tıklama alanı küçük olmaz.

## Efekt katmanı

Crenel zengin, kodla üretilen ve canlı hareket eden bir görsel dile geçiyor. Ayrıntı [MAC-DIRECTION](design/MAC-DIRECTION.md) bölüm 4'te. Özet:

- Malzemeler: SwiftUI `colorEffect`, `distortionEffect`, `layerEffect` ile Metal shader'lar, notch'tan inen ışık huzmesi, parıltı, parçacık, `MeshGradient`, `Canvas` ve `TimelineView` ile çizilen illüstrasyonlar, `PhaseAnimator`, `KeyframeAnimator`, SF Symbols efektleri.
- Efektler sese ve etkileşime tepki verir: dikte denemesi, kayıt, işleme, izin verilmesi, model indirme.
- Ağır efekt yalnız aktif anlarda çalışır (kurulum, kayıt, işleme, açık panel). Boşta GPU kullanımı sıfıra yakın olmalı.
- Kayıt sırasında CPU, GPU ve pil ölçülür. Kayıt güvenilirliği efektten önce gelir.
- "Hareketi Azalt" açıkken efektler sade geçişe döner. Okunurluk ve kontrast korunur.

Görsel dil tek konsepttir: Drive. Tema ya da alternatif yön yoktur. Hareket ve efekt konsepti Drive temelinin üzerine kurulur ve yalnız Crenel'e özgüdür: fluid spring hareket, maskeli ve shader'lı geçişler, derinliği olan ikonlar, her detayda mikro animasyon. Önce Drive prototipinin üzerine hareketli HTML/WebGL hali yapılır, kullanıcı onaylamadan Swift'e uygulanmaz. Ayrıntı: [design/MAC-DIRECTION.md](design/MAC-DIRECTION.md) bölüm 4.

`CrenelShaders.metal` içinde dört shader var: `crenelDotOrb`, `crenelAura`, `crenelShimmer`, `crenelEdgeGlow`. Bugün hiçbir ekran bunları kullanmıyor. Efekt katmanının başlangıç noktasıdır.

## Uygulama ikonu

Kaynak `macos/Crenel/AppIcon.icon` (Icon Composer). Altı lamba bir mazgal gülümsemesi çizer, yani notch'taki lamba dilinin kendisidir. Zemin koyudur, lambalar turkuaz radyal degradelidir ve opaklıkları farklıdır. Cam efekti kapalıdır. Uygulama içinde aynı glif `HudMark` olarak, karo içinde `HudAppTile` olarak kullanılır.

## İnceleme

- Prototip `docs/design/crenel-drive.html` tarayıcıda açılır.
- Swift render'ları: `touch /tmp/CrenelExportUIAudit`, sonra galeri testleri çalıştırılır. Görüntüler `artifacts/ui-audit/` altına yazılır.
- Galeri testleri: `HudFoundationGalleryTests`, `CrenelDesignGalleryTests`, `NotchShellGalleryTests`, `TodaySurfaceGalleryTests`, `RecordingsGalleryTests`, `TasksGalleryTests`, `DesktopGalleryTests`, `SettingsGalleryTests`, `AgentWindowGalleryTests`, ayrıca `DesktopWorkspaceTests`.
