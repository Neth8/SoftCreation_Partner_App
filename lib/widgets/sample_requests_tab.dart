import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../api.dart';

const Color _sea = Color(0xFF127E72);
const Color _seaDark = Color(0xFF26C4AF);
const Color _mint = Color(0xFFE6F2EA);
const Color _ink = Color(0xFF17191A);

const List<String> kSampleStatuses = [
  'Pending',
  'Noted',
  'Processing',
  'Sent',
  'Completed',
  'Rejected',
  'Cancelled',
];

const Map<String, String> _spgsMaterialDescriptions = {
  'DT ECO': 'DT ECO (Direct Thermal Standard)',
  'TT': 'TT (Thermal Transfer Paper)',
  'ELP HYBRID': 'ELP HYBRID (Premium Top Coated)',
  'PVC': 'PVC (Synthetic Film / Durable)',
  'HIGHSTICK': 'HIGHSTICK (Strong Adhesive)',
};

Color sampleStatusColor(String status) {
  switch (status.toLowerCase()) {
    case 'noted':
      return const Color(0xFF2563EB);
    case 'processing':
      return const Color(0xFFD97706);
    case 'sent':
      return const Color(0xFF0D9488);
    case 'completed':
      return const Color(0xFF16A34A);
    case 'rejected':
      return const Color(0xFFDC2626);
    case 'cancelled':
      return const Color(0xFF6B7280);
    default:
      return const Color(0xFF9333EA); // Pending
  }
}

IconData sampleStatusIcon(String status) {
  switch (status.toLowerCase()) {
    case 'noted':
      return Icons.visibility_rounded;
    case 'processing':
      return Icons.settings_suggest_rounded;
    case 'sent':
      return Icons.local_shipping_rounded;
    case 'completed':
      return Icons.check_circle_rounded;
    case 'rejected':
      return Icons.block_rounded;
    case 'cancelled':
      return Icons.cancel_rounded;
    default:
      return Icons.hourglass_top_rounded;
  }
}

String _fmtDate(dynamic raw) {
  final d = DateTime.tryParse('${raw ?? ''}');
  if (d == null) return '—';
  return DateFormat('dd MMM yyyy, hh:mm a').format(d.toLocal());
}

