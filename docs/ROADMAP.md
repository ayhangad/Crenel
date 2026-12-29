# Crenel yol haritası

Sıra önemlidir. Üstteki iş bitmeden alttakine geçilmez, kullanıcı başka karar verirse sıra değişir.

Kullanım:
- Bir işe başlarken satırın sonuna `🚧 <tarih>` eklenir. Başkasının başladığı iş üstlenilmez.
- İş bitince maddesi buradan silinir. Yeni davranış [PRODUCT.md](PRODUCT.md) dosyasına, teknik ayrıntı [ARCHITECTURE.md](../ARCHITECTURE.md) dosyasına yazılır.
- Bitmiş işlerin geçmişi burada tutulmaz. Geçmiş git'te ve [releases/](releases/) altındadır.
- Kapsam ya da karar değişirse önce bu dosya güncellenir.

Yönün ayrıntısı [design/MAC-DIRECTION.md](design/MAC-DIRECTION.md) dosyasındadır.

## Sonraki fikirler

1. Kayıt sırasında işaretleme. Tek tuşla an işaretlenir (Önemli, Karar, Görev, Sonra incele). Özet bu işaretleri öne alır.
2. Günlük özet. Gün sonunda toplantılar, kararlar ve yeni görevler tek kartta toplanır.
3. Dikte geliştirmeleri. Türkçe ve İngilizce arasında otomatik dil algılama, kullanıcının düzeltmelerinden sözlük öğrenme, uygulamaya özel üslup tercihleri, daha güçlü sesli düzenleme komutları.
4. Toplantı sonrası hazır çıktılar. İnceleyip kopyalamak için follow-up e-postası, Slack mesajı ya da haftalık rapor taslağı.

## Cihazda doğrulanacaklar

Otomatik testlerin çalıştıramadığı ve henüz gerçek cihazda kabul edilmemiş davranışlar:

- M1 ve M2 cihazlarda macOS 26 ve 27, Bluetooth kulaklık, gerçek Meet mute ve katılım.
- Gerçek kayıtta duraklatma ve devam, Meet mute uyarısı, sorun raporu paylaşma, iki kaydı birleştirme.
- Agent penceresinde gerçek toplantıyla Claude Code ve Codex sohbeti, model değiştirme, yeniden açılışta geçmiş.
- Ekran Kaydı izin istemi ve gerçek ekran görüntüsü, ses silme açıkken gerçek toplantı.
- Notch'ta yazıp kapattıktan sonra ön plandaki uygulamada imleç titremiyor, Esc paneli kapatıyor.
- Notch'ta ilk kurulum: her iznin sistem penceresi, ret, Sistem Ayarları'ndan dönüş ve kendiliğinden devam. İnternet Hesapları'ndan Google ve Outlook ekleme, gerçek dikte tuşuyla deneme, sahnelerin akıcılığı ve GPU kullanımı.
- Mikrofonla başlayan kayda sistem sesinin sonradan eklenmesi, kayıt sırasında mikrofon değiştirme.
- Gerçek görüşmede canlı transkript: Türkçe ve İngilizce, dil modelinin ilk inişi, uzun kayıtta CPU ve bellek.
- Whisper modelinin inmesi, duraklatılması, hazırlanması ve Türkçe toplantı kalitesi. Cihazda konuşmacı ayrımı.
- Bütün toplantılara soru: Apple'ın yerel modeli, OpenAI, Anthropic, Claude Code ve Codex ile gerçek cevap.
- MCP sunucusuna Claude Code ve Codex ile bağlanma, notch'taki okuma işareti.
- Silinen toplantının Çöp Sepeti'ne gitmesi ve oradan geri konması, gerçek çağrıda Join and record, ses çalarken transkriptin izlenmesi.
- Tarayıcıda ve video oynatıcıda notch'un çekilip geri gelmesi.
- Notch efektleri: boşta ve kayıt sırasında CPU, GPU ve pil ölçümü, Hareketi Azalt.
- Drive arayüzünün uygulamada kullanıcı tarafından gözden geçirilmesi.
