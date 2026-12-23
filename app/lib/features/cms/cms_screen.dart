import 'package:flutter/material.dart';
import '../../core/api_client.dart';
import '../../core/app_popup.dart';

/// Unified Prime Kerala 24x7 CMS Control Panel inside PK24 Studio.
/// Authenticated via the single Studio JWT login — proxies live data to primekerala24x7.com.
class CmsScreen extends StatefulWidget {
  const CmsScreen({super.key, this.onOpenStudio});
  final VoidCallback? onOpenStudio;

  @override
  State<CmsScreen> createState() => _CmsScreenState();
}

class _CmsScreenState extends State<CmsScreen> {
  String _activeTab = 'articles';
  bool _loading = true;
  bool _cmsOnline = false;
  String _cmsUrl = 'https://primekerala24x7.com';
  String? _error;

  List<Map<String, dynamic>> _articles = [];
  List<Map<String, dynamic>> _shorts = [];
  List<Map<String, dynamic>> _aiArticles = [];
  Map<String, dynamic>? _markets;

  String _search = '';
  String _categoryFilter = 'all';

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        ApiClient.instance.getJson('/api/v1/cms/health').catchError((_) => {'connected': false}),
        ApiClient.instance.getJson('/api/v1/cms/articles').catchError((_) => {'items': []}),
        ApiClient.instance.getJson('/api/v1/cms/shorts').catchError((_) => {'items': []}),
        ApiClient.instance.getJson('/api/v1/cms/markets').catchError((_) => <String, dynamic>{}),
        ApiClient.instance.getJson('/api/v1/cms/ai-reporter/articles').catchError((_) => {'items': []}),
      ]);
      if (!mounted) return;
      final health = results[0];
      _cmsOnline = health['connected'] == true;
      _cmsUrl = health['cms_url']?.toString() ?? _cmsUrl;
      _articles = ((results[1]['items'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      _shorts = ((results[2]['items'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      _markets = results[3].isNotEmpty ? Map<String, dynamic>.from(results[3]) : null;
      _aiArticles = ((results[4]['items'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (e) {
      if (mounted) _error = e.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get _filteredArticles {
    final q = _search.trim().toLowerCase();
    return _articles.where((a) {
      final cat = (a['category'] ?? '').toString().toLowerCase();
      if (_categoryFilter != 'all' && cat != _categoryFilter) return false;
      if (q.isEmpty) return true;
      final tEn = (a['titleEn'] ?? a['title_en'] ?? '').toString().toLowerCase();
      final tMl = (a['titleMl'] ?? a['title_ml'] ?? '').toString().toLowerCase();
      return tEn.contains(q) || tMl.contains(q);
    }).toList();
  }

  Future<void> _openArticleModal([Map<String, dynamic>? existing]) async {
    final saved = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ArticleEditorDialog(existing: existing),
    );
    if (saved == null) return;
    try {
      await ApiClient.instance.postJson('/api/v1/cms/articles', saved);
      await _loadAll();
      if (mounted) {
        await showAppPopup(
          context,
          title: existing == null ? 'Article Published' : 'Article Updated',
          message: 'Saved directly to Prime Kerala 24x7 CMS ($_cmsUrl).',
          okLabel: 'Done',
          cancelLabel: 'Close',
        );
      }
    } catch (e) {
      if (mounted) {
        await showAppPopup(
          context,
          title: 'Save Failed',
          message: e.toString(),
          isError: true,
        );
      }
    }
  }

  Future<void> _deleteArticle(Map<String, dynamic> article) async {
    final id = article['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final ok = await showAppPopup(
      context,
      title: 'Delete Article?',
      message: 'Remove "${article['titleEn'] ?? article['titleMl'] ?? id}" from Prime Kerala 24x7 CMS?',
      isError: true,
      okLabel: 'Delete',
      cancelLabel: 'Cancel',
    );
    if (!ok) return;
    try {
      await ApiClient.instance.deleteJson('/api/v1/cms/articles/$id');
      await _loadAll();
    } catch (e) {
      if (mounted) {
        await showAppPopup(context, title: 'Delete Failed', message: e.toString(), isError: true);
      }
    }
  }

  Future<void> _openAddShortModal() async {
    final saved = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _ShortEditorDialog(),
    );
    if (saved == null) return;
    try {
      await ApiClient.instance.postJson('/api/v1/cms/shorts', saved);
      await _loadAll();
      if (mounted) {
        await showAppPopup(
          context,
          title: 'Video Short Added',
          message: 'Published to Prime Kerala 24x7 Video Shorts.',
          okLabel: 'Done',
          cancelLabel: 'Close',
        );
      }
    } catch (e) {
      if (mounted) {
        await showAppPopup(context, title: 'Save Failed', message: e.toString(), isError: true);
      }
    }
  }

  Future<void> _deleteShort(Map<String, dynamic> s) async {
    final id = s['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final ok = await showAppPopup(
      context,
      title: 'Delete Video Short?',
      message: 'Remove "${s['titleEn'] ?? s['titleMl'] ?? id}"?',
      isError: true,
      okLabel: 'Delete',
      cancelLabel: 'Cancel',
    );
    if (!ok) return;
    try {
      await ApiClient.instance.deleteJson('/api/v1/cms/shorts/$id');
      await _loadAll();
    } catch (e) {
      if (mounted) {
        await showAppPopup(context, title: 'Delete Failed', message: e.toString(), isError: true);
      }
    }
  }

  Future<void> _triggerAiIngest() async {
    try {
      await ApiClient.instance.postJson('/api/v1/cms/ai-reporter/ingest', {});
      await _loadAll();
      if (mounted) {
        await showAppPopup(
          context,
          title: 'AI Reporter Ingest Triggered',
          message: 'The CMS AI News Reporter desk has been synced.',
          okLabel: 'OK',
          cancelLabel: 'Close',
        );
      }
    } catch (e) {
      if (mounted) {
        await showAppPopup(context, title: 'Ingest Failed', message: e.toString(), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ApiClient.instance.currentUser;
    return Scaffold(
      backgroundColor: const Color(0xFF07080A),
      body: Row(
        children: [
          // Left CMS Sidebar (matches primekerala24x7.com/supadmin)
          Container(
            width: 245,
            decoration: const BoxDecoration(
              color: Color(0xFF0D0E12),
              border: Border(right: BorderSide(color: Color(0xFF262626))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Image.asset(
                        'assets/images/pk24_official_logo.png',
                        height: 44,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Text(
                          'PRIME KERALA 24x7',
                          style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF9B131A),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: const Text(
                          'CMS CONTROL PANEL',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.0,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Color(0xFF262626)),
                const Padding(
                  padding: EdgeInsets.fromLTRB(18, 16, 14, 8),
                  child: Text(
                    'NAVIGATION MENU',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                      color: Colors.white38,
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    children: [
                      _navTile('articles', 'News Articles', Icons.description_outlined, count: _articles.length),
                      _navTile('ai-reporter', 'AI News Reporter', Icons.smart_toy_outlined, tag: 'AI', tagColor: const Color(0xFFA855F7)),
                      _navTile('live', 'Live Stream Studio', Icons.sensors, tag: 'LIVE', tagColor: const Color(0xFFEF4444)),
                      _navTile('ticker', 'Breaking Tickers', Icons.bolt_outlined),
                      _navTile('markets', 'Market Rates & Gold', Icons.monetization_on_outlined),
                      _navTile('users', 'Editorial Team', Icons.group_outlined),
                      _navTile('shorts', 'Video Shorts', Icons.video_library_outlined, count: _shorts.length),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: const BoxDecoration(
                    color: Color(0xFF0A0B0D),
                    border: Border(top: BorderSide(color: Color(0xFF262626))),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _cmsOnline ? const Color(0xFF22C55E) : const Color(0xFFEF4444),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _cmsOnline ? 'CMS Connected' : 'CMS Offline / Checking',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white70),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        user?['email']?.toString() ?? 'Unified Studio Login',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 10, color: Colors.white38),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Right Main Content Area
          Expanded(
            child: Column(
              children: [
                // Top Header Bar
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                  decoration: const BoxDecoration(
                    color: Color(0xFF0D0E12),
                    border: Border(bottom: BorderSide(color: Color(0xFF262626))),
                  ),
                  child: Row(
                    children: [
                      Text(
                        _tabTitle(),
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white10,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          _cmsUrl,
                          style: const TextStyle(fontSize: 10.5, color: Colors.white60),
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Refresh CMS Data',
                        onPressed: _loadAll,
                        icon: const Icon(Icons.refresh, size: 20),
                      ),
                      if (widget.onOpenStudio != null) ...[
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          onPressed: widget.onOpenStudio,
                          icon: const Icon(Icons.auto_awesome, size: 16),
                          label: const Text('Open Poster Studio', style: TextStyle(fontSize: 12)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white24),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // Content Body
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator(color: Color(0xFFE11D48)))
                      : SingleChildScrollView(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_error != null)
                                Container(
                                  margin: const EdgeInsets.only(bottom: 14),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.red.withOpacity(0.15),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: Colors.redAccent.withOpacity(0.4)),
                                  ),
                                  child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12.5)),
                                ),
                              // Summary stat cards
                              Row(
                                children: [
                                  _statCard('TOTAL ARTICLES', '${_articles.length}', Icons.description_outlined, const Color(0xFFEF4444)),
                                  const SizedBox(width: 12),
                                  _statCard('AI REPORTER DESK', _aiArticles.isNotEmpty ? '${_aiArticles.length}' : 'READY', Icons.smart_toy_outlined, const Color(0xFFA855F7)),
                                  const SizedBox(width: 12),
                                  _statCard('VIDEO SHORTS', '${_shorts.length}', Icons.video_library_outlined, const Color(0xFF38BDF8)),
                                  const SizedBox(width: 12),
                                  _statCard('CMS BACKEND', _cmsOnline ? 'ONLINE' : 'OFFLINE', Icons.cloud_done_outlined, _cmsOnline ? const Color(0xFF22C55E) : const Color(0xFFF59E0B)),
                                ],
                              ),
                              const SizedBox(height: 18),
                              // Main panel
                              Container(
                                padding: const EdgeInsets.all(18),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0D0E12),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFF262626)),
                                ),
                                child: _buildActivePanel(),
                              ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _tabTitle() {
    switch (_activeTab) {
      case 'articles':
        return 'News Articles';
      case 'ai-reporter':
        return 'AI News Reporter';
      case 'live':
        return 'Live Stream Studio';
      case 'ticker':
        return 'Breaking Tickers';
      case 'markets':
        return 'Market Rates & Gold';
      case 'users':
        return 'Editorial Team';
      case 'shorts':
        return 'Video Shorts';
      default:
        return 'CMS Control Panel';
    }
  }

  Widget _navTile(String id, String label, IconData icon, {int? count, String? tag, Color? tagColor}) {
    final active = _activeTab == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: active ? const Color(0xFF14161C) : Colors.transparent,
        child: InkWell(
          onTap: () => setState(() => _activeTab = id),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: active ? const Color(0xFF9B131A) : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            child: Row(
              children: [
                Icon(icon, size: 17, color: active ? const Color(0xFFEF4444) : (tagColor ?? Colors.white54)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? Colors.white : Colors.white70,
                    ),
                  ),
                ),
                if (tag != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: (tagColor ?? Colors.red).withOpacity(0.16),
                      border: Border.all(color: (tagColor ?? Colors.red).withOpacity(0.45)),
                    ),
                    child: Text(
                      tag,
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: tagColor ?? Colors.red),
                    ),
                  ),
                if (count != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    color: active ? const Color(0xFF9B131A) : const Color(0xFF262626),
                    child: Text(
                      '$count',
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statCard(String label, String value, IconData icon, Color accent) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF0D0E12),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF262626)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white54)),
                  const SizedBox(height: 4),
                  Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.white)),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: accent.withOpacity(0.14),
                border: Border.all(color: accent.withOpacity(0.35)),
              ),
              child: Icon(icon, size: 19, color: accent),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActivePanel() {
    switch (_activeTab) {
      case 'articles':
        return _buildArticlesPanel();
      case 'shorts':
        return _buildShortsPanel();
      case 'markets':
        return _buildMarketsPanel();
      case 'ai-reporter':
        return _buildAiReporterPanel();
      case 'live':
        return _buildBackendSyncNote(
          title: 'Live Stream Studio',
          icon: Icons.sensors,
          message:
              'Your current primekerala24x7.com Express backend stores Live Stream config in browser state rather than a REST endpoint. '
              'To sync Live Stream controls directly inside this unified panel, we can add GET/POST /api/stream to your pk247-app server.',
        );
      case 'ticker':
        return _buildBackendSyncNote(
          title: 'Breaking Tickers',
          icon: Icons.bolt_outlined,
          message:
              'Your current primekerala24x7.com Express backend does not yet expose /api/tickers REST endpoints. '
              'Adding GET/POST/DELETE /api/tickers to pk247-app will let you manage live breaking tickers directly here under one login.',
        );
      case 'users':
      default:
        return _buildBackendSyncNote(
          title: 'Editorial Team',
          icon: Icons.group_outlined,
          message:
              'All CMS management here already shares your single PK24 Studio JWT login. '
              'If you want to create/manage editorial users across both Studio & Website CMS from one table, we can expose /api/users with JWT auth on pk247-app.',
        );
    }
  }

  Widget _buildArticlesPanel() {
    final items = _filteredArticles;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                onChanged: (v) => setState(() => _search = v),
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search, size: 18),
                  hintText: 'Search news by title...',
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 170,
              child: DropdownButtonFormField<String>(
                value: _categoryFilter,
                isDense: true,
                decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10)),
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('All Categories')),
                  DropdownMenuItem(value: 'kerala', child: Text('Kerala')),
                  DropdownMenuItem(value: 'national', child: Text('National')),
                  DropdownMenuItem(value: 'world', child: Text('World')),
                  DropdownMenuItem(value: 'business', child: Text('Business')),
                  DropdownMenuItem(value: 'tech', child: Text('Tech')),
                  DropdownMenuItem(value: 'sports', child: Text('Sports')),
                  DropdownMenuItem(value: 'entertainment', child: Text('Entertainment')),
                ],
                onChanged: (v) => setState(() => _categoryFilter = v ?? 'all'),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed: () => _openArticleModal(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('PUBLISH NEW ARTICLE', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE11D48),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: Text('No articles found.', style: TextStyle(color: Colors.white54))),
          )
        else
          ...items.map((a) {
            final img = a['imageUrl']?.toString() ?? a['image_url']?.toString() ?? '';
            final titleEn = a['titleEn']?.toString() ?? a['title_en']?.toString() ?? '';
            final titleMl = a['titleMl']?.toString() ?? a['title_ml']?.toString() ?? '';
            final cat = (a['category']?.toString() ?? 'kerala').toUpperCase();
            final district = a['district']?.toString() ?? '';
            final author = a['author']?.toString() ?? 'PK24 Desk';
            final published = a['publishedAt']?.toString() ?? '';
            final isHero = a['isHero'] == true;
            final isBreaking = a['isBreaking'] == true;
            final isTrending = a['isTrending'] == true;

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF111319),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: Colors.white10),
              ),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox(
                      width: 84,
                      height: 54,
                      child: img.isNotEmpty
                          ? Image.network(img, fit: BoxFit.cover, errorBuilder: (_, __, ___) => _imgFallback())
                          : _imgFallback(),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    flex: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titleEn.isNotEmpty ? titleEn : titleMl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                        ),
                        if (titleMl.isNotEmpty && titleEn.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            titleMl,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: Colors.white60),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 140,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          color: const Color(0xFF9B131A).withOpacity(0.35),
                          child: Text(cat, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFFFDA4AF))),
                        ),
                        if (district.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(district, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.white54)),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        if (isHero) _badge('★ HERO LEAD', const Color(0xFFEAB308)),
                        if (isBreaking) _badge('BREAKING', const Color(0xFFEF4444)),
                        if (isTrending) _badge('TRENDING', const Color(0xFF10B981)),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(published, maxLines: 1, style: const TextStyle(fontSize: 11, color: Colors.white70)),
                        Text('By $author', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Colors.white38)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit article',
                    icon: const Icon(Icons.edit_outlined, size: 18, color: Colors.white70),
                    onPressed: () => _openArticleModal(a),
                  ),
                  IconButton(
                    tooltip: 'Delete article',
                    icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
                    onPressed: () => _deleteArticle(a),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildShortsPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text('Video Shorts Library', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const Spacer(),
            FilledButton.icon(
              onPressed: _openAddShortModal,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('ADD VIDEO SHORT', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_shorts.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 30),
            child: Center(child: Text('No Video Shorts yet.', style: TextStyle(color: Colors.white54))),
          )
        else
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: _shorts.map((s) {
              final thumb = s['videoThumbnail']?.toString() ?? '';
              return SizedBox(
                width: 240,
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF111319),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.white10),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 130,
                        width: double.infinity,
                        child: thumb.isNotEmpty
                            ? Image.network(thumb, fit: BoxFit.cover, errorBuilder: (_, __, ___) => _imgFallback())
                            : _imgFallback(),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s['titleEn']?.toString() ?? s['titleMl']?.toString() ?? 'Video Short',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${s['channel'] ?? 'PK24'} • ${s['views'] ?? '0'}',
                                    style: const TextStyle(fontSize: 10.5, color: Colors.white54),
                                  ),
                                ),
                                IconButton(
                                  constraints: const BoxConstraints.tightFor(width: 28, height: 28),
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(Icons.delete_outline, size: 16, color: Colors.redAccent),
                                  onPressed: () => _deleteShort(s),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
      ],
    );
  }

  Widget _buildMarketsPanel() {
    if (_markets == null || _markets!.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 30),
        child: Center(child: Text('Live market data unavailable from CMS backend.', style: TextStyle(color: Colors.white54))),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Live Market Rates & Gold (from primekerala24x7.com)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        SelectableText(
          _markets.toString(),
          style: const TextStyle(fontSize: 12, color: Colors.white70, fontFamily: 'monospace'),
        ),
      ],
    );
  }

  Widget _buildAiReporterPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text('AI News Reporter Desk', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const Spacer(),
            FilledButton.icon(
              onPressed: _triggerAiIngest,
              icon: const Icon(Icons.sync, size: 17),
              label: const Text('Run AI Ingest', style: TextStyle(fontSize: 12)),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF9333EA)),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_aiArticles.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: Text('No AI Reporter items queued yet. Click "Run AI Ingest" to sync.', style: TextStyle(color: Colors.white54))),
          )
        else
          ..._aiArticles.map((a) => ListTile(
                dense: true,
                title: Text(a['titleEn']?.toString() ?? a['title']?.toString() ?? 'Report'),
                subtitle: Text(a['status']?.toString() ?? '', style: const TextStyle(fontSize: 11, color: Colors.white54)),
              )),
      ],
    );
  }

  Widget _buildBackendSyncNote({required String title, required IconData icon, required String message}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 12),
      child: Column(
        children: [
          Icon(icon, size: 42, color: const Color(0xFFE11D48)),
          const SizedBox(height: 12),
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Colors.white60, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: color.withOpacity(0.18),
          border: Border.all(color: color.withOpacity(0.55)),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(text, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: color)),
      );

  Widget _imgFallback() => Container(
        color: Colors.white10,
        alignment: Alignment.center,
        child: const Icon(Icons.newspaper, size: 22, color: Colors.white38),
      );
}

