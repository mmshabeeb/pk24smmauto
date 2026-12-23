import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/api_client.dart';
import '../../core/app_popup.dart';

class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key, required this.onOpenStudio});
  final VoidCallback onOpenStudio;

  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  List<dynamic> _articles = [];
  String _statusFilter = 'pending';
  bool _loading = false;
  bool _refreshingJob = false;
  String? _jobBanner;
  Timer? _pollTimer;

  static const _tabs = ['website', 'instagram', 'facebook'];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabs.length, vsync: this);
    _loadArticles();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _pollTimer?.cancel();
    super.dispose();
  }

  List<Map<String, dynamic>> _itemsFor(String platform) {
    return _articles
        .cast<Map<String, dynamic>>()
        .where((a) => (a['source_platform']?.toString().toLowerCase() ?? 'website') == platform)
        .toList();
  }

  Future<void> _loadArticles() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.instance.getJson('/api/v1/articles?status=$_statusFilter&page=1');
      if (mounted) {
        setState(() => _articles = (res['items'] as List<dynamic>? ?? []));
      }
    } catch (e) {
      if (mounted) {
        await showAppPopup(context, title: 'Error', message: '$e', isError: true);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _triggerRefresh() async {
    setState(() {
      _refreshingJob = true;
      _jobBanner = 'Fetching latest Malayalam news from live sources...';
    });
    try {
      final res = await ApiClient.instance.postJson('/api/v1/feed/refresh');
      final jobId = res['job_id'] as String;
      _pollTimer?.cancel();
      _pollTimer = Timer.periodic(const Duration(seconds: 2), (t) async {
        try {
          final status = await ApiClient.instance.getJson('/api/v1/feed/status/$jobId');
          final st = status['status'] as String? ?? 'running';
          final processed = status['processed_items'] ?? 0;
          final total = status['total_items'] ?? 0;
          final inserted = status['inserted_articles'];
          if (!mounted) return;
          setState(() => _jobBanner = 'Fetching $st ($processed/$total sources)...');
          if (st == 'completed' || st == 'partial' || st == 'failed') {
            t.cancel();
            setState(() {
              _refreshingJob = false;
              _jobBanner = st == 'failed'
                  ? 'Refresh failed. Check Settings > Sources.'
                  : 'Updated! $processed/$total sources checked${inserted != null ? ' • $inserted new stories' : ''}.';
            });
            await _loadArticles();
          }
        } catch (_) {
          t.cancel();
          if (mounted) setState(() => _refreshingJob = false);
        }
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _refreshingJob = false;
          _jobBanner = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _approve(String id) async {
    try {
      await ApiClient.instance.postJson('/api/v1/articles/$id/approve');
      await _loadArticles();
      if (mounted) {
        await showAppPopup(
          context,
          title: 'Story Approved',
          message: 'This story has been sent to the AI Poster Studio.\n\nClick "Open Studio" to review, rewrite, and generate your poster.',
          okLabel: 'Open Studio',
          cancelLabel: 'Cancel',
          onOk: widget.onOpenStudio,
        );
      }
    } catch (e) {
      if (mounted) {
        await showAppPopup(context, title: 'Approve Failed', message: '$e', isError: true);
      }
    }
  }

  Future<void> _reject(String id) async {
    try {
      await ApiClient.instance.postJson('/api/v1/articles/$id/reject');
      await _loadArticles();
    } catch (e) {
      if (mounted) {
        await showAppPopup(context, title: 'Reject Failed', message: '$e', isError: true);
      }
    }
  }

  void _openFullDialog(Map<String, dynamic> item) {
    final thumb = (item['stored_thumb_url'] ?? item['media_url'])?.toString() ?? '';
    final status = item['status']?.toString() ?? 'pending';
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF0F172A),
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760, maxHeight: 820),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
                child: Row(
                  children: [
                    _platformBadge(item['source_platform']?.toString() ?? 'website'),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        item['source_name']?.toString() ?? 'Source',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                    IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close)),
                  ],
                ),
              ),
              const Divider(height: 1, color: Colors.white12),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (thumb.isNotEmpty)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            thumb,
                            width: double.infinity,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => _placeholderThumb(height: 220),
                          ),
                        ),
                      const SizedBox(height: 18),
                      SelectableText(
                        item['title']?.toString() ?? '',
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.45),
                      ),
                      const SizedBox(height: 14),
                      SelectableText(
                        item['body_text']?.toString() ?? '',
                        style: TextStyle(fontSize: 15, color: Colors.white.withOpacity(0.88), height: 1.7),
                      ),
                      if (item['source_url'] != null) ...[
                        const SizedBox(height: 16),
                        SelectableText(
                          'Source: ${item['source_url']}',
                          style: TextStyle(fontSize: 12, color: Colors.blueAccent.shade100),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (status == 'pending') ...[
                const Divider(height: 1, color: Colors.white12),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _reject(item['id'].toString());
                        },
                        icon: const Icon(Icons.close, size: 18),
                        label: const Text('Reject'),
                      ),
                      const SizedBox(width: 12),
                      FilledButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _approve(item['id'].toString());
                        },
                        icon: const Icon(Icons.check, size: 18),
                        label: const Text('OK (Approve)'),
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  String _formatTime(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    try {
      final dt = DateTime.parse(iso).toLocal();
      final diff = DateTime.now().difference(dt);
      if (diff.inMinutes < 1) return 'Just now';
      if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
      if (diff.inHours < 24) return '${diff.inHours}h ago';
      return '${dt.day}/${dt.month}/${dt.year}';
    } catch (_) {
      return '';
    }
  }

  Widget _platformBadge(String platform) {
    final p = platform.toLowerCase();
    IconData icon = Icons.language;
    Color color = const Color(0xFF0EA5E9);
    String label = 'WEBSITE';
    if (p == 'instagram') {
      icon = Icons.camera_alt_outlined;
      color = const Color(0xFFE1306C);
      label = 'INSTAGRAM';
    } else if (p == 'facebook') {
      icon = Icons.facebook;
      color = const Color(0xFF1877F2);
      label = 'FACEBOOK';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.18),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }

  Widget _buildTabHeader(String label, IconData icon, int count, Color color) {
    return Tab(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Text(label),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text('$count', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyPlatformState(String platform) {
    final isIg = platform == 'instagram';
    final isFb = platform == 'facebook';

    if (isIg || isFb) {
      final title = isIg ? 'Instagram Posts Not Connected Yet' : 'Facebook Page Posts Not Connected Yet';
      final color = isIg ? const Color(0xFFE1306C) : const Color(0xFF1877F2);
      final icon = isIg ? Icons.camera_alt_outlined : Icons.facebook;
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 48, color: color),
                  const SizedBox(height: 14),
                  Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  Text(
                    isIg
                        ? 'Instagram does not provide a public RSS feed and blocks automated unauthenticated scraping. '
                            'To load live Instagram posts and captions here, connect a Meta Graph API token (Business/Creator account) '
                            'in Settings on your production VPS, or add an RSS bridge URL for that profile.'
                        : 'Facebook does not provide a public RSS feed and blocks automated unauthenticated scraping. '
                            'To load live Facebook Page posts and descriptions here, connect a Meta Graph API Page access token '
                            'in Settings on your production VPS, or add an RSS bridge URL for that page.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white.withOpacity(0.75), fontSize: 13.5, height: 1.55),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Center(
      child: Text(
        'No $_statusFilter website articles yet. Tap Refresh to pull live Malayalam news.',
        style: TextStyle(color: Colors.white.withOpacity(0.6)),
      ),
    );
  }

  Widget _buildListForPlatform(String platform, bool isWide) {
    final items = _itemsFor(platform);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (items.isEmpty) return _buildEmptyPlatformState(platform);

    return RefreshIndicator(
      onRefresh: _loadArticles,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: items.length,
        itemBuilder: (context, idx) {
          final item = items[idx];
          final thumb = (item['stored_thumb_url'] ?? item['media_url'])?.toString() ?? '';
          final status = item['status']?.toString() ?? 'pending';
          final isSocial = platform == 'instagram' || platform == 'facebook';
          final timeText = _formatTime(item['published_at']?.toString());

          final imageWidget = thumb.isNotEmpty
              ? GestureDetector(
                  onTap: () => _openFullDialog(item),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      thumb,
                      width: isWide ? (isSocial ? 280 : 300) : double.infinity,
                      height: isWide ? (isSocial ? 280 : 190) : 220,
                      fit: BoxFit.cover,
                      loadingBuilder: (ctx, child, progress) {
                        if (progress == null) return child;
                        return Container(
                          width: isWide ? (isSocial ? 280 : 300) : double.infinity,
                          height: isWide ? (isSocial ? 280 : 190) : 220,
                          color: const Color(0xFF1E293B),
                          child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                        );
                      },
                      errorBuilder: (_, __, ___) => _placeholderThumb(
                        width: isWide ? (isSocial ? 280 : 300) : double.infinity,
                        height: isWide ? (isSocial ? 280 : 190) : 220,
                      ),
                    ),
                  ),
                )
              : _placeholderThumb(
                  width: isWide ? (isSocial ? 280 : 300) : double.infinity,
                  height: isWide ? (isSocial ? 280 : 190) : 220,
                );

          final textColumn = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  _platformBadge(platform),
                  Text(
                    item['source_name']?.toString() ?? 'Source',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  if (timeText.isNotEmpty)
                    Text(
                      '• $timeText',
                      style: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.55)),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              SelectableText(
                item['title']?.toString() ?? '',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.45),
              ),
              const SizedBox(height: 8),
              SelectableText(
                item['body_text']?.toString() ?? '',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.84),
                  fontSize: 14,
                  height: 1.65,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (status == 'pending') ...[
                    FilledButton.icon(
                      onPressed: () => _approve(item['id'].toString()),
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('OK (Approve)'),
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _reject(item['id'].toString()),
                      icon: const Icon(Icons.close, size: 18),
                      label: const Text('Reject'),
                    ),
                  ] else
                    Text(
                      'STATUS: ${status.toUpperCase()}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: status == 'approved' ? Colors.greenAccent : Colors.white54,
                      ),
                    ),
                  TextButton.icon(
                    onPressed: () => _openFullDialog(item),
                    icon: const Icon(Icons.open_in_full, size: 16),
                    label: const Text('Full View'),
                  ),
                ],
              ),
            ],
          );

          return Card(
            margin: const EdgeInsets.only(bottom: 16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: isWide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        imageWidget,
                        const SizedBox(width: 20),
                        Expanded(child: textColumn),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        imageWidget,
                        const SizedBox(height: 14),
                        textColumn,
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 760;
    final webCount = _itemsFor('website').length;
    final igCount = _itemsFor('instagram').length;
    final fbCount = _itemsFor('facebook').length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Live Malayalam News Feed'),
        actions: [
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _statusFilter,
              items: const [
                DropdownMenuItem(value: 'pending', child: Text('Pending')),
                DropdownMenuItem(value: 'approved', child: Text('Approved')),
                DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
                DropdownMenuItem(value: 'all', child: Text('All')),
              ],
              onChanged: (v) {
                if (v == null) return;
                setState(() => _statusFilter = v);
                _loadArticles();
              },
            ),
          ),
          const SizedBox(width: 12),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: FilledButton.icon(
              onPressed: _refreshingJob ? null : _triggerRefresh,
              icon: _refreshingJob
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.refresh, size: 18),
              label: const Text('Refresh'),
            ),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: const Color(0xFFE11D48),
          indicatorWeight: 3,
          tabs: [
            _buildTabHeader('Website', Icons.language, webCount, const Color(0xFF0EA5E9)),
            _buildTabHeader('Instagram', Icons.camera_alt_outlined, igCount, const Color(0xFFE1306C)),
            _buildTabHeader('Facebook', Icons.facebook, fbCount, const Color(0xFF1877F2)),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_jobBanner != null)
            Container(
              width: double.infinity,
              color: const Color(0xFF1E293B),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Text(_jobBanner!, style: const TextStyle(fontSize: 13)),
            ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildListForPlatform('website', isWide),
                _buildListForPlatform('instagram', isWide),
                _buildListForPlatform('facebook', isWide),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _placeholderThumb({double? width, double height = 160}) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.newspaper, color: Colors.white38, size: 40),
      );
}
