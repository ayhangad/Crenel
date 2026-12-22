# Crenel Mac · yeni yön

21 Aralık 2026. Bu dosya Mac uygulaması için verilen son kararları toplar. Tasarım çalışması bu kararlara göre güncellenir. [Drive prototipi](crenel-drive.html) ile çelişen bir yer olursa bu dosya geçerlidir.

## 1. Ürün

- Crenel açık kaynak (MIT) bir macOS notch asistanıdır. Takvim, dikte, toplantı kaydı, transkript, özet ve görevler içerir.
- Ücretsizdir. Abonelik yok. İleride tek seferlik satış olabilir, ama şu an tasarımda paywall ya da satın alma ekranı yok.
- Hesap yok, analytics yok. Veri Mac'te kalır.
- Kullanıcı üç yoldan birini seçer: yerel model, kendi API anahtarı ya da Claude Code / Codex.
- Dağıtım imzalı DMG ve Sparkle ile yapılır. Mac App Store yok, çünkü sandbox dikteyi, Claude Code / Codex'i ve fn ayarını bozuyor.
- iPhone uygulaması (Crenel Pocket) ayrı ve kapalı kaynak bir projedir. Mac ile senkron yok. Bu repoda Pocket tasarımı yapılmaz.

## 2. Notch ve masaüstü iki ayrı deneyimdir

Notch ve masaüstü uygulaması birbirinin yardımcısı değildir. İkisi de tek başına kullanılabilir. Bir kullanıcı her şeyi notch'tan yapabilir, bir başkası notch'a hiç bakmadan masaüstü uygulamasından kullanabilir.

- Masaüstü uygulaması bugünkü Drive tasarımıyla olduğu gibi kalır. Düzeni, görünümü ve işlevleri değişmez. Yeni özellikler mevcut stille eklenir.
- Yeni görsel yön (shader, light beam, parçacık) notch içindir. Masaüstüne efekt eklenmez.
- Notch'ta Today, Meetings ve Tasks sekmeleri var, dikte doğrudan çalışır. Ayrıntılı ayarlar masaüstündedir.
- Değişen tek şey ilk kurulum: artık ayrı bir pencerede değil, notch'ta. Kurulumda verilen her seçim masaüstü Ayarlar'dan da yapılabilir.

## 3. Notch'ta ilk kurulum

Bugünkü ayrı onboarding penceresi (`OnboardingView`, NSWindow) kalkar. Kurulum notch'un kendisinde akar.

1. Karşılamada Takvim izni istenir. İzin verilince bugünün etkinlikleri aynı adımda görünür.
2. Transkripsiyon seçimi
   - Apple yerel: kurulum yok. Türkçe toplantıda zayıf olduğu yazılır.
   - Whisper yerel: yaklaşık 1,5 GB, Türkçe dahil. İndirme notch'ta görünür, kullanıcı beklemeden diğer adımlara geçer.
   - Deepgram ya da ElevenLabs anahtarı.
3. AI seçimi: Apple yerel, OpenAI ya da Anthropic anahtarı, Claude Code ya da Codex.
4. Notların yazılacağı klasör (isteğe bağlı, varsayılan uygulama klasörü).
5. Dikte: Mikrofon, Giriş izleme ve Erişilebilirlik bu adımda istenir. Ardından deneme: fn'ye basılır, bir cümle söylenir, metin canlı yazılır.
6. Bitiş: notch kapalı haline döner.

### İzinler: kurulumda yalnız temel olanlar

macOS izinleri tek pencerede toplayamaz. Her izin ayrı sorulur. Takvim, Hatırlatıcılar, Mikrofon ve Sistem sesi kendi penceresiyle gelir. Erişilebilirlik, Giriş izleme ve Ekran kaydı için Sistem Ayarları'nda anahtar açılır. Bu yüzden ayrı bir izin listesi ekranı yoktur. Her izin kullanıldığı yerde, neden istendiği görünürken sorulur.

| İzin | Ne zaman sorulur |
|---|---|
| Takvim | Kurulum, adım 1 (karşılama) |
| Mikrofon, Giriş izleme, Erişilebilirlik | Kurulum, adım 5 (dikte) |
| Hatırlatıcılar | İlk görev eklenirken. Verilmezse görevler yerelde saklanır. |
| Sistem sesi | Toplantı öncesi hazırlık seçilirse o sırada, aksi durumda ilk kayıtta. |
| Ekran kaydı | İlk ekran görüntüsünde |
| Erişilebilirlik (dikte atlandıysa) | İlk toplantı kaydında. Zoom ve Meet'in mute durumunu okur. |

Kullanıcı kaydı başlattığında mikrofon izni varsa kayıt hemen başlar. Eksikse önce mikrofon izni istenir. Sistem sesi izin verildiği andan itibaren eklenir. İzin beklenirken veya reddedilirse mikrofon kaydı sürer. Takvimde ilk toplantı göründüğünde çentik “Kayıt için hazırla” seçeneğini sunar. Bu işlem yalnızca sistem sesi iznini ister ve kayıt başlatmaz.

Kurallar:
- Her izin notch'ta tek cümleyle açıklanır. Sistem penceresi ya da Sistem Ayarları kısayoluyla verilir.
- Sistem Ayarları'ndan dönüldüğünde notch izni kendisi algılar, kullanıcı bir şeye basmaz.
- Reddedilen izin ve atlanan adım tasarlanır. Özellik o izin olmadan nasıl davrandığını söyler ve izni tekrar ister.
- Kurulumdan çıkmak kayıt ya da dikte başlatmaz.
- Kurulum ve bütün izinler masaüstü Ayarlar'dan da yönetilir.