class _ArticleEditorDialog extends StatefulWidget {
  const _ArticleEditorDialog({this.existing});
  final Map<String, dynamic>? existing;

  @override
  State<_ArticleEditorDialog> createState() => _ArticleEditorDialogState();
}

class _ArticleEditorDialogState extends State<_ArticleEditorDialog> {
  late final TextEditingController _titleEn;
  late final TextEditingController _titleMl;
  late final TextEditingController _summaryEn;
  late final TextEditingController _summaryMl;
  late final TextEditingController _contentMl;
  late final TextEditingController _district;
  late final TextEditingController _author;
  late final TextEditingController _imageUrl;
  String _category = 'kerala';
  bool _isHero = false;
  bool _isBreaking = false;
  bool _isTrending = false;

  @override
  void initState() {
    super.initState();
    final a = widget.existing;
    _titleEn = TextEditingController(text: a?['titleEn']?.toString() ?? '');
    _titleMl = TextEditingController(text: a?['titleMl']?.toString() ?? '');
    _summaryEn = TextEditingController(text: a?['summaryEn']?.toString() ?? '');
    _summaryMl = TextEditingController(text: a?['summaryMl']?.toString() ?? '');
    _contentMl = TextEditingController(text: a?['contentMl']?.toString() ?? '');
    _district = TextEditingController(text: a?['district']?.toString() ?? 'Kochi / Ernakulam');
    _author = TextEditingController(text: a?['author']?.toString() ?? 'PK24 Desk');
    _imageUrl = TextEditingController(text: a?['imageUrl']?.toString() ?? '');
    _category = (a?['category']?.toString() ?? 'kerala').toLowerCase();
    _isHero = a?['isHero'] == true;
    _isBreaking = a?['isBreaking'] == true;
    _isTrending = a?['isTrending'] == true;
  }