String _fmtDuration(int sec) {
  final m = (sec ~/ 60).toString().padLeft(2, '0');
  final s = (sec % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

String _fmtDim(double v) => v.truncateToDouble() == v ? v.toInt().toString() : v.toStringAsFixed(1);

// =====================================================================
// "Sample Requesting" tab
// =====================================================================
class SampleRequestsTab extends StatefulWidget {
  final PartnerApi api;
  final bool isDark;
  final bool active;
  final String defaultCustomer;
  final List<dynamic> existingItems;
  final ValueChanged<int>? onPendingCountChanged;

  const SampleRequestsTab({
    super.key,
    required this.api,
    required this.isDark,
    required this.active,
    this.defaultCustomer = '',
    this.existingItems = const [],
    this.onPendingCountChanged,
  });

  @override
  State<SampleRequestsTab> createState() => _SampleRequestsTabState();
}

class _SampleRequestsTabState extends State<SampleRequestsTab> {
  static const int pageSize = 8;

  final List<Map<String, dynamic>> items = [];
  final TextEditingController searchCtrl = TextEditingController();
  Map<String, dynamic> systemOptions = {};
  Timer? _debounce;
  int page = 0;
  bool hasMore = false;
  bool loading = false;
  bool loadedOnce = false;
  String? error;
  String statusFilter = 'All';
  int _requestId = 0;

  bool get isAdmin => '${widget.api.user?['role']}'.toLowerCase() == 'admin';

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(covariant SampleRequestsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active && !loadedOnce && !loading) _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({int? toPage}) async {
    final target = toPage ?? page;
    final myRequest = ++_requestId;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final res = await widget.api.call('sample_requests', {
        'page': target,
        'pageSize': pageSize,
        if (systemOptions.isEmpty) 'includeOptions': true,
        if (statusFilter != 'All') 'status': statusFilter,
        if (searchCtrl.text.trim().isNotEmpty) 'search': searchCtrl.text.trim(),
      });
      if (!mounted || myRequest != _requestId) return;
      final list = (res['requests'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      setState(() {
        items
          ..clear()
          ..addAll(list);
        if (res['systemOptions'] is Map) {
          systemOptions = Map<String, dynamic>.from(res['systemOptions'] as Map);
        }
        if (res['pendingCount'] is num) {
          widget.onPendingCountChanged?.call((res['pendingCount'] as num).toInt());
        }
        page = target;
        hasMore = res['hasMore'] == true;
        loadedOnce = true;
      });
    } catch (e) {
      if (!mounted || myRequest != _requestId) return;
      setState(() => error = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted && myRequest == _requestId) setState(() => loading = false);
    }
  }

  void _onSearchChanged(String _) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () => _load(toPage: 0));
  }

  Future<void> _openForm() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: widget.isDark ? const Color(0xFF141D19) : const Color(0xFFF8FAF7),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => _SampleRequestForm(
        api: widget.api,
        isDark: widget.isDark,
        defaultCustomer: widget.defaultCustomer,
        existingItems: widget.existingItems,
        systemOptions: systemOptions,
      ),
    );
    if (created == true && mounted) {
      await _load(toPage: 0);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Sample request submitted'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _openDetails(Map<String, dynamic> data) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (ctx) => _SampleRequestChatScreen(
          api: widget.api,
          isDark: widget.isDark,
          isAdmin: isAdmin,
          initialData: data,
          onPendingCountChanged: widget.onPendingCountChanged,
        ),
      ),
    );
    if (changed == true && mounted) _load(toPage: 0);
  }

  Widget _heroCard(bool isDark) {
    final accent = isDark ? _seaDark : _sea;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? const [Color(0xFF142E27), Color(0xFF131B18)]
              : const [Color(0xFFDDF3EC), Color(0xFFF5FAF6)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: isDark ? const Color(0xFF283630) : const Color(0xFFE2EDE6)),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -4,
            top: 0,
            child: Icon(Icons.science_rounded, size: 84, color: accent.withValues(alpha: .11)),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .18),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'SAMPLE WORKFLOW',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.4,
                        color: accent,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Sample Requesting',
                style: TextStyle(
                  fontSize: 24,
                  height: 1.12,
                  fontWeight: FontWeight.w900,
                  color: isDark ? Colors.white : _ink,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                isAdmin
                    ? 'Review & update label sample requests from all users · Latest updates first'
                    : 'Request label samples using system specs & track live status',
                style: TextStyle(
                  fontSize: 12.5,
                  color: isDark ? const Color(0xFF90A39B) : const Color(0xFF68716B),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final accent = isDark ? _seaDark : _sea;
    final titleColor = isDark ? Colors.white : _ink;

    return RefreshIndicator(
      color: accent,
      onRefresh: () => _load(toPage: 0),
      child: ListView(
        key: const PageStorageKey('sample_requests_scroll'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
        children: [
          _heroCard(isDark),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _openForm,
            icon: const Icon(Icons.add_rounded),
            label: const Text('New Sample Request'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: searchCtrl,
            onChanged: _onSearchChanged,
            decoration: InputDecoration(
              hintText: 'Search request no, size, material, customer...',
              hintStyle: const TextStyle(fontSize: 13),
              prefixIcon: Icon(Icons.search_rounded, color: accent),
              suffixIcon: searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () {
                        searchCtrl.clear();
                        _load(toPage: 0);
                      },
                    ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final s in ['All', ...kSampleStatuses]) ...[
                  Builder(
                    builder: (_) {
                      final selected = statusFilter == s;
                      final chipColor = s == 'All' ? accent : sampleStatusColor(s);
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () {
                            setState(() => statusFilter = s);
                            _load(toPage: 0);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                            decoration: BoxDecoration(
                              color: selected
                                  ? chipColor.withValues(alpha: isDark ? .24 : .14)
                                  : (isDark ? const Color(0xFF161F1C) : Colors.white),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: selected
                                    ? chipColor
                                    : (isDark ? const Color(0xFF24322C) : const Color(0xFFE6EFE8)),
                                width: selected ? 1.4 : 1,
                              ),
                            ),
                            child: Text(
                              s,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                                color: selected
                                    ? chipColor
                                    : (isDark ? const Color(0xFF9FB0A8) : const Color(0xFF53615B)),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  isAdmin ? 'All Sample Requests' : 'My Sample Requests',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: titleColor),
                ),
              ),
              Text(
                'Latest updated first',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: isDark ? const Color(0xFF90A39B) : const Color(0xFF68716B),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (loading && items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 44),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (error != null)
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF161F1C) : Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: isDark ? const Color(0xFF24322C) : const Color(0xFFE6EFE8)),
              ),
              child: Column(
                children: [
                  Icon(Icons.wifi_off_rounded, color: accent, size: 36),
                  const SizedBox(height: 10),
                  Text(error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 8),
                  TextButton(onPressed: () => _load(), child: const Text('Try again')),
                ],
              ),
            )
          else if (items.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF161F1C) : Colors.white,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: isDark ? const Color(0xFF24322C) : const Color(0xFFE6EFE8)),
              ),
              child: Column(
                children: [
                  Icon(Icons.science_outlined, size: 42, color: accent.withValues(alpha: .55)),
                  const SizedBox(height: 12),
                  Text(
                    'No sample requests found.',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14.5,
                      color: isDark ? Colors.white70 : _ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tap "New Sample Request" above to request a label sample.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: isDark ? const Color(0xFF90A39B) : const Color(0xFF68716B),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            for (var i = 0; i < items.length; i++) _card(items[i], i),
            _pager(isDark, accent),
          ],
        ],
      ),
    );
  }

  Widget _pager(bool isDark, Color accent) {
    if (page == 0 && !hasMore) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(
            tooltip: 'Previous page',
            onPressed: page > 0 && !loading ? () => _load(toPage: page - 1) : null,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E2E28) : _mint,
              borderRadius: BorderRadius.circular(30),
            ),
            child: loading
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: accent),
                  )
                : Text(
                    'Page ${page + 1}',
                    style: TextStyle(fontWeight: FontWeight.w800, color: accent),
                  ),
          ),
          IconButton(
            tooltip: 'Next page',
            onPressed: hasMore && !loading ? () => _load(toPage: page + 1) : null,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> r, int index) {
    final isDark = widget.isDark;
    final accent = isDark ? _seaDark : _sea;
    final status = '${r['status'] ?? 'Pending'}';
    final color = sampleStatusColor(status);
    final reqNo = '${r['requestNo'] ?? ''}';
    final size = '${r['labelSize'] ?? ''}';
    final pcs = r['pcsPerRoll'];
    final rolls = r['rolls'] ?? 1;
    final material = '${r['material'] ?? ''}'.trim();
    final layout = '${r['layout'] ?? ''}'.trim();
    final notes = '${r['notes'] ?? ''}'.trim();
    final hasVoice = r['hasVoice'] == true;
    final who = isAdmin ? '${r['requesterName'] ?? r['requester'] ?? ''}' : '';
    final customer = '${r['customerName'] ?? ''}'.trim();

    return TweenAnimationBuilder<double>(
      duration: Duration(milliseconds: 260 + (index % 8) * 35),
      curve: Curves.easeOutCubic,
      tween: Tween<double>(begin: 0, end: 1),
      builder: (context, anim, child) => Transform.translate(
        offset: Offset(0, 14 * (1 - anim)),
        child: Opacity(opacity: anim, child: child),
      ),
      child: Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => _openDetails(r),
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 50,
                  height: 56,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: isDark
                          ? const [Color(0xFF0F5752), Color(0xFF073B4C)]
                          : const [Color(0xFFE0F3EC), Color(0xFFC7EBDD)],
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(Icons.science_rounded, color: accent, size: 25),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    reqNo,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Copy request no',
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                  icon: Icon(Icons.copy_rounded, size: 15, color: accent),
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(text: reqNo));
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Copied $reqNo'),
                                        duration: const Duration(seconds: 2),
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          _statusChip(status, color),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _pill(Icons.straighten_rounded, size.isEmpty ? '—' : size, isDark),
                          if (material.isNotEmpty) _pill(Icons.style_outlined, material, isDark),
                          if (layout.isNotEmpty) _pill(Icons.view_column_outlined, layout, isDark),
                          if (pcs != null) _pill(Icons.format_list_numbered_rounded, '$pcs pcs/roll', isDark),
                          _pill(Icons.inventory_2_outlined, '$rolls roll${rolls == 1 ? '' : 's'}', isDark),
                        ],
                      ),
                      if (customer.isNotEmpty || who.isNotEmpty) ...[
                        const SizedBox(height: 7),
                        Text(
                          [if (customer.isNotEmpty) customer, if (who.isNotEmpty) 'by $who'].join(' • '),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isDark ? const Color(0xFF90A39B) : const Color(0xFF55645E),
                          ),
                        ),
                      ],
                      if (notes.isNotEmpty) ...[
                        const SizedBox(height: 5),
                        Text(
                          notes,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.3,
                            color: isDark ? Colors.white70 : const Color(0xFF33413C),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          if (hasVoice) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: .14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.mic_rounded, size: 13, color: accent),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Voice note',
                                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: accent),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Icon(
                            Icons.update_rounded,
                            size: 13,
                            color: isDark ? const Color(0xFF7B8E86) : const Color(0xFF7C8A84),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              _fmtDate(r['updatedAt']),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark ? const Color(0xFF7B8E86) : const Color(0xFF7C8A84),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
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

Widget _statusChip(String status, Color color) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .14),
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: color.withValues(alpha: .45)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(sampleStatusIcon(status), size: 12.5, color: color),
        const SizedBox(width: 4),
        Text(status, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: color)),
      ],
    ),
  );
}

