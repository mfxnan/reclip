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

  static const List<String> groqChatFallbackModels = [
    'openai/gpt-oss-120b',
    'qwen/qwen3.8-27b',
    'openai/gpt-oss-20b',
  ];

  static const List<String> groqWhisperFallbackModels = [
    'whisper-large-v3-turbo',
    'whisper-large-v3',
  ];

  static const List<String> geminiFallbackModels = [
    'gemini-3.5-flash',
    'gemini-3.5-flash-lite',
    'gemini-flash-latest',
    'gemini-2.5-flash',
  ];

  static String get defaultGroqModel => groqChatFallbackModels.first;
  static String get defaultGroqWhisperModel => groqWhisperFallbackModels.first;
  static String get defaultGeminiModel => geminiFallbackModels.first;
}
