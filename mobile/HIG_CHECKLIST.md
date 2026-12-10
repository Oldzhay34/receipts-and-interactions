# HIG kontrol listesi (P5.4)

Kural: bir madde yalnız kanıtıyla [x] olur. Kanıt = test adı (`flutter test`, Kişi B'nin makinesinde geçti) ya da elle deneme. Cihazda ölçülmesi gereken maddeler [ ] kalır.

Kapsam: yeni ekranlar (Favoriler, Geçmiş), 4 sekmeli `AppShell`, `GlassNavBar`, boş/hata durumları.

## Dokunma hedefleri (≥ 44 x 44 pt)
- [x] Favori kaldırma düğmesi ve satırlar — `test/core/hig/hig_screens_test.dart` "favourite remove button and rows".
- [x] Geçmiş satırları — aynı dosya, "history rows".
- [x] Sekme çubuğu öğeleri — `GlassNavBar` minTapTarget 44 (P5.1 testleri: `test/core/widgets/glass/glass_components_test.dart`).

## Kontrast (WCAG 4.5:1 metin, 3:1 ikon/vurgu)
- [x] Açık ve koyu tema: gövde metni, ikincil metin, vurgu, hata rengi; arka plan gradyanının her noktasında, cam yüzeyin üstünde ve opak (azaltılmış şeffaflık) yüzeyde — `test/core/hig/contrast_test.dart` (tüm durumlar).
- [x] Düğme metni / vurgu rengi 4.5:1; yüksek kontrast kenarlığı 7:1 — aynı dosya.
- [ ] Gerçek cihazda parlak ışık altında okunabilirlik — elle, denenmedi.

## Dynamic Type (en büyük boyut, 3x)
- [x] Geçmiş ve Favoriler, açık ve koyu, 360 pt genişlikte taşma yok — `hig_screens_test.dart` "Dynamic Type at the largest size (3x)".
- [x] Sekme etiketleri en fazla 1.35x büyür (sistem sekme çubuğu gibi), 4 etiket tek satıra sığar; ekran okuyucu tam etiketi okur — "the tab bar labels still fit (growth is capped)".
- [x] Emülatörde sistem yazı boyutu en büyük — HAYIR: denenmedi (emülatör maddesi 8).

## Güvenli alan
- [x] Yatay mod + çentik boşlukları (sol/sağ 47, alt 21): başlık ve satırlar boşluklara girmiyor — "landscape with notch insets keeps content out of them".
- [x] Sekme çubuğu ana ekran göstergesinin (alt 34) üstünde — "the tab bar sits above the home indicator".
- [x] Liste sonunda yüzen sekme çubuğu için ≥100 pt boşluk — "the list ends with room for the floating tab bar".
- [ ] Gerçek çentikli iPhone / yatay mod — Mac ve cihaz yok, denenmedi.

## Açık / koyu tema
- [x] Koyu modda yeni iki sekme okunur — Kişi B emülatörde elle denedi (madde 9).
- [x] Boş durum çizimi iki temada çiziliyor, ekran okuyucudan gizli — `test/core/widgets/state_views_test.dart`.

## Şeffaflık azaltma / hareket azaltma
- [x] `highContrast` veya `disableAnimations` ile hiç bulanıklık yok (BackdropFilter = 0) — "no blur at all with …".
- [x] `disableAnimations` ile sayfa geçişi animasyonsuz — `test/core/router/glass_page_test.dart`.

## Erişilebilirlik (VoiceOver / TalkBack)
- [x] Kaldır düğmesi "Remove <ad> from favorites" olarak okunuyor; satır etiketi ad + puan + süre + tarih — `favorites_page_test.dart`, `history_page_test.dart`.
- [ ] VoiceOver (iOS) ve TalkBack ile gerçek dolaşma — denenmedi.

## Performans
- [x] BackdropFilter sayısı: liste ekranı yalnız sekme çubuğunu bulanıklaştırır (≤ 1) ve satır sayısı arttıkça artmaz (1 satır = 20 satır) — "a list screen blurs only the tab bar, however long the list", "the favourites screen blurs only the tab bar". Satırlar bulanıksız `GlassSurface(blurSigma: 0)`.
- [ ] Kaydırma akıcılığı (profile modu, DevTools jank): denenmedi. Nasıl: `flutter run --profile -d <cihaz>`; DevTools > Performance; Geçmiş listesini (≥ 40 kayıt) hızlı kaydır; kırmızı kare sayısını ve en yavaş kare süresini yaz. Emülatör bu ölçüm için güvenilir değil.

## Haptic ve hareket
- [x] Haptic: sekme (selectionClick), düğme (lightImpact), satır (selectionClick), favori kaldırma başarı (mediumImpact) / hata (heavyImpact) — kod: `core/feedback/haptics.dart`, `favorites_page.dart`. Hissi cihazda elle denenmedi.
- [x] Sekme geçişi solma animasyonu, tarif detayı solma + kayma — Kişi B emülatörde gördü.
