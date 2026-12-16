# Changelog

Semua perubahan penting pada **Reclip** dicatat di sini dan otomatis ditampilkan pada GitHub Releases serta popup **Cek Update** di dalam aplikasi.

## [0.1.0] - 2026-12-16
### Fitur Baru
- Inisialisasi aplikasi **Reclip** lintas platform (Android `.apk` & iOS `.ipa`) dengan ID permanen `id.mfxnan.reclip`.
- Input video dari link YouTube (`youtube_explode_dart`) maupun file galeri lokal.
- Transkripsi ucapan via **Groq Whisper Turbo** (gratis) & analisis momen viral 30–89 detik menggunakan **Gemini 2.5 Flash** / **Groq Llama 3.3 70B**.
- Render video vertikal `1080x1920` (`9:16`) dengan mode **Blur Background** & **Smart Face Crop** (Android `FaceDetector` / iOS Apple `Vision`) + burn-in subtitle `.ass` & headline banner.
- Penyimpanan SQLite lokal (`reclip.db`) untuk daftar klip dan antrean jadwal platform (TikTok, YouTube Shorts, Instagram, Facebook) + Share Sheet dengan auto-copy caption.
- **OTA In-App Updater**: cek rilis GitHub terbaru, tampilkan catatan perubahan, verifikasi SHA-256, dan timpa update APK langsung tanpa uninstall.
- GitHub Actions CI/CD otomatis untuk build **Android Signed APK** & **iOS IPA** serta publikasi ke GitHub Releases.
