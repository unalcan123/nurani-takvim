# Nuranî Takvim – Android kilit ekranı widget (pilot)

Android'in kendi PIN/parmak izi kilidini değiştirmeyen yerel AppWidget. Koyu, yarı saydam, açık yeşil/altın panel; cihazın saat ve duvar kâğıdı korunur. Google Play'e veya main'e dağıtım yapılmaz; önce fiziksel Samsung testi.

## Kurulum ve veri
- Ayarlar > Kilit Ekranı, kurulum yönergesi ve senkronizasyon eylemi.
- Samsung Galaxy Store > Good Lock > LockStar > Kilit ekranı > Widget ekle > Nuranî Takvim – Kilit Ekranı. Host desteği cihaz/sürüm bazında değişir.
- Vakitler mevcut uygulamanın seçili ilçe/namaz takvimi önbelleğinden alınır; hizmet tekrar çağrılmaz. Eksik/eskimiş veri tahmini yapılmaz. İmsak öncesi dünün yatsısı yalnız mevcutsa görünür.
- Günün âyeti mevcut Flutter asset'inden, mevcut günlük seçim mantığına uyumlu seçilir; örnek içerik işareti saklanır. Uzun âyetler widget alanına sığdıkça görünür (kalanı uygulamada okunabilir).
- Android'in Chronometer bileşeni (API 24+) canlı sayar; kesin alarm yoksa yalnız vakit gösterilir. Alarm tetikleme Doze/host davranışı nedeniyle gecikebilir. Widget kesin alarm iznini kendisi istemez.
- Kayıtlı takvim sona ererse uygulama açılıp veri yenilenmeli; arka planda konum veya ağ kullanılmaz. Cihaz saat dilimi, mevcut uygulamanın yerel saat yaklaşımıyla aynıdır.
- Telefonun arka planı sistem ayarlarından seçilir. Widget duvar kâğıdını otomatik değiştirmez. Widget kilit ekranı desteklenmeyen cihazda ana ekrana eklenebilir.

## Doğrulama planı
1. flutter analyze; flutter test; flutter build apk --debug. Mevcut TV, Web ve iOS davranışı değişmemeli.
2. Samsung / One UI fiziksel cihaz: widget seçicide görünme, PIN/biometriyi atlamama, konum seçimi, ekran kilidi, güncelleme butonu.
3. İmsak öncesi, vakit geçişi, yatsı sonrası ertesi gün imsak, gece yarısı, yaz saati; eksik/bozuk/sona ermiş önbellek; yeniden başlatma; ekran kilitli ve Doze.
4. Uzun âyet ve büyük yazı tipi; cihazda ekrana sığma, yeniden boyutlandırma; âyet görünürlüğü ayarını kapatıp açma.
5. Kesin alarm izni kapalı/açık; widget silindiğinde özel yenileme alarmının iptali; mevcut ezan bildirimleri ikinci kez tetiklenmemeli.
