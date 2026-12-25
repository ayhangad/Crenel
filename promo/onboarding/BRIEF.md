# Crenel onboarding filmi

- Kaynak: `artifacts/ux-audit/prototip-son.html`. Film prototipin kendisini oynatır; metin, görsel veya sahne eklenmez.
- Biçim: 1200 × 1200 (X gönderisi), 60 fps, 64,8 sn. Düz açık gri zemin (#d6d7da). Ağır kamera, tek imleç, sahneler arası sönme ve yerleşme.
- İlk kare kapaktır (takvim adımı, izin penceresinden önce); X küçük resim olarak bunu gösterir. Akış ikinci kareden başlar.
- 2400 px çizilip 1200 px'e küçültülür: yazı ve ince çizgiler daha keskin olur.
- Ses: yalnızca Earshot pad'lerinden kurulan kısık ambiyans. Vurma, efekt ve melodi yok.
- Filme özgü olanlar: imleç, kamera, düğmelerin yumuşak giriş ve çıkışı. Alttaki prototip gezinme çubuğu ve üstteki menü çubuğu gizlidir.
- Saat 24 Aralık 15:18'e sabittir; ilk etkinlik 15:30, sayaç 12 dakikadır.
- Sistem pencerelerinin içeriği prototiptekiyle aynıdır, yalnızca çizimi macOS 27 Liquid Glass (açık) görünümüne göredir (`scripts/system-windows.css`).

Üretim: `npm install`, ardından `sh scripts/final.sh`. Tıklama anları `src/films/main/timeline.ts` içindedir; değişirse `node scripts/probe.mjs` imleç hedeflerini yeniden ölçer.
