import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

class CityPakMilestone {
  final String title;
  final String subtitle;
  final String timestamp;
  final String location;
  final bool isCompleted;
  final bool isCurrent;
  final IconData icon;

  const CityPakMilestone({
    required this.title,
    required this.subtitle,
    required this.timestamp,
    required this.location,
    required this.isCompleted,
    this.isCurrent = false,
    required this.icon,
  });
}

class CityPakTrackingDialog extends StatefulWidget {
  final String trackingNumber;
  final String orderNo;
  final String? customerName;
  final String? courierName;
  final double? courierCharge;
  final String? deliveryAddress;

  const CityPakTrackingDialog({
    super.key,
    required this.trackingNumber,
    required this.orderNo,
    this.customerName,
    this.courierName,
    this.courierCharge,
    this.deliveryAddress,
  });

  static Future<void> show(
    BuildContext context, {
    required String trackingNumber,
    required String orderNo,
    String? customerName,
    String? courierName,
    double? courierCharge,
    String? deliveryAddress,
  }) {
    return showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => CityPakTrackingDialog(
        trackingNumber: trackingNumber,
        orderNo: orderNo,
        customerName: customerName,
        courierName: courierName,
        courierCharge: courierCharge,
        deliveryAddress: deliveryAddress,
      ),
    );
  }

  @override
  State<CityPakTrackingDialog> createState() => _CityPakTrackingDialogState();
}