Widget _pill(IconData icon, String text, bool isDark) {
  final accent = isDark ? _seaDark : _sea;
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
    decoration: BoxDecoration(
      color: isDark ? const Color(0xFF1E2E28) : _mint,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12.5, color: accent),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: isDark ? Colors.white.withValues(alpha: .9) : _ink,
          ),
        ),
      ],
    ),
  );
}

// =====================================================================
// Voice note player (bytes preview or signed url)
// =====================================================================
class _VoicePlayer extends StatefulWidget {
  final Uint8List? bytes;
  final Future<String> Function()? urlLoader;
  final bool isDark;

  const _VoicePlayer({super.key, this.bytes, this.urlLoader, required this.isDark});

  @override
  State<_VoicePlayer> createState() => _VoicePlayerState();
}

class _VoicePlayerState extends State<_VoicePlayer> {
  final AudioPlayer _player = AudioPlayer();
  final List<StreamSubscription<dynamic>> _subs = [];
  PlayerState _state = PlayerState.stopped;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _subs.add(_player.onPlayerStateChanged.listen((s) {
      if (mounted) setState(() => _state = s);
    }));
    _subs.add(_player.onPositionChanged.listen((p) {
      if (mounted) setState(() => _pos = p);
    }));
    _subs.add(_player.onDurationChanged.listen((d) {
      if (mounted) setState(() => _dur = d);
    }));
    _subs.add(_player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _pos = Duration.zero);
    }));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    try {
      if (_state == PlayerState.playing) {
        await _player.pause();
        return;
      }
      if (_state == PlayerState.paused) {
        await _player.resume();
        return;
      }
      setState(() {
        _loading = true;
        _error = null;
      });
      if (widget.bytes != null) {
        await _player.play(BytesSource(widget.bytes!));
      } else if (widget.urlLoader != null) {
        final url = await widget.urlLoader!();
        await _player.play(UrlSource(url));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not play voice note');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.isDark ? _seaDark : _sea;
    final playing = _state == PlayerState.playing;
    final max = _dur.inMilliseconds <= 0 ? 1.0 : _dur.inMilliseconds.toDouble();
    final value = _pos.inMilliseconds.toDouble().clamp(0.0, max);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 14, 6),
      decoration: BoxDecoration(
        color: widget.isDark ? const Color(0xFF1B2B25) : _mint,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withValues(alpha: .35)),
      ),
      child: Row(
        children: [
          _loading
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: accent)),
                )
              : IconButton(
                  onPressed: _toggle,
                  icon: Icon(playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded),
                  iconSize: 40,
                  color: accent,
                ),
          Expanded(
            child: _error != null
                ? Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12))
                : SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: accent,
                      thumbColor: accent,
                      inactiveTrackColor: accent.withValues(alpha: .22),
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                    ),
                    child: Slider(
                      value: value,
                      max: max,
                      onChanged: _dur == Duration.zero
                          ? null
                          : (v) => _player.seek(Duration(milliseconds: v.toInt())),
                    ),
                  ),
          ),
          Text(
            _fmtDuration(_pos.inSeconds),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: accent),
          ),
        ],
      ),
    );
  }
}

// =====================================================================
// New sample request form (uses SPGS system materials, sizes, UPs & pcs)
// =====================================================================
class _SampleRequestForm extends StatefulWidget {
  final PartnerApi api;
  final bool isDark;
  final String defaultCustomer;
  final List<dynamic> existingItems;
  final Map<String, dynamic> systemOptions;

  const _SampleRequestForm({
    required this.api,
    required this.isDark,
    this.defaultCustomer = '',
    this.existingItems = const [],
    this.systemOptions = const {},
  });

  @override
  State<_SampleRequestForm> createState() => _SampleRequestFormState();
}

class _SampleRequestFormState extends State<_SampleRequestForm> {
  static const int maxRecordSeconds = 120;

  final _customer = TextEditingController();
  final _width = TextEditingController(text: '38');
  final _height = TextEditingController(text: '25');
  final _pcs = TextEditingController(text: '1000');
  final _notes = TextEditingController();
  final AudioRecorder _recorder = AudioRecorder();
  Timer? _timer;

  late final List<String> _materials;
  late final List<int> _upsOptions;
  late final List<int> _pcsPresets;
  late final List<Map<String, dynamic>> _sizePresets;

  String? _selectedPresetKey;
  late String _material;
  int _ups = 1;
  int rolls = 1;

  bool recording = false;
  int recSeconds = 0;
  Uint8List? voiceBytes;
  String voiceName = 'voice.m4a';
  int voiceDuration = 0;

