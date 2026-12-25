# Crenel Drive ve macOS arasındaki tasarım farkları

21 Aralık 2026 · [Etkileşimli referans](crenel-drive.html)

## Sıradaki tasarımlar

Aşağıdaki durumlar macOS uygulamasında var. HTML'de bazılarının temel ekranı var, ancak bu durumlar için ayrı bir tasarım yok. Bunlar mevcut bileşenlerle ve gerektiğinde yerel macOS denetimleriyle çalışıyor.

| Öncelik | Nerede görülür? | Tasarlanacak durumlar |
| --- | --- | --- |
| 1 | İlk kurulum ve izinler | Tüm özellikleri tek seferde kurma, yedi ayrı izin, reddedilen izin için Sistem Ayarları'na geçiş, geri dönüş ve kısmi başarı. |
| 1 | Kayıt ve kurtarma | Yarım kalan ses dosyasını kurtarma, mikrofon değişimi, toplantı uygulamasının değişmesi, sessiz durumunun doğrulanamaması, sistem kesintisi, otomatik durma sayacı, işlemeyi durdurma ve kayıt silme onayı. |
| 1 | Toplantı işleme | Yükleme yüzdesi, kuyrukta bekleme, özet oluşmadan yalnızca transkriptin hazır olması, yerel dosyanın okunamaması ve yeniden deneme. |
| 2 | Agent penceresi | Bağımsız üç sütunlu pencere, araç kurulu değilken açılış, oturum hatası ve araç işlem günlüğü. Toplantı içindeki sohbet, model seçimi ve görsel ekleri prototipte var. |
| 2 | Dikte ve kapalı notch | Modeli hazırlama, konuşma algılanmaması, korumalı alana yazamama, panoya kopyalama, geri alma, aktif görev süresi ve görev sayısı. |
| 2 | Ayarlar | Ayar araması, takvim hesabı ve bağlantı hataları, Hatırlatıcılar erişimi kesilince yerel depoya geçiş, API anahtarı ve kurulum durumu, cihaz içi model ve transkripsiyon sağlayıcısı ayrıntıları. |
| 2 | Görev geçmişi ve kullanım bilgileri | Geçmiş günlerde tamamlananları elle arşivlenenlerden ayırma, geçmişi temizleme onayı, haftalık kayıt dağılımı ve günlük dikte karşılaştırması. |
| 3 | Veri ve güncelleme | Veri klasörü, alan kullanımı, saklama süresini kısaltma ve tüm verileri silme onayları. Güncellemeyi indirme, kaydın bitmesini bekleme, yeniden başlatma ve güncelleme sonrası bildirim. |

İlk iki satırı birlikte tasarlamak, izin eksikliğiyle yarıda kalan bir kayıttan tekrar çalışır duruma geçişi uçtan uca gösterir.

## Uygulamadaki karşılıklar

- Pencerede açık ve koyu görünüm seçimi kenar çubuğunda ve Settings → General altında bulunur. Kamera çevresi ve ana gösterge koyu kalır. Ayarlar açılan sayfayı koruyan bir macOS panelidir.
- Notch'taki Meetings ve Tasks aynı depolardaki veriyi kullanır. Toplantıdan eklenmiş bir görev, notlar içinden de düzenlenir. Arşivden geri yükleme görevin durumunu değiştirmez.
- Görev alanında Return yazıldığı gibi kaydeder. Tab gösterilen tarih, tekrar ve öncelik önerilerini uygular. ⌘N yeni görev formunu, toplantı detayında ise yeni sohbeti açar.
- Önceki ana sayfadaki günlük cetvelin yerini sıralı takvim aldı. Haftalık kayıt sürelerine ve dikte sayılarına kenar çubuğunun altındaki sistem durumu satırından ulaşılır.
- Kayıt adı, takvim bağlantısı ve birleştirme Details → Edit recording altında bulunur. Transkript dili Settings → Recording altında yönetilir. Sorun raporunun önizlemesi Settings → Data altında açılır.
- Dikte geçmişinden metni başka bir uygulamaya taşımak için ok simgesinden sürükleme veya kopyalama kullanılır. Kısayol, macOS uygulamasındaki dikte tercihinden gelir.
- Kurulumdan çıkmak kayıt ya da dikte başlatmaz. Notları açmak modele istek göndermez. Kullanıcı mesaj gönderdiğinde veya Agent'ta devam etmeyi seçtiğinde oturum başlar.
- HTML'nin masaüstü duvar kâğıdı, tarayıcı kısayolları, örnek verileri sıfırlama ve senaryo seçicisi yalnızca tanıtım içindir. Pencere kontrolleri, dosya seçimi ve sistem izinleri macOS'a aittir.
