class AppConfig {
  static const String appName = 'Reclip';
  static const String packageId = 'id.mfxnan.reclip';

  static const String githubOwner = 'mfxnan';
  static const String githubRepo = 'reclip';
  static const String githubLatestReleaseApi =
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';
  static const String githubReleasesWebUrl =
      'https://github.com/$githubOwner/$githubRepo/releases';

  static const String groqChatUrl =
      'https://api.groq.com/openai/v1/chat/completions';
  static const String groqWhisperUrl =
      'https://api.groq.com/openai/v1/audio/transcriptions';
  static const String geminiBaseUrl =
      'https://generativelanguage.googleapis.com/v1beta/models';

  static const String defaultGroqModel = 'llama-3.3-70b-versatile';
  static const String defaultGroqWhisperModel = 'whisper-large-v3-turbo';
  static const String defaultGeminiModel = 'gemini-2.5-flash';
}
