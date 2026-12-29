# Crenel ürün tanımı

Bu dosya Crenel'in bugün ne olduğunu ve hangi kurallarla çalıştığını anlatır. Yapılacak işler [ROADMAP.md](ROADMAP.md) dosyasında, teknik sınırlar [ARCHITECTURE.md](../ARCHITECTURE.md) dosyasında, görsel dil [DESIGN.md](DESIGN.md) ve [design/MAC-DIRECTION.md](design/MAC-DIRECTION.md) dosyalarındadır. Bir davranış değişince bu dosya da güncellenir.

## Crenel nedir

Crenel, MacBook notch'unda çalışan açık kaynak bir macOS asistanıdır. Takvim, dikte, toplantı kaydı, transkript, özet ve görevler aynı yüzeyde durur. Adı, sur dişleri arasındaki çentikten gelir.

Kimin için: gün içinde çok toplantıya giren, çok yazan ve işini Apple uygulamalarıyla (Takvim, Hatırlatıcılar) yürüten Mac kullanıcıları için. Türkçe ve İngilizce kullanım birlikte düşünülür.

Sistem gereksinimi macOS 26 ve üstüdür. Apple silicon ve Intel desteklenir.

## İlkeler

- Veri Mac'te kalır. Kayıtlar, transkriptler, notlar, ekran görüntüleri, Agent sohbetleri ve görevler yereldedir.
- Hesap yok, analytics yok, takip SDK'sı yok.
- Model seçimi kullanıcınındır: yerel model, kendi API anahtarı ya da bilgisayardaki Claude Code / Codex oturumu. Uzak bir sağlayıcıya veri yalnız kullanıcı onu seçtiğinde gider. Anahtarlar Keychain'de tutulur.
- MIT lisanslı ve ücretsizdir. Abonelik yoktur. İleride tek seferlik satış olabilir, şu an paywall yoktur.
- Dağıtım imzalı ve noter onaylı DMG ile yapılır, güncellemeler Sparkle ile gelir. Mac App Store'a çıkılmaz. Sandbox, Erişilebilirlik ile imlece yazmayı, Claude Code / Codex çalıştırmayı, fn tuşu ayarını ve Sparkle'ı bozar.
- Notch ve masaüstü uygulaması iki ayrı, tek başına kullanılabilen deneyimdir. Kullanıcı ikisinden birini ya da ikisini birden kullanabilir. Ayrıntılı ayarlar masaüstündedir.
- Gizli otomasyon yoktur. Crenel kaydı kullanıcıdan habersiz başlatmaz.
- Kayıt güvenilirliği görsel efektten ve yeni özellikten önce gelir.

## Yüzeyler

### Notch

Görsel kaynak [Drive v2 prototipidir](design/crenel-next.html). Onaylandı ve Swift uygulamasına geçirildi.

Notch'un üç hali vardır. Kapalıyken kameranın iki yanında birer bilgi durur: sıradaki etkinlik ve kalan süre, kayıt sırasında süre ve ses. Bir şey kullanıcıyı beklediğinde notch'un altına tek satır iner. Üstüne gelince panel açılır.

Açık panelde üç sekme vardır: Today, Meetings, Tasks. Today sonraki günlerin etkinliklerini de Upcoming altında hep açık gösterir, masaüstündeki Today de öyledir. Dikte sekme değil, doğrudan çalışır. Ayrıntılı ayarlar ana penceredir. Esc notch'u kapatır. Kayıt iptali ve durdurma Esc'ten ayrıdır (`⌘.`). Notch kapanınca klavye odağı ön plandaki uygulamaya geri döner.

Dikte ve kayıt dışında kapalı notch kısa haberleri de taşır: hazır olan not, hazır olan transkript, not klasörüne yazılamayan dosya. Later denince şerit kapanır, kulakta küçük "Note ready" yazısı kalır. Yaklaşan toplantı bu yazının önüne geçer. Not notch'ta ya da masaüstünde açılınca hazır haberi tamamen kalkar. Dış bir agent toplantı okurken okuma işareti görünür.