  bool saving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _customer.text = widget.defaultCustomer;
    _initSystemOptions();
    _width.addListener(_onDimChanged);
    _height.addListener(_onDimChanged);
  }

  void _onDimChanged() {
    if (mounted) setState(() {});
  }

  void _initSystemOptions() {
    // 1. Materials from SPGS pricing settings + backend systemOptions + customer items
    final matSet = <String>{};
    final rates = widget.api.pricing['materialRates'];
    if (rates is Map) {
      for (final k in rates.keys) {
        final s = '$k'.trim();
        if (s.isNotEmpty) matSet.add(s);
      }
    }
    if (widget.systemOptions['materials'] is List) {
      for (final m in widget.systemOptions['materials'] as List) {
        final s = '$m'.trim();
        if (s.isNotEmpty) matSet.add(s);
      }
    }
    for (final it in widget.existingItems) {
      if (it is Map) {
        final s = '${it['material'] ?? ''}'.trim();
        if (s.isNotEmpty) matSet.add(s);
      }
    }
    if (matSet.isEmpty) {
      matSet.addAll(_spgsMaterialDescriptions.keys);
    }
    _materials = matSet.toList();
    _material = _materials.contains('DT ECO') ? 'DT ECO' : _materials.first;

    // 2. UPs (Across) from systemOptions + customer items (always includes 1..4 from SPGS)
    final upSet = <int>{1, 2, 3, 4};
    if (widget.systemOptions['ups'] is List) {
      for (final u in widget.systemOptions['ups'] as List) {
        final n = int.tryParse('$u') ?? 0;
        if (n > 0 && n <= 12) upSet.add(n);
      }
    }
    for (final it in widget.existingItems) {
      if (it is Map) {
        final m = RegExp(r'(\d+)').firstMatch('${it['layout'] ?? ''}');
        final n = m != null ? (int.tryParse(m.group(1)!) ?? 0) : 0;
        if (n > 0 && n <= 12) upSet.add(n);
      }
    }
    _upsOptions = upSet.toList()..sort();

    // 3. System label sizes & pcs presets from spgs_entities items + customer's approved items
    final pcsSet = <int>{};
    if (widget.systemOptions['pcsOptions'] is List) {
      for (final p in widget.systemOptions['pcsOptions'] as List) {
        final n = int.tryParse('$p') ?? 0;
        if (n > 0) pcsSet.add(n);
      }
    }

    final sizeMap = <String, Map<String, dynamic>>{};
    void addPreset({
      required String sizeStr,
      double? width,
      double? height,
      String material = '',
      int ups = 1,
      int? pcs,
      String desc = '',
    }) {
      final cleanSize = sizeStr.trim();
      if (cleanSize.isEmpty) return;
      double? w = width;
      double? h = height;
      if (w == null || h == null) {
        final dm = RegExp(r'(\d+(?:\.\d+)?)\s*(?:mm)?\s*[xX×]\s*(\d+(?:\.\d+)?)').firstMatch(cleanSize);
        if (dm != null) {
          w = double.tryParse(dm.group(1)!);
          h = double.tryParse(dm.group(2)!);
        }
      }
      final label = (w != null && h != null && w > 0 && h > 0)
          ? '${_fmtDim(w)}mm x ${_fmtDim(h)}mm'
          : cleanSize;
      final key = '${label.toLowerCase()}|${material.toLowerCase()}|$ups|${pcs ?? 0}';
      if (!sizeMap.containsKey(key)) {
        sizeMap[key] = {
          'key': key,
          'size': label,
          'width': w,
          'height': h,
          'material': material,
          'ups': ups > 0 ? ups : 1,
          'pcs': pcs,
          'desc': desc,
        };
      }
      if (pcs != null && pcs > 0) pcsSet.add(pcs);
    }

    // Customer's approved items first (most relevant to them)
    for (final it in widget.existingItems) {
      if (it is! Map) continue;
      final kind = '${it['kind'] ?? ''}'.toLowerCase();
      if (kind == 'device' || kind == 'hardware') continue;
      final sz = '${it['size'] ?? ''}'.trim();
      if (sz.isEmpty) continue;
      final mat = '${it['material'] ?? ''}'.trim();
      final upMatch = RegExp(r'(\d+)').firstMatch('${it['layout'] ?? ''}');
      final up = upMatch != null ? (int.tryParse(upMatch.group(1)!) ?? 1) : 1;
      final pcs = int.tryParse('${it['pcs'] ?? ''}');
      addPreset(
        sizeStr: sz,
        material: mat,
        ups: up,
        pcs: pcs,
        desc: '${it['desc'] ?? it['name'] ?? ''}'.trim(),
      );
    }

    // System catalog sizes from SPGS spgs_entities
    if (widget.systemOptions['sizes'] is List) {
      for (final s in widget.systemOptions['sizes'] as List) {
        if (s is! Map) continue;
        addPreset(
          sizeStr: '${s['size'] ?? ''}',
          width: s['width'] is num ? (s['width'] as num).toDouble() : double.tryParse('${s['width'] ?? ''}'),
          height: s['height'] is num ? (s['height'] as num).toDouble() : double.tryParse('${s['height'] ?? ''}'),
          material: '${s['material'] ?? ''}'.trim(),
          ups: int.tryParse('${s['ups'] ?? 1}') ?? 1,
          pcs: int.tryParse('${s['pcs'] ?? ''}'),
          desc: '${s['desc'] ?? ''}'.trim(),
        );
      }
    }

    _sizePresets = sizeMap.values.toList();
    _pcsPresets = (pcsSet.toList()..sort()).take(8).toList();

    // Pre-fill initial width/height/material/ups/pcs from first system item if available
    if (_sizePresets.isNotEmpty) {
      _applyPreset(_sizePresets.first, markSelected: false);
    }
  }

  void _applyPreset(Map<String, dynamic> preset, {bool markSelected = true}) {
    final w = preset['width'] as double?;
    final h = preset['height'] as double?;
    final mat = '${preset['material'] ?? ''}'.trim();
    final up = (preset['ups'] as int?) ?? 1;
    final pcs = preset['pcs'] as int?;
    setState(() {
      if (markSelected) _selectedPresetKey = preset['key'] as String?;
      if (w != null && w > 0) _width.text = _fmtDim(w);
      if (h != null && h > 0) _height.text = _fmtDim(h);
      if (mat.isNotEmpty && _materials.contains(mat)) _material = mat;
      if (_upsOptions.contains(up)) _ups = up;
      if (pcs != null && pcs > 0) _pcs.text = '$pcs';
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _recorder.dispose();
    _width.removeListener(_onDimChanged);
    _height.removeListener(_onDimChanged);
    _customer.dispose();
    _width.dispose();
    _height.dispose();
    _pcs.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _startRecording() async {
    try {
      if (!await _recorder.hasPermission()) {
        setState(() => error = 'Microphone permission is required to record a voice note.');
        return;
      }
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/sample_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 22050),
        path: path,
      );
      setState(() {
        error = null;
        recording = true;
        recSeconds = 0;
        voiceBytes = null;
      });
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        setState(() => recSeconds++);
        if (recSeconds >= maxRecordSeconds) _stopRecording();
      });
    } catch (e) {
      setState(() => error = 'Could not start recording: $e');
    }
  }

  Future<void> _stopRecording() async {
    _timer?.cancel();
    try {
      final path = await _recorder.stop();
      if (path != null) {
        final bytes = await File(path).readAsBytes();
        setState(() {
          voiceBytes = bytes;
          voiceName = path.split(RegExp(r'[\\/]')).last;
          voiceDuration = recSeconds;
        });
        try {
          await File(path).delete();
        } catch (_) {}
      }
    } catch (e) {
      setState(() => error = 'Could not save recording: $e');
    } finally {
      if (mounted) setState(() => recording = false);
    }
  }

  Future<void> _pickAudio() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.audio, withData: true);
      final f = result?.files.single;
      if (f == null) return;
      if (f.bytes == null) {
        setState(() => error = 'Could not read that audio file.');
        return;
      }
      if (f.bytes!.length > 5 * 1024 * 1024) {
        setState(() => error = 'Audio file is too large (max 5 MB).');
        return;
      }
      setState(() {
        error = null;
        voiceBytes = f.bytes;
        voiceName = f.name;
        voiceDuration = 0;
      });
    } catch (e) {
      setState(() => error = 'Could not attach audio: $e');
    }
  }

  Future<void> _submit() async {
    final w = double.tryParse(_width.text.trim()) ?? 0;
    final h = double.tryParse(_height.text.trim()) ?? 0;
    if (w <= 0 || h <= 0) {
      setState(() => error = 'Enter valid label Width and Height in mm.');
      return;
    }
    final finalSize = '${_fmtDim(w)}mm x ${_fmtDim(h)}mm';
    final pcs = int.tryParse(_pcs.text.trim()) ?? 0;
    if (pcs <= 0 && _notes.text.trim().isEmpty && voiceBytes == null) {
      setState(() => error = 'Add the pcs per roll, a text note or a voice note.');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.api.call('submit_sample_request', {
        'customerName': _customer.text.trim(),
        'labelSize': finalSize,
        'pcsPerRoll': pcs,
        'rolls': rolls,
        'material': _material,
        'layout': '${_ups}UP',
        'notes': _notes.text.trim(),
        if (voiceBytes != null) ...{
          'voiceBase64': base64Encode(voiceBytes!),
          'voiceFileName': voiceName,
          'voiceDurationSec': voiceDuration,
        },
      });
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = '$e'.replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Widget _buildBlueprint(bool isDark, Color accent) {
    final w = double.tryParse(_width.text.trim()) ?? 38.0;
    final h = double.tryParse(_height.text.trim()) ?? 25.0;
    final count = _ups.clamp(1, 6);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF141F1B) : const Color(0xFFF3F8F5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isDark ? const Color(0xFF263830) : const Color(0xFFDCE9E1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.view_agenda_outlined, size: 15, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'LIVE ROLL BLUEPRINT (${_ups}UP • ${_fmtDim(w)}mm × ${_fmtDim(h)}mm • $_material)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.9,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1A2622) : const Color(0xFFE4EEE8),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(count, (_) {
                return Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2.5),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF273832) : Colors.white,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: isDark ? const Color(0xFF3B564C) : const Color(0xFFC7D7CD)),
                    ),
                    child: Center(
                      child: Text(
                        '${_fmtDim(w)}×${_fmtDim(h)}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: accent),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final accent = isDark ? _seaDark : _sea;
    final dropdownBg = isDark ? const Color(0xFF1B2622) : Colors.white;
    final mq = MediaQuery.of(context);
    final bottomInset = math.max(mq.viewInsets.bottom, mq.viewPadding.bottom);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.white : Colors.black).withValues(alpha: .22),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(Icons.science_rounded, color: accent, size: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'New Sample Request',
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 18.5,
                            color: isDark ? Colors.white : _ink,
                          ),
                        ),
                        Text(
                          'Using SPGS system materials, sizes & UPs',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: isDark ? const Color(0xFF90A39B) : const Color(0xFF68716B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Live Roll Blueprint (matches New Quotation Label Calculator)
              _buildBlueprint(isDark, accent),
              const SizedBox(height: 12),

              // Quick-select from System Label Sizes (from SPGS items & approved catalog)
              if (_sizePresets.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  initialValue: _selectedPresetKey,
                  isExpanded: true,
                  dropdownColor: dropdownBg,
                  decoration: InputDecoration(
                    labelText: 'Quick-Fill from System Sizes',
                    prefixIcon: Icon(Icons.straighten_rounded, size: 18, color: accent),
                  ),
                  items: [
                    for (final p in _sizePresets)
                      DropdownMenuItem<String>(
                        value: p['key'] as String,
                        child: Text(
                          [
                            p['size'],
                            if ('${p['material']}'.isNotEmpty) p['material'],
                            '${p['ups']}UP',
                            if (p['pcs'] != null) '${p['pcs']} pcs',
                          ].join(' • '),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                  ],
                  onChanged: (val) {
                    if (val == null) return;
                    final match = _sizePresets.firstWhere(
                      (p) => p['key'] == val,
                      orElse: () => _sizePresets.first,
                    );
                    _applyPreset(match);
                  },
                ),
                const SizedBox(height: 12),
              ],

              // Label Material from SPGS system pricing settings
              DropdownButtonFormField<String>(
                initialValue: _material,
                isExpanded: true,
                dropdownColor: dropdownBg,
                decoration: InputDecoration(
                  labelText: 'Label Material *',
                  prefixIcon: Icon(Icons.style_outlined, size: 18, color: accent),
                ),
                items: [
                  for (final m in _materials)
                    DropdownMenuItem(
                      value: m,
                      child: Text(
                        _spgsMaterialDescriptions[m] ?? m,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _material = v);
                },
              ),
              const SizedBox(height: 12),

              // Dimensions: Width & Height (mm)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _width,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Width (mm) *', suffixText: 'mm'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _height,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Height (mm) *', suffixText: 'mm'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Layout (Across / UPs) & Pieces / Roll
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: _ups,
                      isExpanded: true,
                      dropdownColor: dropdownBg,
                      decoration: const InputDecoration(labelText: 'Layout (Across) *'),
                      items: [
                        for (final u in _upsOptions)
                          DropdownMenuItem(
                            value: u,
                            child: Text('$u Across (${u}UP)', style: const TextStyle(fontSize: 12.5)),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _ups = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _pcs,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Pieces / Roll *'),
                    ),
                  ),
                ],
              ),

              if (_pcsPresets.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final p in _pcsPresets)
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(() => _pcs.text = '$p'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: _pcs.text.trim() == '$p'
                                ? accent.withValues(alpha: .2)
                                : (isDark ? const Color(0xFF1B2622) : Colors.white),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _pcs.text.trim() == '$p'
                                  ? accent
                                  : (isDark ? const Color(0xFF273832) : const Color(0xFFE5ECE6)),
                            ),
                          ),
                          child: Text(
                            '$p pcs',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: _pcs.text.trim() == '$p'
                                  ? accent
                                  : (isDark ? Colors.white70 : const Color(0xFF4B5B55)),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),

              // Customer & Sample Rolls Stepper
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _customer,
                      decoration: const InputDecoration(labelText: 'Customer / company'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    height: 54,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1B2622) : Colors.white,
                      border: Border.all(
                        color: isDark ? const Color(0xFF273832) : const Color(0xFFE5ECE6),
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: rolls > 1 ? () => setState(() => rolls--) : null,
                          icon: const Icon(Icons.remove_rounded, size: 18),
                        ),
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text('$rolls', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                            Text(
                              'roll${rolls == 1 ? '' : 's'}',
                              style: TextStyle(
                                fontSize: 9.5,
                                color: isDark ? const Color(0xFF90A39B) : const Color(0xFF68716B),
                              ),
                            ),
                          ],
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: rolls < 20 ? () => setState(() => rolls++) : null,
                          icon: const Icon(Icons.add_rounded, size: 18),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              TextField(
                controller: _notes,
                minLines: 2,
                maxLines: 4,
                maxLength: 2000,
                decoration: const InputDecoration(
                  labelText: 'Text note',
                  hintText: 'Design, colours, print details, delivery instructions...',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 6),
              Text('Voice note', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5, color: accent)),
              const SizedBox(height: 8),
              if (recording)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: .1),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.red.withValues(alpha: .4)),
                  ),
                  child: Row(
                    children: [
                      const _PulsingDot(),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Recording...  ${_fmtDuration(recSeconds)} / ${_fmtDuration(maxRecordSeconds)}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: Colors.red),
                        onPressed: _stopRecording,
                        icon: const Icon(Icons.stop_rounded),
                        label: const Text('Stop'),
                      ),
                    ],
                  ),
                )
              else if (voiceBytes != null) ...[
                _VoicePlayer(key: ValueKey(voiceBytes.hashCode), bytes: voiceBytes, isDark: isDark),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => setState(() => voiceBytes = null),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: Text('Remove ($voiceName)', overflow: TextOverflow.ellipsis),
                  ),
                ),
              ] else
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(46),
                          foregroundColor: accent,
                          side: BorderSide(color: accent.withValues(alpha: .55)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        onPressed: saving ? null : _startRecording,
                        icon: const Icon(Icons.mic_rounded, size: 18),
                        label: const Text('Record', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(46),
                          foregroundColor: accent,
                          side: BorderSide(color: accent.withValues(alpha: .55)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        onPressed: saving ? null : _pickAudio,
                        icon: const Icon(Icons.attach_file_rounded, size: 18),
                        label: const Text('Attach audio', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(error!, style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w700, fontSize: 12.5)),
              ],
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: (saving || recording) ? null : _submit,
                icon: saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.send_rounded),
                label: Text(saving ? 'Submitting...' : 'Submit Sample Request'),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

class _PulsingDot extends StatefulWidget {
  const _PulsingDot();

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 800))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: .3, end: 1).animate(_c),
      child: Container(
        width: 14,
        height: 14,
        decoration: const BoxDecoration(color: Colors.red, shape: BoxShape.circle),
      ),
    );
  }
}

