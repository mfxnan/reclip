# Blueprint Aplikasi **Reclip** — AI Video Clipper & Multi-Platform Autopilot (Android & iOS)

> [!NOTE]
> Blueprint ini dirancang berdasarkan hasil analisis arsitektur **ClipPilot** (`id.musicautopilot`) yang dioptimalkan ulang agar berjalan **lintas platform (Android `.apk` + iOS `.ipa`)**, menggunakan **tech stack terbaik yang 100% gratis**, serta memiliki **CI/CD GitHub Actions otomatis** dengan signing permanen agar update aplikasi bisa langsung ditimpa tanpa uninstall.

---

## 1. Pilihan Tech Stack Terbaik (100% Gratis & Lintas Platform)

Untuk membangun versi Android & iOS dari satu basis kode dengan performa native untuk pemrosesan video & AI on-device, pilihan terbaik adalah **Flutter (Dart)** dengan **Native Platform Channels / FFI** untuk modul berat.

| Komponen | Pilihan Gratis Terbaik | Alasan & Catatan Teknis (Android vs iOS) |
|---|---|---|
| **Framework UI & App** | **Flutter (Dart)** | 1 codebase untuk Android & iOS, animasi 60/120fps untuk timeline & preview video, dukungan FFI langsung ke C/C++ (ONNX). |
| **State Management & DB Lokal** | **Riverpod** + **Drift (SQLite)** | Gratis, type-safe, mendukung relasi kompleks (proyek, transkrip, klip, antrean jadwal, riwayat publikasi). |
| **Video Downloader** | **Hybrid:**<br>• **iOS & Android:** `youtube_explode_dart` (Pure Dart) + Import File Lokal<br>• **Android Ekstra:** `youtubedl-android` (`yt-dlp`)<br>• **Fallback Opsional Gratis:** Self-hosted Cobalt / `yt-dlp` di HuggingFace Spaces / Render Free | **Penting:** iOS melarang menjalankan binary/subprocess Python (`yt-dlp`) di dalam sandbox aplikasi. `youtube_explode_dart` berjalan murni di Dart pada iOS & Android. |
| **Video Processing & Burn-in Subtitle** | `ffmpeg_kit_flutter_new` (komunitas aktif pengganti `ffmpeg-kit`) + **Media3 Transformer** (Android) / **AVFoundation** (iOS) | Mendukung filter `split`, `boxblur`, `crop`, `overlay`, dan burn-in subtitle `.ass` (`libass`). |
| **Speech-to-Text (Hybrid)** | • **Online (Gratis & Cepat):** **Groq Whisper API** (`whisper-large-v3-turbo`)<br>• **Offline (Unlimited):** `sherpa_onnx` (Whisper `tiny`/`base` int8 + Silero VAD) | `sherpa_onnx` mendukung Android & iOS. Model diunduh on-demand dari HuggingFace agar ukuran APK/IPA tetap kecil. |
| **AI Viral Moment, Headline & Caption** | • **Groq Free Tier** (`llama-3.3-70b-versatile` / `gpt-oss-120b`)<br>• **Google Gemini API Free Tier** (`gemini-2.5-flash`) | Gemini 2.5 Flash gratis dengan *context window* 1 juta token—bisa menganalisis transkrip video panjang (1–2 jam) sekaligus tanpa terpotong! |
| **Face Tracking (Smart 9:16 Framing)** | • **Android:** Google ML Kit Face Detection (on-device, gratis) atau `android.media.FaceDetector`<br>• **iOS:** Apple **Vision Framework** (`VNDetectFaceRectanglesRequest`) | 100% gratis, offline, dan memakai akselerasi Neural Engine / GPU bawaan HP tanpa membengkakkan ukuran aplikasi. |
| **Terjemahan Subtitle (Opsional)** | **Google ML Kit On-Device Translation** (Android/iOS) / **LibreTranslate** | Gratis tanpa batas kuota API. |
| **Auto-Publish Sosial Media** | • **API Resmi Gratis:** YouTube Data API v3, Meta Graph API (FB & IG Reels), TikTok Content Posting API v2<br>• **Fallback Gratis Tanpa Ribet:** Native Share Sheet + Auto-Copy Caption | Menggantikan layanan berbayar pihak ketiga (seperti Zernio) dengan integrasi langsung API resmi gratis + fallback Share Sheet. |
| **CI/CD & Distribusi Update** | **GitHub Actions** (Ubuntu + macOS runner gratis untuk repo publik) + **GitHub Releases** | Build otomatis `.apk` (signed) & `.ipa`, auto-changelog, serta OTA update checker di dalam aplikasi. |

---

## 2. Arsitektur Sistem & Alur Pipeline

### 2.1 Arsitektur Modular (`mfxnan/reclip`)