Öndeki uygulamada video oynarken kapalı notch kameranın altına çekilir, boştaki hali de görünmez. Notch'suz ekranda tamamen kaybolur. Video durunca birkaç saniye içinde geri gelir. İzlerken yalnızca bekleyemeyecek şeyler görünür: başlamasına 2 dakika kalan etkinlik, algılanan çağrı, kayıt, dikte, izin sorusu, hata ve cevap bekleyen uyarı. Hazır olan not videodan sonra haber verilir. Görüşmeler video sayılmaz. İmleç kameranın üstüne gelince panel yine açılır. Settings → General → Hide during video ile kapatılır, varsayılan açıktır.

### İlk kurulum

İlk kurulum notch'un içindedir, ayrı pencere yoktur. Beş adımdan oluşur:

1. Karşılama: açılış animasyonunun ardından uygulamanın ne yaptığı beş kısa sahneyle gösterilir (gün, sıradaki toplantı, görüşmenin iki tarafı, not, görevler). Sahneler Start'a basılana kadar döner, noktalardan istenen sahneye geçilir.
2. Takvim: Google, Notion, Outlook ya da Apple seçilir, takvim izni o anda istenir. Hesap bu Mac'te varsa sahne gerçek etkinliklerle dolar. Yoksa İnternet Hesapları açılır, hesap eklenince kurulum kendiliğinden devam eder. Notion Calendar etkinliklerini Google'da tuttuğu için Google hesabı istenir.
3. Ses: “sen” ve “diğerleri” için iki anahtar vardır. Biri mikrofon, öteki sistem sesi iznini ister.
4. Dikte: çizilen tuşa ya da klavyedeki dikte tuşuna basılı tutup konuşulur, söylenenler sahnede yazılır. Metin başka bir uygulamaya yazılmaz.
5. Bitiş: açılış animasyonu döner ve notch kapanır.

Her adım Later ile atlanabilir. Tamamlanmayan adımlar Today'in altında tek satırda (“Finish setup”) durur. Satır yalnızca o adımları açar, çarpıyla kaldırılır, izin başka bir yerden verilince kendiliğinden kalkar. Üst banttaki logo tamamlanan adımlarla yanar.

Transkripsiyon, özet modeli ve not klasörü kurulumda sorulmaz, Settings'tedir. Varsayılan Apple'ın yerel modelleri ve Crenel klasörüdür. Kurulum Settings → General → View setup ile yeniden açılır.

Kurulumda verilmeyen izinler gerektiği anda istenir:

- Mikrofon, giriş izleme ve erişilebilirlik dikte ilk denendiğinde.
- Hatırlatıcılar ilk görevde. Verilmezse görev bu Mac'te kalır.
- Sistem sesi ilk kayıtta ya da toplantıdan önce “Prepare to record” ile. Kapalı notch bu hazırlığı bir kez kendisi önerir.
- Ekran kaydı ilk ekran görüntüsünde.

Reddedilmiş izinde notch nedenini yazar ve Sistem Ayarları'nın ilgili sayfasını açar. İzin açılınca bekleyen iş kendiliğinden sürer. Bütün izinlerin durumu Settings → General sayfasındadır. Takvim izni verilmiş ama Mac'te yalnızca boş iCloud ya da yerel takvim varsa Today, Google ya da Outlook hesabını eklemeyi önerir. Google hesabından gelen etkinlik Google Calendar'da açılır.

Notch'taki toplantı notunda başlığın altında Summary ve Transcript sekmeleri durur. Yanlarındaki düğme açık olan sekmeyi kopyalar ve adını yazar: Copy summary ya da Copy transcript. Üç nokta menüsünde iki kopyalama ayrı ayrı bulunur, dosyaya kaydetme özet ile transkripti birlikte yazar. Menü açıkken notch kapanmaz. Summary sekmesinde özet, kararlar ve görevler görünür. Sekmeler arasında geçince her biri bırakıldığı yerden açılır.

