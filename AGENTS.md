# Crenel çalışma kuralları

- İşe başlamadan önce `docs/PRODUCT.md` ve `ARCHITECTURE.md` dosyalarını oku. Arayüz işiyse
  `docs/DESIGN.md` ve `docs/design/MAC-DIRECTION.md` dosyalarını da oku.
- Yapılacak işler `docs/ROADMAP.md` içindedir. Üstlendiğin maddeyi `🚧 <tarih>` ile işaretle.
  Başkasının işaretlediği maddeye dokunma. İş bitince maddeyi ROADMAP'ten sil, yeni davranışı
  `docs/PRODUCT.md` ve gerekiyorsa `ARCHITECTURE.md` içine yaz.
- Xcode proje ayarları için yalnızca `macos/project.yml` dosyasını değiştir, ardından `macos/`
  içinde `xcodegen generate` çalıştır. `macos/Crenel.xcodeproj/project.pbxproj` elle düzenlenmez.
- Depo monorepo'dur: macOS uygulaması `macos/`, web sitesi `website/`, tanıtım videosu `promo/`
  altındadır.
- Kod değişikliğinden sonra ilgili build ve testleri yerelde çalıştır. CI yoktur, GitHub Actions
  eklenmez.
- Crenel Pocket (iOS) bu depoda değildir. Burada yalnızca web sitesindeki Pocket sayfası ve
  gizlilik metni durur.