class _CityPakTrackingDialogState extends State<CityPakTrackingDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;
  bool _isLoading = true;
  String? _error;
  List<CityPakMilestone> _milestones = [];
  String _currentStatus = 'Fetching Live Status...';
  String _reference = '';
  String _receivedBy = '';

  static const String stagingToken =
      '221-60252326-64f3-4eaa-a947-38905873e0c8';
  static const String stagingBase =
      'https://staging.citypak.lk/client_panel_api/v1';
  static const String _edgeTrackUrl =
      'https://qyxgamverzdmhtvezbft.supabase.co/functions/v1/spgs-mobile';
  static const String _edgeAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InF5eGdhbXZlcnpkbWh0dmV6YmZ0Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3Njc4NjUwMDgsImV4cCI6MjA4MzQ0MTAwOH0.HQhMiD8DwMHMoHj0JtVIXCXhJArfiNnwMfz3a8Z5jyk';

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.92, end: 1.08).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _fetchTrackingData();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _fetchTrackingData() async {
    setState(() {
      _isLoading = true;
      _error = null;
      _milestones = [];
      _currentStatus = 'Connecting to CityPak...';
      _reference = '';
      _receivedBy = '';
    });

    final trk = widget.trackingNumber.trim();
    if (trk.isEmpty) {
      setState(() {
        _isLoading = false;
        _error = 'No tracking number is assigned to this order yet.';
        _currentStatus = 'Unassigned';
      });
      return;
    }

    bool loadedWithRows = false;
    bool htmlReached = false;

    // 1. On non-web platforms, try public CityPak web tracker directly first
    if (!kIsWeb) {
      try {
        final webUrl = Uri.parse(
          'https://track.citypak.lk/track?tracking_number=${Uri.encodeComponent(trk)}',
        );
        final webResp = await http.get(
          webUrl,
          headers: {
            'Accept': 'text/html,application/xhtml+xml',
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          },
        ).timeout(const Duration(seconds: 8));

        if (webResp.statusCode == 200) {
          final html = webResp.body;
          if (!html.contains('Invalid Tracking Number') &&
              !html.contains('must be at least 4 characters') &&
              html.contains('tracking_table')) {
            htmlReached = true;
            loadedWithRows = _parseWebHtml(html, trk);
          }
        }
      } catch (_) {}
    }

    if (loadedWithRows) return;

    // 2. Try CityPak client panel API if no HTML rows yet
    if (!kIsWeb) {
      try {
        final apiUrl = Uri.parse(
          '$stagingBase/tracking-history/show?tracking_number=${Uri.encodeComponent(trk)}',
        );
        final apiResp = await http.get(
          apiUrl,
          headers: {
            'Authorization': 'Bearer $stagingToken',
            'Accept': 'application/json',
            'User-Agent': 'OrdexaCourierTracker/1.0',
          },
        ).timeout(const Duration(seconds: 6));

        if (apiResp.statusCode == 200) {
          final decoded = jsonDecode(apiResp.body);
          if (decoded is Map && decoded['status'] == 'success' && decoded['data'] is Map) {
            final data = decoded['data'] as Map;
            final hist = data['tracking_history'];
            if (hist is List && hist.isNotEmpty) {
              _parseJsonHistory(hist, data);
              return;
            }
          }
        }
      } catch (_) {}
    }

    // 3. Server-side CORS-free proxy via spgs-mobile track_citypak (essential for Flutter Web)
    try {
      final proxyResp = await http
          .post(
            Uri.parse(_edgeTrackUrl),
            headers: const {
              'Content-Type': 'application/json',
              'apikey': _edgeAnonKey,
            },
            body: jsonEncode({
              'action': 'track_citypak',
              'trackingNumber': trk,
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (proxyResp.statusCode == 200) {
        final decoded = jsonDecode(proxyResp.body);
        if (decoded is Map && decoded['ok'] == true) {
          final rawList = decoded['milestones'];
          final List<CityPakMilestone> list = [];
          if (rawList is List) {
            for (int i = 0; i < rawList.length; i++) {
              final m = rawList[i];
              if (m is! Map) continue;
              final title = '${m['title'] ?? 'Checkpoint'}'.toUpperCase();
              final loc = '${m['location'] ?? ''}';
              list.add(
                CityPakMilestone(
                  title: title,
                  subtitle: '${m['subtitle'] ?? (loc.isNotEmpty ? 'Location: $loc' : 'Checkpoint scan recorded')}',
                  timestamp: '${m['timestamp'] ?? ''}',
                  location: loc,
                  isCompleted: true,
                  isCurrent: i == 0,
                  icon: _iconForStatus(title),
                ),
              );
            }
          }
          if (mounted) {
            final st = '${decoded['currentStatus'] ?? ''}'.trim();
            setState(() {
              _milestones = list;
              _currentStatus = st.isNotEmpty
                  ? st.toUpperCase()
                  : (list.isNotEmpty ? list.first.title : 'AWAITING SCAN');
              _reference = '${decoded['reference'] ?? _reference}'.trim();
              _receivedBy = '${decoded['receivedBy'] ?? _receivedBy}'.trim();
              _isLoading = false;
              _error = null;
            });
          }
          return;
        }
      }
    } catch (_) {}

    if (htmlReached) return;

    // 4. Show route map card + awaiting scan message if CityPak has no scans yet
    if (mounted) {
      setState(() {
        _isLoading = false;
        _milestones = [];
        _error = null;
        _currentStatus = 'AWAITING SCAN';
      });
    }
  }

  bool _parseWebHtml(String html, String trk) {
    // Extract status badge
    final statusMatch = RegExp(r'id=["' "'" r']single-label-status["' "'" r'][^>]*>([^<]+)</span>', caseSensitive: false).firstMatch(html);
    final statusStr = statusMatch != null ? statusMatch.group(1)?.trim() ?? '' : '';

    // Extract reference
    final refMatch = RegExp(r'REFERENCE:\s*([^<]+)', caseSensitive: false).firstMatch(html);
    final refStr = refMatch != null ? refMatch.group(1)?.trim() ?? '' : '';

    // Extract received by
    final recMatch = RegExp(r'id=["' "'" r']pod-receiver-name["' "'" r'][^>]*>([^<]+)</h5>', caseSensitive: false).firstMatch(html);
    final recStr = recMatch != null ? recMatch.group(1)?.trim() ?? '' : '';

    // Extract table rows from tbody
    final tbodyMatch = RegExp(r'<tbody>(.*?)</tbody>', dotAll: true, caseSensitive: false).firstMatch(html);
    final List<CityPakMilestone> list = [];

    if (tbodyMatch != null) {
      final tbody = tbodyMatch.group(1) ?? '';
      final rowMatches = RegExp(r'<tr>(.*?)</tr>', dotAll: true).allMatches(tbody);

      final List<List<String>> rows = [];
      for (final rm in rowMatches) {
        final r = rm.group(1) ?? '';
        final colMatches = RegExp(r'<td>(.*?)</td>', dotAll: true).allMatches(r);
        final cols = colMatches.map((c) {
          final raw = c.group(1) ?? '';
          return raw.replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
        }).toList();
        if (cols.length >= 4) {
          rows.add(cols);
        }
      }

      // Web table lists rows chronologically (first row is earliest scan, last row is latest)
      // Reverse so the latest checkpoint is on top
      final reversedRows = rows.reversed.toList();
      for (int i = 0; i < reversedRows.length; i++) {
        final r = reversedRows[i];
        final date = r[0];
        final time = r[1];
        final statusTitle = r[2];
        final location = r[3];
        final isLatest = i == 0;

        list.add(
          CityPakMilestone(
            title: statusTitle.toUpperCase(),
            subtitle: location.isNotEmpty ? 'Location: $location' : 'Checkpoint scan recorded',
            timestamp: '$date • $time',
            location: location,
            isCompleted: true,
            isCurrent: isLatest,
            icon: _iconForStatus(statusTitle),
          ),
        );
      }
    }

    if (mounted) {
      setState(() {
        _milestones = list;
        _currentStatus = statusStr.isNotEmpty
            ? statusStr.toUpperCase()
            : (list.isNotEmpty ? list.first.title : 'AWAITING SCAN');
        _reference = refStr;
        _receivedBy = recStr;
        _isLoading = false;
        _error = null;
      });
    }
    return list.isNotEmpty;
  }

  void _parseJsonHistory(List<dynamic> hist, Map data) {
    final List<CityPakMilestone> list = [];
    for (int i = 0; i < hist.length; i++) {
      final item = hist[i];
      if (item is! Map) continue;
      final statusType = item['tracking_status_type'] is Map
          ? '${item['tracking_status_type']['type'] ?? 'Checkpoint'}'
          : 'Checkpoint';
      final facility = item['facility'] is Map
          ? '${item['facility']['name'] ?? 'Citypak Hub'}'
          : 'Citypak Hub';
      final dt = '${item['action_datetime'] ?? ''}'.trim();
      final remarks = '${item['remarks'] ?? item['category_code'] ?? ''}'.trim();

      list.add(
        CityPakMilestone(
          title: statusType.toUpperCase(),
          subtitle: remarks.isNotEmpty ? remarks : 'Package scanned at facility',
          timestamp: dt,
          location: facility,
          isCompleted: true,
          isCurrent: i == 0,
          icon: _iconForStatus(statusType),
        ),
      );
    }

    if (mounted) {
      setState(() {
        _milestones = list;
        _currentStatus = list.isNotEmpty ? list.first.title : 'IN TRANSIT';
        _isLoading = false;
        _error = null;
      });
    }
  }

  IconData _iconForStatus(String status) {
    final s = status.toLowerCase();
    if (s.contains('deliver') && !s.contains('out')) {
      return Icons.check_circle_rounded;
    }
    if (s.contains('out for delivery')) {
      return Icons.directions_bike_rounded;
    }
    if (s.contains('facility') || s.contains('hub') || s.contains('receive')) {
      return Icons.warehouse_rounded;
    }
    if (s.contains('dispatch') || s.contains('transit')) {
      return Icons.local_shipping_rounded;
    }
    if (s.contains('first mile') || s.contains('pickup')) {
      return Icons.inventory_2_rounded;
    }
    return Icons.radio_button_checked_rounded;
  }

  Color _statusColor(String status) {
    final s = status.toLowerCase();
    if (s.contains('delivered')) return const Color(0xFF10B981);
    if (s.contains('out for delivery')) return const Color(0xFF0EA5E9);
    if (s.contains('transit') || s.contains('dispatch')) return const Color(0xFFF59E0B);
    if (s.contains('fail') || s.contains('cancel') || s.contains('return')) return const Color(0xFFEF4444);
    return const Color(0xFF0F766E);
  }

  Future<void> _openPortal() async {
    final trk = widget.trackingNumber.trim();
    final uri = Uri.parse('https://track.citypak.lk/track?tracking_number=${Uri.encodeComponent(trk)}');
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
  }

  void _copyTrackingNumber() {
    Clipboard.setData(ClipboardData(text: widget.trackingNumber.trim()));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle_outline, color: Colors.white, size: 16),
            const SizedBox(width: 8),
            Text('Copied "${widget.trackingNumber.trim()}" to clipboard'),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryColor = const Color(0xFF0F766E);
    final badgeColor = _statusColor(_currentStatus);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 540, maxHeight: 680),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF121B18) : Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: isDark ? const Color(0xFF243B33) : const Color(0xFFD1E4DC),
            width: 1.5,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.6 : 0.15),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Header: CityPak Logo & Close button
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 14, 16),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF182622) : const Color(0xFFF0FDF8),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
                border: Border(
                  bottom: BorderSide(
                    color: isDark ? const Color(0xFF243B33) : const Color(0xFFE2EFEA),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: primaryColor.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                      border: Border.all(color: primaryColor.withValues(alpha: 0.3)),
                    ),
                    child: const Icon(Icons.local_shipping_rounded, color: Color(0xFF0F766E), size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'CITYPAK',
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                                letterSpacing: 0.8,
                                color: Color(0xFF0F766E),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F766E).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Text(
                                'LIVE API',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0F766E),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Order #${widget.orderNo}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white70 : const Color(0xFF4B5563),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: isDark ? Colors.white60 : Colors.black45),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Middle Content: Status & Tracking Number Bar + Timeline
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Tracking Number Card with Copy button
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF18221E) : const Color(0xFFF3F7F5),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isDark ? const Color(0xFF263A31) : const Color(0xFFE0ECE6),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'TRACKING NUMBER',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.6,
                                    color: isDark ? Colors.white54 : const Color(0xFF6B7280),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                SelectableText(
                                  widget.trackingNumber.trim().isNotEmpty
                                      ? widget.trackingNumber.trim()
                                      : 'Not Assigned',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (widget.trackingNumber.trim().isNotEmpty) ...[
                            IconButton(
                              tooltip: 'Copy Tracking Number',
                              icon: const Icon(Icons.copy_rounded, size: 19),
                              color: primaryColor,
                              onPressed: _copyTrackingNumber,
                            ),
                            IconButton(
                              tooltip: 'Open in CityPak Portal',
                              icon: const Icon(Icons.open_in_new_rounded, size: 19),
                              color: primaryColor,
                              onPressed: _openPortal,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Current Status Pill
                    Row(
                      children: [
                        ScaleTransition(
                          scale: _pulseAnimation,
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: badgeColor,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: badgeColor.withValues(alpha: 0.5),
                                  blurRadius: 6,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _currentStatus,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                              color: badgeColor,
                            ),
                          ),
                        ),
                        if (_isLoading)
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                      ],
                    ),

                    if (_reference.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Recipient / Ref: $_reference',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white70 : const Color(0xFF4B5563),
                        ),
                      ),
                    ],

                    if (_receivedBy.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Received by: $_receivedBy',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF10B981),
                        ),
                      ),
                    ],

                    const SizedBox(height: 18),
                    const Divider(height: 1),
                    const SizedBox(height: 16),

                    // Tracking Milestones Timeline OR Loading / Empty Notice
                    if (_isLoading) ...[
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: Column(
                            children: [
                              CircularProgressIndicator(),
                              SizedBox(height: 16),
                              Text('Connecting to CityPak live servers...'),
                            ],
                          ),
                        ),
                      ),
                    ] else if (_error != null) ...[
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.3)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.info_outline_rounded, color: Color(0xFFF59E0B), size: 20),
                                SizedBox(width: 8),
                                Text(
                                  'Live Tracking Status',
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Color(0xFFB45309)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _error!,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: isDark ? Colors.white70 : const Color(0xFF4B5563),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'The courier may not have performed the first pickup scan yet. You can retry the check below or open the CityPak tracking portal.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isDark ? Colors.white54 : const Color(0xFF6B7280),
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                OutlinedButton.icon(
                                  onPressed: _fetchTrackingData,
                                  icon: const Icon(Icons.refresh_rounded, size: 14),
                                  label: const Text('Retry Scan', style: TextStyle(fontSize: 12)),
                                  style: OutlinedButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                ElevatedButton.icon(
                                  onPressed: _openPortal,
                                  icon: const Icon(Icons.open_in_new_rounded, size: 14),
                                  label: const Text('Open CityPak Portal', style: TextStyle(fontSize: 12)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: primaryColor,
                                    foregroundColor: Colors.white,
                                    visualDensity: VisualDensity.compact,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      _CityPakRouteMapCard(
                        milestones: _milestones,
                        trackingNumber: widget.trackingNumber,
                        deliveryAddress: widget.deliveryAddress,
                        isDark: isDark,
                        pulseAnimation: _pulseAnimation,
                      ),
                      const SizedBox(height: 18),
                      // Real Milestones Timeline
                      Text(
                        'TRACKING TIMELINE (${_milestones.length} checkpoints)',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: isDark ? Colors.white54 : const Color(0xFF6B7280),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_milestones.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF1A2521) : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isDark ? const Color(0xFF283A33) : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Text(
                            'No CityPak hub scan rows posted for "${widget.trackingNumber}" yet. Once scanned at courier pickup/sorting hubs, each stop will connect along the route map automatically.',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: isDark ? Colors.white70 : const Color(0xFF475569),
                            ),
                          ),
                        )
                      else
                        for (int i = 0; i < _milestones.length; i++)
                          _buildTimelineItem(
                            milestone: _milestones[i],
                            isFirst: i == 0,
                            isLast: i == _milestones.length - 1,
                            isDark: isDark,
                          ),
                    ],
                  ],
                ),
              ),
            ),

            // Bottom Actions Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF141E1A) : const Color(0xFFF9FBFA),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(22)),
                border: Border(
                  top: BorderSide(
                    color: isDark ? const Color(0xFF243B33) : const Color(0xFFE2EFEA),
                  ),
                ),
              ),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: _fetchTrackingData,
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Refresh', style: TextStyle(fontWeight: FontWeight.w700)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: primaryColor,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const Spacer(),
                  ElevatedButton.icon(
                    onPressed: _openPortal,
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('CityPak Web Portal', style: TextStyle(fontWeight: FontWeight.w700)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 1,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimelineItem({
    required CityPakMilestone milestone,
    required bool isFirst,
    required bool isLast,
    required bool isDark,
  }) {
    final accentColor = milestone.isCurrent
        ? _statusColor(milestone.title)
        : (isDark ? Colors.white38 : const Color(0xFF94A3B8));

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Left: Indicator with connecting line
          SizedBox(
            width: 32,
            child: Column(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: milestone.isCurrent ? accentColor : (isDark ? const Color(0xFF202C27) : const Color(0xFFE2E8F0)),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: accentColor,
                      width: milestone.isCurrent ? 2 : 1.2,
                    ),
                    boxShadow: milestone.isCurrent
                        ? [
                            BoxShadow(
                              color: accentColor.withValues(alpha: 0.4),
                              blurRadius: 8,
                              spreadRadius: 1,
                            ),
                          ]
                        : null,
                  ),
                  child: Icon(
                    milestone.icon,
                    size: 11,
                    color: milestone.isCurrent ? Colors.white : accentColor,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: isDark ? const Color(0xFF263830) : const Color(0xFFCBD5E1),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),

          // Right: Content
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: milestone.isCurrent
                      ? (isDark ? const Color(0xFF1B2823) : const Color(0xFFF0FDF8))
                      : (isDark ? const Color(0xFF161F1C) : const Color(0xFFF8FAFC)),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: milestone.isCurrent
                        ? accentColor.withValues(alpha: 0.4)
                        : (isDark ? Colors.white10 : const Color(0xFFE2E8F0)),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            milestone.title,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: milestone.isCurrent ? FontWeight.w900 : FontWeight.w700,
                              color: milestone.isCurrent ? accentColor : (isDark ? Colors.white : const Color(0xFF1E293B)),
                            ),
                          ),
                        ),
                        if (milestone.isCurrent)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: accentColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'LATEST',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                                color: accentColor,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      milestone.subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: isDark ? Colors.white70 : const Color(0xFF475569),
                      ),
                    ),
                    if (milestone.timestamp.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Icon(
                            Icons.access_time_rounded,
                            size: 12,
                            color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            milestone.timestamp,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                              color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RouteStop {
  final int stepNumber;
  final String placeName;
  final String statusTitle;
  final String timestamp;
  final double lat;
  final double lng;
  final bool isFirst;
  final bool isLatest;
  final bool isDestination;

  const _RouteStop({
    required this.stepNumber,
    required this.placeName,
    required this.statusTitle,
    required this.timestamp,
    required this.lat,
    required this.lng,
    required this.isFirst,
    required this.isLatest,
    this.isDestination = false,
  });
}

class _CityPakRouteMapCard extends StatefulWidget {
  final List<CityPakMilestone> milestones;
  final String trackingNumber;
  final String? deliveryAddress;
  final bool isDark;
  final Animation<double> pulseAnimation;
  final bool fullscreen;

  const _CityPakRouteMapCard({
    required this.milestones,
    required this.trackingNumber,
    this.deliveryAddress,
    required this.isDark,
    required this.pulseAnimation,
    this.fullscreen = false,
  });

  @override
  State<_CityPakRouteMapCard> createState() => _CityPakRouteMapCardState();
}

class _CityPakRouteMapCardState extends State<_CityPakRouteMapCard> {
  static final Map<String, ({double lat, double lng, String label})?> _geocodeCache = {};

  static const Map<String, ({double lat, double lng, String label})> _sriLankaPlaces = {
    'kurunegala': (lat: 7.4863, lng: 80.3623, label: 'Kurunegala'),
    'kuliyapitiya': (lat: 7.4688, lng: 80.0401, label: 'Kuliyapitiya'),
    'narammala': (lat: 7.4328, lng: 80.2144, label: 'Narammala'),
    'wariyapola': (lat: 7.6286, lng: 80.2442, label: 'Wariyapola'),
    'pannala': (lat: 7.3264, lng: 80.0172, label: 'Pannala'),
    'mawathagama': (lat: 7.4317, lng: 80.4439, label: 'Mawathagama'),
    'alawwa': (lat: 7.2942, lng: 80.2372, label: 'Alawwa'),
    'polgahawela': (lat: 7.3350, lng: 80.3008, label: 'Polgahawela'),
    'colombo': (lat: 6.9271, lng: 79.8612, label: 'Colombo'),
    'peliyagoda': (lat: 6.9604, lng: 79.8837, label: 'Peliyagoda Hub'),
    'kelaniya': (lat: 6.9553, lng: 79.9220, label: 'Kelaniya'),
    'wattala': (lat: 6.9892, lng: 79.8917, label: 'Wattala'),
    'kadawatha': (lat: 7.0014, lng: 79.9522, label: 'Kadawatha'),
    'kiribathgoda': (lat: 6.9794, lng: 79.9289, label: 'Kiribathgoda'),
    'ragama': (lat: 7.0289, lng: 79.9219, label: 'Ragama'),
    'gampaha': (lat: 7.0873, lng: 80.0144, label: 'Gampaha'),
    'negombo': (lat: 7.2008, lng: 79.8737, label: 'Negombo'),
    'katunayake': (lat: 7.1699, lng: 79.8883, label: 'Katunayake'),
    'ja-ela': (lat: 7.0744, lng: 79.8919, label: 'Ja-Ela'),
    'ja ela': (lat: 7.0744, lng: 79.8919, label: 'Ja-Ela'),
    'minuwangoda': (lat: 7.1667, lng: 79.9500, label: 'Minuwangoda'),
    'veyangoda': (lat: 7.1525, lng: 80.0567, label: 'Veyangoda'),
    'mirigama': (lat: 7.2450, lng: 80.1286, label: 'Mirigama'),
    'nittambuwa': (lat: 7.1436, lng: 80.0956, label: 'Nittambuwa'),
    'malabe': (lat: 6.9040, lng: 79.9547, label: 'Malabe'),
    'kaduwela': (lat: 6.9356, lng: 79.9844, label: 'Kaduwela'),
    'biyagama': (lat: 6.9475, lng: 79.9889, label: 'Biyagama'),
    'nugegoda': (lat: 6.8649, lng: 79.8997, label: 'Nugegoda'),
    'maharagama': (lat: 6.8480, lng: 79.9265, label: 'Maharagama'),
    'kottawa': (lat: 6.8408, lng: 79.9656, label: 'Kottawa'),
    'homagama': (lat: 6.8442, lng: 80.0025, label: 'Homagama'),
    'piliyandala': (lat: 6.8018, lng: 79.9227, label: 'Piliyandala'),
    'dehiwala': (lat: 6.8511, lng: 79.8653, label: 'Dehiwala'),
    'mount lavinia': (lat: 6.8300, lng: 79.8669, label: 'Mount Lavinia'),
    'moratuwa': (lat: 6.7730, lng: 79.8816, label: 'Moratuwa'),
    'panadura': (lat: 6.7133, lng: 79.9044, label: 'Panadura'),
    'kalutara': (lat: 6.5854, lng: 79.9607, label: 'Kalutara'),
    'horana': (lat: 6.7158, lng: 80.0625, label: 'Horana'),
    'matugama': (lat: 6.5228, lng: 80.1142, label: 'Matugama'),
    'avissawella': (lat: 6.9544, lng: 80.2044, label: 'Avissawella'),
    'wellawatta': (lat: 6.8744, lng: 79.8606, label: 'Wellawatta'),
    'bambalapitiya': (lat: 6.8939, lng: 79.8556, label: 'Bambalapitiya'),
    'kollupitiya': (lat: 6.9117, lng: 79.8511, label: 'Kollupitiya'),
    'maradana': (lat: 6.9289, lng: 79.8656, label: 'Maradana'),
    'pettah': (lat: 6.9353, lng: 79.8500, label: 'Pettah'),
    'fort': (lat: 6.9344, lng: 79.8428, label: 'Colombo Fort'),
    'rajagiriya': (lat: 6.9094, lng: 79.8944, label: 'Rajagiriya'),
    'battaramulla': (lat: 6.9000, lng: 79.9181, label: 'Battaramulla'),
    'borella': (lat: 6.9147, lng: 79.8778, label: 'Borella'),
    'dematagoda': (lat: 6.9367, lng: 79.8789, label: 'Dematagoda'),
    'nawala': (lat: 6.8906, lng: 79.8886, label: 'Nawala'),
    'rathmalana': (lat: 6.8206, lng: 79.8744, label: 'Ratmalana'),
    'ratmalana': (lat: 6.8206, lng: 79.8744, label: 'Ratmalana'),
    'kandy': (lat: 7.2906, lng: 80.6337, label: 'Kandy'),
    'peradeniya': (lat: 7.2667, lng: 80.6000, label: 'Peradeniya'),
    'gampola': (lat: 7.1642, lng: 80.5697, label: 'Gampola'),
    'nawalapitiya': (lat: 7.0542, lng: 80.5333, label: 'Nawalapitiya'),
    'katugastota': (lat: 7.3333, lng: 80.6167, label: 'Katugastota'),
    'matale': (lat: 7.4675, lng: 80.6234, label: 'Matale'),
    'dambulla': (lat: 7.8675, lng: 80.6517, label: 'Dambulla'),
    'nuwara eliya': (lat: 6.9497, lng: 80.7891, label: 'Nuwara Eliya'),
    'hatton': (lat: 6.8917, lng: 80.5958, label: 'Hatton'),
    'galle': (lat: 6.0535, lng: 80.2210, label: 'Galle'),
    'ambalangoda': (lat: 6.2355, lng: 80.0538, label: 'Ambalangoda'),
    'elpitiya': (lat: 6.2906, lng: 80.1617, label: 'Elpitiya'),
    'matara': (lat: 5.9549, lng: 80.5550, label: 'Matara'),
    'weligama': (lat: 5.9739, lng: 80.4294, label: 'Weligama'),
    'tangalle': (lat: 6.0242, lng: 80.7942, label: 'Tangalle'),
    'hambantota': (lat: 6.1246, lng: 81.1185, label: 'Hambantota'),
    'tissamaharama': (lat: 6.2833, lng: 81.2833, label: 'Tissamaharama'),
    'ratnapura': (lat: 6.6828, lng: 80.3992, label: 'Ratnapura'),
    'balangoda': (lat: 6.6500, lng: 80.7000, label: 'Balangoda'),
    'embilipitiya': (lat: 6.3422, lng: 80.8511, label: 'Embilipitiya'),
    'kegalle': (lat: 7.2513, lng: 80.3464, label: 'Kegalle'),
    'mawanella': (lat: 7.2525, lng: 80.4458, label: 'Mawanella'),
    'warakapola': (lat: 7.2267, lng: 80.1972, label: 'Warakapola'),
    'badulla': (lat: 6.9934, lng: 81.0550, label: 'Badulla'),
    'bandarawela': (lat: 6.8300, lng: 80.9850, label: 'Bandarawela'),
    'welimada': (lat: 6.9008, lng: 80.9167, label: 'Welimada'),
    'mahiyanganaya': (lat: 7.3333, lng: 81.0000, label: 'Mahiyanganaya'),
    'monaragala': (lat: 6.8728, lng: 81.3507, label: 'Monaragala'),
    'wellawaya': (lat: 6.7367, lng: 81.1028, label: 'Wellawaya'),
    'puttalam': (lat: 8.0408, lng: 79.8394, label: 'Puttalam'),
    'chilaw': (lat: 7.5758, lng: 79.7953, label: 'Chilaw'),
    'wennappuwa': (lat: 7.3425, lng: 79.8414, label: 'Wennappuwa'),
    'marawila': (lat: 7.4200, lng: 79.8256, label: 'Marawila'),
    'anuradhapura': (lat: 8.3114, lng: 80.4037, label: 'Anuradhapura'),
    'kekirawa': (lat: 8.0394, lng: 80.5975, label: 'Kekirawa'),
    'polonnaruwa': (lat: 7.9403, lng: 81.0188, label: 'Polonnaruwa'),
    'kaduruwela': (lat: 7.9347, lng: 81.0044, label: 'Kaduruwela'),
    'trincomalee': (lat: 8.5874, lng: 81.2152, label: 'Trincomalee'),
    'batticaloa': (lat: 7.7310, lng: 81.6747, label: 'Batticaloa'),
    'ampara': (lat: 7.2975, lng: 81.6820, label: 'Ampara'),
    'kalmunai': (lat: 7.4167, lng: 81.8167, label: 'Kalmunai'),
    'akkaraipattu': (lat: 7.2167, lng: 81.8500, label: 'Akkaraipattu'),
    'vavuniya': (lat: 8.7542, lng: 80.4982, label: 'Vavuniya'),
    'mannar': (lat: 8.9810, lng: 79.9044, label: 'Mannar'),
    'kilinochchi': (lat: 9.3803, lng: 80.3770, label: 'Kilinochchi'),
    'mullaitivu': (lat: 9.2671, lng: 80.8142, label: 'Mullaitivu'),
    'jaffna': (lat: 9.6615, lng: 80.0255, label: 'Jaffna'),
    'chavakachcheri': (lat: 9.6614, lng: 80.1656, label: 'Chavakachcheri'),
    'point pedro': (lat: 9.8167, lng: 80.2333, label: 'Point Pedro'),
    'central hub': (lat: 6.9604, lng: 79.8837, label: 'Colombo Central Hub'),
    'colombo hub': (lat: 6.9604, lng: 79.8837, label: 'Colombo Hub'),
    'main hub': (lat: 6.9604, lng: 79.8837, label: 'Main Hub'),
    'head office': (lat: 6.9271, lng: 79.8612, label: 'Head Office'),
  };

  List<_RouteStop> _stops = [];
  bool _resolving = true;
  double _centerLat = 7.45;
  double _centerLng = 80.25;
  int _zoom = 8;
  int? _selectedStopIndex;

  @override
  void initState() {
    super.initState();
    _resolveRouteStops();
  }

  @override
  void didUpdateWidget(covariant _CityPakRouteMapCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.milestones != widget.milestones ||
        oldWidget.trackingNumber != widget.trackingNumber) {
      _resolveRouteStops();
    }
  }

  ({double lat, double lng, String label})? _lookupLocalPlace(String raw) {
    final cleaned = raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s\-]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return null;

    final keys = _sriLankaPlaces.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final k in keys) {
      if (RegExp(r'\b' + RegExp.escape(k) + r'\b').hasMatch(cleaned)) {
        return _sriLankaPlaces[k];
      }
    }
    for (final k in keys) {
      if (cleaned.contains(k)) {
        return _sriLankaPlaces[k];
      }
    }
    return null;
  }

  String _extractCandidateQuery(CityPakMilestone m) {
    final raw = m.location.trim().isNotEmpty
        ? m.location.trim()
        : m.subtitle.replaceFirst(RegExp(r'^Location:\s*', caseSensitive: false), '').trim();
    return raw
        .replaceAll(
          RegExp(r'\b(hub|branch|centre|center|depot|warehouse|facility|office|sorting|checkpoint)\b',
              caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<({double lat, double lng, String label})?> _geocodeNominatim(String query) async {
    final key = query.toLowerCase().trim();
    if (key.isEmpty || key.length < 3) return null;
    if (_geocodeCache.containsKey(key)) return _geocodeCache[key];

    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'q': '$query, Sri Lanka',
        'format': 'json',
        'limit': '1',
        'countrycodes': 'lk',
      });
      final resp = await http
          .get(
            uri,
            headers: kIsWeb
                ? null
                : const {'User-Agent': 'SoftCreationPartnerApp/1.0 (https://softcreation.lk)'},
          )
          .timeout(const Duration(seconds: 5));
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is List && decoded.isNotEmpty) {
          final first = decoded.first as Map<String, dynamic>;
          final lat = double.tryParse(first['lat']?.toString() ?? '');
          final lng = double.tryParse(first['lon']?.toString() ?? '');
          if (lat != null && lng != null) {
            final res = (lat: lat, lng: lng, label: query);
            _geocodeCache[key] = res;
            return res;
          }
        }
      }
    } catch (_) {}
    _geocodeCache[key] = null;
    return null;
  }

  Future<void> _resolveRouteStops() async {
    if (mounted) {
      setState(() => _resolving = true);
    }

    // _milestones is newest-first; reverse so route progresses origin -> latest
    final chronological = widget.milestones.reversed.toList();
    final rawPoints = <({
      CityPakMilestone milestone,
      ({double lat, double lng, String label}) coord,
    })>[];

    for (final m in chronological) {
      final candidate = '${m.location} ${m.subtitle} ${m.title}';
      var coord = _lookupLocalPlace(m.location.isNotEmpty ? m.location : candidate);
      coord ??= _lookupLocalPlace(candidate);
      if (coord == null) {
        final q = _extractCandidateQuery(m);
        if (q.isNotEmpty &&
            !RegExp(r'^(scan|checkpoint|shipment|system|courier|unknown|n/?a)',
                    caseSensitive: false)
                .hasMatch(q)) {
          coord = await _geocodeNominatim(q);
        }
      }
      if (coord != null) {
        rawPoints.add((milestone: m, coord: coord));
      }
    }

    // Merge consecutive checkpoints at the same coordinate so pins stay clean,
    // keeping the latest status/timestamp at that stop.
    final compact = <_RouteStop>[];
    for (int i = 0; i < rawPoints.length; i++) {
      final item = rawPoints[i];
      final sameAsPrev = compact.isNotEmpty &&
          (compact.last.lat - item.coord.lat).abs() < 0.002 &&
          (compact.last.lng - item.coord.lng).abs() < 0.002;
      if (sameAsPrev) {
        final prev = compact.removeLast();
        compact.add(_RouteStop(
          stepNumber: prev.stepNumber,
          placeName: prev.placeName,
          statusTitle: item.milestone.title,
          timestamp: item.milestone.timestamp,
          lat: item.coord.lat,
          lng: item.coord.lng,
          isFirst: prev.isFirst,
          isLatest: i == rawPoints.length - 1,
        ));
      } else {
        compact.add(_RouteStop(
          stepNumber: compact.length + 1,
          placeName: item.coord.label,
          statusTitle: item.milestone.title,
          timestamp: item.milestone.timestamp,
          lat: item.coord.lat,
          lng: item.coord.lng,
          isFirst: compact.isEmpty,
          isLatest: i == rawPoints.length - 1,
        ));
      }
    }

    if (compact.isNotEmpty) {
      compact[compact.length - 1] = _RouteStop(
        stepNumber: compact.last.stepNumber,
        placeName: compact.last.placeName,
        statusTitle: compact.last.statusTitle,
        timestamp: compact.last.timestamp,
        lat: compact.last.lat,
        lng: compact.last.lng,
        isFirst: compact.length == 1,
        isLatest: true,
      );
    } else if ((widget.deliveryAddress ?? '').trim().isNotEmpty) {
      final addr = widget.deliveryAddress!.trim();
      var dest = _lookupLocalPlace(addr);
      dest ??= await _geocodeNominatim(addr);
      if (dest != null) {
        compact.add(_RouteStop(
          stepNumber: 1,
          placeName: dest.label,
          statusTitle: 'Delivery Destination (Awaiting Scan)',
          timestamp: addr,
          lat: dest.lat,
          lng: dest.lng,
          isFirst: true,
          isLatest: true,
          isDestination: true,
        ));
      }
    }

    if (!mounted) return;
    setState(() {
      _stops = compact;
      _resolving = false;
      _selectedStopIndex = compact.isNotEmpty ? compact.length - 1 : null;
    });
    _fitBounds();
  }

  void _fitBounds() {
    if (_stops.isEmpty) {
      setState(() {
        _centerLat = 7.65;
        _centerLng = 80.55;
        _zoom = 7;
      });
      return;
    }
    if (_stops.length == 1) {
      setState(() {
        _centerLat = _stops.first.lat;
        _centerLng = _stops.first.lng;
        _zoom = 11;
      });
      return;
    }
    double minLat = _stops.first.lat, maxLat = _stops.first.lat;
    double minLng = _stops.first.lng, maxLng = _stops.first.lng;
    for (final s in _stops) {
      if (s.lat < minLat) minLat = s.lat;
      if (s.lat > maxLat) maxLat = s.lat;
      if (s.lng < minLng) minLng = s.lng;
      if (s.lng > maxLng) maxLng = s.lng;
    }
    final latSpan = (maxLat - minLat).abs();
    final lngSpan = (maxLng - minLng).abs();
    final span = math.max(latSpan, lngSpan);
    int z = 12;
    if (span > 3.2) {
      z = 7;
    } else if (span > 1.6) {
      z = 8;
    } else if (span > 0.75) {
      z = 9;
    } else if (span > 0.35) {
      z = 10;
    } else if (span > 0.14) {
      z = 11;
    }
    setState(() {
      _centerLat = (minLat + maxLat) / 2.0;
      _centerLng = (minLng + maxLng) / 2.0;
      _zoom = z;
    });
  }

  double _worldSize(int zoom) => 256.0 * math.pow(2.0, zoom);

  double _lngToWorldX(double lng, double worldSize) => ((lng + 180.0) / 360.0) * worldSize;

  double _latToWorldY(double lat, double worldSize) {
    final clamped = lat.clamp(-85.0511, 85.0511);
    final sinLat = math.sin(clamped * math.pi / 180.0);
    final y = 0.5 - math.log((1.0 + sinLat) / (1.0 - sinLat)) / (4.0 * math.pi);
    return y * worldSize;
  }

  void _panBy(Offset delta) {
    final ws = _worldSize(_zoom);
    final cx = _lngToWorldX(_centerLng, ws) - delta.dx;
    final cy = _latToWorldY(_centerLat, ws) - delta.dy;
    final nextLng = ((cx / ws) * 360.0 - 180.0).clamp(78.5, 82.8);
    final n = math.pi - 2.0 * math.pi * (cy / ws);
    final sinhN = 0.5 * (math.exp(n) - math.exp(-n));
    final nextLat = (180.0 / math.pi * math.atan(sinhN)).clamp(5.2, 10.4);
    setState(() {
      _centerLat = nextLat;
      _centerLng = nextLng;
    });
  }

  Widget _mapSlot(Widget child) =>
      widget.fullscreen ? Expanded(child: child) : child;

  void _openEnlargedMap() {
    showDialog<void>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: widget.isDark ? const Color(0xFF0F1A16) : const Color(0xFFF6FBF9),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: _CityPakRouteMapCard(
              milestones: widget.milestones,
              trackingNumber: widget.trackingNumber,
              deliveryAddress: widget.deliveryAddress,
              isDark: widget.isDark,
              pulseAnimation: widget.pulseAnimation,
              fullscreen: true,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openExternalRouteMap() async {
    if (_stops.isEmpty) {
      final url = Uri.parse(
        'https://www.openstreetmap.org/?mlat=7.8731&mlon=80.7718#map=8/7.8731/80.7718',
      );
      await launchUrl(url, mode: LaunchMode.externalApplication);
      return;
    }
    if (_stops.length == 1) {
      final s = _stops.first;
      final url = Uri.parse(
        'https://www.openstreetmap.org/?mlat=${s.lat.toStringAsFixed(5)}&mlon=${s.lng.toStringAsFixed(5)}#map=12/${s.lat.toStringAsFixed(5)}/${s.lng.toStringAsFixed(5)}',
      );
      await launchUrl(url, mode: LaunchMode.externalApplication);
      return;
    }
    final origin = _stops.first;
    final dest = _stops.last;
    final waypoints = _stops.length > 2
        ? _stops
            .sublist(1, _stops.length - 1)
            .map((s) => '${s.lat.toStringAsFixed(5)},${s.lng.toStringAsFixed(5)}')
            .join('|')
        : '';
    final params = <String, String>{
      'api': '1',
      'origin': '${origin.lat.toStringAsFixed(5)},${origin.lng.toStringAsFixed(5)}',
      'destination': '${dest.lat.toStringAsFixed(5)},${dest.lng.toStringAsFixed(5)}',
      'travelmode': 'driving',
    };
    if (waypoints.isNotEmpty) {
      params['waypoints'] = waypoints;
    }
    final url = Uri.https('www.google.com', '/maps/dir/', params);
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    const primaryColor = Color(0xFF079C9F);
    final selectedStop = (_selectedStopIndex != null &&
            _selectedStopIndex! >= 0 &&
            _selectedStopIndex! < _stops.length)
        ? _stops[_selectedStopIndex!]
        : null;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF14211D) : const Color(0xFFF6FBF9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF233A32) : const Color(0xFFD6ECE6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Row
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.route_rounded, size: 15, color: primaryColor),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'LIVE ORDER ROUTE MAP',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: isDark ? Colors.white : const Color(0xFF0F2F28),
                        ),
                      ),
                      Text(
                        _resolving
                            ? 'Locating courier hubs along route...'
                            : (_stops.length >= 2
                                ? '${_stops.first.placeName} -> ${_stops.last.placeName} (${_stops.length} stops)'
                                : (_stops.length == 1
                                    ? '${_stops.first.isDestination ? 'Destination' : 'Current location'}: ${_stops.first.placeName}'
                                    : 'No hub coordinates yet — drag/zoom map freely')),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: isDark ? Colors.white60 : const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_stops.isNotEmpty)
                  IconButton(
                    tooltip: 'Open in Maps app',
                    onPressed: _openExternalRouteMap,
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    color: primaryColor,
                    visualDensity: VisualDensity.compact,
                  ),
                IconButton(
                  tooltip: widget.fullscreen ? 'Close map' : 'Enlarge map',
                  onPressed: widget.fullscreen
                      ? () => Navigator.of(context).pop()
                      : _openEnlargedMap,
                  icon: Icon(
                    widget.fullscreen ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded,
                    size: 18,
                  ),
                  color: primaryColor,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),

          // Interactive Free OpenStreetMap Viewport
          _mapSlot(
            Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                height: widget.fullscreen ? null : 230,
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0E1A17) : const Color(0xFFE7F3F0),
                  border: Border.all(
                    color: isDark ? const Color(0xFF254239) : const Color(0xFFCDE5DF),
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    final height = constraints.maxHeight;
                    final ws = _worldSize(_zoom);
                    final centerWorldX = _lngToWorldX(_centerLng, ws);
                    final centerWorldY = _latToWorldY(_centerLat, ws);
                    final leftWorld = centerWorldX - width / 2.0;
                    final topWorld = centerWorldY - height / 2.0;
                    final minTx = (leftWorld / 256.0).floor();
                    final maxTx = ((leftWorld + width) / 256.0).floor();
                    final minTy = (topWorld / 256.0).floor();
                    final maxTy = ((topWorld + height) / 256.0).floor();
                    final maxTileIdx = (1 << _zoom) - 1;

                    final tileWidgets = <Widget>[];
                    for (int tx = minTx; tx <= maxTx; tx++) {
                      if (tx < 0 || tx > maxTileIdx) continue;
                      for (int ty = minTy; ty <= maxTy; ty++) {
                        if (ty < 0 || ty > maxTileIdx) continue;
                        final left = tx * 256.0 - leftWorld;
                        final top = ty * 256.0 - topWorld;
                        tileWidgets.add(
                          Positioned(
                            left: left,
                            top: top,
                            width: 256,
                            height: 256,
                            child: Image.network(
                              'https://tile.openstreetmap.org/$_zoom/$tx/$ty.png',
                              headers: kIsWeb
                                  ? null
                                  : const {
                                      'User-Agent': 'SoftCreationPartnerApp/1.0 (https://softcreation.lk)',
                                    },
                              fit: BoxFit.fill,
                              gaplessPlayback: true,
                              errorBuilder: (ctx, err, stack) => const SizedBox.shrink(),
                            ),
                          ),
                        );
                      }
                    }

                    final projectedStops = _stops.map((s) {
                      final x = _lngToWorldX(s.lng, ws) - leftWorld;
                      final y = _latToWorldY(s.lat, ws) - topWorld;
                      return Offset(x, y);
                    }).toList();

                    return GestureDetector(
                      onPanUpdate: (details) => _panBy(details.delta),
                      child: Stack(
                        children: [
                          // Offline vector grid fallback
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _MapGridPainter(isDark: isDark),
                            ),
                          ),
                          // Free OSM Tiles
                          ...tileWidgets,
                          // Dark-mode subtle tint so route line pops cleanly
                          if (isDark)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: Container(color: Colors.black.withValues(alpha: 0.16)),
                              ),
                            ),
                          // Route Polyline + Directional Arrows
                          if (projectedStops.length >= 2)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: CustomPaint(
                                  painter: _RoutePathPainter(points: projectedStops),
                                ),
                              ),
                            ),
                          // Stop Markers
                          for (int i = 0; i < _stops.length; i++)
                            Builder(builder: (ctx) {
                              final stop = _stops[i];
                              final pt = projectedStops[i];
                              final isSelected = _selectedStopIndex == i;
                              final pinColor = stop.isDestination
                                  ? const Color(0xFF7C3AED)
                                  : (stop.isLatest
                                      ? const Color(0xFF10B981)
                                      : (stop.isFirst ? const Color(0xFF2563EB) : const Color(0xFF079C9F)));
                              return Positioned(
                                left: pt.dx - 18,
                                top: pt.dy - 18,
                                child: GestureDetector(
                                  onTap: () {
                                    setState(() {
                                      _selectedStopIndex = i;
                                      _centerLat = stop.lat;
                                      _centerLng = stop.lng;
                                    });
                                  },
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AnimatedBuilder(
                                        animation: widget.pulseAnimation,
                                        builder: (ctx, child) {
                                          final scale = stop.isLatest
                                              ? (1.0 + widget.pulseAnimation.value * 0.16)
                                              : (isSelected ? 1.15 : 1.0);
                                          return Transform.scale(
                                            scale: scale,
                                            child: Container(
                                              width: 28,
                                              height: 28,
                                              decoration: BoxDecoration(
                                                color: pinColor,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: isSelected ? Colors.amberAccent : Colors.white,
                                                  width: isSelected ? 2.5 : 2,
                                                ),
                                                boxShadow: [
                                                  BoxShadow(
                                                    color: pinColor.withValues(alpha: 0.45),
                                                    blurRadius: 8,
                                                    offset: const Offset(0, 2),
                                                  ),
                                                ],
                                              ),
                                              child: Center(
                                                child: stop.isLatest
                                                    ? const Icon(Icons.local_shipping_rounded,
                                                        size: 14, color: Colors.white)
                                                    : Text(
                                                        '${stop.stepNumber}',
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 11,
                                                          fontWeight: FontWeight.w800,
                                                        ),
                                                      ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                      Container(
                                        margin: const EdgeInsets.only(top: 2),
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(alpha: 0.92),
                                          borderRadius: BorderRadius.circular(5),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(alpha: 0.12),
                                              blurRadius: 4,
                                            ),
                                          ],
                                        ),
                                        child: Text(
                                          stop.placeName,
                                          style: const TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF0F2F28),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),

                          // Zoom & Fit Controls
                          Positioned(
                            right: 8,
                            top: 8,
                            child: Column(
                              children: [
                                _mapCtrlBtn(
                                  icon: Icons.add_rounded,
                                  tooltip: 'Zoom In',
                                  isDark: isDark,
                                  onTap: () {
                                    if (_zoom < 16) setState(() => _zoom++);
                                  },
                                ),
                                const SizedBox(height: 4),
                                _mapCtrlBtn(
                                  icon: Icons.remove_rounded,
                                  tooltip: 'Zoom Out',
                                  isDark: isDark,
                                  onTap: () {
                                    if (_zoom > 6) setState(() => _zoom--);
                                  },
                                ),
                                const SizedBox(height: 4),
                                _mapCtrlBtn(
                                  icon: Icons.fit_screen_rounded,
                                  tooltip: 'Fit Route',
                                  isDark: isDark,
                                  onTap: _fitBounds,
                                ),
                              ],
                            ),
                          ),

                          // Selected Checkpoint Callout Pill
                          if (selectedStop != null)
                            Positioned(
                              left: 8,
                              right: 48,
                              bottom: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: (isDark ? const Color(0xFF10201B) : Colors.white)
                                      .withValues(alpha: 0.94),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isDark ? const Color(0xFF28473D) : const Color(0xFFCDE5DF),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      selectedStop.isLatest
                                          ? Icons.my_location_rounded
                                          : Icons.location_on_rounded,
                                      size: 15,
                                      color: selectedStop.isLatest
                                          ? const Color(0xFF10B981)
                                          : primaryColor,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            'Stop ${selectedStop.stepNumber}: ${selectedStop.placeName} • ${selectedStop.statusTitle}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: isDark ? Colors.white : const Color(0xFF0F2F28),
                                            ),
                                          ),
                                          if (selectedStop.timestamp.isNotEmpty)
                                            Text(
                                              selectedStop.timestamp,
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                color: isDark ? Colors.white60 : const Color(0xFF64748B),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),

                          // OSM Attribution Badge
                          Positioned(
                            right: 6,
                            bottom: 4,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.78),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                '© OpenStreetMap',
                                style: TextStyle(fontSize: 8.5, color: Color(0xFF334155)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            ),
          ),

          // Horizontal Scrollable Route Path Stop Chips
          if (_stops.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (int i = 0; i < _stops.length; i++) ...[
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () {
                          setState(() {
                            _selectedStopIndex = i;
                            _centerLat = _stops[i].lat;
                            _centerLng = _stops[i].lng;
                            if (_zoom < 10) _zoom = 10;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: _selectedStopIndex == i
                                ? primaryColor.withValues(alpha: 0.16)
                                : (isDark ? const Color(0xFF1A2C27) : Colors.white),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: _selectedStopIndex == i
                                  ? primaryColor
                                  : (isDark ? const Color(0xFF284139) : const Color(0xFFD5E9E3)),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  color: _stops[i].isLatest
                                      ? const Color(0xFF10B981)
                                      : (_stops[i].isFirst
                                          ? const Color(0xFF2563EB)
                                          : primaryColor),
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: Text(
                                    '${_stops[i].stepNumber}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _stops[i].placeName,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: isDark ? Colors.white : const Color(0xFF0F2F28),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (i < _stops.length - 1)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Icon(
                            Icons.arrow_forward_rounded,
                            size: 13,
                            color: isDark ? Colors.white38 : const Color(0xFF94A3B8),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            )
          else
            const SizedBox(height: 10),
        ],
      ),
    );
  }

  Widget _mapCtrlBtn({
    required IconData icon,
    required String tooltip,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return Material(
      color: (isDark ? const Color(0xFF14211D) : Colors.white).withValues(alpha: 0.92),
      borderRadius: BorderRadius.circular(8),
      elevation: 2,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            width: 28,
            height: 28,
            child: Icon(
              icon,
              size: 16,
              color: isDark ? Colors.white : const Color(0xFF0F2F28),
            ),
          ),
        ),
      ),
    );
  }
}

class _RoutePathPainter extends CustomPainter {
  final List<Offset> points;

  const _RoutePathPainter({required this.points});

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;

    final haloPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..strokeWidth = 6.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final linePaint = Paint()
      ..color = const Color(0xFF079C9F)
      ..strokeWidth = 3.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (int i = 1; i < points.length; i++) {
      path.lineTo(points[i].dx, points[i].dy);
    }

    canvas.drawPath(path, haloPaint);
    canvas.drawPath(path, linePaint);

    // Draw directional arrowheads at the midpoint of each route segment
    final arrowPaint = Paint()
      ..color = const Color(0xFF046C6E)
      ..style = PaintingStyle.fill;

    for (int i = 0; i < points.length - 1; i++) {
      final a = points[i];
      final b = points[i + 1];
      final dist = (b - a).distance;
      if (dist < 24) continue;
      final mid = Offset((a.dx + b.dx) / 2.0, (a.dy + b.dy) / 2.0);
      final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
      canvas.save();
      canvas.translate(mid.dx, mid.dy);
      canvas.rotate(angle);
      final arrow = Path()
        ..moveTo(6, 0)
        ..lineTo(-5, -4.5)
        ..lineTo(-3, 0)
        ..lineTo(-5, 4.5)
        ..close();
      canvas.drawPath(arrow, arrowPaint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _RoutePathPainter oldDelegate) {
    return oldDelegate.points != points;
  }
}

class _MapGridPainter extends CustomPainter {
  final bool isDark;
  const _MapGridPainter({required this.isDark});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = (isDark ? Colors.white : const Color(0xFF079C9F)).withValues(alpha: 0.08)
      ..strokeWidth = 1;
    const step = 32.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MapGridPainter oldDelegate) => oldDelegate.isDark != isDark;
}
