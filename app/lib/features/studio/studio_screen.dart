import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/api_client.dart';
import '../../core/app_popup.dart';
import '../../core/download_helper.dart';
import 'poster_editor_dialog.dart';

class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key});

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  List<dynamic> _posts = [];
  Map<String, dynamic>? _selected;
  List<dynamic> _publishLogs = [];
  bool _loading = false;
  bool _rewriting = false;
  bool _rendering = false;
  String _rewriteProvider = 'auto_free';
  String _imageSource = 'original'; // 'original' | 'auto_free' | 'pollinations' | 'gemini' | 'openai'
  String _designMode = 'preset'; // 'preset' | 'claude_preset' | 'ai_fresh'
  final Map<String, int> _rewriteAttempts = {};
  final Map<String, int> _posterAttempts = {};
  bool _publishToWebsite = true;
  bool _publishToSocial = true;
  bool _publishing = false;

  final _badgeCtrl = TextEditingController();
  final _headlineCtrl = TextEditingController();
  final _subCtrl = TextEditingController();
  final _detailedCtrl = TextEditingController();
  final _captionCtrl = TextEditingController();
  final _xCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadPosts();
  }

  Future<void> _loadPosts() async {
    setState(() => _loading = true);
    try {
      final res = await ApiClient.instance.getJson('/api/v1/posts?limit=30');
      final items = (res['items'] as List<dynamic>? ?? []);
      setState(() {
        _posts = items;
        if (_selected == null && items.isNotEmpty) {
          _selectPost(items.first as Map<String, dynamic>);
        } else if (_selected != null) {
          final match = items.cast<Map<String, dynamic>>().where((p) => p['id'] == _selected!['id']);
          if (match.isNotEmpty) _selectPost(match.first);
        }
      });
    } catch (e) {
      if (mounted) await showAppPopup(context, title: 'Error', message: '$e', isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _selectPost(Map<String, dynamic> post) async {
    setState(() {
      _selected = post;
      _badgeCtrl.text = post['category_badge']?.toString() ?? 'പ്രധാന വാർത്ത';
      _headlineCtrl.text = post['poster_headline']?.toString() ?? '';
      _subCtrl.text = post['poster_subheadline']?.toString() ?? '';
      _detailedCtrl.text = post['detailed_description']?.toString() ?? '';
      _captionCtrl.text = post['social_caption']?.toString() ?? '';
      _xCtrl.text = post['x_post_text']?.toString() ?? '';
    });
    try {
      final logRes = await ApiClient.instance.getJson('/api/v1/posts/${post['id']}/publish-status');
      if (mounted) setState(() => _publishLogs = (logRes['items'] as List<dynamic>? ?? []));
    } catch (_) {}
  }

  String _ordinal(int n) {
    if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
    switch (n % 10) {
      case 1:
        return '${n}st';
      case 2:
        return '${n}nd';
      case 3:
        return '${n}rd';
      default:
        return '${n}th';
    }
  }

  Future<bool> _confirmRetryIfNeeded(String actionName, int nextTry) async {
    if (nextTry < 3) return true;
    final ord = _ordinal(nextTry);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: Colors.amber, size: 26),
            const SizedBox(width: 10),
            Text('Warning: $ord Try'),
          ],
        ),
        content: Text(
          'This is your $ord try to $actionName for this story.\n\n'
          'Processing again will call the selected AI API fresh and may use additional free quota or paid credits.\n\n'
          'Do you want to continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD97706)),
            child: Text('Proceed ($ord Try)'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _showLiveStatusPopup({
    required String title,
    required String postId,
    required Map<String, dynamic> initialResponse,
    required String doneLabel,
  }) async {
    String status = initialResponse['status']?.toString() ?? 'queued';
    String detail = 'Starting $title...';
    String? errorMsg = initialResponse['error_message']?.toString();
    bool finished = status == 'ready' || status == 'published' || status == 'failed';
    Map<String, dynamic> latestPost = initialResponse;
    Timer? timer;

    String statusText(String st) {
      switch (st) {
        case 'queued':
        case 'generating':
          return 'Queued in background worker...';
        case 'rewriting':
          return 'Rewriting Malayalam news for Prime Kerala 24x7...';
        case 'imaging':
          return 'Generating visual / preparing news photo...';
        case 'rendering':
          return 'Rendering 1080×1350 PK24 poster...';
        case 'ready':
        case 'published':
          return '$doneLabel ✓';
        case 'failed':
          return 'Failed';
        default:
          return 'Processing ($st)...';
      }
    }

    detail = statusText(status);

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setPopup) {
          if (!finished && timer == null) {
            int ticks = 0;
            timer = Timer.periodic(const Duration(milliseconds: 1500), (t) async {
              ticks++;
              try {
                final fresh = await ApiClient.instance.getJson('/api/v1/posts/$postId');
                final st = fresh['status']?.toString() ?? status;
                latestPost = fresh;
                status = st;
                errorMsg = fresh['error_message']?.toString();
                detail = statusText(st);

                if (st == 'ready' || st == 'published' || st == 'failed' || ticks >= 40) {
                  finished = true;
                  t.cancel();
                  if (ticks >= 40 && st != 'ready' && st != 'published' && st != 'failed') {
                    status = 'failed';
                    errorMsg = 'Timed out waiting for worker response.';
                  }
                }
                if (ctx.mounted) setPopup(() {});
              } catch (e) {
                finished = true;
                status = 'failed';
                errorMsg = e.toString().replaceFirst('Exception: ', '');
                t.cancel();
                if (ctx.mounted) setPopup(() {});
              }
            });
          }

          final isOk = status == 'ready' || status == 'published';
          final isFail = status == 'failed';

          return AlertDialog(
            backgroundColor: const Color(0xFF0F172A),
            title: Row(
              children: [
                if (!finished)
                  const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                else
                  Icon(
                    isOk ? Icons.check_circle : Icons.error_outline,
                    color: isOk ? Colors.greenAccent : Colors.redAccent,
                    size: 26,
                  ),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: const TextStyle(fontSize: 17))),
              ],
            ),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    detail,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: isFail ? Colors.redAccent : (isOk ? Colors.greenAccent : Colors.white),
                    ),
                  ),
                  if (!finished) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                  ],
                  if (isFail && errorMsg != null && errorMsg!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.redAccent.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.redAccent.withOpacity(0.4)),
                      ),
                      child: SelectableText(
                        errorMsg!,
                        style: const TextStyle(fontSize: 12.5, color: Colors.redAccent),
                      ),
                    ),
                  ],
                  if (isOk && latestPost['poster_headline'] != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.green.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.greenAccent.withOpacity(0.4)),
                      ),
                      child: Text(
                        latestPost['poster_headline'].toString(),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              if (finished)
                FilledButton(
                  onPressed: () {
                    timer?.cancel();
                    Navigator.pop(ctx);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: isOk ? const Color(0xFF16A34A) : const Color(0xFFE11D48),
                  ),
                  child: const Text('Done'),
                ),
            ],
          );
        },
      ),
    );
    timer?.cancel();
    if (mounted) {
      await _selectPost(latestPost);
      await _loadPosts();
    }
  }

  /// Step 1: Rewrite copy specifically for Prime Kerala 24x7 News with NO original reference
  Future<void> _step1Rewrite() async {
    if (_selected == null) return;
    final postId = _selected!['id'].toString();
    final nextTry = (_rewriteAttempts[postId] ?? 0) + 1;
    if (!await _confirmRetryIfNeeded('rewrite the news', nextTry)) return;

    setState(() {
      _rewriting = true;
      _rewriteAttempts[postId] = nextTry;
    });
    try {
      final res = await ApiClient.instance.postJson('/api/v1/posts/$postId/rewrite', {
        'ai_provider': _rewriteProvider,
        'attempt': nextTry,
        'nonce': DateTime.now().millisecondsSinceEpoch,
      });
      if (mounted) {
        await _showLiveStatusPopup(
          title: 'Step 1: Rewriting (${_ordinal(nextTry)} Try)',
          postId: postId,
          initialResponse: res,
          doneLabel: 'Rewritten content ready!',
        );
      }
    } catch (e) {
      if (mounted) {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.error_outline, color: Colors.redAccent),
                SizedBox(width: 10),
                Text('Rewrite Failed'),
              ],
            ),
            content: SelectableText(e.toString().replaceFirst('Exception: ', '')),
            actions: [
              FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _rewriting = false);
    }
  }

  Future<void> _openLayerEditor() async {
    if (_selected == null) return;
    final post = _selected!;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PosterEditorDialog(
        post: post,
        kicker: _badgeCtrl.text.trim(),
        headline: _headlineCtrl.text.trim(),
        subheadline: _subCtrl.text.trim(),
        heroImageUrl: post['hero_layer_url']?.toString() ?? post['bg_image_url']?.toString(),
        onSaveAndRender: (layoutJson, textOverrides) async {
          final postId = post['id'].toString();
          final badge = (textOverrides['category_badge'] ?? '').trim();
          final headline = (textOverrides['poster_headline'] ?? '').trim();
          final sub = (textOverrides['poster_subheadline'] ?? '').trim();
          if (badge.isNotEmpty) _badgeCtrl.text = badge;
          if (headline.isNotEmpty) _headlineCtrl.text = headline;
          _subCtrl.text = sub;

          await ApiClient.instance.patchJson('/api/v1/posts/$postId', {
            'layout_json': layoutJson,
            'category_badge': _badgeCtrl.text.trim(),
            'poster_headline': _headlineCtrl.text.trim(),
            'poster_subheadline': _subCtrl.text.trim(),
          });
          final res = await ApiClient.instance.postJson('/api/v1/posts/$postId/regenerate', {
            'mode': 'render',
            'image_source': _imageSource,
            'design_mode': 'preset',
          });
          if (mounted) {
            await _showLiveStatusPopup(
              title: 'Rendering Custom Poster Layout',
              postId: postId,
              initialResponse: res,
              doneLabel: 'Custom poster layout rendered!',
            );
          }
        },
      ),
    );
  }

  Future<void> _downloadPosterDialog() async {
    final url = _selected?['final_poster_url']?.toString();
    if (url == null || url.isEmpty) return;

    const presets = [
      {'label': '1080 × 1350 px (4:5) — Instagram Portrait', 'w': 1080, 'h': 1350},
      {'label': '1080 × 1080 px (1:1) — Square Post', 'w': 1080, 'h': 1080},
      {'label': '1200 × 630 px — Facebook / Link Preview', 'w': 1200, 'h': 630},
      {'label': '1600 × 900 px — HD Wide / X Banner', 'w': 1600, 'h': 900},
      {'label': '1280 × 720 px (16:9) — YouTube / Video', 'w': 1280, 'h': 720},
    ];

    int selectedIdx = 0;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          backgroundColor: const Color(0xFF0F172A),
          title: const Row(
            children: [
              Icon(Icons.download_outlined, color: Color(0xFFE11D48)),
              SizedBox(width: 10),
              Text('Download Poster', style: TextStyle(fontSize: 17)),
            ],
          ),
          content: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Select size & aspect ratio:', style: TextStyle(fontSize: 13, color: Colors.white70)),
                const SizedBox(height: 10),
                ...List.generate(presets.length, (i) {
                  final p = presets[i];
                  return RadioListTile<int>(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: i,
                    groupValue: selectedIdx,
                    title: Text(p['label'] as String, style: const TextStyle(fontSize: 13.5)),
                    onChanged: (v) => setModal(() => selectedIdx = v ?? 0),
                  );
                }),
                const SizedBox(height: 6),
                Text(
                  'Choose format below to download immediately:',
                  style: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.6)),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('Cancel'),
            ),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(ctx, {
                'format': 'jpg',
                'w': presets[selectedIdx]['w'],
                'h': presets[selectedIdx]['h'],
              }),
              icon: const Icon(Icons.image_outlined, size: 16),
              label: const Text('JPG'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, {
                'format': 'png',
                'w': presets[selectedIdx]['w'],
                'h': presets[selectedIdx]['h'],
              }),
              icon: const Icon(Icons.high_quality_outlined, size: 16),
              label: const Text('PNG'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;

    try {
      final idShort = _selected!['id'].toString().split('-').first;
      await downloadPoster(
        url,
        'pk24-poster-$idShort',
        format: result['format'] as String,
        targetWidth: result['w'] as int,
        targetHeight: result['h'] as int,
      );
    } catch (e) {
      if (mounted) {
        await showAppPopup(context, title: 'Download Failed', message: '$e', isError: true);
      }
    }
  }

  /// Step 2: Regenerate 1080x1350 branded PK24 poster using original news image or AI image + regenerated text
  Future<void> _step2RegeneratePoster() async {
    if (_selected == null) return;
    final postId = _selected!['id'].toString();
    final nextTry = (_posterAttempts[postId] ?? 0) + 1;
    if (!await _confirmRetryIfNeeded('regenerate the poster', nextTry)) return;

    setState(() {
      _rendering = true;
      _posterAttempts[postId] = nextTry;
    });
    try {
      final res = await ApiClient.instance.postJson('/api/v1/posts/$postId/regenerate', {
        'mode': 'render',
        'image_source': _imageSource,
        'design_mode': _designMode,
        'attempt': nextTry,
        'nonce': DateTime.now().millisecondsSinceEpoch,
        'category_badge': _badgeCtrl.text.trim(),
        'poster_headline': _headlineCtrl.text.trim(),
        'poster_subheadline': _subCtrl.text.trim(),
        'social_caption': _captionCtrl.text.trim(),
        'x_post_text': _xCtrl.text.trim(),
      });
      if (mounted) {
        await _showLiveStatusPopup(
          title: 'Step 2: Regenerating Poster (${_ordinal(nextTry)} Try)',
          postId: postId,
          initialResponse: res,
          doneLabel: 'Poster regenerated!',
        );
      }
    } catch (e) {
      if (mounted) {
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.error_outline, color: Colors.redAccent),
                SizedBox(width: 10),
                Text('Poster Render Failed'),
              ],
            ),
            content: SelectableText(e.toString().replaceFirst('Exception: ', '')),
            actions: [
              FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _rendering = false);
    }
  }

  Future<void> _saveCopy() async {
    if (_selected == null) return;
    await ApiClient.instance.patchJson('/api/v1/posts/${_selected!['id']}', {
      'category_badge': _badgeCtrl.text.trim(),
      'poster_headline': _headlineCtrl.text.trim(),
      'poster_subheadline': _subCtrl.text.trim(),
      'detailed_description': _detailedCtrl.text.trim(),
      'social_caption': _captionCtrl.text.trim(),
      'x_post_text': _xCtrl.text.trim(),
    });
    if (mounted) {
      await showAppPopup(context, title: 'Draft Saved', message: 'All text changes have been saved to the database.');
    }
    await _loadPosts();
  }

  String _mapCategoryToCms(String badge) {
    final b = badge.trim().toLowerCase();
    if (b.contains('സിനിമ') || b.contains('ചലച്ചിത്ര') || b.contains('വിനോദ') || b.contains('ent')) {
      return 'entertainment';
    }
    if (b.contains('സ്പോർട്സ്') || b.contains('കായിക') || b.contains('sport') || b.contains('ക്രിക്കറ്റ്') || b.contains('ഫുട്ബോൾ')) {
      return 'sports';
    }
    if (b.contains('ബിസിനസ്') || b.contains('വ്യാപാര') || b.contains('സാമ്പത്തിക') || b.contains('bus')) {
      return 'business';
    }
    if (b.contains('ടെക്') || b.contains('സാങ്കേതിക') || b.contains('ശാസ്ത്ര') || b.contains('tech')) {
      return 'tech';
    }
    if (b.contains('ദേശീയ') || b.contains('ഇന്ത്യ') || b.contains('nation')) {
      return 'national';
    }
    if (b.contains('ലോക') || b.contains('വിദേശ') || b.contains('അന്താരാഷ്ട്ര') || b.contains('world')) {
      return 'world';
    }
    return 'kerala';
  }

  String _resolvePublicMediaUrl(String? raw) {
    final u = (raw ?? '').trim();
    if (u.isEmpty) return '';
    if (u.startsWith('http://') || u.startsWith('https://')) return u;
    final base = ApiClient.instance.baseUrl.replaceAll(RegExp(r'/+$'), '');
    if (u.startsWith('/')) return '$base$u';
    return '$base/$u';
  }

  Future<void> _openPublishDialog() async {
    if (_selected == null) return;
    if (!_publishToWebsite && !_publishToSocial) {
      await showAppPopup(
        context,
        title: 'Select Destination',
        message: 'Tick "Website" and/or "Social Media" before clicking Publish.',
        isError: true,
      );
      return;
    }

    // Load connected accounts so Studio ONLY offers publishing to connected accounts
    final connectedPlatforms = <String>{};
    try {
      final socialRes = await ApiClient.instance.getJson('/api/v1/settings/social-accounts');
      for (final raw in (socialRes['items'] as List? ?? [])) {
        if (raw is Map && raw['is_active'] == true) {
          connectedPlatforms.add(raw['platform'].toString().toLowerCase());
        }
      }
    } catch (_) {}

    final selectedPlatforms = <String>{...connectedPlatforms.intersection({'instagram', 'facebook', 'x', 'threads'})};
    bool sendWeb = _publishToWebsite;
    bool sendSocial = _publishToSocial && connectedPlatforms.isNotEmpty;

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          backgroundColor: const Color(0xFF0F172A),
          title: const Text('Confirm Publish Destinations'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CheckboxListTile(
                  value: sendWeb,
                  activeColor: const Color(0xFFE11D48),
                  title: const Text('Website (primekerala24x7.com)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                  subtitle: Text(
                    'Auto-posts headline, description, category (${_mapCategoryToCms(_badgeCtrl.text).toUpperCase()}) & image to CMS.',
                    style: const TextStyle(fontSize: 11.5, color: Colors.white60),
                  ),
                  onChanged: (v) => setModalState(() => sendWeb = v == true),
                ),
                const Divider(height: 14, color: Colors.white12),
                CheckboxListTile(
                  value: sendSocial,
                  activeColor: const Color(0xFFE11D48),
                  title: const Text('Social Media (Connected Accounts Only)', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                  subtitle: Text(
                    connectedPlatforms.isEmpty
                        ? 'No social accounts connected yet. Connect Instagram, Facebook or Threads in Settings.'
                        : 'Only your connected accounts can be published to:',
                    style: const TextStyle(fontSize: 11.5, color: Colors.white60),
                  ),
                  onChanged: connectedPlatforms.isEmpty ? null : (v) => setModalState(() => sendSocial = v == true),
                ),
                if (sendSocial && connectedPlatforms.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: ['instagram', 'facebook', 'x', 'threads'].map((p) {
                        final isConnected = connectedPlatforms.contains(p);
                        final on = selectedPlatforms.contains(p);
                        return FilterChip(
                          label: Text(
                            isConnected ? p.toUpperCase() : '${p.toUpperCase()} (Not Connected)',
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: on,
                          selectedColor: const Color(0xFFE11D48),
                          onSelected: !isConnected
                              ? null
                              : (v) => setModalState(() {
                                    if (v) {
                                      selectedPlatforms.add(p);
                                    } else {
                                      selectedPlatforms.remove(p);
                                    }
                                  }),
                        );
                      }).toList(),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
              onPressed: (!sendWeb && (!sendSocial || selectedPlatforms.isEmpty))
                  ? null
                  : () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.send, size: 16),
              label: const Text('Publish Now'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;

    setState(() => _publishing = true);
    final results = <String>[];
    final errors = <String>[];
    try {
      // Save latest inline edits first so DB matches published content
      await ApiClient.instance.patchJson('/api/v1/posts/${_selected!['id']}', {
        'category_badge': _badgeCtrl.text.trim(),
        'poster_headline': _headlineCtrl.text.trim(),
        'poster_subheadline': _subCtrl.text.trim(),
        'detailed_description': _detailedCtrl.text.trim(),
        'social_caption': _captionCtrl.text.trim(),
        'x_post_text': _xCtrl.text.trim(),
      });

      if (sendWeb) {
        try {
          final badge = _badgeCtrl.text.trim();
          final cat = _mapCategoryToCms(badge);
          final headlineMl = _headlineCtrl.text.trim();
          final subMl = _subCtrl.text.trim();
          final fullMl = _detailedCtrl.text.trim().isNotEmpty ? _detailedCtrl.text.trim() : _captionCtrl.text.trim();
          final imgUrl = _resolvePublicMediaUrl(
            _selected!['final_poster_url']?.toString() ??
                _selected!['hero_layer_url']?.toString() ??
                _selected!['bg_image_url']?.toString(),
          );
          final isBreaking = badge.toLowerCase().contains('breaking') || badge.contains('ബ്രേക്കിംഗ്');
          await ApiClient.instance.postJson('/api/v1/cms/articles', {
            'id': 'studio-${_selected!['id']}',
            'titleEn': headlineMl,
            'titleMl': headlineMl,
            'summaryEn': subMl,
            'summaryMl': subMl,
            'contentEn': fullMl,
            'contentMl': fullMl,
            'category': cat,
            'district': 'Kerala',
            'author': 'PK24 Desk',
            'imageUrl': imgUrl,
            'isHero': false,
            'isBreaking': isBreaking,
            'isTrending': true,
            'publishedAt': 'Just now',
          });
          results.add('Website CMS (primekerala24x7.com) • Category: ${cat.toUpperCase()}');
        } catch (e) {
          errors.add('Website CMS failed: $e');
        }
      }

      if (sendSocial && selectedPlatforms.isNotEmpty) {
        try {
          await ApiClient.instance.postJson('/api/v1/posts/${_selected!['id']}/publish', {
            'platforms': selectedPlatforms.toList(),
          });
          results.add('Social Media queued: ${selectedPlatforms.map((p) => p.toUpperCase()).join(', ')}');
        } catch (e) {
          errors.add('Social Media failed: $e');
        }
      }

      if (mounted) {
        await showAppPopup(
          context,
          title: errors.isEmpty ? 'Published Successfully' : 'Publish Completed with Warnings',
          message: [
            if (results.isNotEmpty) ...results.map((r) => '✓ $r'),
            if (errors.isNotEmpty) ...errors.map((e) => '✗ $e'),
          ].join('\n'),
          isError: errors.isNotEmpty && results.isEmpty,
          okLabel: 'OK',
          cancelLabel: 'Close',
        );
      }
      await _selectPost(_selected!);
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Poster Studio — Prime Kerala 24x7'),
        actions: [
          IconButton(onPressed: _loadPosts, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _posts.isEmpty
              ? const Center(child: Text('No generated posts yet. Approve a story in the Feed tab.'))
              : Row(
                  children: [
                    SizedBox(
                      width: 280,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(12),
                        itemCount: _posts.length,
                        itemBuilder: (ctx, i) {
                          final p = _posts[i] as Map<String, dynamic>;
                          final isSel = _selected?['id'] == p['id'];
                          return Card(
                            color: isSel ? const Color(0xFF1E293B) : null,
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              title: Text(
                                p['poster_headline']?.toString() ?? p['original_title']?.toString() ?? 'Untitled',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                '${p['status']} • v${p['version'] ?? 1}',
                                style: const TextStyle(fontSize: 11),
                              ),
                              onTap: () => _selectPost(p),
                            ),
                          );
                        },
                      ),
                    ),
                    const VerticalDivider(width: 1, color: Colors.white12),
                    Expanded(
                      child: _selected == null
                          ? const Center(child: Text('Select a post'))
                          : SingleChildScrollView(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Prominent 2-step workflow banner
                                  Card(
                                    color: const Color(0xFF0F1B35),
                                    margin: const EdgeInsets.only(bottom: 20),
                                    child: Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Wrap(
                                        spacing: 12,
                                        runSpacing: 12,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          SizedBox(
                                            width: 225,
                                            child: DropdownButtonFormField<String>(
                                              value: _rewriteProvider,
                                              isDense: true,
                                              decoration: const InputDecoration(
                                                labelText: 'Rewrite API',
                                                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                              ),
                                              items: const [
                                                DropdownMenuItem(value: 'auto_free', child: Text('Auto (Best Free API)')),
                                                DropdownMenuItem(value: 'pollinations', child: Text('Pollinations (Free)')),
                                                DropdownMenuItem(value: 'groq', child: Text('Groq (Free Key)')),
                                                DropdownMenuItem(value: 'openrouter', child: Text('OpenRouter (:free)')),
                                                DropdownMenuItem(value: 'gemini', child: Text('Gemini 3.5 Flash Lite')),
                                                DropdownMenuItem(value: 'openai', child: Text('OpenAI GPT-4o (Paid)')),
                                                DropdownMenuItem(value: 'anthropic', child: Text('Claude Sonnet (Paid)')),
                                              ],
                                              onChanged: (v) => setState(() => _rewriteProvider = v ?? 'auto_free'),
                                            ),
                                          ),
                                          FilledButton.icon(
                                            onPressed: _rewriting ? null : _step1Rewrite,
                                            icon: _rewriting
                                                ? const SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child: CircularProgressIndicator(strokeWidth: 2),
                                                  )
                                                : const Icon(Icons.auto_fix_high, size: 18),
                                            label: Text(
                                              (_rewriteAttempts[_selected!['id'].toString()] ?? 0) > 0
                                                  ? 'Step 1: Rewrite (${_rewriteAttempts[_selected!['id'].toString()]})'
                                                  : 'Step 1: Rewrite',
                                            ),
                                            style: FilledButton.styleFrom(
                                              backgroundColor: const Color(0xFF2563EB),
                                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                                            ),
                                          ),
                                          const Icon(Icons.arrow_forward, color: Colors.white38, size: 18),
                                          SizedBox(
                                            width: 225,
                                            child: DropdownButtonFormField<String>(
                                              value: _imageSource,
                                              isDense: true,
                                              decoration: const InputDecoration(
                                                labelText: 'Poster Image API',
                                                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                              ),
                                              items: const [
                                                DropdownMenuItem(value: 'original', child: Text('Original News Photo')),
                                                DropdownMenuItem(value: 'auto_free', child: Text('AI: Auto (Best Free)')),
                                                DropdownMenuItem(value: 'pollinations', child: Text('AI: Pollinations (Free)')),
                                                DropdownMenuItem(value: 'gemini', child: Text('AI: Gemini Imagen (Paid)')),
                                                DropdownMenuItem(value: 'openai', child: Text('AI: OpenAI Image (Paid)')),
                                              ],
                                              onChanged: (v) => setState(() => _imageSource = v ?? 'original'),
                                            ),
                                          ),
                                          SizedBox(
                                            width: 240,
                                            child: DropdownButtonFormField<String>(
                                              value: _designMode,
                                              isDense: true,
                                              decoration: const InputDecoration(
                                                labelText: 'Poster Design Mode',
                                                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                              ),
                                              items: const [
                                                DropdownMenuItem(value: 'preset', child: Text('Preset Template (PK24)')),
                                                DropdownMenuItem(value: 'claude_preset', child: Text('Claude Design (Keep Preset)')),
                                                DropdownMenuItem(value: 'ai_fresh', child: Text('AI Fresh Design (Creative)')),
                                              ],
                                              onChanged: (v) => setState(() => _designMode = v ?? 'preset'),
                                            ),
                                          ),
                                          FilledButton.icon(
                                            onPressed: _rendering ? null : _step2RegeneratePoster,
                                            icon: _rendering
                                                ? const SizedBox(
                                                    width: 16,
                                                    height: 16,
                                                    child: CircularProgressIndicator(strokeWidth: 2),
                                                  )
                                                : const Icon(Icons.image_outlined, size: 18),
                                            label: Text(
                                              (_posterAttempts[_selected!['id'].toString()] ?? 0) > 0
                                                  ? 'Step 2: Regenerate Poster (${_posterAttempts[_selected!['id'].toString()]})'
                                                  : 'Step 2: Regenerate Poster',
                                            ),
                                            style: FilledButton.styleFrom(
                                              backgroundColor: const Color(0xFF16A34A),
                                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                                            ),
                                          ),
                                          // Destination checkboxes directly before Publish button
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF0B132B),
                                              borderRadius: BorderRadius.circular(10),
                                              border: Border.all(color: Colors.white12),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                InkWell(
                                                  onTap: () => setState(() => _publishToWebsite = !_publishToWebsite),
                                                  child: Row(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Checkbox(
                                                        value: _publishToWebsite,
                                                        activeColor: const Color(0xFFE11D48),
                                                        visualDensity: VisualDensity.compact,
                                                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                        onChanged: (v) => setState(() => _publishToWebsite = v == true),
                                                      ),
                                                      const Text('Website', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                                                    ],
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                InkWell(
                                                  onTap: () => setState(() => _publishToSocial = !_publishToSocial),
                                                  child: Row(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Checkbox(
                                                        value: _publishToSocial,
                                                        activeColor: const Color(0xFFE11D48),
                                                        visualDensity: VisualDensity.compact,
                                                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                        onChanged: (v) => setState(() => _publishToSocial = v == true),
                                                      ),
                                                      const Text('Social Media', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          FilledButton.icon(
                                            onPressed: (_selected!['final_poster_url'] != null &&
                                                    !_publishing &&
                                                    (_publishToWebsite || _publishToSocial))
                                                ? _openPublishDialog
                                                : null,
                                            icon: _publishing
                                                ? const SizedBox(
                                                    width: 15,
                                                    height: 15,
                                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                                  )
                                                : const Icon(Icons.send, size: 16),
                                            label: Text(_publishing ? 'Publishing...' : 'Publish'),
                                            style: FilledButton.styleFrom(
                                              backgroundColor: const Color(0xFFE11D48),
                                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  Wrap(
                                    spacing: 24,
                                    runSpacing: 24,
                                    crossAxisAlignment: WrapCrossAlignment.start,
                                    children: [
                                      SizedBox(
                                        width: 380,
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.stretch,
                                          children: [
                                            AspectRatio(
                                              aspectRatio: 4 / 5,
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF111B33),
                                                  borderRadius: BorderRadius.circular(14),
                                                  border: Border.all(color: Colors.white12),
                                                ),
                                                clipBehavior: Clip.antiAlias,
                                                child: _rendering
                                                    ? const Center(
                                                        child: Column(
                                                          mainAxisSize: MainAxisSize.min,
                                                          children: [
                                                            CircularProgressIndicator(),
                                                            SizedBox(height: 12),
                                                            Text('Rendering 1080×1350 PK24 poster...'),
                                                          ],
                                                        ),
                                                      )
                                                    : _selected!['final_poster_url'] != null
                                                        ? Image.network(
                                                            _selected!['final_poster_url'].toString(),
                                                            fit: BoxFit.cover,
                                                            errorBuilder: (_, __, ___) => const Center(
                                                              child: Text('Poster preview unavailable'),
                                                            ),
                                                          )
                                                        : Center(
                                                            child: Text(
                                                              'Status: ${_selected!['status']}',
                                                              style: const TextStyle(color: Colors.white60),
                                                            ),
                                                          ),
                                              ),
                                            ),
                                            const SizedBox(height: 10),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: OutlinedButton.icon(
                                                    onPressed: _selected != null ? _openLayerEditor : null,
                                                    icon: const Icon(Icons.edit_outlined, size: 16),
                                                    label: const Text('Edit Layers', style: TextStyle(fontSize: 13)),
                                                    style: OutlinedButton.styleFrom(
                                                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: FilledButton.icon(
                                                    onPressed: _selected?['final_poster_url'] != null
                                                        ? _downloadPosterDialog
                                                        : null,
                                                    icon: const Icon(Icons.download_outlined, size: 16),
                                                    label: const Text('Download', style: TextStyle(fontSize: 13)),
                                                    style: FilledButton.styleFrom(
                                                      backgroundColor: const Color(0xFF2563EB),
                                                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              'Uses original news photo + regenerated text + Prime Kerala 24x7 branding (no original source reference).',
                                              style: TextStyle(fontSize: 11.5, color: Colors.white.withOpacity(0.55)),
                                            ),
                                          ],
                                        ),
                                      ),
                                      SizedBox(
                                        width: 480,
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.stretch,
                                          children: [
                                            TextField(
                                              controller: _badgeCtrl,
                                              decoration: const InputDecoration(labelText: 'Category Badge (Top Right)'),
                                            ),
                                            const SizedBox(height: 12),
                                            TextField(
                                              controller: _headlineCtrl,
                                              decoration: const InputDecoration(labelText: 'Poster Headline (Malayalam)'),
                                              maxLines: 3,
                                            ),
                                            const SizedBox(height: 12),
                                            TextField(
                                              controller: _subCtrl,
                                              decoration: const InputDecoration(labelText: 'Poster Subheadline'),
                                              maxLines: 2,
                                            ),
                                            const SizedBox(height: 12),
                                            TextField(
                                              controller: _detailedCtrl,
                                              decoration: const InputDecoration(
                                                labelText: 'Detailed News Description (Malayalam — Social Media & Web)',
                                                hintText: 'Full 2-4 paragraph original report used when posting to Facebook, Instagram & Threads',
                                              ),
                                              maxLines: 7,
                                            ),
                                            const SizedBox(height: 12),
                                            TextField(
                                              controller: _captionCtrl,
                                              decoration: const InputDecoration(
                                                labelText: 'Short Social Caption (Instagram / FB / Threads)',
                                              ),
                                              maxLines: 4,
                                            ),
                                            const SizedBox(height: 12),
                                            TextField(
                                              controller: _xCtrl,
                                              decoration: const InputDecoration(labelText: 'X (x.com) Text'),
                                              maxLines: 3,
                                            ),
                                            const SizedBox(height: 12),
                                            Align(
                                              alignment: Alignment.centerRight,
                                              child: OutlinedButton.icon(
                                                onPressed: _saveCopy,
                                                icon: const Icon(Icons.save_outlined, size: 18),
                                                label: const Text('Save Draft'),
                                              ),
                                            ),
                                            if (_publishLogs.isNotEmpty) ...[
                                              const SizedBox(height: 20),
                                              const Text('Publish Logs', style: TextStyle(fontWeight: FontWeight.bold)),
                                              const SizedBox(height: 8),
                                              ..._publishLogs.map((l) => ListTile(
                                                    dense: true,
                                                    contentPadding: EdgeInsets.zero,
                                                    title: Text('${l['platform']} — ${l['status']}'.toUpperCase()),
                                                    subtitle: Text(
                                                      l['remote_url']?.toString() ??
                                                          l['error_message']?.toString() ??
                                                          '',
                                                    ),
                                                  )),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ],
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