Transkriptte arama vardır (⌘F). Yazdıkça ilk eşleşen satıra gidilir, eşleşmeler boyanır, ↩ sonrakine, ⇧↩ öncekine geçer. Ses çalarken konuşulan satır yanar ve liste onu izler. Kullanıcı başka bir yere kaydırdıysa liste yerinde kalır. Oynatma hızı da oradan değişir. Arama, izleme ve hız masaüstünde aynı çalışır.

Görev satırında kişi, tarih ve sesin o anını çalan düğme bulunur. Notch'tan açılan her şey notch'un içinde kalır; üstüne sheet, popover ya da uyarı penceresi gelmez. Göreve tıklayınca düzenleme kendi sayfasında açılır; tarih, saat, tekrar, öncelik ve durum sayfanın üzerinde seçilir. Gün değişince saat korunur. Satırdaki halka tek tıkla görevi tamamlar, bir daha tıklayınca geri açar. Diğer durumlar sağ tık menüsünde ve görevin sayfasındadır. Toplantının kayıt düzenleme, duraklatma listesi, konuşmacı adı ve ekran görüntüsü sayfaları toplantının içindedir. Silme sorusu da sayfada ya da satırda sorulur. Kaydedilmemiş değişiklik varken imleç dışarı çıksa da notch kapanmaz.

### Masaüstü penceresi

Today, Meetings, Tasks, Dictation ve Settings sayfaları vardır. Notch'taki her şey burada da açılır. Toplantı notu, transkript, konuşmacı düzenleme, kayıt ayrıntısı ve Agent sohbeti burada okunur.

Settings pencerenin sağ alanında açılır, uygulamanın kenar çubuğu yerinde kalır ve bölümler kendi alt çubuğundadır. Arama, görev kartı, kayıt düzenleme, konuşmacı adı ve ekran görüntüsü popup olarak açılır, yanlarındaki boşluğa tıklanınca kapanır. Görev kartında ve konuşmacı adında yazılan değişiklik bu tıklamayla kaydedilir. Kayıt düzenlemede değişiklik varsa popup açık kalır.

Meetings sayfasındaki tek alan hem arar hem soru sorar. Yazdıkça liste süzülür, Ask düğmesi ya da ⌘↩ yazılanı bütün toplantılara soru olarak gönderir. Arama Mac'te yapılır. Soruyla eşleşen bölümler, soru gönderilince seçili AI sağlayıcısına gider. Cevabın altında kaynak toplantılar ve zamanları durur, tıklanınca transkript o satırda açılır. Toplantılarda cevap yoksa bunu söyler.

### Takvim

Etkinlikler Apple Takvim'den (EventKit) okunur. iCloud, Google ve Exchange hesapları macOS İnternet Hesapları üzerinden gelir, ayrı Google girişi yoktur. Kapalı notch'ta sıradaki etkinliğe kalan süre, başlamışsa bitişe kalan süre görünür. Etkinlik saatler ya da günler sonra olsa da saat yerine kalan süre yazar ("3 h 48 min", "2 d 4 h"). Çağrı başlayınca Join düğmesi çıkar. Yanındaki Join and record çağrıyı açar ve kaydı başlatır, çağrı açılamazsa kayıt başlamaz. Yanıt bekleyen davetler işaretlenir. İsteğe bağlı olarak toplantıdan önce macOS bildirimi gelir.

Tekrar eden bir toplantıya 5 dakika kala notch geçen seferi bir kez hatırlatır: kaç karar alındı, o toplantıdan kaç görev açık kaldı. Show etkinliğin sayfasını açar. Orada "Last time" altında kararlar, açık görevler ve eski notun düğmesi durur. Aynı takvim serisi ya da aynı adı ve ortak bir katılımcısı olan toplantı geçen sefer sayılır. Kayıt sırasında, video izlerken ve söylenecek bir şey yoksa çıkmaz.