  @override
  void dispose() {
    _titleEn.dispose();
    _titleMl.dispose();
    _summaryEn.dispose();
    _summaryMl.dispose();
    _contentMl.dispose();
    _district.dispose();
    _author.dispose();
    _imageUrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF0D0E12),
      title: Row(
        children: [
          Expanded(
            child: Text(widget.existing == null ? 'Publish New Article' : 'Edit Article', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          ),
          IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        ],
      ),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: _titleEn, decoration: const InputDecoration(labelText: 'Headline (English)', isDense: true)),
              const SizedBox(height: 10),
              TextField(controller: _titleMl, decoration: const InputDecoration(labelText: 'Headline (Malayalam)', isDense: true)),
              const SizedBox(height: 10),
              TextField(controller: _summaryEn, maxLines: 2, decoration: const InputDecoration(labelText: 'Summary (English)', isDense: true)),
              const SizedBox(height: 10),
              TextField(controller: _summaryMl, maxLines: 2, decoration: const InputDecoration(labelText: 'Summary (Malayalam)', isDense: true)),
              const SizedBox(height: 10),
              TextField(controller: _contentMl, maxLines: 4, decoration: const InputDecoration(labelText: 'Full Content (Malayalam)', isDense: true)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _category,
                      isDense: true,
                      decoration: const InputDecoration(labelText: 'Category'),
                      items: const [
                        DropdownMenuItem(value: 'kerala', child: Text('Kerala')),
                        DropdownMenuItem(value: 'national', child: Text('National')),
                        DropdownMenuItem(value: 'world', child: Text('World')),
                        DropdownMenuItem(value: 'business', child: Text('Business')),
                        DropdownMenuItem(value: 'tech', child: Text('Tech')),
                        DropdownMenuItem(value: 'sports', child: Text('Sports')),
                        DropdownMenuItem(value: 'entertainment', child: Text('Entertainment')),
                      ],
                      onChanged: (v) => setState(() => _category = v ?? 'kerala'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: _district, decoration: const InputDecoration(labelText: 'District', isDense: true))),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: TextField(controller: _author, decoration: const InputDecoration(labelText: 'Author', isDense: true))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: _imageUrl, decoration: const InputDecoration(labelText: 'Image URL', isDense: true))),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                children: [
                  FilterChip(label: const Text('HERO LEAD'), selected: _isHero, onSelected: (v) => setState(() => _isHero = v)),
                  FilterChip(label: const Text('BREAKING'), selected: _isBreaking, onSelected: (v) => setState(() => _isBreaking = v)),
                  FilterChip(label: const Text('TRENDING'), selected: _isTrending, onSelected: (v) => setState(() => _isTrending = v)),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
          onPressed: () {
            final payload = Map<String, dynamic>.from(widget.existing ?? {});
            payload['id'] ??= 'art-${DateTime.now().millisecondsSinceEpoch}';
            payload['titleEn'] = _titleEn.text.trim();
            payload['titleMl'] = _titleMl.text.trim();
            payload['summaryEn'] = _summaryEn.text.trim();
            payload['summaryMl'] = _summaryMl.text.trim();
            payload['contentMl'] = _contentMl.text.trim();
            payload['category'] = _category;
            payload['district'] = _district.text.trim();
            payload['author'] = _author.text.trim();
            payload['imageUrl'] = _imageUrl.text.trim();
            payload['isHero'] = _isHero;
            payload['isBreaking'] = _isBreaking;
            payload['isTrending'] = _isTrending;
            payload['publishedAt'] ??= 'Just now';
            Navigator.pop(context, payload);
          },
          child: Text(widget.existing == null ? 'Publish' : 'Save Changes'),
        ),
      ],
    );
  }
}

