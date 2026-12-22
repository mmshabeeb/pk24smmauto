import 'package:flutter/material.dart';

/// Represents a single draggable, resizable layer on the 1080x1350 PK24 poster canvas.
class PosterLayer {
  PosterLayer({
    required this.id,
    required this.label,
    required this.x,
    required this.y,
    required this.scale,
    this.visible = true,
    this.fontSize,
    this.maxWidth,
    this.opacity = 1.0,
    this.removeBg = true,
    this.blendTop = false,
    this.blendBottom = false,
  });

  final String id;
  final String label;
  double x; // logical px on 1080x1350 canvas
  double y; // logical px on 1080x1350 canvas
  double scale; // 0.3 .. 2.5
  bool visible;
  double? fontSize;
  double? maxWidth;
  double opacity; // 0.1 .. 1.0
  bool removeBg;
  bool blendTop;
  bool blendBottom;

  Map<String, dynamic> toJson() => {
        'x': x.round(),
        'y': y.round(),
        'scale': double.parse(scale.toStringAsFixed(3)),
        'visible': visible,
        'opacity': double.parse(opacity.toStringAsFixed(2)),
        if (fontSize != null) 'font_size': fontSize!.round(),
        if (maxWidth != null) 'max_width': maxWidth!.round(),
        if (id == 'hero') 'remove_bg': removeBg,
        if (id == 'hero') 'blend_top': blendTop,
        if (id == 'hero') 'blend_bottom': blendBottom,
      };

  static PosterLayer fromDefaults(
    String id,
    String label,
    double dx,
    double dy,
    double dScale,
    Map<String, dynamic>? saved, {
    double? dFontSize,
    double? dMaxWidth,
    bool dRemoveBg = true,
    bool dBlendTop = false,
    bool dBlendBottom = false,
  }) {
    final s = saved?[id] is Map ? Map<String, dynamic>.from(saved![id] as Map) : null;
    return PosterLayer(
      id: id,
      label: label,
      x: (s?['x'] as num?)?.toDouble() ?? dx,
      y: (s?['y'] as num?)?.toDouble() ?? dy,
      scale: (s?['scale'] as num?)?.toDouble() ?? dScale,
      visible: s?['visible'] == null ? true : s!['visible'] == true,
      fontSize: (s?['font_size'] as num?)?.toDouble() ?? dFontSize,
      maxWidth: (s?['max_width'] as num?)?.toDouble() ?? dMaxWidth,
      opacity: (s?['opacity'] as num?)?.toDouble() ?? 1.0,
      removeBg: s?['remove_bg'] == null ? dRemoveBg : s!['remove_bg'] == true,
      blendTop: s?['blend_top'] == true || (s?['blend_top'] == null && dBlendTop),
      blendBottom: s?['blend_bottom'] == true || (s?['blend_bottom'] == null && dBlendBottom),
    );
  }
}

class PosterEditorDialog extends StatefulWidget {
  const PosterEditorDialog({
    super.key,
    required this.post,
    required this.kicker,
    required this.headline,
    required this.subheadline,
    this.heroImageUrl,
    required this.onSaveAndRender,
  });

  final Map<String, dynamic> post;
  final String kicker;
  final String headline;
  final String subheadline;
  final String? heroImageUrl;
  final Future<void> Function(Map<String, dynamic> layoutJson) onSaveAndRender;

  @override
  State<PosterEditorDialog> createState() => _PosterEditorDialogState();
}

class _PosterEditorDialogState extends State<PosterEditorDialog> {
  static const double _canvasW = 1080;
  static const double _canvasH = 1350;