### Dikte

fn basılı tutulur, konuşulur, metin imlecin olduğu yere yazılır. Sağ ⌥ ve sağ ⌘ de seçilebilir. Basılı tutma ya da aç/kapa çalışır.

- Ses Mac'te Apple SpeechAnalyzer ile yazıya çevrilir ve diske yazılmaz. Türkçeyi yalnız `DictationTranscriber` destekler, motor seçimi buna göre yapılır.
- Dikte dili bu Mac'te yoksa dikte bunu söyler ve Download düğmesi gösterir. Kendiliğinden indirmez.
- Metin, sonucu doğrulanabiliyorsa Erişilebilirlik ile doğrudan yazılır. Değilse pano ile ⌘V yapılır ve pano geri yüklenir. Şifre alanına yazılmaz.
- fn dikte tuşuyken macOS'un 🌐 ayarı geçici olarak "Hiçbir şey yapma"ya alınır. Dikte kapanınca, tuş değişince ya da uygulama kapanınca eski değer geri gelir.
- Metin temizliği: dolgu sözcükleri, noktalama, kendini düzeltme ve uygulamaya göre üslup (Mail, mesajlaşma, kod editörü). Model yoksa ya da hata verirse ham metin yazılır. Claude Code ve Codex diktede kullanılmaz.
- Komut modu seçili metni sesle dönüştürür ("daha kısa yap").
- "Görev ekle ..." diye başlayan dikte görev olur.
- Kişisel sözlük, yerel dikte geçmişi ve Undo vardır.
- Toplantı kaydı sırasında dikte kullanılabilir. Dikte sesi kayda girmez.

### Toplantı kaydı

Crenel Zoom ve Google Meet çağrılarını algılar ve kayıt teklif eder. Kayıt her zaman elle de başlatılabilir. Algılama kaydı hiçbir zaman engellemez. Eşleşen bir istemci yoksa kayıt sistem sesinin tamamıyla başlar.

- İki iz kaydedilir: Mac'in tüm ses çıkışı (Core Audio tap) ve mikrofon. Başka uygulamaların sesi de kayda girer. Kaydı kimin bildiği kullanıcının sorumluluğudur.
- Toplantı mikrofonu her kayıtta açık başlar. Zoom ya da Meet'te mute algılanırsa mikrofon kayda yazılmadan önce sıfırlanır. Belirsizlik durumu değiştirmez. Kullanıcı mikrofonu elle kapatabilir ve bu tercih korunur.
- Kayıt sırasında ekran görüntüsü alınabilir (ScreenCaptureKit, Crenel pencereleri hariç). Görüntü, o anda konuşulan bölümün altına bağlanır.
- Duraklatma iki izi birlikte susturur, saat devam eder. Devam edince mikrofon tercihi korunur.
- Mikrofon izni varsa kayıt hemen başlar. Sistem sesi izni sonradan gelirse ikinci iz o andan itibaren eklenir. İzin bir kez reddedilmişse her kayıtta soru sormadan yeniden bakılır, sonradan açılmışsa sistem sesi kayda katılır. Kayıt bitince ona ait açık izin sorusu kapanır. Mute takibi için gereken Erişilebilirlik izni görüşme sırasında sorulmaz, ilk kayıt bittikten sonra bir kez sorulur.
- Kayıt sırasında mikrofon değiştirilebilir.
- Canlı transkript konuşulanı Mac'te yazar. Notch son satırları, masaüstünde Today tamamını gösterir. Taslaktır ve kaydedilmez, asıl transkript kayıttan sonra yazılır. Settings → Recording'den kapatılır. Dil bu Mac'te yoksa canlı satır çıkmaz, indirme aynı sayfada önerilir.
- Canlı ölçerler ses düzeyini gösterir. Ayrı bir akış kontrolü, izlerden biri veri vermeyi bırakınca uyarır.
- Kayıt ayrıntısındaki Timeline duraklatmaları ve algılanan kesintileri gösterir.
- Kayıt düzenleme: yeniden adlandırma, sonradan takvim etkinliğine bağlama, kayıtları zaman sırasıyla birleştirme. Birleştirme orijinalleri korur ve yeni bir kayıt üretir.
- Uygulama çökerse ya da kapanırsa yarım kayıt kurtarılır. İşleme kuyruğu çıkışta korunur, açılışta devam eder.
- Sorun raporu: uygulama ve macOS sürümü, çip, izinler ve son olay kodları. Kullanıcı önce görür, paylaşmayı kendisi seçer. Toplantı içeriği, cihaz adları ve ham loglar rapora girmez.