```text
reclip/
├── lib/
│   ├── core/
│   │   ├── database/          # Drift SQLite (projects, transcripts, clips, queue, history)
│   │   ├── network/           # Dio HTTP client, rate limiter, retry backoff
│   │   ├── updater/           # GitHub Releases OTA checker & changelog viewer
│   │   └── storage/           # Manajemen cache, model AI, & auto-cleanup
│   ├── services/
│   │   ├── downloader/        # Hybrid: youtube_explode_dart + Android yt-dlp channel + File Picker
│   │   ├── speech/            # Groq Whisper client + Sherpa-ONNX offline worker + checkpoint
│   │   ├── ai_brain/          # Gemini 2.5 Flash & Groq LLM (Moment Scorer, Headline, Caption)
│   │   ├── vision/            # Platform channel -> ML Kit (Android) / Apple Vision (iOS)
│   │   ├── renderer/          # FFmpeg filtergraph builder + generator file .ass subtitle
│   │   └── publisher/         # YouTube v3, Meta Graph API, TikTok API v2, Native Share
│   └── features/
│       ├── home/              # Discovery feed, tempel link, status kuota API & OTA banner
│       ├── studio/            # Editor klip, timeline trim 30-89s, preset subtitle & framing
│       ├── schedule/          # Kalender slot tayang (WIB), antrean publish, background worker
│       └── settings/          # API keys (disimpan terenkripsi), model offline, akun sosmed
├── android/                   # Kotlin bridge (yt-dlp, Media3/FaceDetector, ForegroundService, FileProvider)
├── ios/                       # Swift bridge (AVFoundation, Vision FaceDetector, BackgroundTasks)
└── .github/workflows/
    └── release.yml            # Build APK (signed) + IPA (unsigned/signed) + GitHub Release
```

### 2.2 Alur Kerja Pemrosesan Video (End-to-End)

```mermaid
flowchart TD
    A["Input Sumber (Link YouTube / Discovery / File Lokal)"] --> B{"Platform & Sumber?"}
    B -- "Android + URL" --> C["youtubedl-android / youtube_explode_dart"]
    B -- "iOS + URL" --> D["youtube_explode_dart / Fallback Server Gratis"]
    B -- "File Galeri / Files" --> E["Copy ke Workspace Proyek"]
    C --> F["Ekstrak Audio 16kHz Mono via FFmpeg"]
    D --> F
    E --> F

    F --> G{"Mode Transkripsi"}
    G -- "Online Gratis" --> H["Groq Whisper API (whisper-large-v3-turbo)"]
    G -- "Offline Unlimited" --> I["Sherpa-ONNX (Whisper + Silero VAD + Checkpoint)"]
    H --> J["Simpan Transkrip & Word/Segment Timestamps ke SQLite"]
    I --> J

    J --> K["AI Moment Selector (Gemini 2.5 Flash / Groq LLM)"]
    K --> L["Filter Durasi 30-89s + Viral Score (Hook, Emotion, Context)"]
    L --> M["Generate Headline, Caption & Hashtag"]

    M --> N["Smart Framing & Look Engine"]
    N --> O["Face Detection (ML Kit / Apple Vision)"]
    O --> P["Generate Filtergraph FFmpeg (9:16 Crop / Blur BG) + Subtitle .ass"]
    P --> Q["Render Final MP4 (Foreground Service Android / Background Task iOS)"]

    Q --> R["Preview Studio & Approval"]
    R --> S["Auto-Schedule / Publish (YouTube, IG, FB, TikTok, Share Sheet)"]
```

### 2.3 Detail Fitur Visual & Rendering (Meniru & Menyempurnakan ClipPilot)

1. **Tiga Mode Framing Otomatis (`9:16` / `1080x1920`):**
   - **Smart Face Crop:** Sampling frame setiap 0.5 detik menggunakan ML Kit (Android) / Apple Vision (iOS), lalu menghitung *smoothed pan curve* agar kamera mengikuti pembicara tanpa patah-patah.
   - **Split-Speaker (Podcast 2 Orang):** Mendeteksi 2 wajah aktif dan membagi layar atas-bawah secara otomatis.
   - **Blurred Background (Aman untuk Screen/Gameplay):** `split=2[bg][fg]` → background di-scale `1080:1920` + `boxblur=20:2` → foreground di-overlay tepat di tengah.
2. **Engine Subtitle Dinamis (`.ass` / `libass`):**
   - Mendukung preset gaya: **Hormozi/Bold Pop**, **Karaoke Word-Highlight** (pakai tag `\kf` / `\k` dari word timestamps), **Klasik**, dan **Minimal**.
   - Fitur **Headline Banner** di bagian atas video (Hook teks 2 baris dengan kotak background semi-transparan) + **Watermark** teks/logo opsional + **Auto-Thumbnail** (< 2 MB).

---