// =====================================================================
// Sample Request Chat Screen (Text + Voice Notes + Admin Status Bar)
// =====================================================================
class _SampleRequestChatScreen extends StatefulWidget {
  final PartnerApi api;
  final bool isDark;
  final bool isAdmin;
  final Map<String, dynamic> initialData;
  final ValueChanged<int>? onPendingCountChanged;

  const _SampleRequestChatScreen({
    required this.api,
    required this.isDark,
    required this.isAdmin,
    required this.initialData,
    this.onPendingCountChanged,
  });

  @override
  State<_SampleRequestChatScreen> createState() => _SampleRequestChatScreenState();
}

class _SampleRequestChatScreenState extends State<_SampleRequestChatScreen> {
  static const int maxRecordSeconds = 120;

  late Map<String, dynamic> data = Map<String, dynamic>.from(widget.initialData);
  final List<Map<String, dynamic>> messages = [];
  final TextEditingController _msgCtrl = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final AudioRecorder _recorder = AudioRecorder();

  Timer? _pollTimer;
  Timer? _recTimer;

  bool loading = true;
  bool sending = false;
  bool updatingStatus = false;
  bool deleting = false;
  bool changed = false;
  bool specsExpanded = false;
  String? error;

  bool recording = false;
  int recSeconds = 0;
  Uint8List? pendingVoiceBytes;
  String pendingVoiceName = 'voice.m4a';
  int pendingVoiceDur = 0;

