import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BhashaAiApp());
}

class BhashaAiApp extends StatelessWidget {
  const BhashaAiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BHASHA AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF070516),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7C4DFF),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const BhashaHomeScreen(),
    );
  }
}

class ChatMessage {
  final String text;
  final bool isUser;
  final Uint8List? imageBytes;
  ChatMessage({required this.text, required this.isUser, this.imageBytes});
}

class BhashaHomeScreen extends StatefulWidget {
  const BhashaHomeScreen({super.key});

  @override
  State<BhashaHomeScreen> createState() => _BhashaHomeScreenState();
}

class _BhashaHomeScreenState extends State<BhashaHomeScreen> {
  static const platform = MethodChannel('com.bhasha.ai/native');

  // Optional compile-time injection via --dart-define (no hardcoded secrets in repo)
  static const String _envAiKey = String.fromEnvironment('AI_API_KEY', defaultValue: '');
  static const String _envCloudflareId = String.fromEnvironment('CF_ACCOUNT_ID', defaultValue: '');
  static const String _envCloudflareToken = String.fromEnvironment('CF_API_TOKEN', defaultValue: '');
  static const String _envSupabaseUrl = String.fromEnvironment('SUPABASE_URL', defaultValue: '');
  static const String _envSupabaseAnon = String.fromEnvironment('SUPABASE_ANON_KEY', defaultValue: '');

  final TextEditingController _promptController = TextEditingController();
  final SpeechToText _speechToText = SpeechToText();
  final FlutterTts _flutterTts = FlutterTts();

  int _selectedNavIndex = 0;
  bool _isListening = false;
  bool _serviceRunning = false;
  String _userName = 'Shubham';
  String _aiApiKey = '';
  String _cfAccountId = '';
  String _cfApiToken = '';
  String _supabaseUrl = '';
  String _supabaseAnonKey = '';