## 3. Strategi Signature, "Timpa Update" Tanpa Uninstall, & GitHub Releases

Bagian ini memastikan pengguna bisa menginstal versi baru langsung menimpa versi lama (**in-place upgrade**) tanpa kehilangan data, transkrip, atau jadwal yang sudah tersimpan.

### 3.1 Android (`.apk`) — In-Place Update 100% Konsisten

Agar Android mengizinkan aplikasi baru menimpa aplikasi lama (bukan error *App not installed / signatures do not match*):
1. **`applicationId` Permanen:** Tetapkan satu ID sejak rilis pertama, misalnya `id.mfxnan.reclip` (tidak boleh berubah).
2. **`versionCode` Selalu Naik:** Otomatis diambil dari jumlah commit / nomor run CI (`github.run_number` + offset) atau di-bump setiap tag rilis (`100`, `101`, `102`, dst.).
3. **Keystore Signing Permanen (Disimpan Aman di GitHub Secrets):**
   - **PENTING:** Jangan pernah menaruh file `.jks` / `.keystore` atau password secara langsung di dalam repo Git (terutama jika repo publik), karena siapa pun bisa mengambilnya dan memalsukan update atas nama kamu!
   - **Cara yang benar & aman:**
     1. Buat 1 file keystore permanen secara lokal sekali saja (`keytool -genkey -v -keystore reclip-release.jks ...`).
     2. Backup file `.jks` tersebut di penyimpanan pribadimu (Google Drive pribadi / password manager).
     3. Encode ke Base64 (`base64 -w 0 reclip-release.jks`) lalu simpan ke **GitHub Repository → Settings → Secrets and variables → Actions**:
        - `ANDROID_KEYSTORE_BASE64`
        - `ANDROID_KEYSTORE_PASSWORD`
        - `ANDROID_KEY_ALIAS`
        - `ANDROID_KEY_PASSWORD`
     4. Workflow GitHub Actions akan me-decode keystore dari Secrets saat build berlangsung, menandatangani APK dengan signature yang **selalu sama selamanya**, lalu menghapus file keystore sementara setelah runner selesai.
4. **In-App OTA Updater (Timpa Update dari Dalam Aplikasi):**
   - Aplikasi memanggil endpoint gratis GitHub: `https://api.github.com/repos/mfxnan/reclip/releases/latest` (atau file `version.json` pada asset release).
   - Membandingkan `versionCode` terpasang vs `latest_version_code`.
   - Menampilkan popup **"Pembaruan Tersedia (vX.Y.Z)"** lengkap dengan **daftar perubahan (Release Notes / Changelog)** yang diambil langsung dari deskripsi GitHub Release!
   - Mengunduh `.apk` ke folder cache internal, memverifikasi **SHA-256 checksum**, lalu memicu instalasi via `FileProvider` (`ACTION_INSTALL_PACKAGE`) → **langsung menimpa aplikasi lama tanpa uninstall**.

### 3.2 iOS (`.ipa`) — Build & Signing via GitHub Actions Workflow (`macos-latest`)

GitHub Actions menyediakan **macOS runner gratis** untuk repository publik (dan kuota gratis bulanan untuk repo privat), sehingga kamu tidak butuh Mac fisik untuk mem-build `.ipa`. Karena Apple memiliki aturan ketat soal *code signing*, workflow dirancang dengan **2 mode otomatis**:

| Mode Build iOS | Syarat | Hasil di GitHub Release | Cara Install & Timpa Update di iPhone/iPad |
|---|---|---|---|
| **Mode A: Sideload / Unsigned IPA (100% Gratis, \$0)** | Tidak butuh akun Apple Developer berbayar. | `Reclip-vX.Y.Z-ios-unsigned.ipa` (+ opsional `altstore-repo.json`) | Install via **AltStore / SideStore / Sideloadly / TrollStore**. Selama diinstal ulang lewat aplikasi sideloader & Apple ID yang sama (Bundle ID tetap `id.mfxnan.reclip`), **update bisa langsung ditimpa tanpa menghapus data aplikasi**. |
| **Mode B: Signed IPA Resmi (Opsional jika punya sertifikat)** | Ada `IOS_CERT_P12_BASE64`, `IOS_CERT_PASSWORD`, `IOS_PROVISION_PROFILE_BASE64` di **GitHub Secrets**. | `Reclip-vX.Y.Z-ios-signed.ipa` | Install langsung (Ad-Hoc / Enterprise / TestFlight) dengan signature konsisten untuk timpa update otomatis. |

> [!TIP]
> **Trik Bonus Gratis untuk iOS:** GitHub Actions bisa sekaligus menghasilkan file `altstore-source.json` di GitHub Pages / Release. Pengguna iPhone yang memakai **AltStore** atau **SideStore** cukup menambahkan URL repo kamu satu kali, lalu setiap ada rilis baru di GitHub, mereka bisa menekan tombol **Update** di AltStore/SideStore untuk langsung menimpa aplikasi beserta melihat catatan update!

