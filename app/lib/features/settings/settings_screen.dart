import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/api_client.dart';
import '../../core/app_popup.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  List<dynamic> _sources = [];
  List<dynamic> _socialAccounts = [];
  List<dynamic> _templates = [];
  String _rewriteProvider = 'pollinations';
  String _imageProvider = 'pollinations';
  String _defaultTemplateId = 'tmpl-portrait';
  bool _hasGemini = false;
  bool _hasOpenai = false;
  bool _hasAnthropic = false;
  bool _hasGroq = false;
  bool _hasOpenRouter = false;

  final _brandNameCtrl = TextEditingController();
  final _promptCtrl = TextEditingController();
  final _examplesCtrl = TextEditingController();
  final _geminiKeyCtrl = TextEditingController();
  final _openaiKeyCtrl = TextEditingController();
  final _anthropicKeyCtrl = TextEditingController();
  final _groqKeyCtrl = TextEditingController();
  final _openrouterKeyCtrl = TextEditingController();
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    try {
      final srcRes = await ApiClient.instance.getJson('/api/v1/sources');
      final brandRes = await ApiClient.instance.getJson('/api/v1/settings/brand');
      final socialRes = await ApiClient.instance.getJson('/api/v1/settings/social-accounts').catchError((_) => {'items': []});
      final brand = brandRes['brand'] as Map<String, dynamic>? ?? {};
      final examples = brand['few_shot_examples_json'];
      setState(() {
        _sources = srcRes['items'] as List<dynamic>? ?? [];
        _socialAccounts = socialRes['items'] as List<dynamic>? ?? [];
        _templates = brandRes['templates'] as List<dynamic>? ?? [];
        _brandNameCtrl.text = brand['brand_name']?.toString() ?? 'Prime Kerala 24x7';
        _promptCtrl.text = brand['rewrite_system_prompt']?.toString() ?? '';
        _rewriteProvider = brand['default_rewrite_provider']?.toString() ?? 'pollinations';
        _imageProvider = brand['default_image_provider']?.toString() ?? 'pollinations';
        _defaultTemplateId = brand['default_template_id']?.toString() ?? 'tmpl-portrait';
        _hasGemini = brand['has_gemini_key'] == true;
        _hasOpenai = brand['has_openai_key'] == true;
        _hasAnthropic = brand['has_anthropic_key'] == true;
        _hasGroq = brand['has_groq_key'] == true;
        _hasOpenRouter = brand['has_openrouter_key'] == true;
        if (examples is List && examples.isNotEmpty) {
          _examplesCtrl.text = const JsonEncoder.withIndent('  ').convert(examples);
        }
      });
    } catch (e) {
      if (mounted) await showAppPopup(context, title: 'Load Error', message: '$e', isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveBrand() async {
    List<dynamic> parsedExamples = [];
    final rawEx = _examplesCtrl.text.trim();
    if (rawEx.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawEx);
        parsedExamples = decoded is List ? decoded : [decoded];
      } catch (_) {
        parsedExamples = [
          {'style_sample': rawEx}
        ];
      }
    }

    final payload = <String, dynamic>{
      'brand_name': _brandNameCtrl.text.trim(),
      'default_rewrite_provider': _rewriteProvider,
      'default_image_provider': _imageProvider,
      'default_template_id': _defaultTemplateId,
      'rewrite_system_prompt': _promptCtrl.text.trim(),
      'few_shot_examples_json': parsedExamples,
    };
    if (_geminiKeyCtrl.text.trim().isNotEmpty) {
      payload['gemini_api_key'] = _geminiKeyCtrl.text.trim();
    }
    if (_openaiKeyCtrl.text.trim().isNotEmpty) {
      payload['openai_api_key'] = _openaiKeyCtrl.text.trim();
    }
    if (_anthropicKeyCtrl.text.trim().isNotEmpty) {
      payload['anthropic_api_key'] = _anthropicKeyCtrl.text.trim();
    }
    if (_groqKeyCtrl.text.trim().isNotEmpty) {
      payload['groq_api_key'] = _groqKeyCtrl.text.trim();
    }
    if (_openrouterKeyCtrl.text.trim().isNotEmpty) {
      payload['openrouter_api_key'] = _openrouterKeyCtrl.text.trim();
    }

    try {
      await ApiClient.instance.putJson('/api/v1/settings/brand', payload);
      _geminiKeyCtrl.clear();
      _openaiKeyCtrl.clear();
      _anthropicKeyCtrl.clear();
      _groqKeyCtrl.clear();
      _openrouterKeyCtrl.clear();
      await _loadAll();
      if (mounted) {
        await showAppPopup(
          context,
          title: 'Settings Saved',
          message: 'AI models, API keys, and template settings have been saved.',
        );
      }
    } catch (e) {
      if (mounted) await showAppPopup(context, title: 'Save Failed', message: '$e', isError: true);
    }
  }

  Future<void> _connectSocialDialog(String platform) async {
    final nameCtrl = TextEditingController(text: 'Prime Kerala 24x7');
    final idCtrl = TextEditingController();
    final tokenCtrl = TextEditingController();
    final labelMap = {
      'instagram': 'Instagram Business',
      'facebook': 'Facebook Page',
      'threads': 'Threads',
      'x': 'X (Twitter)',
    };
    final idHintMap = {
      'instagram': 'IG Business Account ID (e.g. 178414...)',
      'facebook': 'Facebook Page ID (e.g. 102938...)',
      'threads': 'Threads User ID',
      'x': 'X Account ID / Handle',
    };

    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: Text('Connect ${labelMap[platform] ?? platform}'),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Display Name', isDense: true)),
              const SizedBox(height: 10),
              TextField(controller: idCtrl, decoration: InputDecoration(labelText: idHintMap[platform] ?? 'Account ID', isDense: true)),
              const SizedBox(height: 10),
              TextField(
                controller: tokenCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Long-Lived Access Token', isDense: true),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save & Connect'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ApiClient.instance.postJson('/api/v1/settings/social-accounts', {
        'platform': platform,
        'account_name': nameCtrl.text.trim(),
        'remote_account_id': idCtrl.text.trim(),
        'access_token': tokenCtrl.text.trim(),
      });
      await _loadAll();
      if (mounted) {
        await showAppPopup(
          context,
          title: 'Account Connected',
          message: '${labelMap[platform] ?? platform} credentials saved (AES-256 encrypted). Click "Verify" to test the token live.',
        );
      }
    } catch (e) {
      if (mounted) await showAppPopup(context, title: 'Connection Failed', message: '$e', isError: true);
    }
  }

  Future<void> _verifySocial(String id, String label) async {
    try {
      final res = await ApiClient.instance.postJson('/api/v1/settings/social-accounts/$id/verify', {});
      final profile = res['profile'];
      if (mounted) {
        await showAppPopup(
          context,
          title: '$label Verified ✓',
          message: profile != null ? 'Live Meta API response:\n$profile' : (res['note']?.toString() ?? 'Token is valid!'),
        );
      }
    } catch (e) {
      if (mounted) await showAppPopup(context, title: '$label Verification Failed', message: '$e', isError: true);
    }
  }

  Future<void> _deleteSocial(String id) async {
    final ok = await showAppPopup(
      context,
      title: 'Disconnect Account?',
      message: 'Remove this social account token from PK24 Studio?',
      isError: true,
      okLabel: 'Disconnect',
    );
    if (!ok) return;
    try {
      try {
        await ApiClient.instance.deleteJson('/api/v1/settings/social-accounts/$id');
      } catch (_) {
        await ApiClient.instance.postJson('/api/v1/settings/social-accounts/$id/delete', {});
      }
      await _loadAll();
      if (mounted) {
        await showAppPopup(
          context,
          title: 'Account Disconnected',
          message: 'The social account has been removed from PK24 Studio.',
          okLabel: 'OK',
          cancelLabel: 'Close',
        );
      }
    } catch (e) {
      if (mounted) {
        await showAppPopup(
          context,
          title: 'Disconnect Failed',
          message: '$e',
          isError: true,
        );
      }
    }
  }

  Future<void> _addSourceDialog() async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final groupCtrl = TextEditingController(text: 'Malayalam News');
    String platform = 'website';
    String mode = 'rss';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          title: const Text('Add News Source'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Source Name')),
                const SizedBox(height: 10),
                TextField(controller: groupCtrl, decoration: const InputDecoration(labelText: 'Group / Outlet')),
                const SizedBox(height: 10),
                TextField(controller: urlCtrl, decoration: const InputDecoration(labelText: 'RSS / Page URL')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: platform,
                  decoration: const InputDecoration(labelText: 'Platform'),
                  items: const [
                    DropdownMenuItem(value: 'website', child: Text('Website')),
                    DropdownMenuItem(value: 'instagram', child: Text('Instagram')),
                    DropdownMenuItem(value: 'facebook', child: Text('Facebook')),
                  ],
                  onChanged: (v) => setModal(() => platform = v ?? 'website'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: mode,
                  decoration: const InputDecoration(labelText: 'Fetch Mode'),
                  items: const [
                    DropdownMenuItem(value: 'rss', child: Text('RSS Feed')),
                    DropdownMenuItem(value: 'html', child: Text('HTML OpenGraph')),
                  ],
                  onChanged: (v) => setModal(() => mode = v ?? 'rss'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add Source')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await ApiClient.instance.postJson('/api/v1/sources', {
      'name': nameCtrl.text.trim(),
      'group_name': groupCtrl.text.trim(),
      'url': urlCtrl.text.trim(),
      'platform': platform,
      'source_mode': mode,
    });
    await _loadAll();
  }

  Future<void> _toggleSource(String id, bool active) async {
    await ApiClient.instance.patchJson('/api/v1/sources/$id', {'is_active': active});
    await _loadAll();
  }

  Future<void> _deleteSource(String id) async {
    await ApiClient.instance.deleteJson('/api/v1/sources/$id');
    await _loadAll();
  }

  Widget _keyField(String label, TextEditingController ctrl, bool isConfigured) {
    return TextField(
      controller: ctrl,
      obscureText: true,
      decoration: InputDecoration(
        labelText: label,
        hintText: isConfigured ? 'Configured ✓ (leave blank to keep)' : 'Paste API key here',
        suffixIcon: Icon(
          isConfigured ? Icons.check_circle : Icons.key_outlined,
          color: isConfigured ? Colors.greenAccent : Colors.white38,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings, AI Models & Sources')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'AI Model Providers & API Keys',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Connect Gemini, OpenAI, or Anthropic keys to enable live AI Malayalam rewriting and AI background generation.',
                          style: TextStyle(fontSize: 12.5, color: Colors.white.withOpacity(0.65)),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: _rewriteProvider,
                                decoration: const InputDecoration(labelText: 'Step 1: Rewrite AI Model'),
                                items: const [
                                  DropdownMenuItem(value: 'pollinations', child: Text('Pollinations AI (Free / No Key)')),
                                  DropdownMenuItem(value: 'openrouter', child: Text('OpenRouter (:free models)')),
                                  DropdownMenuItem(value: 'groq', child: Text('Groq (Free Tier Llama 3.3)')),
                                  DropdownMenuItem(value: 'gemini', child: Text('Google Gemini 3.5 Flash Lite')),
                                  DropdownMenuItem(value: 'openai', child: Text('OpenAI GPT-4o-mini')),
                                  DropdownMenuItem(value: 'anthropic', child: Text('Anthropic Claude 3.5 Sonnet')),
                                  DropdownMenuItem(value: 'mock', child: Text('Local Rules (Offline)')),
                                ],
                                onChanged: (v) => setState(() => _rewriteProvider = v ?? 'pollinations'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: _imageProvider,
                                decoration: const InputDecoration(labelText: 'Step 2: AI Image Model'),
                                items: const [
                                  DropdownMenuItem(value: 'pollinations', child: Text('Pollinations AI (Free / No Key)')),
                                  DropdownMenuItem(value: 'gemini', child: Text('Google Imagen 3')),
                                  DropdownMenuItem(value: 'openai', child: Text('OpenAI gpt-image-1')),
                                  DropdownMenuItem(value: 'mock', child: Text('Use Original News Image')),
                                ],
                                onChanged: (v) => setState(() => _imageProvider = v ?? 'pollinations'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _keyField('Groq API Key (Free Tier)', _groqKeyCtrl, _hasGroq),
                        const SizedBox(height: 10),
                        _keyField('OpenRouter API Key (:free models)', _openrouterKeyCtrl, _hasOpenRouter),
                        const SizedBox(height: 10),
                        _keyField('Google Gemini API Key', _geminiKeyCtrl, _hasGemini),
                        const SizedBox(height: 10),
                        _keyField('OpenAI API Key', _openaiKeyCtrl, _hasOpenai),
                        const SizedBox(height: 10),
                        _keyField('Anthropic (Claude) API Key', _anthropicKeyCtrl, _hasAnthropic),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Prime Kerala 24x7 Trained Template Profile',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _brandNameCtrl,
                                decoration: const InputDecoration(labelText: 'Brand Name'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: _defaultTemplateId,
                                decoration: const InputDecoration(labelText: 'Poster Template Layout'),
                                items: _templates.isNotEmpty
                                    ? _templates
                                        .map((t) => DropdownMenuItem<String>(
                                              value: t['id'].toString(),
                                              child: Text('${t['name']}'),
                                            ))
                                        .toList()
                                    : const [
                                        DropdownMenuItem(value: 'tmpl-portrait', child: Text('PK24 Portrait (4:5)')),
                                        DropdownMenuItem(value: 'tmpl-square', child: Text('PK24 Square (1:1)')),
                                      ],
                                onChanged: (v) => setState(() => _defaultTemplateId = v ?? 'tmpl-portrait'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _promptCtrl,
                          maxLines: 4,
                          decoration: const InputDecoration(
                            labelText: 'Editorial Rewrite System Prompt (Brand Voice & Rules)',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _examplesCtrl,
                          maxLines: 5,
                          decoration: const InputDecoration(
                            labelText: 'Few-Shot Style Examples (Past PK24 Malayalam Posts)',
                            hintText: 'Paste 2-3 sample Prime Kerala 24x7 headlines & captions (plain text or JSON array)',
                          ),
                        ),
                        const SizedBox(height: 14),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton.icon(
                            onPressed: _saveBrand,
                            icon: const Icon(Icons.save_outlined, size: 18),
                            label: const Text('Save AI & Template Settings'),
                            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE11D48)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Connected Social Accounts (Publish Only — Your PK24 Accounts)',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Publishing is strictly restricted to the accounts connected below. News is fetched ONLY from active Monitored Sources.',
                          style: TextStyle(fontSize: 12.5, color: Colors.white.withOpacity(0.65)),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _connectSocialDialog('instagram'),
                              icon: const Icon(Icons.camera_alt_outlined, size: 17),
                              label: const Text('Connect Instagram'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _connectSocialDialog('facebook'),
                              icon: const Icon(Icons.facebook, size: 17),
                              label: const Text('Connect Facebook Page'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _connectSocialDialog('threads'),
                              icon: const Icon(Icons.alternate_email, size: 17),
                              label: const Text('Connect Threads'),
                            ),
                          ],
                        ),
                        if (_socialAccounts.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          ..._socialAccounts.map((raw) {
                            final acc = raw as Map<String, dynamic>;
                            final id = acc['id'].toString();
                            final platform = (acc['platform'] ?? '').toString().toUpperCase();
                            return ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                              leading: const Icon(Icons.check_circle, color: Colors.greenAccent, size: 20),
                              title: Text('$platform — ${acc['account_name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text('ID: ${acc['remote_account_id']}', style: const TextStyle(fontSize: 11.5, color: Colors.white60)),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextButton(
                                    onPressed: () => _verifySocial(id, platform),
                                    child: const Text('Verify'),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 19),
                                    onPressed: () => _deleteSocial(id),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Monitored Sources (Fetch Only)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    FilledButton.icon(
                      onPressed: _addSourceDialog,
                      icon: const Icon(Icons.add),
                      label: const Text('Add Source'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ..._sources.map((s) {
                  final src = s as Map<String, dynamic>;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: ListTile(
                      title: Text('${src['name']} (${src['platform']})'),
                      subtitle: Text('${src['source_mode']} • ${src['url']}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Switch(
                            value: src['is_active'] == true,
                            onChanged: (v) => _toggleSource(src['id'].toString(), v),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                            onPressed: () => _deleteSource(src['id'].toString()),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
    );
  }
}
