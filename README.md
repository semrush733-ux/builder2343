# Home CCTV - Android TV app (BWP Experts)

Hikvision NVR ke saare cameras Android TV par live grid mein dikhata hai (LibVLC, RTSP).

- Grid: har camera sub stream (x02) par, kam bandwidth.
- OK / click: woh camera full screen, main stream (x01) HD.
- ◀ ▶ (ya Channel +/-): agla / pichla camera. BACK ya OK: grid par wapas.
- Aakhri tile ya remote ka MENU button: Settings (NVR IP, port, username, password, camera names, auto start).
- TV aur NVR ek hi WiFi / network par hone chahiyein.

## APK kaise bane
GitHub par push karte hi **Actions → Build APK** chalta hai. Khatam hone par run kholein aur
**Artifacts → HomeCCTV-TV-apk** download karein (zip ke andar `HomeCCTV-TV.apk`).

Ya Android Studio mein project kholein → Build → Build APK(s).

## TV par install
1. TV Settings → Security/Device Preferences → **Unknown sources** on karein.
2. APK USB se, ya "Send Files to TV" / "Downloader" app se TV par le jayein aur install karein.
3. Pehli dafa app Settings kholegi: NVR password daal kar Save karein.