  late List<PosterLayer> _layers;
  String _selectedId = 'headline';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _initLayers(widget.post['layout_json'] is Map ? Map<String, dynamic>.from(widget.post['layout_json'] as Map) : null);
  }

  void _initLayers(Map<String, dynamic>? saved) {
    _layers = [
      PosterLayer.fromDefaults('hero', 'Hero Image / Cutout', 0, 620, 1.0, saved, dMaxWidth: 1080, dRemoveBg: true, dBlendTop: false, dBlendBottom: false),
      PosterLayer.fromDefaults('logo', 'PRIME KERALA 24x7 Logo', 52, 40, 1.0, saved),
      PosterLayer.fromDefaults('date', 'Date & Domain', 790, 52, 1.0, saved),
      PosterLayer.fromDefaults('kicker', 'Category Kicker', 60, 205, 1.0, saved, dFontSize: 36),
      PosterLayer.fromDefaults('headline', 'Headline (Malayalam)', 60, 270, 1.0, saved, dFontSize: 64, dMaxWidth: 940),
      PosterLayer.fromDefaults('attrib', 'Attribution Line', 60, 620, 1.0, saved, dFontSize: 32),
      PosterLayer.fromDefaults('subcard', 'Subheadline Box', 60, 700, 1.0, saved, dFontSize: 28, dMaxWidth: 540),
    ];
  }

  PosterLayer get _selected => _layers.firstWhere((l) => l.id == _selectedId, orElse: () => _layers.first);

  Map<String, dynamic> _exportLayout() => {for (final l in _layers) l.id: l.toJson()};

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.onSaveAndRender(_exportLayout());
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildLayerContent(PosterLayer layer) {
    switch (layer.id) {
      case 'logo':
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      color: const Color(0xFFDC141C),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      child: const Text(
                        'PRIME',
                        style: TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: 2),
                      ),
                    ),
                    Container(
                      color: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                      child: const Text(
                        'KERALA',
                        style: TextStyle(color: Colors.black, fontSize: 32, fontWeight: FontWeight.w900, letterSpacing: 1),
                      ),
                    ),
                  ],
                ),
                Container(
                  color: Colors.black,
                  width: 38,
                  height: 98,
                  alignment: Alignment.center,
                  child: const RotatedBox(
                    quarterTurns: 3,
                    child: Text('24×7', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            const Text(
              'NEWS | BUSINESS | ENTERTAINMENT',
              style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.8),
            ),
          ],
        );
      case 'date':
        return const Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('22 | DEC 2026', style: TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900)),
            SizedBox(height: 6),
            Text('primekerala24x7.com', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
          ],
        );
      case 'kicker':
        return Text(
          widget.kicker.isNotEmpty ? widget.kicker : 'പ്രധാന വാർത്ത',
          style: TextStyle(color: const Color(0xFFEFE5E5), fontSize: layer.fontSize ?? 36, fontWeight: FontWeight.w700),
        );
      case 'headline':
        final words = widget.headline.trim().split(RegExp(r'\s+'));
        final split = words.length >= 4 ? words.length - 2 : (words.length > 1 ? words.length - 1 : words.length);
        return SizedBox(
          width: layer.maxWidth ?? 940,
          child: RichText(
            text: TextSpan(
              style: TextStyle(fontSize: layer.fontSize ?? 64, fontWeight: FontWeight.w900, height: 1.2),
              children: [
                TextSpan(text: '${words.take(split).join(' ')} ', style: const TextStyle(color: Colors.white)),
                TextSpan(text: words.skip(split).join(' '), style: const TextStyle(color: Color(0xFFF04848))),
              ],
            ),
          ),
        );
      case 'attrib':
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 44, height: 6, color: const Color(0xFFDC2626)),
            const SizedBox(width: 14),
            Text(
              'PRIME KERALA 24x7',
              style: TextStyle(color: Colors.white, fontSize: layer.fontSize ?? 32, fontWeight: FontWeight.w800),
            ),
          ],
        );
      case 'subcard':
        return Container(
          width: layer.maxWidth ?? 540,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
          decoration: const BoxDecoration(
            color: Color(0x9E080203),
            border: Border(left: BorderSide(color: Color(0xFFE5252A), width: 6)),
          ),
          child: Text(
            widget.subheadline.isNotEmpty ? widget.subheadline : 'വാർത്തയുടെ വിശദാംശങ്ങൾ',
            style: TextStyle(color: Colors.white, fontSize: layer.fontSize ?? 28, fontWeight: FontWeight.w700, height: 1.4),
          ),
        );
      case 'hero':
      default:
        final imgUrl = widget.heroImageUrl;
        Widget img = imgUrl != null && imgUrl.isNotEmpty
            ? Image.network(imgUrl, fit: BoxFit.contain, alignment: Alignment.topLeft, errorBuilder: (_, __, ___) => _heroPlaceholder())
            : _heroPlaceholder();

        if (layer.blendTop || layer.blendBottom) {
          img = ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                layer.blendTop ? Colors.transparent : Colors.black,
                Colors.black,
                Colors.black,
                layer.blendBottom ? Colors.transparent : Colors.black,
              ],
              stops: [
                0.0,
                layer.blendTop ? 0.28 : 0.0,
                layer.blendBottom ? 0.72 : 1.0,
                1.0,
              ],
            ).createShader(bounds),
            child: img,
          );
        }

        return Opacity(
          opacity: layer.opacity.clamp(0.1, 1.0),
          child: SizedBox(
            width: layer.maxWidth ?? 1080,
            child: img,
          ),
        );
    }
  }

  Widget _heroPlaceholder() => Container(
        color: Colors.white10,
        alignment: Alignment.center,
        child: const Icon(Icons.person, size: 120, color: Colors.white38),
      );

  @override
  Widget build(BuildContext context) {
    final viewScale = 0.44; // 1080*0.44=475px, 1350*0.44=594px (fits comfortably on desktop!)
    return Dialog(
      backgroundColor: const Color(0xFF090F1D),
      insetPadding: const EdgeInsets.all(16),
      child: SizedBox(
        width: 1120,
        height: 700,
        child: Column(
          children: [
            // Top bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: const BoxDecoration(
                color: Color(0xFF0F172A),
                border: Border(bottom: BorderSide(color: Colors.white12)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.layers, color: Color(0xFFE11D48)),
                  const SizedBox(width: 10),
                  const Text('Interactive Poster Layer Editor (4:5 • 1080×1350)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => setState(() => _initLayers(null)),
                    icon: const Icon(Icons.restart_alt, size: 18),
                    label: const Text('Reset Layout'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.check, size: 18),
                    label: const Text('Save & Render Poster'),
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF16A34A)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  // Left: Layers list
                  SizedBox(
                    width: 240,
                    child: Container(
                      color: const Color(0xFF0D1528),
                      child: ListView(
                        padding: const EdgeInsets.all(10),
                        children: [
                          const Padding(
                            padding: EdgeInsets.all(8),
                            child: Text('LAYERS (click to edit)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white54)),
                          ),
                          ..._layers.reversed.map((l) {
                            final isSel = l.id == _selectedId;
                            return Card(
                              color: isSel ? const Color(0xFF1E293B) : const Color(0xFF111B33),
                              margin: const EdgeInsets.only(bottom: 6),
                              child: ListTile(
                                dense: true,
                                title: Text(l.label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                                subtitle: Text('x:${l.x.round()}  y:${l.y.round()}  ${(l.scale * 100).round()}%', style: const TextStyle(fontSize: 10.5)),
                                trailing: IconButton(
                                  icon: Icon(l.visible ? Icons.visibility : Icons.visibility_off, size: 17),
                                  onPressed: () => setState(() => l.visible = !l.visible),
                                ),
                                onTap: () => setState(() => _selectedId = l.id),
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                  // Center: Live draggable 1080x1350 canvas
                  Expanded(
                    child: Center(
                      child: Container(
                        width: _canvasW * viewScale,
                        height: _canvasH * viewScale,
                        decoration: BoxDecoration(
                          gradient: const RadialGradient(
                            center: Alignment(-0.5, -0.7),
                            radius: 1.2,
                            colors: [Color(0xFF52090F), Color(0xFF2B0407), Color(0xFF0C0102)],
                          ),
                          border: Border.all(color: Colors.white24),
                          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24)],
                        ),
                        clipBehavior: Clip.hardEdge,
                        child: Stack(
                          children: _layers.where((l) => l.visible).map((l) {
                            final isSel = l.id == _selectedId;
                            return Positioned(
                              left: l.x * viewScale,
                              top: l.y * viewScale,
                              child: GestureDetector(
                                onTap: () => setState(() => _selectedId = l.id),
                                onPanUpdate: (d) {
                                  setState(() {
                                    _selectedId = l.id;
                                    l.x += d.delta.dx / viewScale;
                                    l.y += d.delta.dy / viewScale;
                                  });
                                },
                                child: Container(
                                  decoration: isSel
                                      ? BoxDecoration(
                                          border: Border.all(color: Colors.cyanAccent, width: 2),
                                        )
                                      : null,
                                  child: Transform.scale(
                                    scale: viewScale * l.scale,
                                    alignment: Alignment.topLeft,
                                    child: _buildLayerContent(l),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                  ),
                  // Right: Inspector for selected layer
                  SizedBox(
                    width: 260,
                    child: Container(
                      color: const Color(0xFF0D1528),
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(_selected.label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          const Text('Drag directly on the poster or fine-tune below:', style: TextStyle(fontSize: 11.5, color: Colors.white54)),
                          const SizedBox(height: 18),
                          Text('Position X: ${_selected.x.round()} px', style: const TextStyle(fontSize: 12)),
                          Slider(
                            min: -300,
                            max: 1080,
                            value: _selected.x.clamp(-300, 1080),
                            onChanged: (v) => setState(() => _selected.x = v),
                          ),
                          Text('Position Y: ${_selected.y.round()} px', style: const TextStyle(fontSize: 12)),
                          Slider(
                            min: -200,
                            max: 1350,
                            value: _selected.y.clamp(-200, 1350),
                            onChanged: (v) => setState(() => _selected.y = v),
                          ),
                          Text('Scale / Size: ${(_selected.scale * 100).round()}%', style: const TextStyle(fontSize: 12)),
                          Slider(
                            min: 0.35,
                            max: 2.2,
                            value: _selected.scale.clamp(0.35, 2.2),
                            onChanged: (v) => setState(() => _selected.scale = v),
                          ),
                          if (_selected.fontSize != null) ...[
                            Text('Font Size: ${_selected.fontSize!.round()} px', style: const TextStyle(fontSize: 12)),
                            Slider(
                              min: 18,
                              max: 110,
                              value: _selected.fontSize!.clamp(18, 110),
                              onChanged: (v) => setState(() => _selected.fontSize = v),
                            ),
                          ],
                          if (_selected.maxWidth != null) ...[
                            Text('Box Width: ${_selected.maxWidth!.round()} px', style: const TextStyle(fontSize: 12)),
                            Slider(
                              min: 220,
                              max: 1040,
                              value: _selected.maxWidth!.clamp(220, 1040),
                              onChanged: (v) => setState(() => _selected.maxWidth = v),
                            ),
                          ],
                          Text('Opacity: ${(_selected.opacity * 100).round()}%', style: const TextStyle(fontSize: 12)),
                          Slider(
                            min: 0.1,
                            max: 1.0,
                            value: _selected.opacity.clamp(0.1, 1.0),
                            onChanged: (v) => setState(() => _selected.opacity = v),
                          ),
                          if (_selected.id == 'hero') ...[
                            const Divider(height: 20, color: Colors.white12),
                            const Text('IMAGE EFFECTS', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.white54)),
                            SwitchListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Remove BG (Cutout)', style: TextStyle(fontSize: 12.5)),
                              value: _selected.removeBg,
                              onChanged: (v) => setState(() => _selected.removeBg = v),
                            ),
                            SwitchListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Blend Top Edge', style: TextStyle(fontSize: 12.5)),
                              value: _selected.blendTop,
                              onChanged: (v) => setState(() => _selected.blendTop = v),
                            ),
                            SwitchListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Blend Bottom Edge', style: TextStyle(fontSize: 12.5)),
                              value: _selected.blendBottom,
                              onChanged: (v) => setState(() => _selected.blendBottom = v),
                            ),
                            const Divider(height: 12, color: Colors.white12),
                          ],
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Visible', style: TextStyle(fontSize: 13)),
                            value: _selected.visible,
                            onChanged: (v) => setState(() => _selected.visible = v),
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
      ),
    );
  }
}
