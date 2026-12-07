# Home CCTV - Android TV app (BWP Experts)

Hikvision NVR ke saare cameras Android TV par live grid mein dikhata hai (LibVLC, RTSP).

- Grid: har camera sub stream (x02) par, kam bandwidth.
- OK / click: woh camera full screen, main stream (x01) HD.
- ◀ ▶ (ya Channel +/-): agla / pichla camera. BACK ya OK: grid par wapas.
- Camera par OK daba kar rakhein (ya MENU): Full screen / Bari screen par lagayen / Jagah badlein (move) / Hide.
- Move: camera utha kar arrow se nayi jagah par OK dabayen (BACK = cancel). Touch ya mouse: daba kar drag-drop.
- Bari screen layout: ek camera bada (HD main stream), baaqi chhote side aur neeche.
- Aakhri tile (Menu): layout badlein, hidden cameras wapas lao, NVR settings.
- Order, bari screen aur hidden cameras TV par save rehte hain.
- TV aur NVR ek hi WiFi / network par hone chahiyein.

## APK kaise bane
GitHub par push karte hi **Actions → Build APK** chalta hai. Khatam hone par run kholein aur
**Artifacts → HomeCCTV-TV-apk** download karein (zip ke andar `HomeCCTV-TV.apk`).

Ya Android Studio mein project kholein → Build → Build APK(s).

## TV par install
1. TV Settings → Security/Device Preferences → **Unknown sources** on karein.
2. APK USB se, ya "Send Files to TV" / "Downloader" app se TV par le jayein aur install karein.
3. Pehli dafa app Settings kholegi: NVR password daal kar Save karein.
