import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class LocalAiChatButton extends StatefulWidget {
  final bool isDark;
  final bool isAdmin;
  final String userDisplayName;
  final String Function() buildLiveContext;

  const LocalAiChatButton({
    super.key,
    required this.isDark,
    required this.isAdmin,
    required this.userDisplayName,
    required this.buildLiveContext,
  });

  @override
  State<LocalAiChatButton> createState() => _LocalAiChatButtonState();
}

class _LocalAiChatButtonState extends State<LocalAiChatButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _floatCtrl;
  late final Animation<double> _floatAnim;
  bool? _serverOnline;

  @override
  void initState() {
    super.initState();
    _floatCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);
    _floatAnim = Tween<double>(begin: 0, end: -2.2).animate(
      CurvedAnimation(parent: _floatCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _floatCtrl.dispose();
    super.dispose();
  }

  void _openChatSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _LocalAiChatSheet(
        isDark: widget.isDark,
        isAdmin: widget.isAdmin,
        userDisplayName: widget.userDisplayName,
        buildLiveContext: widget.buildLiveContext,
        onStatusChanged: (online) {
          if (mounted) setState(() => _serverOnline = online);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.isDark ? const Color(0xFF26C4AF) : const Color(0xFF079C9F);
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Tooltip(
        message: 'SoftCreation AI Assistant',
        child: InkWell(
          onTap: _openChatSheet,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accent.withValues(alpha: 0.28)),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedBuilder(
                  animation: _floatAnim,
                  builder: (ctx, child) => Transform.translate(
                    offset: Offset(0, _floatAnim.value),
                    child: child,
                  ),
                  child: Icon(Icons.smart_toy_outlined, size: 22, color: accent),
                ),
                Positioned(
                  right: 5,
                  top: 5,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: _serverOnline == false
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF10B981),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: widget.isDark ? const Color(0xFF0F1412) : Colors.white,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChatMsg {
  final String role;
  final String content;
  const _ChatMsg({required this.role, required this.content});
}

class _LocalAiChatSheet extends StatefulWidget {
  final bool isDark;
  final bool isAdmin;
  final String userDisplayName;
  final String Function() buildLiveContext;
  final ValueChanged<bool> onStatusChanged;

  const _LocalAiChatSheet({
    required this.isDark,
    required this.isAdmin,
    required this.userDisplayName,
    required this.buildLiveContext,
    required this.onStatusChanged,
  });

  @override
  State<_LocalAiChatSheet> createState() => _LocalAiChatSheetState();
}

class _LocalAiChatSheetState extends State<_LocalAiChatSheet> {
  static const String _routexSupaUrl =
      'https://pazppuiclbnfuzjkrmwg.supabase.co';
  static const String _routexAiRest =
      '$_routexSupaUrl/rest/v1/routex_ai_config?id=eq.default&select=base_url,model';
  static const String _routexAiAnon =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InBhenBwdWljbGJuZnV6amtybXdnIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjYzNzU1MDQsImV4cCI6MjA4MTk1MTUwNH0.Zv7vzFsUgPgdyq6OAmI8ilrpZIiButjwZzw5fGC9bso';
  static const String _routexAuthEmail = 'soffice@gmail.com';
  static const String _routexAuthPass = '22222222';
  static const String _defaultBaseUrl =
      'https://cow-exploration-pubs-rich.trycloudflare.com';
  static const String _defaultModel = 'auto';
  static const String _prefUrl = 'partner_ai_base_url';
  static const String _prefModel = 'partner_ai_model';

  static String? _cachedRouteXToken;
  static DateTime? _cachedRouteXTokenExpiry;

  static const List<String> _quickPrompts = [
    'Summarize my recent orders and due balance',
    'How many pending quotation requests do I have?',
    'List my approved price items',
    'How do I track a CityPak courier delivery?',
  ];

  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final _urlCtrl = TextEditingController(text: _defaultBaseUrl);
  final _modelCtrl = TextEditingController(text: _defaultModel);

  final List<_ChatMsg> _messages = [];
  String _baseUrl = _defaultBaseUrl;
  String _modelPref = _defaultModel;
  bool? _online;
  String _detectedModel = '';
  List<String> _availableModels = [];
  bool _sending = false;
  bool _settingsOpen = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initAndVerify();
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    _urlCtrl.dispose();
    _modelCtrl.dispose();
    super.dispose();
  }

  Future<void> _initAndVerify() async {
    final prefs = await SharedPreferences.getInstance();
    _baseUrl = (prefs.getString(_prefUrl) ?? _defaultBaseUrl).trim().replaceAll(RegExp(r'/+$'), '');
    _modelPref = (prefs.getString(_prefModel) ?? _defaultModel).trim();
    if (_modelPref.isEmpty) _modelPref = _defaultModel;

    await _syncRemoteConfig();
    if (mounted) {
      _urlCtrl.text = _baseUrl;
      _modelCtrl.text = _modelPref;
    }
    await _checkHealth();
  }

  Future<String?> _getRouteXToken({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _cachedRouteXToken != null &&
        _cachedRouteXTokenExpiry != null &&
        DateTime.now().isBefore(_cachedRouteXTokenExpiry!)) {
      return _cachedRouteXToken;
    }
    try {
      final resp = await http
          .post(
            Uri.parse('$_routexSupaUrl/auth/v1/token?grant_type=password'),
            headers: const {
              'apikey': _routexAiAnon,
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'email': _routexAuthEmail,
              'password': _routexAuthPass,
            }),
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        if (data is Map && data['access_token'] != null) {
          _cachedRouteXToken = '${data['access_token']}';
          final secs = int.tryParse('${data['expires_in'] ?? 3600}') ?? 3600;
          _cachedRouteXTokenExpiry =
              DateTime.now().add(Duration(seconds: secs > 120 ? secs - 60 : secs));
          return _cachedRouteXToken;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<void> _syncRemoteConfig() async {
    try {
      var token = await _getRouteXToken();
      var resp = await http.get(
        Uri.parse(_routexAiRest),
        headers: {
          'apikey': _routexAiAnon,
          'Authorization': 'Bearer ${token ?? _routexAiAnon}',
        },
      ).timeout(const Duration(seconds: 8));
      if (resp.statusCode == 401) {
        token = await _getRouteXToken(forceRefresh: true);
        if (token != null) {
          resp = await http.get(
            Uri.parse(_routexAiRest),
            headers: {
              'apikey': _routexAiAnon,
              'Authorization': 'Bearer $token',
            },
          ).timeout(const Duration(seconds: 8));
        }
      }
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
          final row = decoded.first as Map;
          final u = '${row['base_url'] ?? ''}'.trim().replaceAll(RegExp(r'/+$'), '');
          final m = '${row['model'] ?? _defaultModel}'.trim();
          if (u.isNotEmpty) {
            _baseUrl = u;
            _modelPref = m.isNotEmpty ? m : _defaultModel;
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(_prefUrl, _baseUrl);
            await prefs.setString(_prefModel, _modelPref);
          }
        }
      }
    } catch (_) {}
  }

  String _pickChatModel(List<String> models, String pref) {
    final chat = models.where((m) => !RegExp(r'embed|bge-|e5-|nomic-embed', caseSensitive: false).hasMatch(m)).toList();
    final pool = chat.isNotEmpty ? chat : models;
    if (pool.isEmpty) return '';
    final p = pref.trim();
    if (p.isNotEmpty && p.toLowerCase() != 'auto' && pool.contains(p)) return p;
    return pool.first;
  }

  Future<bool> _checkHealth() async {
    try {
      final resp = await http
          .get(Uri.parse('$_baseUrl/v1/models'))
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        final list = (decoded is Map && decoded['data'] is List)
            ? (decoded['data'] as List)
                .map((e) => '${(e is Map ? e['id'] : '') ?? ''}'.trim())
                .where((e) => e.isNotEmpty)
                .toList()
            : <String>[];
        final picked = _pickChatModel(list, _modelPref);
        if (mounted) {
          setState(() {
            _online = true;
            _availableModels = list;
            _detectedModel = picked;
          });
        }
        widget.onStatusChanged(true);
        return true;
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _online = false;
        _availableModels = [];
      });
    }
    widget.onStatusChanged(false);
    return false;
  }

  String _stripThink(String raw) {
    return raw
        .replaceAll(RegExp(r'<think>[\s\S]*?</think>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<think>[\s\S]*$', caseSensitive: false), '')
        .trim();
  }

  void _scrollBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _send([String? override]) async {
    final text = (override ?? _inputCtrl.text).trim();
    if (text.isEmpty || _sending) return;

    setState(() {
      _messages.add(_ChatMsg(role: 'user', content: text));
      if (override == null) _inputCtrl.clear();
      _error = null;
      _sending = true;
    });
    _scrollBottom();

    try {
      await _syncRemoteConfig();
      final ok = await _checkHealth();
      if (!ok) {
        throw Exception('Local AI server is offline');
      }
      final model = _pickChatModel(_availableModels, _modelPref).isNotEmpty
          ? _pickChatModel(_availableModels, _modelPref)
          : (_modelPref.toLowerCase() != 'auto' ? _modelPref : '');
      if (model.isEmpty) {
        throw Exception('LM Studio is online, but no chat model is loaded.');
      }

      final sysPrompt = [
        'You are SoftCreation Partner Portal AI, a helpful built-in local assistant.',
        'Answer concisely and clearly in English or Sinhala matching the user.',
        'Use ONLY the live Partner Portal snapshot below for numbers. Never invent prices or order figures.',
        '',
        '=== LIVE PARTNER PORTAL SNAPSHOT ===',
        widget.buildLiveContext(),
      ].join('\n');

      final recent = _messages.length > 10
          ? _messages.sublist(_messages.length - 10)
          : _messages;

      final resp = await http
          .post(
            Uri.parse('$_baseUrl/v1/chat/completions'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'model': model,
              'messages': [
                {'role': 'system', 'content': sysPrompt},
                ...recent.map((m) => {'role': m.role, 'content': m.content}),
              ],
              'temperature': 0.3,
              'max_tokens': 1024,
              'stream': false,
            }),
          )
          .timeout(const Duration(seconds: 90));

      if (resp.statusCode != 200) {
        throw Exception('LM Studio HTTP ${resp.statusCode}');
      }

      final decoded = jsonDecode(resp.body);
      final rawReply = (decoded is Map &&
              decoded['choices'] is List &&
              (decoded['choices'] as List).isNotEmpty)
          ? '${decoded['choices'][0]['message']?['content'] ?? ''}'
          : '';
      final reply = _stripThink(rawReply);

      if (mounted) {
        setState(() {
          _detectedModel = model;
          _messages.add(_ChatMsg(
            role: 'assistant',
            content: reply.isNotEmpty
                ? reply
                : 'I received an empty response from the local AI model.',
          ));
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _online = false;
          _error = widget.isAdmin
              ? '${e.toString().replaceFirst('Exception: ', '')} — Check LM Studio / Cloudflare Tunnel or Settings.'
              : 'Local AI assistant is temporarily offline. Please try again shortly.';
        });
      }
      widget.onStatusChanged(false);
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _scrollBottom();
      }
    }
  }

  Future<void> _saveSettings() async {
    final nextUrl = _urlCtrl.text.trim().isEmpty
        ? _defaultBaseUrl
        : _urlCtrl.text.trim().replaceAll(RegExp(r'/+$'), '');
    final nextModel =
        _modelCtrl.text.trim().isEmpty ? _defaultModel : _modelCtrl.text.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefUrl, nextUrl);
    await prefs.setString(_prefModel, nextModel);
    setState(() {
      _baseUrl = nextUrl;
      _modelPref = nextModel;
      _settingsOpen = false;
      _error = null;
    });
    await _checkHealth();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    const primary = Color(0xFF079C9F);
    final bg = isDark ? const Color(0xFF111C18) : Colors.white;
    final media = MediaQuery.of(context);
    final viewInsetsBottom = media.viewInsets.bottom;
    final navBarBottom = media.viewPadding.bottom;
    final bottomClearance = math.max(viewInsetsBottom, navBarBottom);

    final screenH = media.size.height;
    final sheetH = (screenH * 0.86 - bottomClearance).clamp(300.0, screenH * 0.90);

    return AnimatedPadding(
      duration: const Duration(milliseconds: 140),
      padding: EdgeInsets.only(bottom: bottomClearance),
      child: Container(
        height: sheetH,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF079C9F), Color(0xFF05787B)],
                ),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.smart_toy_rounded, color: Colors.white, size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'SoftCreation AI',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: _online == true
                                    ? const Color(0xFF10B981).withValues(alpha: 0.28)
                                    : Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                _online == true
                                    ? 'ONLINE'
                                    : (_online == false ? 'OFFLINE' : 'CHECKING'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          _detectedModel.isNotEmpty
                              ? _detectedModel
                              : 'Local LM Studio Assistant',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.88),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.isAdmin)
                    IconButton(
                      tooltip: 'AI Server Settings',
                      onPressed: () => setState(() => _settingsOpen = !_settingsOpen),
                      icon: const Icon(Icons.settings_rounded, color: Colors.white, size: 20),
                    ),
                  if (_messages.isNotEmpty)
                    IconButton(
                      tooltip: 'Clear chat',
                      onPressed: () => setState(() {
                        _messages.clear();
                        _error = null;
                      }),
                      icon: const Icon(Icons.delete_outline_rounded, color: Colors.white, size: 20),
                    ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
                  ),
                ],
              ),
            ),

            // Admin-only AI Settings drawer
            if (widget.isAdmin && _settingsOpen)
              Container(
                padding: const EdgeInsets.all(12),
                color: isDark ? const Color(0xFF16241F) : const Color(0xFFF6FBF9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _urlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'AI Server / Cloudflare Tunnel URL',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _modelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Model ID ("auto" for active model)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () async {
                            await _syncRemoteConfig();
                            _urlCtrl.text = _baseUrl;
                            _modelCtrl.text = _modelPref;
                            await _checkHealth();
                          },
                          child: const Text('Sync Tunnel'),
                        ),
                        const SizedBox(width: 6),
                        ElevatedButton(
                          onPressed: _saveSettings,
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          ),
                          child: const Text('Save & Test'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

            // Messages list
            Expanded(
              child: ListView(
                controller: _scrollCtrl,
                padding: const EdgeInsets.all(14),
                children: [
                  if (_messages.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF182822) : const Color(0xFFF1F8F6),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isDark ? const Color(0xFF274239) : const Color(0xFFD6ECE6),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Hi ${widget.userDisplayName}! Ask me anything about your orders, approved prices, or quotation requests (English & Sinhala).',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.45,
                              color: isDark ? Colors.white : const Color(0xFF0F2F28),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: _quickPrompts
                                .map(
                                  (q) => ActionChip(
                                    label: Text(q, style: const TextStyle(fontSize: 11.5)),
                                    onPressed: () => _send(q),
                                  ),
                                )
                                .toList(),
                          ),
                        ],
                      ),
                    ),
                  for (final m in _messages)
                    Align(
                      alignment: m.role == 'user'
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.of(context).size.width * 0.82,
                        ),
                        decoration: BoxDecoration(
                          color: m.role == 'user'
                              ? primary
                              : (isDark ? const Color(0xFF1A2A24) : const Color(0xFFF1F7F5)),
                          borderRadius: BorderRadius.circular(14),
                          border: m.role == 'user'
                              ? null
                              : Border.all(
                                  color: isDark
                                      ? const Color(0xFF284239)
                                      : const Color(0xFFD7EBE5),
                                ),
                        ),
                        child: SelectableText(
                          m.content,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.45,
                            color: m.role == 'user'
                                ? Colors.white
                                : (isDark ? Colors.white : const Color(0xFF0F2F28)),
                          ),
                        ),
                      ),
                    ),
                  if (_sending)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1A2A24) : const Color(0xFFF1F7F5),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Text('Thinking...', style: TextStyle(fontSize: 12.5)),
                      ),
                    ),
                  if (_error != null)
                    Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),

            // Input bar (always above device nav bar & keyboard)
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0E1714) : const Color(0xFFFAFDFB),
                  border: Border(
                    top: BorderSide(
                      color: isDark ? const Color(0xFF233831) : const Color(0xFFE2E8F0),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _inputCtrl,
                        readOnly: false,
                        enabled: !_sending,
                        keyboardType: TextInputType.text,
                        textInputAction: TextInputAction.send,
                        minLines: 1,
                        maxLines: 3,
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(
                          hintText: 'Type your question for SoftCreation AI...',
                          isDense: true,
                          filled: true,
                          fillColor: isDark ? const Color(0xFF16241F) : Colors.white,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 46,
                      height: 46,
                      child: Material(
                        color: _sending ? primary.withValues(alpha: 0.45) : primary,
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          onTap: _sending ? null : () => _send(),
                          borderRadius: BorderRadius.circular(14),
                          child: const Center(
                            child: Icon(Icons.send_rounded, color: Colors.white, size: 20),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
