# Crenel Pocket gizlilik politikası

Yürürlük tarihi · {{effectiveDate}}

Bu metin iPhone için Pocket uygulamasını ve Pocket destek sayfalarını kapsar. Veri sorumlusu ve iletişim bilgileri · {{operator}}

## Telefonunda neler kalır?

Pocket hesabı açmadan ses kaydedebilirsin. Mikrofonu kayıt için kullanırız. Kayıtlar, içe alınan ses, klasörler, özel kelimeler, konuşmacı adları, metinler, özetler ve sohbetler iPhone’unda saklanır. Yedekler cihaz ayarlarına bağlıdır. Yalnızca yerel kayıt yaparken sesini yapay zekâ hizmetlerine göndermeyiz.

Birini kaydetmeden önce amacı, kimlerin erişeceğini ve varsa çevrimiçi işlemeyi anlat. Herkesin iznini al. Başkasından gelen dosyaları yalnızca işlemeye yetkin varsa kullan. Sesin bir kayıtta yer alıyorsa yerel kopya için kaydı yapan kişiye, bizim işlediğimiz bilgiler için [bize ulaşabilirsin](/pocket/support#privacy-request).

## Çevrimiçi işlemeyi seçtiğinde

- **Transkript.** Yapay zekâ izninle Pocket API, canlı veya dosyadan alınan sesi, dil ayarını ve varsa özel kelimelerini Deepgram’a iletir. Konuşmayı metne çevirir ve konuşmacıları ayırır. Her istekte model geliştirme programı dışında kalmayı seçeriz. Genel hizmet adresi belirli bir ülkede işleme garantisi vermez.
- **Başlık ve özet.** Otomatik başlık ve özet ilk kurulumda kapalıdır. Açarsan tamamlanan yeni transkriptler, kapalıyken özet istersen seçtiğin metin, dil ve özet tercihiyle birlikte Anthropic’e gider.
- **Sorular.** Anthropic sorunla birlikte ilgili transkript bölümlerini ve varsa son dört soru-cevap çiftini alabilir. Bu işlem için ses gönderilmez. Yanıtlar hatalı olabilir. Önemli bilgileri kayıttan kontrol et.
- **İznini değiştirme.** Ayarlar → Gizlilik’te otomatik özeti kapatabilirsin. Elle özet istemek veya soru sormak yine metin gönderir. Yapay zekâ iznini geri çekmek bu hizmetlere yeni aktarımları durdurur. Önceden iletilen bilgileri geri almaz. Yerel kayıt ve mevcut içerikleri dışa aktarma çalışmaya devam eder.

## Satın alma, güvenlik ve kullanım

Apple ödemeyi işler. Abonelik hakkını kontrol etmek, satın alımları geri yüklemek ve abonelikleri analiz etmek için RevenueCat kullanırız. Uygulama açıldığında RevenueCat rastgele oluşturulmuş bir uygulama kimliği, cihaz bilgileri ve satın alma geçmişini alabilir. Müşteri profilinde varsa işlem ülkesini, yoksa son bağlantının IP adresinden tahmin ettiği ülkeyi gösterebilir. RevenueCat, ülkeyi belirledikten sonra IP adresini saklamadığını bildirir. RevenueCat’e ses veya metin göndermeyiz. Reklam takibi yapmayız.

Pocket telefonunun konum iznini istemez ve GPS kullanmaz. Otomatik başlık, özet ve sohbetin kullanılabilirliğini kontrol etmek için Cloudflare’ın bağlantının IP adresinden tahmin ettiği ülkeyi ve Ukrayna’da bölgeyi kullanırız. Bu kontrolün sonucunu veya ülkeyi Pocket veritabanına kaydetmeyiz. Abonelikteki transkript süresi ise Apple hesabının App Store ülkesine göre belirlenir.

Pocket API, cihaz doğrulama isteklerini sınırlamak için IP adresinden geçici bir değer üretir. Bu sayaçlarda açık IP adresi tutulmaz. Ağ ve barındırma sağlayıcılarının günlükleri ayrıca değerlendirilir.

Hakkını doğrulamak, aynı işlemi iki kez saymamak ve kötüye kullanımı önlemek için Apple işlem bilgilerini ve cihaz doğrulamasını kontrol ederiz. Kurulumun doğrulama anahtarı ve sayacı, işlem ve içerikten türetilmiş özet değerler, kullanım miktarı, işlenen zaman aralıkları ve iptal durumu tutulabilir.

## Saklama ve aktarım

Pocket API ses, transkript veya sohbet arşivi tutmaz. Saatlik temizlik, 24 saati aşan işlem kayıtlarını, başlangıcından 40 gün geçen kota dönemlerini ve alındıktan sonra 40 günü geçen RevenueCat olaylarını siler. Kurulum ve iptal kayıtlarında otomatik son tarih yoktur. Anthropic API girdilerini ve çıktılarını normalde 30 gün içinde siler. Güvenlik, hukuk ve sözleşme istisnaları olabilir. {{retention}}

İşleme yurt dışında gerçekleşebilir. Hizmet sağlayıcılarımızdan bilgilerini bu politikayla eşdeğer düzeyde korumalarını isteriz. {{transfers}}

Bilgileri uygulamadaki seçimlerinden, kayıt ve dosyalardan, cihazdan ve satın alma hizmetlerinden elektronik olarak alırız. İşleme amaçları ve hukuki dayanaklar · {{legalBases}}

Bize e-posta gönderirsen adresini ve mesajını talebini yanıtlamak için işleriz. {{supportProcessing}}

Verilerinin nasıl işlendiğiyle ilgili bir şikâyetin varsa [bize yazabilirsin](/pocket/support#privacy-request). Başvurunu aldığımızı bildirir, konuyu inceler ve sonucu sana iletiriz. Ses kaydı, transkript, şifre, doğrulama kodu veya ödeme belgesi gönderme.

## Silme ve hakların

Kütüphane’den bir kaydı silebilir veya Ayarlar → Gizlilik → Yerel kayıtları ve içerikleri sil’i seçebilirsin. Bu işlem aboneliğini iptal etmez. Dışa aktardığın kopyalar, yedekler, teknik kayıtlar ve sağlayıcılardaki bilgiler ayrıca yönetilir.

Uygulanabilir hukuka göre işleme ve alıcılar hakkında bilgi, erişim, düzeltme, silme, kısıtlama, taşınabilirlik ve değişikliklerin alıcılara bildirilmesini isteyebilir, işlemeye itiraz edebilir, rızanı geri çekebilir ve yetkili kuruma şikâyette bulunabilirsin. Yalnızca otomatik analizden doğan aleyhine sonuçlara itiraz ve hukuka aykırı işlemeden doğan zararın giderilmesini talep etme hakların saklıdır. [Özel başvuru gönder](/pocket/support#privacy-request). Gerekirse yalnızca talebi doğrulamaya yetecek ek bilgi isteriz. {{rightsChannel}}