Bitiş kuralları:
- Takvim saati tek başına başlangıç ya da bitiş sayılmaz. Sessizlik bitiş sayılmaz.
- Güçlü bitiş sinyalinde iptal edilebilir kısa bir geri sayım sonra kayıt durur.
- Meet ve serbest kayıtta dolaylı bitiş sinyalleri yalnız onay sorar.
- Görüşmenin bittiği ancak düğmeleri ve sesi 5 saniye boyunca birlikte kaybolursa düşünülür. Sekme değiştirmek, okunamayan bir an ya da erişilebilirlik izninin kapalı olması tek başına soru çıkarmaz.
- Görüşme sürerken durdurulan kayıt için aynı görüşme yeniden teklif edilmez. Görüşmeden çıkıp yenisine girince teklif gelir.
- Stop, kayıt ekrana geldikten sonraki ilk saniyede tıklamayı almaz. Record'a çift tıklamak kaydı durdurmaz.
- Sistem sesi kendiliğinden yeniden bağlanırken panel açılmaz.
- Ekran karardığında kayıt sürer. Sistem uykusu ve oturum kaybında kayıt korunarak durur.

### Transkripsiyon

Toplantı sesi kayıt bittikten sonra toplu olarak yazıya çevrilir.

Hiçbir dil ya da ses modeli kendiliğinden inmez. Her indirme isteğe bağlıdır ve kullanıcı düğmeye basınca başlar. Settings → Recording'deki “Transcribe on this Mac” bölümü, seçili sağlayıcı ne olursa olsun yerel seçenekleri gösterir: Apple Speech, Whisper ve konuşmacı ayırma. İnmiş motor “Use” ile seçilir. Seçili yerel motor inmemişse kayıt saklanır ve bekler, notch bunu söyler ve ayarı açmayı önerir.

Dört seçenek vardır:

- Apple SpeechAnalyzer: yerel, anahtarsız. Dil paketi bu Mac'te yoksa isteğe bağlı iner. Türkçe toplantıda zayıftır.
- Whisper large-v3-turbo: yerel, anahtarsız, Türkçede Apple'dan güçlü. 1,6 GB model bir kez iner. İndirme duraklatılır ve kaldığı yerden sürer. Model gelene kadar kayıtlar bekler, başka sağlayıcıya geçilmez. Notch kaydın saklandığını ve Whisper'ı beklediğini yazar. Kullanıcı başka bir motor seçerse bekleyen kayıtlar o motorla hemen işlenir.
- ElevenLabs Scribe v2: kullanıcının anahtarıyla, ses ElevenLabs'e gider.
- Deepgram Nova-3: kullanıcının anahtarıyla, ses Deepgram'a gider.

Uzak sağlayıcılar konuşmacıları kendileri ayırır. Yerel transkriptte sistem sesindeki kişiler Mac'te ayrılır, bunun için 33 MB'lık isteğe bağlı bir model gerekir. Model yoksa ya da ayrım başarısız olursa transkript konuşmacısız kalır.

