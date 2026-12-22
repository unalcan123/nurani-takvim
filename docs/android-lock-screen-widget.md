# Nuranî Takvim – Android mini kilit ekranı widget

Android'in kendi PIN/parmak izi kilidini değiştirmeyen yerel AppWidget. 160 × 60 dp hedef boyutuyla şeffaf, gölgeli beyaz iki satır: sıradaki namaz vakti ve kalan süre. Âyet, şehir, önceki vakit ve panel arka planı kullanıcı tercihiyle kaldırıldı; uygulamanın kendi içeriği değişmez.

## Kurulum ve veri
- Ayarlar > Kilit Ekranı, kurulum yönergesi ve senkronizasyon eylemi.
- Samsung Galaxy Store > Good Lock > LockStar > Kilit ekranı > Widget ekle > Nuranî Takvim – Kilit Ekranı. Host desteği cihaz/sürüm bazında değişir.
- Önceki büyük widget ekliyse kaldırıp yeniden ekleyin. Widget yerini ve boyutunu LockStar'da ayarlayın.
- Vakitler mevcut uygulamanın seçili ilçe/namaz takvimi önbelleğinden alınır; hizmet tekrar çağrılmaz. Eksik/eskimiş veri tahmini yapılmaz.
- Android Chronometer bileşeni (API 24+) canlı sayar; kesin alarm yoksa yalnız vakit gösterilir. Alarm tetikleme Doze/host davranışı nedeniyle gecikebilir. Widget kesin alarm iznini kendisi istemez.
- Kayıtlı takvim sona ererse uygulama açılıp veri yenilenmeli; arka planda konum veya ağ kullanılmaz. Cihaz saat dilimi, mevcut uygulamanın yerel saat yaklaşımıyla aynıdır.
- Telefonun arka planı sistem ayarlarından seçilir. Widget duvar kâğıdını otomatik değiştirmez. Widget kilit ekranı desteklenmeyen cihazda ana ekrana eklenebilir.

## Doğrulama planı
1. flutter test ve flutter build apk. Mevcut TV, Web ve iOS davranışı değişmemeli.
2. Samsung / One UI fiziksel cihaz: widget seçicide görünme, PIN/biometriyi atlamama, konum seçimi, ekran kilidi, güncelleme butonu.
3. İmsak öncesi, vakit geçişi, yatsı sonrası ertesi gün imsak, gece yarısı, yaz saati; eksik/bozuk/sona ermiş önbellek; yeniden başlatma; ekran kilitli ve Doze.
4. Büyük yazı tipi ve farklı açık/koyu duvar kâğıtları; cihazda ekrana sığma, yeniden boyutlandırma.
5. Kesin alarm izni kapalı/açık; widget silindiğinde özel yenileme alarmının iptali; mevcut ezan bildirimleri ikinci kez tetiklenmemeli.