## 4. Görsel yön: Drive üzerine kurulan tek konsept

Temel [crenel-drive.html](crenel-drive.html). Bileşenler, ölçüler, renkler ve tipografi Drive'dan gelir. Hareket ve efekt konseptini tasarım ajanı bu temelin üzerine kendisi kurgular. Aşağıdaki kurallar sabittir.

Kurallar:
- Tek konsept. Tema, stil seçici ya da alternatif yön yok. Kullanıcı görünüm seçmez.
- Konsept Crenel'e özgü olur. Hazır, jenerik efekt (rastgele parçacık, sıradan gradient, hazır "AI parıltısı") kullanılmaz. Her efekt konseptin bir parçasıdır.
- Hareket fluid olur. Doğrusal, düz geçiş yok. Dynamic Island gibi spring tabanlı, kütlesi ve esnekliği olan, şekil değiştirerek akan (morph) hareket.
- Efektler yalnız göstergelerde kalmaz. İleri seviye işler beklenir: maskeli geçişler, shader dokuları, ışık ve derinlik, şekil değiştirme, katmanlı kompozisyon.
- Her küçük detay canlıdır: hover, basma, seçim, sayı değişimi, satır ekleme ve silme, izin verilmesi, hata, başarı.
- İkonların derinliği olur: katman, ışık, iç gölge, hareket. Düz tek renkli glif yeterli değil. Eylemle birlikte canlanırlar.

Beklenen akış örneği (kurulumdan sonra ilk açılış):
1. Notch hafifçe kıpırdanır, canlı bir şey olduğunu belli eder.
2. Fluid bir şekilde büyüyüp açılır. Doğrusal değil, spring ile.
3. Kurulum maskeli, shader'lı, etkileyici bir girişle başlar.
4. Her adım geçişi, her seçim ve her izin kendi küçük animasyonuyla gelir.
5. Bitişte notch düzgün bir şekilde küçülüp kapanır ve kullanıma hazır olduğunu gösterir.

Teknik malzemeler: Metal shader'lar (SwiftUI `colorEffect`, `distortionEffect`, `layerEffect`), maskeler, `MeshGradient`, `Canvas` ve `TimelineView`, `PhaseAnimator`, `KeyframeAnimator`, spring, `matchedGeometryEffect`, SF Symbols efektleri, katmanlı ikonlar. `CrenelShaders.metal` içindeki shader'lar ve kullanılmayan Hud bileşenleri (`HudGauge`, `HudScanner` vb.) kullanılabilir.

Sınırlar:
- Efekt katmanı notch içindir. Masaüstü Drive tasarımıyla olduğu gibi kalır.
- Notch hep ekranda durur. Ağır efektler yalnız aktif anlarda çalışır: kurulum, açılış ve kapanış, kayıt, işleme, açık panel. Boşta GPU kullanımı sıfıra yakın olmalı.
- Kayıt sırasında CPU, GPU ve pil tüketimi ölçülür. Kayıt güvenilirliği efektten önce gelir.
- "Hareketi Azalt" açıksa efektler sade geçişe döner. Metin okunurluğu ve kontrast korunur.
- Kamera çevresi ve ana gösterge koyu kalır.

## 5. Eklenecek özellikler

Tasarımda yeri açılması gereken yeni yüzeyler:

1. Yerel Whisper: kurulumda seçim, indirme, Ayarlar'da model durumu.
2. Cihazda konuşmacı ayrımı: konuşmacı isimleri takvim davetinden önerilir. Transkriptte konuşmacı adı düzenlenir.
3. Canlı transkript: kayıt sırasında notch'ta son satırlar, masaüstünde tamamı.
4. Not klasörü seçimi: `meeting.md` kullanıcının klasörüne okunur isimlerle yazılır.
5. Bütün toplantılarda soru sorma: cevap kaynak toplantıyı ve zamanı gösterir.
6. MCP server: varsayılan kapalı. Ayarlar'dan açılır. Dış bir agent okuma yaparken notch'ta işaret görünür.

## 6. Korunan davranışlar

- Kayıt yaşam döngüsü kuralları aynen kalır. Dolaylı bitiş sinyalleri yalnız onay sorar (2026-12-12 kararı). Güçlü bitişteki iptal edilebilir sayaç korunur.
- Kayıt güvenilirliği yüzeyleri (duraklatma, kurtarma, kesinti zaman çizelgesi, sorun raporu) korunur, yeni görsel dile taşınır.
- Notları açmak modele istek göndermez. Oturum, kullanıcı mesaj gönderince başlar.
- Görevler Apple Hatırlatıcılar ile çalışır.

## 7. Tasarım ajanından beklenen

1. Drive prototipini temel al. Bileşen, ölçü, renk ve tipografiyi değiştirme. Hareket ve efekt konseptini bu temelin üzerine bölüm 4'teki kurallarla sen kurgula.
2. Önce ilk kurulumu notch'a taşı, sonra kayıt, işleme, dikte ve kapalı notch'u canlandır.
3. Tek konsept üret. Alternatif yön, tema ya da stil seçici yapma.
4. Bölüm 5'teki yeni yüzeyleri prototipe ekle.
5. Her efekt için Swift karşılığını not et: hangi SwiftUI veya Metal aracıyla yapılacağı.
6. Sonucu kullanıcıya göster. Onay gelmeden Swift'e uygulama. (`crenel-next.html` 2026-12-22'de onaylandı ve uygulandı.)