İsimler takvim davetinden önerilir ve kullanıcı onaylamadan yazılmaz. Geriye tek isimsiz ses ve tek davetli kaldıysa o isim doğrudan önerilir. Bir ad düzenlenince bütün satırlar güncellenir.
 İsteğe bağlı "Transkriptten sonra sesi sil" ayarı vardır, varsayılan kapalıdır ve eski kayıtlara dokunmaz.

### Özet ve aksiyonlar

Transkriptten özet, kararlar ve aksiyon maddeleri çıkarılır. Sağlayıcılar:

- Apple Foundation Models (yerel, varsayılan)
- OpenAI ya da Anthropic, kullanıcının anahtarıyla (Anthropic varsayılan modeli `claude-haiku-5-5`)
- Claude Code ya da Codex, kullanıcının yerel oturumuyla

Aksiyon maddeleri yalnız kaydı yapan kişiye ait işleri listeler. Başkalarının işleri kişisel listeye eklenmez.

### Agent

Hazır bir toplantı Agent penceresinde Claude Code ya da Codex ile konuşulur. Agent toplantı klasörünü yalnız okur: Claude Code `Read/Glob/Grep` araçlarıyla, Codex `read-only` sandbox ile çalışır. Kullanıcı ayarları ve MCP kapalıdır. Codex yalnız araç kapıları kapalı doğrulanırsa çalışır.

- Sohbetler toplantı klasöründe saklanır, toplantıyla birlikte silinir.
- Transkript paneli ekran görüntülerini konuşmanın içinde gösterir. Görüntüler mesaja eklenebilir.
- Model seçimi sağlayıcı başına yapılır. Özetler de aynı modeli kullanır.
- Notu açmak modele istek göndermez. Oturum, kullanıcı mesaj gönderince başlar.

### Dış agent erişimi (MCP)

Settings → AI → Agent access altındadır ve varsayılan olarak kapalıdır. Açılınca kullanıcının bağladığı agent'lar toplantıları listeler, arar, not ve transkript okur. Hiçbir şeyi değiştiremez. Sunucu yalnız bu Mac'ten erişilir ve her istekte erişim anahtarı ister. Claude Code için bağlantı komutu tek düğmeyle kopyalanır. Anahtar yenilenince eski bağlantılar kesilir.

Agent'ın okuduğu metin, o agent'ın kullandığı modele gidebilir.

### Görevler

Tek satırlık giriş: "yarın 15'te annemi ara", "her pazartesi", "acil". Tarih, tekrar ve öncelik yazarken önerilir. Tab kabul eder, Enter düz kaydeder.

Görevler Apple Hatırlatıcılar'da Crenel listesinde durur, iPhone ve Watch'a da gider. Mac'e özel bilgiler (üzerinde çalışılıyor, sıralama) yerel yan dosyadadır. İzin yoksa görevler yerel dosyada kalır. Tamamlanan görev listede kalır. Arşivleme ve geri yükleme sağ tık menüsünden ve görev detayından yapılır.

### Silme ve geri alma

Silinen toplantı ya da görev listeden hemen kalkar ve 6 saniye boyunca Undo görünür. Notch'ta silinen notch'ta, pencerede silinen pencerede geri alınır. Süre dolunca toplantının klasörü Mac'in Çöp Sepeti'ne gider, görev silinir. Bu sürede Crenel kapanırsa silme tamamlanır. Klasör taşınamazsa toplantı listeye döner ve uyarı çıkar. Saklama süresi dolan kayıtlar ve "Delete all data" kalıcı siler.

### Dosyalar ve dışa aktarma

Her toplantı kendi klasöründedir: `meeting.md`, `transcript.json`, ses, `screenshots/` ve `chats/`. Notlar Markdown, PDF ya da düz metin olarak dışa aktarılır. Not klasörü seçilirse her notun Markdown kopyası okunur bir adla oraya da yazılır (Settings → Data). Obsidian vault'u olabilir. Kullanıcının düzenlediği kopya ezilmez, silinmez. Saklama süresi kısaltılırsa silmeden önce onay istenir.

### Güncellemeler