---

## 4. Rancangan GitHub Actions Workflow (`.github/workflows/release.yml`)

Alur otomatis setiap kali kamu membuat tag versi baru (misal `git tag v0.1.0 && git push origin v0.1.0`) atau menjalankan tombol **Run workflow** secara manual:

```mermaid
sequenceDiagram
    participant Dev as Developer (Push Tag v0.1.0)
    participant GA_A as Runner Ubuntu (Android)
    participant GA_I as Runner macOS (iOS)
    participant GH as GitHub Releases

    Dev->>GA_A: Trigger workflow release.yml
    Dev->>GA_I: Trigger parallel job iOS

    Note over GA_A: Decode ANDROID_KEYSTORE_BASE64 dari Secrets<br/>flutter build apk --release<br/>Hitung SHA-256 & buat version.json
    Note over GA_I: Cek Secrets sertifikat iOS:<br/>Jika ada -> Signed IPA<br/>Jika kosong -> Build no-codesign & kemas Payload/*.ipa

    GA_A->>GH: Upload Reclip-v0.1.0-android-signed.apk + version.json
    GA_I->>GH: Upload Reclip-v0.1.0-ios.ipa
    GH-->>Dev: Rilis terbit + Auto Changelog ("Apa yang Baru") + Checksums
```

### Isi Informasi di Setiap GitHub Release:
1. **Penjelasan Update Otomatis ("Apa yang Baru"):**
   - Menggunakan `softprops/action-gh-release` dengan `generate_release_notes: true` (otomatis mengelompokkan PR/commit sejak tag sebelumnya menjadi daftar *Features*, *Fixes*, *Improvements*) + bisa membaca blok catatan rilis dari `CHANGELOG.md` agar bahasanya rapi dan ramah pengguna (ini juga yang ditampilkan di popup OTA dalam aplikasi Android!).
2. **File Assets di Release:**
   - `Reclip-vX.Y.Z-android-signed.apk` (bertanda tangan keystore permanen)
   - `Reclip-vX.Y.Z-ios-unsigned.ipa` *(atau `-signed.ipa` jika secret sertifikat Apple diisi)*
   - `version.json` (berisi `versionName`, `versionCode`, `apkUrl`, `sha256`, `releaseNotes`, `publishedAt`)
   - `SHA256SUMS.txt`

---

## 5. Roadmap Implementasi di Repo `mfxnan/reclip`

Agar proses development terstruktur dan cepat menghasilkan APK & IPA yang bisa dites sejak dini:

- **Fase 1 — Fondasi, Repo & CI/CD Lebih Dulu (Day 1):**
  - Inisialisasi project Flutter di `mfxnan/reclip` dengan `applicationId` & `Bundle ID` permanen (`id.mfxnan.reclip`).
  - Setup script pembuatan Keystore Android + konfigurasi `.github/workflows/release.yml` (Android APK signed + iOS IPA + GitHub Release + `version.json`).
  - Implementasi **In-App OTA Updater** di Android sejak v0.1.0 agar semua build berikutnya sudah bisa langsung timpa update.
- **Fase 2 — Media Input & Transkripsi Hybrid:**
  - Integrasi `youtube_explode_dart` + Android `youtubedl-android` bridge + Local File Picker.
  - Ekstraksi audio FFmpeg + Groq Whisper API + `sherpa_onnx` offline mode dengan checkpoint SQLite.
- **Fase 3 — AI Brain & Video Studio:**
  - Integrasi Gemini 2.5 Flash & Groq LLM untuk *Viral Moment Detection* (30–89 detik), skor, headline, dan caption.
  - Integrasi Face Detection (`ML Kit` Android / `Apple Vision` iOS) + FFmpeg filtergraph (`Smart Crop`, `Blur BG`, burn-in subtitle `.ass` Karaoke/Bold).
- **Fase 4 — Scheduler & Multi-Platform Publishing:**
  - Manajemen slot jadwal harian, integrasi OAuth gratis YouTube Data API v3, Meta Graph API, TikTok API v2, dan fallback Native Share Sheet.

---

## Pertanyaan Konfirmasi Sebelum Mulai Coding

Sebelum saya mulai menulis kode ke repository `mfxnan/reclip`, mohon konfirmasi 2 hal singkat:
1. **Stack Pilihan:** Setuju menggunakan **Flutter (Dart)** sebagai core UI + native bridge Kotlin/Swift agar bisa menghasilkan **Android `.apk` & iOS `.ipa`** sekaligus dari satu repo?
2. **Package ID & Nama Aplikasi:** Apakah `id.mfxnan.reclip` (nama: **Reclip**) sudah cocok untuk dipakai permanen sebagai ID signature Android & iOS?