class _ShortEditorDialog extends StatefulWidget {
  const _ShortEditorDialog();

  @override
  State<_ShortEditorDialog> createState() => _ShortEditorDialogState();
}

class _ShortEditorDialogState extends State<_ShortEditorDialog> {
  final _titleEn = TextEditingController();
  final _titleMl = TextEditingController();
  final _videoUrl = TextEditingController();
  final _thumbUrl = TextEditingController();
  final _channel = TextEditingController(text: 'Prime Kerala 24x7');
  final _category = TextEditingController(text: 'Kerala News');

  @override
  void dispose() {
    _titleEn.dispose();
    _titleMl.dispose();
    _videoUrl.dispose();
    _thumbUrl.dispose();
    _channel.dispose();
    _category.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF0D0E12),
      title: Row(
        children: [
          const Expanded(child: Text('Add Video Short', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
          IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _titleEn, decoration: const InputDecoration(labelText: 'Title (English)', isDense: true)),
            const SizedBox(height: 10),
            TextField(controller: _titleMl, decoration: const InputDecoration(labelText: 'Title (Malayalam)', isDense: true)),
            const SizedBox(height: 10),
            TextField(controller: _videoUrl, decoration: const InputDecoration(labelText: 'Video URL (MP4 / YouTube)', isDense: true)),
            const SizedBox(height: 10),
            TextField(controller: _thumbUrl, decoration: const InputDecoration(labelText: 'Thumbnail Image URL', isDense: true)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: TextField(controller: _channel, decoration: const InputDecoration(labelText: 'Channel', isDense: true))),
                const SizedBox(width: 10),
                Expanded(child: TextField(controller: _category, decoration: const InputDecoration(labelText: 'Category', isDense: true))),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
          onPressed: () => Navigator.pop(context, {
            'id': 'v-${DateTime.now().millisecondsSinceEpoch}',
            'titleEn': _titleEn.text.trim(),
            'titleMl': _titleMl.text.trim(),
            'videoUrl': _videoUrl.text.trim(),
            'videoThumbnail': _thumbUrl.text.trim(),
            'channel': _channel.text.trim(),
            'category': _category.text.trim(),
            'duration': '01:00',
            'views': '0',
          }),
          child: const Text('Publish Short'),
        ),
      ],
    );
  }
}