Sparkle ile otomatik güncelleme vardır. Güncelleme çağrı sırasında kurulmaz. Sürüm ve güncelleme Settings → General sayfasının en altındadır: indirme ve paketi açma yüzdeyle görünür, hazır olunca Restart to update düğmesi çıkar. Crenel kapanamazsa düğme geri gelir. Debug build `gad.Crenel.dev` kimliğiyle ayrı çalışır, yayın sürümünün izinlerini ezmez.

## Bilerek yapılmayanlar

- Mac App Store sürümü
- Hesap, bulut senkronu, cihazlar arası senkron
- Abonelik ve paywall
- Analytics ve telemetri
- Toplantıya katılan bot ya da sanal katılımcı
- Kullanıcıdan habersiz kayıt başlatma
- Takım, workspace, yönetici özellikleri, transkripti ortak düzenleme
- Chrome uzantısı ya da sekme bazlı ses ayırma
- Görevlerde proje ve etiket düzeni

## Mac web sitesi

Ana sayfadaki çentik ilk kez göründüğünde açılır. Altı turkuaz lamba Crenel simgesini oluşturur, kısa karşılamadan sonra Today paneli görünür. Çentiğe tıklamak animasyonu atlar. “Hareketi Azalt” açıksa doğrudan Today gösterilir.

Mac ve iPhone sayfaları aynı düzeni kullanır: başlık ve ürün, tek başına duran bir animasyon, özellik kartları, büyük bir ekran, diğer cihaz, gizlilik, sorular ve kapanış. Üst çubuk, alt bilgi, yazı boyutları, kartlar ve zemin ortaktır. Animasyonla uygulama ekranları aynı bölümde yer almaz.

Mac sayfasındaki animasyon uygulamanın kurulum anlatısını izler: gün, sıradaki görüşme, görüşmenin iki tarafı, notlar, görevler ve dikte. Bölüm ekranda sabit kalır, kaydırdıkça her ışık sahnesi bir öncekinin parçalarından oluşur. Altında yalnızca kısa bir başlık ve cümle durur. Çizgiler adımı gösterir, tıklayınca o adıma gider. Son adımda `fn` tuşuna basılı tutulabilir. “Hareketi Azalt” açıkken her sahne sabit bir kare olarak görünür. WebGL 2 yoksa adımlar düz bir liste olur. Uygulamanın gerçek panelleri sonraki bölümde, özellik kartlarındadır.

Sayfanın altındaki indirme bölümünde aynı altı lamba ilk kareden itibaren şeffaf zeminde birleşir. Bölüm ekrana geldiğinde animasyon bir kez oynar. Simgeye tıklayınca tekrarlanır. Başlığın yanlarından ve masaüstü görünüm düğmelerinden ışık çizgileri geçer. “Hareketi Azalt” açıkken simge ve çizgiler sabit kalır.

Ana sayfada [Drive v2 prototipinden](design/crenel-next.html) alınan örnek verilerle çentiğin açık, şerit ve kapalı halleri denenebilir. Açık panelde Today, Meetings ve Tasks arasında geçiş yapılır. Kayıt ve dikte önizlemeleri mikrofonu açmaz ve izin istemez. Masaüstü penceresinin açık ve koyu görünümleri ayrı ayrı incelenebilir. İndirme düğmesi GitHub’daki son DMG dosyasına gider.

Gizlilik bölümünde yerel depolamayı ışıklı disk, kayıt kontrollerini kırmızı düğme, isteğe bağlı sağlayıcıları bağlantı noktaları simgeler. Sık sorulan sorular yumuşak geçişle açılıp kapanır. “Hareketi Azalt” açıkken yanıtlar anında gösterilir ve gizlenir. GitHub depo bağlantıları yeni sekmede açılır.

## Crenel Redesigned

