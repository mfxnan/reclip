# Reclip — AI Video Clipper & Autopilot (Android & iOS)

Aplikasi pembuat klip video pendek vertikal (`9:16` / `1080x1920`) otomatis berbasis AI menggunakan **100% stack gratis**, dibangun dengan **Flutter** + native bridge **Kotlin** (Android) & **Swift** (iOS).

Lihat [BLUEPRINT.md](BLUEPRINT.md) untuk rancangan arsitektur lengkap.

## Fitur Utama (v0.1.0)
- **Import Fleksibel:** Unduh video dari link YouTube (`youtube_explode_dart`) atau pilih file video lokal dari perangkat.
- **Transkripsi & AI Moment Selection (Gratis):**
  - Speech-to-Text via **Groq Whisper Turbo** (`whisper-large-v3-turbo`).
  - Seleksi momen viral 30–89 detik + Viral Score + Hook Headline + Caption + Hashtag via **Gemini 2.5 Flash** atau **Groq Llama 3.3 70B**.
- **Smart 9:16 Render Engine (`FFmpegKit`):**
  - Mode **Blur Background** (`1080x1920`, `boxblur=20:2`) dan **Smart Face Crop** (Android `FaceDetector` / iOS Apple `Vision`).
  - Burn-in subtitle `.ass` (`libass`) + top headline banner.
- **In-App OTA Updater (Timpa Update Tanpa Uninstall):**
  - Cek rilis terbaru dari **GitHub Releases**, tampilkan daftar perubahan ("Apa yang Baru"), verifikasi `SHA-256`, lalu install APK menimpa versi lama tanpa kehilangan data.

## Signing & Timpa Update (Android & iOS)
- **Permanent Package / Bundle ID:** `id.mfxnan.reclip`
- **Android Release Signing:** Keystore permanen disimpan di **GitHub Actions Secrets** (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`). SHA-256 sertifikat:
  `84:21:D0:E7:AC:F5:89:CB:D6:46:31:64:18:EC:2D:1E:43:98:89:1D:81:EF:E6:8A:4A:6A:0A:F0:63:A9:86:75`
- **iOS IPA Workflow (`macos-latest`):**
  - **Gratis (\$0):** Jika secret sertifikat Apple belum diisi, workflow otomatis menghasilkan `Reclip-vX.Y.Z-ios-unsigned.ipa` siap install/timpa update via **AltStore / SideStore / Sideloadly / TrollStore**.
  - **Signed Resmi:** Isi `IOS_CERT_P12_BASE64`, `IOS_CERT_PASSWORD`, dan `IOS_PROVISION_PROFILE_BASE64` di GitHub Secrets untuk menghasilkan `-ios-signed.ipa`.

## Cara Merilis Versi Baru ke GitHub Releases
1. Catat pembaruan fitur/perbaikan di `CHANGELOG.md` di bawah header `## [X.Y.Z]`.
2. Push tag versi baru:
   ```bash
   git tag v0.1.0
   git push origin v0.1.0
   ```
   Atau jalankan workflow **Release Android APK & iOS IPA** secara manual melalui tab **Actions** di GitHub.
