# Changelog

Semua perubahan penting pada **Reclip** dicatat di sini dan otomatis ditampilkan pada GitHub Releases serta popup **Cek Update** di dalam aplikasi.

## [0.3.6] - 2026-12-19
### Added
- **Downloader Video TikTok (Tanpa Watermark — Android, iOS, & Windows)**: Mendukung `tiktok.com`, `vt.tiktok.com`, dan `vm.tiktok.com` via TikWM HD API (otomatis retry jika kena jeda 1 req/s), fallback HTML `__UNIVERSAL_DATA_FOR_REHYDRATION__`, serta fallback `yt-dlp` Android.
- **Tombol Paste Link & Clear**: Menambahkan tombol **Paste Link** (otomatis mengekstrak URL bersih dari teks share Sosmed) dan tombol **Clear** di bawah kolom input link pada tab Beranda.
- **Anti-Limit Download & AI**:
  - Rotasi User-Agent browser + multi-endpoint fallback untuk Instagram (`/embed/captioned/`, GraphQL), Facebook (`m.facebook.com`, `plugins/video.php`), Threads (`.com`/`.net`), dan YouTube (`mweb` + backoff 429).
  - Menambahkan opsi **Cookie Browser Meta (Opsional)** di tab **Pengaturan -> Anti-Limit Download Sosmed** untuk melewati batas anonim 2–3 video pada Instagram/Facebook/Threads.
  - Menambahkan pacing batch, backoff retry `429`, dan auto-failover Gemini <-> Groq saat memproses mode **AI Auto**.

## [0.3.5] - 2026-12-17
### Added
- **Versi Windows Desktop (`.exe` Installer & `.zip` Portable)**: Menambahkan runner Windows 64-bit (`Reclip Studio`) beserta dukungan `sqflite_common_ffi`, `video_player_win`, `ffmpeg_kit_flutter_new` (GPL + `libx264`/`libass`), `sherpa_onnx`, escaping path FFmpeg Windows, serta simpan video ke folder `Videos\Reclip`.
- **Workflow Build Windows Otomatis**: GitHub Actions kini membuild `Reclip-vX.Y.Z-windows-x64-setup.exe` (Inno Setup installer yang mendukung timpa update) dan `Reclip-vX.Y.Z-windows-x64-portable.zip` di setiap rilis bersama Android APK & iOS IPA.

## [0.3.4] - 2026-12-17
### Added
- **Downloader Video Meta (Instagram, Facebook, Threads) — Android & iOS**: Kini Reclip mendukung unduh & klip otomatis langsung dari link **Instagram** (Reels / Post / IGTV / `/share/`), **Facebook** (Watch / Reels / `fb.watch` / `/share/`), dan **Threads** (`threads.net` & `threads.com`), selain YouTube dan URL MP4 langsung.
- **Ekstraktor Lintas Platform**: Extractor Dart bawaan membaca stream HD/MP4 (`browser_native_hd_url`, `video_versions`, `progressive_url`, + fallback GraphQL Instagram) sehingga berjalan di **iOS & Android**, lengkap dengan fallback `yt-dlp` di Android.

## [0.3.3] - 2026-12-17
### Fixed
- **Pencarian YouTube Anti-Crash (Android & iOS)**: Memperbaiki crash `FormatException: Invalid radix-10 number ... Streamed` dari `youtube_explode_dart` saat mencari channel gaming/livestream (seperti hasil video *Streamed ...* atau *LIVE*).
- **Parser InnerTube JSON + Fallback**: Pencarian YouTube kini memakai endpoint InnerTube JSON (`youtubei/v1/search`) dengan fallback otomatis ke `ytInitialData` serta parsing durasi yang aman untuk video normal, VOD *Streamed*, maupun *LIVE*.

## [0.3.2] - 2026-12-17
### Perbaikan Teks & Bahasa Subtitle
- **Fix Tulisan Melebar Keluar Layar:** Mengubah `.ass` dari `WrapStyle: 2` (non-wrap) ke `WrapStyle: 0`, menambahkan margin aman `80px`, ukuran font proporsional (`48`/`54`), *auto word-wrap* headline, serta pemecah subtitle menjadi potongan pendek maks 6 kata agar selalu rapi di dalam layar `1080x1920`.
- **Auto-Detect Bahasa Video & Terjemahan Subtitle ke Indonesia:** Menambahkan opsi **Bahasa Video** (`Deteksi Auto` / `Indonesia` / `English`) dan **Bahasa Subtitle** (`Indonesia (Translate)` / `Sesuai Video` / `English`) menggunakan AI gratis (Gemini/Groq), sehingga video berbahasa Inggris tetap mendapat subtitle bahasa Indonesia yang serasi dengan headline.

## [0.3.1] - 2026-12-17
### Perbaikan Kritis AI & iOS Build
- **Update Model AI Aktif + Auto-Fallback:** Memperbarui model default **Gemini** (`gemini-3.5-flash` / `gemini-3.5-flash-lite` / `gemini-flash-latest`) dan **Groq** (`openai/gpt-oss-120b` / `qwen/qwen3.8-27b` / `openai/gpt-oss-20b`) beserta fallback otomatis, serta `whisper-large-v3-turbo` → `whisper-large-v3` agar tidak terkena error `404 model_not_found`.
- **Perbaikan Build iOS `.ipa`:** Memakai runner `macos-latest` (Xcode terbaru) untuk kompatibilitas `video_player_avfoundation` Swift.

## [0.3.0] - 2026-12-16
### Perbaikan Kritis & Fitur Baru
- **Perbaikan Download YouTube (`yt-dlp` + Multi-Client Fallback):** Menambahkan `youtubedl-android` (`yt-dlp` + Python runtime) di Android beserta tombol **Update yt-dlp** di Pengaturan, serta memperbaiki `youtube_explode_dart` agar memakai `requireWatchPage: false` + auto-merge stream `videoOnly + audioOnly` via FFmpeg (mengatasi error HTTP 403 & WatchPage).
- **Perbaikan Subtitle `.ass` (`libass`):** Membundel font `Roboto-Bold.ttf` dan parameter `fontsdir` sehingga subtitle & headline banner tampil tajam di Android maupun iOS.
- **Bisa Dipakai Tanpa API Key (Mode Potong Manual & Unduh Video):** Menambahkan mode **Manual** (potong detik mulai/durasi + opsional import `.srt`), mode **Unduh Saja**, serta fitur **Cari Video YouTube** langsung di Beranda.
- **Simpan ke Galeri:** Ekspor hasil klip `9:16` langsung ke Galeri HP (`Movies/Reclip` di Android MediaStore & Photos di iOS).
- **Ukuran APK Lebih Ringkas & Audio Aman:** Menambahkan `abiFilters` `arm64-v8a` di Gradle dan kompresi audio Groq Whisper ke AAC 32kbps (~14 MB/jam agar aman dari batas 25 MB).
- **Uji Koneksi API Key & Jadwal Kustom:** Tombol **Uji** key Groq/Gemini di Pengaturan, pemilih tanggal/jam jadwal di Studio, dan tombol **Jalankan Antrean Jatuh Tempo** di Jadwal.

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