Sürüm karşılaştırması 9,5 saniyelik sessiz bir döngüdür. İmleç yalnızca videoda yer alan seçicide 1.8.1’den 1.9.1’e geçer. Önce Today sekmesinin alt çizgisi genişler ve sekme simgeleri çizilir. Her iki sürümde de 14.30 toplantısına 33 dakika vardır. Soldaki eski kadranda başlayan ışık zaman cetvelini ve kartın kenarını izler. Sağdaki yeni kadranın çizgileri ve rakamları sırayla yanar. Takvimde yanıt bekleyen Partner call daveti öne çıkar. Diğer etkinliklerin saatleri ve konumları yeni sütunlarına yerleşir. Son olarak Dictate ve Record düğmeleriyle Upcoming bölümü yerleşir. İmleç Join’e bastığında çentik daralır ve döngü yeniden başlar. [Üretim adımları](DEVELOPMENT.md#tanıtım-videosu) geliştirme belgesindedir.

## Crenel Pocket

Crenel Pocket, iPhone için ayrı ve kapalı kaynak bir uygulamadır. Transkripsiyon odaklıdır, abonelikle çalışır ve kendi sunucusunu kullanır. Mac uygulamasıyla senkron yoktur, kod paylaşmaz. Bu repoda Pocket geliştirilmez. Yalnız web sitesinde Pocket sayfaları yer alır.

`/pocket`, `/pocket/privacy`, `/pocket/support` ve `/pocket/terms` Türkçe, İngilizce ve Almanca yayımlanır. Dil sağ üstteki menüden seçilir. Seçim yoksa tarayıcının dili, o da desteklenmiyorsa İngilizce kullanılır. Gizlilik, destek ve koşullar sayfalarında hareket yoktur, sistemin açık veya koyu görünümü kullanılır.

Ürün sayfası 32 saniyelik tek bir örnek kaydı kullanır. Baştaki telefon uygulamanın kayıt ekranıdır, kendiliğinden kayda başlar, duraklatılıp bitirilebilir. Ses dalgası telefondan sayfaya taşar. Altındaki bölümler normal kaydırmayla akar, kaydırmaya bağlı sahne yoktur. Önce içe aktarma animasyonu gelir. Özelliklerin ilk kartında kaydın transkripti ve oynatıcısı durur, bir kelimeye dokununca kayıt o andan ilerler. Sayfa ses çalmaz. Kararlar ve aksiyonlar, kayda sorulan bir soru, altı dosya biçimi ve kütüphane diğer dört karttadır.

Kilit ekranı bölümünde süren kayıt duraklatılıp bitirilebilir. İçe aktarma bölümünde çizginin solunda ses, sağında o sesin metni vardır. Bölüm göründüğünde satırlar bir kez yazıya dönüşür, “Hareketi Azalt” açıksa veya JavaScript yoksa tamamlanmış hâliyle durur. Sonra aboneliksiz ve abonelikle gelenler, Mac uygulaması, gizlilik, sık sorulan sorular ve kapanış yer alır. Başlıkta ve kapanışta App Store ile Crenel for macOS düğmeleri durur.

Pocket yayımlandığında ana sayfa iki cihazı birlikte anlatır. Başlıktaki ikinci düğme Crenel for iPhone’dur, GitHub bağlantısı üst çubukta ve altta kalır. Başlığın altında Mac ekranının yanında çalışan bir iPhone durur. Masaüstü bölümünden sonra çentik ekrandan ayrılır, Dynamic Island olur ve telefon çevresinde açılır. Telefona veya düğmeye tıklayınca Pocket sayfası normal bir bağlantı gibi açılır. Senkron olmadığı ve uygulama içi satın alma gerektiği bu bölümde yazar.

İletişim adresi `crenel@ayhan.fyi`dir. Destek sayfasında, gizlilik başvurusu bağlantısının açtığı bölümde ve iki uygulamanın alt menüsünde durur, sitede form yoktur. Paylaşılan bağlantılar her dilde kendi görselini gösterir. App Store sayfası açılana kadar indirme düğmesinin yerinde “Yakında App Store’da” yazar.