  String get _myUsername => '${widget.api.user?['username'] ?? ''}'.toLowerCase();

  @override
  void initState() {
    super.initState();
    _msgCtrl.addListener(_onInputChanged);
    _fetchMessages(scrollToBottom: true);
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted && !sending && !recording) {
        _fetchMessages(silent: true);
      }
    });
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _recTimer?.cancel();
    _recorder.dispose();
    _msgCtrl.removeListener(_onInputChanged);
    _msgCtrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _fetchMessages({bool silent = false, bool scrollToBottom = false}) async {
    if (!silent && mounted) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      final res = await widget.api.call('sample_messages', {'id': data['id']});
      if (!mounted) return;
      final prevLen = messages.length;
      final list = (res['messages'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      setState(() {
        if (res['request'] is Map) {
          data = Map<String, dynamic>.from(res['request'] as Map);
        }
        messages
          ..clear()
          ..addAll(list);
        loading = false;
      });
      if (scrollToBottom || list.length > prevLen) {
        _scrollToBottom();
      }
    } catch (e) {
      if (!mounted) return;
      if (!silent) {
        setState(() {
          loading = false;
          error = '$e'.replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _updateStatus(String newStatus) async {
    if (updatingStatus || '${data['status']}' == newStatus) return;
    setState(() {
      updatingStatus = true;
      error = null;
    });
    try {
      final res = await widget.api.call('update_sample_request', {
        'id': data['id'],
        'status': newStatus,
      });
      if (!mounted) return;
      if (res['request'] is Map) {
        data = Map<String, dynamic>.from(res['request'] as Map);
      }
      if (res['pendingCount'] is num) {
        widget.onPendingCountChanged?.call((res['pendingCount'] as num).toInt());
      }
      changed = true;
      await _fetchMessages(silent: true, scrollToBottom: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Status updated to $newStatus'),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = '$e'.replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => updatingStatus = false);
    }
  }

  Future<void> _deleteRequest() async {
    final reqNo = '${data['requestNo'] ?? 'this request'}';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: widget.isDark ? const Color(0xFF161F1C) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('Delete Sample Request?', style: TextStyle(fontWeight: FontWeight.w900)),
        content: Text('Permanently delete $reqNo and all chat messages / voice notes? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.delete_rounded, size: 18),
            label: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => deleting = true);
    try {
      final res = await widget.api.call('delete_sample_request', {'id': data['id']});
      if (res['pendingCount'] is num) {
        widget.onPendingCountChanged?.call((res['pendingCount'] as num).toInt());
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deleted $reqNo'), behavior: SnackBarBehavior.floating),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          deleting = false;
          error = '$e'.replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _startRecording() async {
    try {
      if (!await _recorder.hasPermission()) {
        setState(() => error = 'Microphone permission is required to record a voice note.');
        return;
      }
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/chat_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 22050),
        path: path,
      );
      setState(() {
        error = null;
        recording = true;
        recSeconds = 0;
        pendingVoiceBytes = null;
      });
      _recTimer?.cancel();
      _recTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => recSeconds++);
        if (recSeconds >= maxRecordSeconds) _stopRecording(autoSend: false);
      });
    } catch (e) {
      setState(() => error = 'Could not start recording: $e');
    }
  }

  Future<void> _cancelRecording() async {
    _recTimer?.cancel();
    try {
      final path = await _recorder.stop();
      if (path != null) {
        try {
          await File(path).delete();
        } catch (_) {}
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        recording = false;
        recSeconds = 0;
      });
    }
  }

  Future<void> _stopRecording({bool autoSend = true}) async {
    _recTimer?.cancel();
    try {
      final path = await _recorder.stop();
      if (path != null) {
        final bytes = await File(path).readAsBytes();
        final name = path.split(RegExp(r'[\\/]')).last;
        final dur = recSeconds;
        try {
          await File(path).delete();
        } catch (_) {}
        if (!mounted) return;
        setState(() {
          recording = false;
          pendingVoiceBytes = bytes;
          pendingVoiceName = name;
          pendingVoiceDur = dur;
        });
        if (autoSend) {
          await _sendMessage();
        }
        return;
      }
    } catch (e) {
      if (mounted) setState(() => error = 'Could not save recording: $e');
    }
    if (mounted) setState(() => recording = false);
  }

  Future<void> _pickAudio() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.audio, withData: true);
      final f = result?.files.single;
      if (f == null) return;
      if (f.bytes == null) {
        setState(() => error = 'Could not read that audio file.');
        return;
      }
      if (f.bytes!.length > 5 * 1024 * 1024) {
        setState(() => error = 'Audio file is too large (max 5 MB).');
        return;
      }
      setState(() {
        error = null;
        pendingVoiceBytes = f.bytes;
        pendingVoiceName = f.name;
        pendingVoiceDur = 0;
      });
    } catch (e) {
      setState(() => error = 'Could not attach audio: $e');
    }
  }

  Future<void> _sendMessage() async {
    final text = _msgCtrl.text.trim();
    final voice = pendingVoiceBytes;
    if ((text.isEmpty && voice == null) || sending) return;

    setState(() {
      sending = true;
      error = null;
    });
    try {
      final res = await widget.api.call('send_sample_message', {
        'id': data['id'],
        'body': text,
        if (voice != null) ...{
          'voiceBase64': base64Encode(voice),
          'voiceFileName': pendingVoiceName,
          'voiceDurationSec': pendingVoiceDur,
        },
      });
      if (!mounted) return;
      _msgCtrl.clear();
      pendingVoiceBytes = null;
      pendingVoiceDur = 0;
      changed = true;
      if (res['message'] is Map) {
        setState(() {
          messages.add(Map<String, dynamic>.from(res['message'] as Map));
        });
        _scrollToBottom();
      } else {
        await _fetchMessages(silent: true, scrollToBottom: true);
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e'.replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<String> _voiceUrlFor(Map<String, dynamic> msg) async {
    final isLegacy = msg['legacyRequestVoice'] == true || '${msg['id']}'.startsWith('legacy_');
    final res = await widget.api.call('sample_voice_url', {
      if (isLegacy) 'id': data['id'] else 'messageId': msg['id'],
    });
    return '${res['url']}';
  }

  Widget _specSummaryBar(bool isDark, Color accent) {
    final size = '${data['labelSize'] ?? ''}';
    final mat = '${data['material'] ?? ''}'.trim();
    final layout = '${data['layout'] ?? ''}'.trim();
    final pcs = data['pcsPerRoll'];
    final rolls = data['rolls'] ?? 1;
    final customer = '${data['customerName'] ?? ''}'.trim();
    final requester = '${data['requesterName'] ?? ''}'.trim();

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161F1C) : Colors.white,
        border: Border(
          bottom: BorderSide(color: isDark ? const Color(0xFF24322C) : const Color(0xFFE6EFE8)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => specsExpanded = !specsExpanded),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 5,
                      children: [
                        if (size.isNotEmpty) _pill(Icons.straighten_rounded, size, isDark),
                        if (mat.isNotEmpty) _pill(Icons.style_outlined, mat, isDark),
                        if (layout.isNotEmpty) _pill(Icons.view_column_outlined, layout, isDark),
                        if (pcs != null) _pill(Icons.format_list_numbered_rounded, '$pcs pcs/roll', isDark),
                        _pill(Icons.inventory_2_outlined, '$rolls roll${rolls == 1 ? '' : 's'}', isDark),
                      ],
                    ),
                  ),
                  Icon(
                    specsExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                    color: accent,
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
          if (specsExpanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  if (customer.isNotEmpty)
                    Text(
                      'Customer: $customer',
                      style: TextStyle(fontSize: 12, color: isDark ? Colors.white70 : const Color(0xFF4B5B55)),
                    ),
                  if (requester.isNotEmpty)
                    Text(
                      'By: $requester',
                      style: TextStyle(fontSize: 12, color: isDark ? Colors.white70 : const Color(0xFF4B5B55)),
                    ),
                  Text(
                    'Created: ${_fmtDate(data['createdAt'])}',
                    style: TextStyle(fontSize: 12, color: isDark ? Colors.white54 : const Color(0xFF68716B)),
                  ),
                ],
              ),
            ),
          if (widget.isAdmin)
            Container(
              height: 44,
              padding: const EdgeInsets.only(bottom: 8),
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  for (final s in kSampleStatuses) ...[
                    Builder(
                      builder: (_) {
                        final selected = '${data['status']}' == s;
                        final c = sampleStatusColor(s);
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: updatingStatus ? null : () => _updateStatus(s),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: selected
                                    ? c.withValues(alpha: isDark ? .26 : .16)
                                    : (isDark ? const Color(0xFF0F1412) : const Color(0xFFF8FAF7)),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: selected
                                      ? c
                                      : (isDark ? const Color(0xFF24322C) : const Color(0xFFE2EDE6)),
                                  width: selected ? 1.4 : 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(sampleStatusIcon(s), size: 13.5, color: c),
                                  const SizedBox(width: 4),
                                  Text(
                                    s,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                                      color: selected ? c : (isDark ? Colors.white70 : _ink),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMessageItem(Map<String, dynamic> m, bool isDark, Color accent) {
    final type = '${m['type'] ?? 'text'}';
    if (type == 'status') {
      return Center(
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1A2823) : _mint,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            '${m['body']}  •  ${m['senderName']}  •  ${_fmtDate(m['createdAt'])}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: isDark ? _seaDark : _sea,
            ),
          ),
        ),
      );
    }

    final sender = '${m['sender'] ?? ''}'.toLowerCase();
    final isMe = sender == _myUsername;
    final senderRole = '${m['senderRole'] ?? 'user'}'.toLowerCase();
    final body = '${m['body'] ?? ''}'.trim();
    final hasVoice = m['hasVoice'] == true;

    final bubbleColor = isMe
        ? (isDark ? const Color(0xFF164A3F) : const Color(0xFFD6F1E6))
        : (isDark ? const Color(0xFF1A2420) : Colors.white);
    final borderColor = isMe
        ? accent.withValues(alpha: .38)
        : (isDark ? const Color(0xFF283832) : const Color(0xFFE3ECE6));

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.80),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isMe ? 18 : 4),
            bottomRight: Radius.circular(isMe ? 4 : 18),
          ),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    isMe ? 'You' : '${m['senderName'] ?? m['sender'] ?? ''}',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                      color: accent,
                    ),
                  ),
                ),
                if (senderRole == 'admin') ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: .18),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'ADMIN',
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: accent),
                    ),
                  ),
                ],
              ],
            ),
            if (hasVoice) ...[
              const SizedBox(height: 6),
              _VoicePlayer(
                key: ValueKey('msg_voice_${m['id']}'),
                urlLoader: () => _voiceUrlFor(m),
                isDark: isDark,
              ),
            ],
            if (body.isNotEmpty) ...[
              const SizedBox(height: 5),
              SelectableText(
                body,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.35,
                  color: isDark ? Colors.white : _ink,
                ),
              ),
            ],
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.bottomRight,
              child: Text(
                _fmtDate(m['createdAt']),
                style: TextStyle(
                  fontSize: 10,
                  color: isDark ? const Color(0xFF8CA198) : const Color(0xFF6B7B74),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _composer(bool isDark, Color accent) {
    final hasDraft = _msgCtrl.text.trim().isNotEmpty || pendingVoiceBytes != null;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161F1C) : Colors.white,
        border: Border(
          top: BorderSide(color: isDark ? const Color(0xFF24322C) : const Color(0xFFE6EFE8)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6, left: 4, right: 4),
                  child: Text(
                    error!,
                    style: const TextStyle(color: Colors.redAccent, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              if (recording)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: .1),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.red.withValues(alpha: .4)),
                  ),
                  child: Row(
                    children: [
                      const _PulsingDot(),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Recording  ${_fmtDuration(recSeconds)} / ${_fmtDuration(maxRecordSeconds)}',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Cancel recording',
                        onPressed: _cancelRecording,
                        icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: isDark ? const Color(0xFF0C1D18) : Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                        onPressed: () => _stopRecording(autoSend: true),
                        icon: const Icon(Icons.send_rounded, size: 17),
                        label: const Text('Send', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                )
              else ...[
                if (pendingVoiceBytes != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E2E28) : _mint,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.mic_rounded, size: 18, color: accent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Voice attached: $pendingVoiceName',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: accent),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => setState(() => pendingVoiceBytes = null),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                      ],
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: 'Attach audio',
                      onPressed: sending ? null : _pickAudio,
                      icon: Icon(Icons.attach_file_rounded, color: accent),
                    ),
                    Expanded(
                      child: TextField(
                        controller: _msgCtrl,
                        minLines: 1,
                        maxLines: 4,
                        textInputAction: TextInputAction.newline,
                        decoration: InputDecoration(
                          hintText: 'Type a message...',
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                          filled: true,
                          fillColor: isDark ? const Color(0xFF101815) : const Color(0xFFF3F7F4),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide(
                              color: isDark ? const Color(0xFF273832) : const Color(0xFFE2EDE6),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide(color: accent, width: 1.4),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (sending)
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2.2, color: accent),
                        ),
                      )
                    else if (hasDraft)
                      IconButton.filled(
                        tooltip: 'Send message',
                        style: IconButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: isDark ? const Color(0xFF0C1D18) : Colors.white,
                        ),
                        onPressed: _sendMessage,
                        icon: const Icon(Icons.send_rounded, size: 20),
                      )
                    else
                      IconButton.filled(
                        tooltip: 'Record voice note',
                        style: IconButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: isDark ? const Color(0xFF0C1D18) : Colors.white,
                        ),
                        onPressed: _startRecording,
                        icon: const Icon(Icons.mic_rounded, size: 22),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final accent = isDark ? _seaDark : _sea;
    final currentStatus = '${data['status'] ?? 'Pending'}';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(changed);
      },
      child: Scaffold(
        backgroundColor: isDark ? const Color(0xFF0F1412) : const Color(0xFFF8FAF7),
        appBar: AppBar(
          backgroundColor: isDark ? const Color(0xFF161F1C) : Colors.white,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () => Navigator.of(context).pop(changed),
          ),
          titleSpacing: 0,
          title: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${data['requestNo'] ?? 'Sample Request'}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 15.5,
                        color: isDark ? Colors.white : _ink,
                      ),
                    ),
                    Text(
                      'Sample Request Chat',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? const Color(0xFF90A39B) : const Color(0xFF68716B),
                      ),
                    ),
                  ],
                ),
              ),
              _statusChip(currentStatus, sampleStatusColor(currentStatus)),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Refresh chat',
              onPressed: loading ? null : () => _fetchMessages(),
              icon: Icon(Icons.refresh_rounded, color: accent),
            ),
            if (widget.isAdmin)
              IconButton(
                tooltip: 'Delete sample request',
                onPressed: deleting ? null : _deleteRequest,
                icon: deleting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFDC2626)),
                      )
                    : const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
              ),
          ],
        ),
        body: Column(
          children: [
            _specSummaryBar(isDark, accent),
            Expanded(
              child: loading && messages.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : messages.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.forum_outlined, size: 46, color: accent.withValues(alpha: .5)),
                                const SizedBox(height: 10),
                                Text(
                                  'No messages yet',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 15,
                                    color: isDark ? Colors.white70 : _ink,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Send a text message or voice note below to discuss this sample request.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: isDark ? const Color(0xFF90A39B) : const Color(0xFF68716B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          color: accent,
                          onRefresh: () => _fetchMessages(),
                          child: ListView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
                            itemCount: messages.length,
                            itemBuilder: (ctx, i) => _buildMessageItem(messages[i], isDark, accent),
                          ),
                        ),
            ),
            _composer(isDark, accent),
          ],
        ),
      ),
    );
  }
}