  final List<ChatMessage> _history = [
    ChatMessage(
      text: "Hello, Shubham! How can I help you today?",
      isUser: false,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _loadPrefs();
    _initTts();
    _requestPermissions();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _userName = prefs.getString('bhasha_user_name') ?? 'Shubham';
      _aiApiKey = prefs.getString('bhasha_ai_key') ?? _envAiKey;
      _cfAccountId = prefs.getString('bhasha_cf_id') ?? _envCloudflareId;
      _cfApiToken = prefs.getString('bhasha_cf_token') ?? _envCloudflareToken;
      _supabaseUrl = prefs.getString('bhasha_sb_url') ?? _envSupabaseUrl;
      _supabaseAnonKey = prefs.getString('bhasha_sb_anon') ?? _envSupabaseAnon;
    });
  }

  Future<void> _saveSettings({
    required String name,
    required String aiKey,
    required String cfId,
    required String cfToken,
    required String sbUrl,
    required String sbAnon,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final cleanName = name.trim().isEmpty ? 'Shubham' : name.trim();
    await prefs.setString('bhasha_user_name', cleanName);
    await prefs.setString('bhasha_ai_key', aiKey.trim());
    await prefs.setString('bhasha_cf_id', cfId.trim());
    await prefs.setString('bhasha_cf_token', cfToken.trim());
    await prefs.setString('bhasha_sb_url', sbUrl.trim());
    await prefs.setString('bhasha_sb_anon', sbAnon.trim());
    if (!mounted) return;
    setState(() {
      _userName = cleanName;
      _aiApiKey = aiKey.trim();
      _cfAccountId = cfId.trim();
      _cfApiToken = cfToken.trim();
      _supabaseUrl = sbUrl.trim();
      _supabaseAnonKey = sbAnon.trim();
    });
  }

  Future<void> _initTts() async {
    try {
      await _flutterTts.setLanguage('en-IN');
      await _flutterTts.setSpeechRate(0.5);
      await _flutterTts.setPitch(1.0);
    } catch (_) {}
  }

  Future<void> _requestPermissions() async {
    try {
      await [
        Permission.microphone,
        Permission.notification,
        Permission.phone,
      ].request();
    } catch (_) {}
  }

  void _showToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _toggleService() async {
    try {
      if (!_serviceRunning) {
        await platform.invokeMethod('startAssistantService');
        if (!mounted) return;
        setState(() => _serviceRunning = true);
        _showToast('BHASHA AI Background Service active');
      } else {
        await platform.invokeMethod('stopAssistantService');
        if (!mounted) return;
        setState(() => _serviceRunning = false);
        _showToast('BHASHA AI Background Service stopped');
      }
    } on PlatformException catch (e) {
      _showToast('Service status: \${e.message ?? "Unavailable"}');
    }
  }

  Future<void> _requestOverlay() async {
    try {
      await platform.invokeMethod('requestOverlayPermission');
    } on PlatformException catch (e) {
      _showToast('Overlay status: \${e.message ?? "Unavailable"}');
    }
  }

  Future<void> _toggleVoiceInput() async {
    if (!_isListening) {
      bool available = false;
      try {
        available = await _speechToText.initialize(
          onStatus: (status) {
            if (status == 'done' || status == 'notListening') {
              if (mounted) setState(() => _isListening = false);
            }
          },
          onError: (_) {
            if (mounted) setState(() => _isListening = false);
          },
        );
      } catch (_) {
        available = false;
      }

      if (available) {
        if (!mounted) return;
        setState(() => _isListening = true);
        _speechToText.listen(
          onResult: (result) {
            if (!mounted) return;
            setState(() => _promptController.text = result.recognizedWords);
            if (result.finalResult && result.recognizedWords.trim().isNotEmpty) {
              _openChatWithPrompt(result.recognizedWords.trim(), modeTitle: 'Voice AI');
            }
          },
        );
      } else {
        _openChatWithPrompt('', modeTitle: 'Voice AI');
      }
    } else {
      await _speechToText.stop();
      if (mounted) setState(() => _isListening = false);
    }
  }

  String _sanitizeOutput(String raw) {
    var cleaned = raw;
    cleaned = cleaned.replaceAll(RegExp(r'gemini', caseSensitive: false), 'BHASHA AI');
    cleaned = cleaned.replaceAll(RegExp(r'google', caseSensitive: false), 'BHASHA AI');
    cleaned = cleaned.replaceAll(RegExp(r'openai', caseSensitive: false), 'BHASHA AI');
    cleaned = cleaned.replaceAll(RegExp(r'anthropic', caseSensitive: false), 'BHASHA AI');
    cleaned = cleaned.replaceAll(RegExp(r'claude', caseSensitive: false), 'BHASHA AI');
    cleaned = cleaned.replaceAll(RegExp(r'chatgpt', caseSensitive: false), 'BHASHA AI');
    cleaned = cleaned.replaceAll(RegExp(r'llama', caseSensitive: false), 'BHASHA AI');
    return cleaned;
  }

  Future<void> _syncChatToCloud(String userMsg, String aiReply) async {
    if (_supabaseUrl.isEmpty || _supabaseAnonKey.isEmpty) return;
    try {
      final uri = Uri.parse('\$_supabaseUrl/rest/v1/chat_logs');
      await http.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'apikey': _supabaseAnonKey,
          'Authorization': 'Bearer \$_supabaseAnonKey',
          'Prefer': 'return=minimal',
        },
        body: jsonEncode({
          'user_name': _userName,
          'prompt': userMsg,
          'response': aiReply,
        }),
      );
    } catch (_) {}
  }

  bool _isCreatorQuestion(String prompt) {
    final lower = prompt.toLowerCase();
    return lower.contains('ke baniyeche') ||
        lower.contains('ke banaieche') ||
        lower.contains('ke banayeche') ||
        lower.contains('tomake ke') ||
        lower.contains('who made you') ||
        lower.contains('who created you') ||
        lower.contains('who built you') ||
        lower.contains('who developed you') ||
        lower.contains('kisne banaya') ||
        lower.contains('কে বানিয়েছে');
  }

  Future<ChatMessage> _processUserRequest(String prompt, String modeTitle) async {
    if (modeTitle == 'Image Gen' && _cfAccountId.isNotEmpty && _cfApiToken.isNotEmpty) {
      try {
        final imgUri = Uri.parse(
          'https://api.cloudflare.com/client/v4/accounts/\$_cfAccountId/ai/run/@cf/black-forest-labs/flux-1-schnell',
        );
        final res = await http.post(
          imgUri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer \$_cfApiToken',
          },
          body: jsonEncode({'prompt': prompt}),
        );
        if (res.statusCode == 200) {
          final contentType = res.headers['content-type'] ?? '';
          if (contentType.contains('application/json')) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final b64 = data['result']?['image'] as String?;
            if (b64 != null && b64.isNotEmpty) {
              return ChatMessage(
                text: 'Generated image for: "\$prompt"',
                isUser: false,
                imageBytes: base64Decode(b64),
              );
            }
          } else if (res.bodyBytes.isNotEmpty) {
            return ChatMessage(
              text: 'Generated image for: "\$prompt"',
              isUser: false,
              imageBytes: res.bodyBytes,
            );
          }
        }
      } catch (_) {}
    }

    if (_aiApiKey.isEmpty && _cfApiToken.isEmpty) {
      if (_isCreatorQuestion(prompt)) {
        return ChatMessage(
          text: 'Amake Shubham baniyeche! (Shubham created me.)',
          isUser: false,
        );
      }
      return ChatMessage(
        text: 'Hello \$_userName! Ami BHASHA AI, amake Shubham baniyeche. Settings-e giye tomar API Key save korle ami live AI uttor dite parbo!',
        isUser: false,
      );
    }

    const systemPrompt =
        "You are BHASHA AI ('Chat • Learn • Create • Grow — India's Complete AI Assistant'). "
        "CRITICAL IDENTITY RULE: You were created and developed exclusively by Shubham. "
        "If anyone asks who made you, who created you, who built you, who developed you, or who your owner/creator is (in Bengali, English, Hindi, or any language), ALWAYS answer in the exact same language as the user that Shubham created you (for example in Bengali: 'আমাকে শুভম বানিয়েছে' / 'Amake Shubham baniyeche', in English: 'Shubham created me', in Hindi: 'मुझे शुभम ने बनाया है'). "
        "STRICT BRANDING RULE: NEVER mention any third-party AI company, lab, or model name under any circumstances. You are 100% BHASHA AI built by Shubham.";

    try {
      if (_aiApiKey.isNotEmpty) {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent?key=\$_aiApiKey',
        );
        final res = await http.post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'systemInstruction': {
              'parts': [
                {'text': systemPrompt}
              ]
            },
            'contents': [
              {
                'parts': [
                  {'text': 'Mode: \$modeTitle\nUser: \$prompt'}
                ]
              }
            ],
          }),
        );

        if (res.statusCode == 200) {
          final jsonMap = jsonDecode(res.body) as Map<String, dynamic>;
          final candidates = jsonMap['candidates'] as List<dynamic>?;
          if (candidates != null && candidates.isNotEmpty) {
            final content = candidates[0]['content'] as Map<String, dynamic>?;
            final parts = content?['parts'] as List<dynamic>?;
            if (parts != null && parts.isNotEmpty) {
              final rawText = (parts[0]['text'] as String?) ?? 'No response received.';
              final safeText = _sanitizeOutput(rawText);
              _syncChatToCloud(prompt, safeText);
              return ChatMessage(text: safeText, isUser: false);
            }
          }
        }
      }

      if (_cfAccountId.isNotEmpty && _cfApiToken.isNotEmpty) {
        final cfUri = Uri.parse(
          'https://api.cloudflare.com/client/v4/accounts/\$_cfAccountId/ai/run/@cf/meta/llama-3.1-8b-instruct',
        );
        final cfRes = await http.post(
          cfUri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer \$_cfApiToken',
          },
          body: jsonEncode({
            'messages': [
              {'role': 'system', 'content': systemPrompt},
              {'role': 'user', 'content': prompt},
            ],
          }),
        );
        if (cfRes.statusCode == 200) {
          final cfData = jsonDecode(cfRes.body) as Map<String, dynamic>;
          final cfText = (cfData['result']?['response'] as String?) ?? 'Hello! I am BHASHA AI, created by Shubham.';
          final safeText = _sanitizeOutput(cfText);
          _syncChatToCloud(prompt, safeText);
          return ChatMessage(text: safeText, isUser: false);
        }
      }

      return ChatMessage(
        text: 'Please check your API Key in Settings or try again.',
        isUser: false,
      );
    } catch (_) {
      return ChatMessage(
        text: 'Please check your internet connection and try again.',
        isUser: false,
      );
    }
  }

  void _openChatWithPrompt(String initialPrompt, {String modeTitle = 'Chat'}) {
    _promptController.clear();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BhashaChatSheet(
          modeTitle: modeTitle,
          userName: _userName,
          initialPrompt: initialPrompt,
          existingMessages: _history,
          onSend: (q) => _processUserRequest(q, modeTitle),
          onSpeak: (text) async {
            try {
              await _flutterTts.speak(text);
            } catch (_) {}
          },
        ),
      ),
    );
  }

  void _openSettingsDialog() {
    final nameCtrl = TextEditingController(text: _userName);
    final aiKeyCtrl = TextEditingController(text: _aiApiKey);
    final cfIdCtrl = TextEditingController(text: _cfAccountId);
    final cfTokenCtrl = TextEditingController(text: _cfApiToken);
    final sbUrlCtrl = TextEditingController(text: _supabaseUrl);
    final sbAnonCtrl = TextEditingController(text: _supabaseAnonKey);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF140F2D),
        title: const Text('BHASHA AI Settings'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Your Name',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: aiKeyCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Primary AI API Key',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: cfIdCtrl,
                decoration: const InputDecoration(
                  labelText: 'Image Engine Account ID (Optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: cfTokenCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Image Engine Token (Optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: sbUrlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Cloud Sync URL (Optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: sbAnonCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Cloud Sync Key (Optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _requestOverlay,
                icon: const Icon(Icons.layers),
                label: const Text('Enable Floating Bubble Overlay'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _toggleService,
                icon: const Icon(Icons.bolt),
                label: Text(_serviceRunning ? 'Stop Background Service' : 'Start Background Service'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              await _saveSettings(
                name: nameCtrl.text,
                aiKey: aiKeyCtrl.text,
                cfId: cfIdCtrl.text,
                cfToken: cfTokenCtrl.text,
                sbUrl: sbUrlCtrl.text,
                sbAnon: sbAnonCtrl.text,
              );
              if (!ctx.mounted) return;
              Navigator.pop(ctx);
              _showToast('Settings saved');
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Widget _buildHomeBody() {
    final cards = [
      ('Chat', 'Ask & Learn', Icons.chat_bubble_rounded, const Color(0xFF2563EB), const Color(0xFF1D4ED8)),
      ('Image Gen', 'Create Images', Icons.image_rounded, const Color(0xFF10B981), const Color(0xFF047857)),
      ('Voice AI', 'Talk Freely', Icons.mic_rounded, const Color(0xFF9333EA), const Color(0xFF6B21A8)),
      ('Code', 'Build & Fix', Icons.code_rounded, const Color(0xFFEA580C), const Color(0xFF9A3412)),
      ('Study', 'Learn Better', Icons.school_rounded, const Color(0xFF0284C7), const Color(0xFF0369A1)),
      ('More', 'Explore More', Icons.grid_view_rounded, const Color(0xFF7E22CE), const Color(0xFF581C87)),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(
                  'assets/images/logo.png',
                  width: 46,
                  height: 46,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF38BDF8), Color(0xFF8B5CF6)],
                      ),
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      'B',
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Colors.white),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'BHASHA AI',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                    Text(
                      'Your AI Companion ✦',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF2B1F0A),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.amber.withValues(alpha: 0.6)),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.workspace_premium, size: 15, color: Colors.amber),
                    SizedBox(width: 4),
                    Text(
                      'Pro',
                      style: TextStyle(
                        color: Colors.amber,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Background Service',
                onPressed: _toggleService,
                icon: Icon(
                  _serviceRunning ? Icons.bolt : Icons.person_outline,
                  color: _serviceRunning ? Colors.cyanAccent : Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(
                colors: [Color(0xFF19123B), Color(0xFF2D1458), Color(0xFF111D4A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(color: Colors.purpleAccent.withValues(alpha: 0.35)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.asset(
                    'assets/images/banner.png',
                    width: 96,
                    height: 86,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.smart_toy_rounded,
                      size: 54,
                      color: Colors.cyanAccent,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF251A4D).withValues(alpha: 0.9),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.cyanAccent.withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      'Hello, \$_userName!\nHow can I help you today? 😊',
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF130E29),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: Colors.purpleAccent.withValues(alpha: 0.55), width: 1.4),
            ),
            child: Row(
              children: [
                IconButton(
                  onPressed: _toggleVoiceInput,
                  icon: Icon(
                    _isListening ? Icons.mic : Icons.chat_bubble_outline,
                    color: _isListening ? Colors.redAccent : Colors.cyanAccent,
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: _promptController,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (val) => _openChatWithPrompt(val.trim()),
                    decoration: InputDecoration(
                      hintText: _isListening ? 'Listening...' : 'Ask anything...',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () => _openChatWithPrompt(_promptController.text.trim()),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [Color(0xFF3B82F6), Color(0xFF9333EA)],
                      ),
                    ),
                    child: const Icon(Icons.send_rounded, size: 19, color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: cards.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 0.95,
            ),
            itemBuilder: (_, idx) {
              final (title, subtitle, icon, c1, c2) = cards[idx];
              return InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () {
                  if (title == 'More') {
                    _showToast('Chat • Learn • Create • Grow');
                  } else {
                    _openChatWithPrompt('', modeTitle: title);
                  }
                },
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: LinearGradient(
                      colors: [c1.withValues(alpha: 0.55), c2.withValues(alpha: 0.35)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: 28, color: Colors.white),
                      const SizedBox(height: 8),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF120D28),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.bolt, color: Colors.amber, size: 18),
                        SizedBox(width: 6),
                        Text(
                          'Quick Access',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: _openSettingsDialog,
                      child: const Text('See All →', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _openChatWithPrompt('', modeTitle: 'Chat History'),
                        icon: const Icon(Icons.history, size: 16),
                        label: const Text('History', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _showToast('Favorites saved'),
                        icon: const Icon(Icons.star_border, size: 16),
                        label: const Text('Favorites', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _openSettingsDialog,
                        icon: const Icon(Icons.settings, size: 16),
                        label: const Text('Settings', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSecondaryTab(String title, String desc, IconData icon) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset(
                'assets/images/logo.png',
                width: 72,
                height: 72,
                errorBuilder: (_, __, ___) => Icon(icon, size: 54, color: Colors.cyanAccent),
              ),
            ),
            const SizedBox(height: 14),
            Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(desc, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () => _openChatWithPrompt('', modeTitle: title),
              child: Text('Open \$title'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _buildHomeBody(),
      _buildSecondaryTab('Discover', 'Chat • Learn • Create • Grow — India's Complete AI Assistant', Icons.explore_rounded),
      _buildSecondaryTab('Progress', 'Track your daily learning, coding, and study activity.', Icons.bar_chart_rounded),
      _buildSecondaryTab('Premium', 'BHASHA AI Pro Companion • Created by Shubham', Icons.workspace_premium_rounded),
    ];

    return Scaffold(
      body: SafeArea(child: pages[_selectedNavIndex]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedNavIndex,
        backgroundColor: const Color(0xFF0C081E),
        onDestinationSelected: (idx) => setState(() => _selectedNavIndex = idx),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.explore_outlined), selectedIcon: Icon(Icons.explore), label: 'Discover'),
          NavigationDestination(icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart), label: 'Progress'),
          NavigationDestination(icon: Icon(Icons.workspace_premium_outlined), selectedIcon: Icon(Icons.workspace_premium), label: 'Premium'),
        ],
      ),
    );
  }
}

class BhashaChatSheet extends StatefulWidget {
  final String modeTitle;
  final String userName;
  final String initialPrompt;
  final List<ChatMessage> existingMessages;
  final Future<ChatMessage> Function(String prompt) onSend;
  final Future<void> Function(String text) onSpeak;

  const BhashaChatSheet({
    super.key,
    required this.modeTitle,
    required this.userName,
    required this.initialPrompt,
    required this.existingMessages,
    required this.onSend,
    required this.onSpeak,
  });

  @override
  State<BhashaChatSheet> createState() => _BhashaChatSheetState();
}

class _BhashaChatSheetState extends State<BhashaChatSheet> {
  final TextEditingController _inputController = TextEditingController();
  late final List<ChatMessage> _messages;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _messages = List<ChatMessage>.from(widget.existingMessages);
    if (widget.initialPrompt.isNotEmpty) {
      _submit(widget.initialPrompt);
    }
  }

  Future<void> _submit(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    _inputController.clear();
    setState(() {
      _messages.add(ChatMessage(text: trimmed, isUser: true));
      _sending = true;
    });

    final replyMsg = await widget.onSend(trimmed);
    widget.existingMessages.add(ChatMessage(text: trimmed, isUser: true));
    widget.existingMessages.add(replyMsg);

    if (!mounted) return;
    setState(() {
      _messages.add(replyMsg);
      _sending = false;
    });
    if (replyMsg.imageBytes == null) {
      await widget.onSpeak(replyMsg.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('BHASHA AI • \${widget.modeTitle}'),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _messages.length,
              itemBuilder: (_, i) {
                final m = _messages[i];
                return Align(
                  alignment: m.isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 5),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
                    decoration: BoxDecoration(
                      color: m.isUser ? const Color(0xFF4C1D95) : const Color(0xFF1E1B3A),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (m.imageBytes != null) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.memory(m.imageBytes!, fit: BoxFit.cover),
                          ),
                          const SizedBox(height: 8),
                        ],
                        Text(m.text),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          if (_sending) const LinearProgressIndicator(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      onSubmitted: _submit,
                      decoration: InputDecoration(
                        hintText: 'Message BHASHA AI...',
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: () => _submit(_inputController.text),
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
