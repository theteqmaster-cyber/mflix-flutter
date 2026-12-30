# MFlix (Flutter)

Native Android local-network media streaming client for **Mphatic Gateway**.

## Highlights
- **Gateway Radar & QR Pairing (`lib/services/radar_service.dart`, `pair_screen.dart`, `qr_scan_screen.dart`)** — pairs seamlessly with your local MFlix Gateway host over Wi-Fi.
- **Catalog & Series Browser (`lib/screens/home_screen.dart`, `series_detail_screen.dart`)** — organizes movies and multi-episode series cleanly.
- **Native Playback & System Controls (`lib/screens/player_screen.dart`, `lib/services/system_service.dart`)** — full-screen orientation, brightness/volume ergonomics, and resume support.

## Build
```bash
flutter pub get
flutter build apk --release
```

---

*Built by **Mphathisi Ndlovu** (`Teqmaster` / `Mphatic`) under **M.P.A.S** · [mphathisi.com](https://mphathisi.com) · [iDevMight29K](https://idevmight29k.vercel.app) · [@theteqmaster-cyber](https://github.com/theteqmaster-cyber)*
