# Changelog

Semua perubahan penting pada **Reclip** dicatat di sini dan otomatis ditampilkan pada GitHub Releases serta popup **Cek Update** di dalam aplikasi.

## [0.2.0] - 2026-12-16
### Pembaruan & Fitur Baru
- **Ukuran APK Lebih Kecil (~75 MB):** Build Android kini dikhususkan untuk arsitektur `arm64-v8a` (`--target-platform android-arm64`) dengan tetap menjaga `versionCode` konsisten untuk timpa update tanpa uninstall.
- **Transkripsi Offline (Tanpa Internet / Tanpa Kuota):** Menambahkan mesin **Sherpa-ONNX Whisper Tiny + Silero VAD** yang berjalan di background `Isolate` + downloader model on-demand di menu Pengaturan.
- **Video Preview Player & Re-Render di Studio:** Putar hasil klip `9:16` langsung di dalam aplikasi dengan timeline scrubber, edit headline/caption/framing/subtitle, dan render ulang instan tanpa transkripsi ulang.
- **Auto-Upload Sosmed Gratis:** Dukungan unggah langsung via **YouTube Data API v3** (Shorts), **Meta Graph API v26.0** (Facebook & Instagram Reels), dan **TikTok Content Posting API v2** (Draft/Inbox), plus fallback Share Sheet.
- **Migrasi Database SQLite v2:** Data klip & jadwal lama tetap tersimpan aman saat menimpa update dari `v0.1.0` ke `v0.2.0`.

## [0.1.0] - 2026-12-16
### Fitur Baru
- Inisialisasi aplikasi **Reclip** lintas platform (Android `.apk` & iOS `.ipa`) dengan ID permanen `id.mfxnan.reclip`.
- Input video dari link YouTube (`youtube_explode_dart`) maupun file galeri lokal.
- Transkripsi ucapan via **Groq Whisper Turbo** (gratis) & analisis momen viral 30–89 detik menggunakan **Gemini 2.5 Flash** / **Groq Llama 3.3 70B**.
- Render video vertikal `1080x1920` (`9:16`) dengan mode **Blur Background** & **Smart Face Crop** (Android `FaceDetector` / iOS Apple `Vision`) + burn-in subtitle `.ass` & headline banner.
- Penyimpanan SQLite lokal (`reclip.db`) untuk daftar klip dan antrean jadwal platform (TikTok, YouTube Shorts, Instagram, Facebook) + Share Sheet dengan auto-copy caption.
- **OTA In-App Updater**: cek rilis GitHub terbaru, tampilkan catatan perubahan, verifikasi SHA-256, dan timpa update APK langsung tanpa uninstall.
- GitHub Actions CI/CD otomatis untuk build **Android Signed APK** & **iOS IPA** serta publikasi ke GitHub Releases.
