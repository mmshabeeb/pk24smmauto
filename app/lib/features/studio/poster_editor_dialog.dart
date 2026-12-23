import 'package:flutter/material.dart';

/// Represents a single draggable, resizable, styleable layer on the 1080x1350 PK24 poster canvas.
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
    this.fontFamily = 'PK24Headline',
    this.bold = true,
    this.italic = false,
    this.align = 'left',
    this.removeBg = true,
    this.blendTop = false,
    this.blendBottom = false,
    this.cropTop = 0,
    this.cropBottom = 0,
    this.cropLeft = 0,
    this.cropRight = 0,
  });

  final String id;
  final String label;
  double x; // logical px on 1080x1350 canvas
  double y; // logical px on 1080x1350 canvas
  double scale; // 0.35 .. 2.2
  bool visible;
  double? fontSize;
  double? maxWidth;
  double opacity; // 0.1 .. 1.0
  String fontFamily; // PK24Headline | PK24HeadlineWide | PK24Body | PK24Regular
  bool bold;
  bool italic;
  String align; // left | center | right | justify
  bool removeBg;
  bool blendTop;
  bool blendBottom;
  double cropTop; // 0 .. 45 %
  double cropBottom; // 0 .. 45 %
  double cropLeft; // 0 .. 45 %
  double cropRight; // 0 .. 45 %

  bool get isTextLayer => id == 'kicker' || id == 'headline' || id == 'attrib' || id == 'subcard';

  Map<String, dynamic> toJson() => {
        'x': x.round(),
        'y': y.round(),
        'scale': double.parse(scale.toStringAsFixed(3)),
        'visible': visible,
        'opacity': double.parse(opacity.toStringAsFixed(2)),
        if (fontSize != null) 'font_size': fontSize!.round(),
        if (maxWidth != null) 'max_width': maxWidth!.round(),
        if (isTextLayer) 'font_family': fontFamily,
        if (isTextLayer) 'bold': bold,
        if (isTextLayer) 'italic': italic,
        if (isTextLayer) 'align': align,
        if (id == 'hero') 'remove_bg': removeBg,
        if (id == 'hero') 'blend_top': blendTop,
        if (id == 'hero') 'blend_bottom': blendBottom,
        if (id == 'hero') 'crop_top': cropTop.round(),
        if (id == 'hero') 'crop_bottom': cropBottom.round(),
        if (id == 'hero') 'crop_left': cropLeft.round(),
        if (id == 'hero') 'crop_right': cropRight.round(),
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
    String dFontFamily = 'PK24Headline',
    bool dBold = true,
    bool dItalic = false,
    String dAlign = 'left',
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
      fontFamily: s?['font_family']?.toString() ?? dFontFamily,
      bold: s?['bold'] == null ? dBold : s!['bold'] == true,
      italic: s?['italic'] == true || (s?['italic'] == null && dItalic),
      align: s?['align']?.toString() ?? dAlign,
      removeBg: s?['remove_bg'] == null ? dRemoveBg : s!['remove_bg'] == true,
      blendTop: s?['blend_top'] == true || (s?['blend_top'] == null && dBlendTop),
      blendBottom: s?['blend_bottom'] == true || (s?['blend_bottom'] == null && dBlendBottom),
      cropTop: (s?['crop_top'] as num?)?.toDouble() ?? 0,
      cropBottom: (s?['crop_bottom'] as num?)?.toDouble() ?? 0,
      cropLeft: (s?['crop_left'] as num?)?.toDouble() ?? 0,
      cropRight: (s?['crop_right'] as num?)?.toDouble() ?? 0,
    );
  }
}

/// Custom clipper matching CSS `clip-path: inset(top% right% bottom% left%)`.
class _InsetRectClipper extends CustomClipper<Rect> {
  _InsetRectClipper({
    required this.topPct,
    required this.rightPct,
    required this.bottomPct,
    required this.leftPct,
  });

  final double topPct;
  final double rightPct;
  final double bottomPct;
  final double leftPct;

  @override
  Rect getClip(Size size) {
    final l = size.width * (leftPct / 100.0);
    final t = size.height * (topPct / 100.0);
    final r = size.width * (1.0 - rightPct / 100.0);
    final b = size.height * (1.0 - bottomPct / 100.0);
    return Rect.fromLTRB(l, t, r.clamp(l + 1, size.width), b.clamp(t + 1, size.height));
  }

  @override
  bool shouldReclip(covariant _InsetRectClipper oldClipper) =>
      topPct != oldClipper.topPct ||
      rightPct != oldClipper.rightPct ||
      bottomPct != oldClipper.bottomPct ||
      leftPct != oldClipper.leftPct;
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
  final Future<void> Function(
    Map<String, dynamic> layoutJson,
    Map<String, String> textOverrides,
  ) onSaveAndRender;

  @override
  State<PosterEditorDialog> createState() => _PosterEditorDialogState();
}

class _PosterEditorDialogState extends State<PosterEditorDialog> {
  static const double _canvasW = 1080;
  static const double _canvasH = 1350;

  late List<PosterLayer> _layers;
  String _selectedId = 'headline';
  bool _saving = false;

  late final TextEditingController _kickerCtrl;
  late final TextEditingController _headlineCtrl;
  late final TextEditingController _subCtrl;
  late final TextEditingController _attribCtrl;

  @override
  void initState() {
    super.initState();
    _kickerCtrl = TextEditingController(text: widget.kicker);
    _headlineCtrl = TextEditingController(text: widget.headline);
    _subCtrl = TextEditingController(text: widget.subheadline);
    _attribCtrl = TextEditingController(
      text: widget.post['layout_json']?['attrib']?['text']?.toString() ?? 'PRIME KERALA 24x7',
    );
    _initLayers(widget.post['layout_json'] is Map ? Map<String, dynamic>.from(widget.post['layout_json'] as Map) : null);
  }

  @override
  void dispose() {
    _kickerCtrl.dispose();
    _headlineCtrl.dispose();
    _subCtrl.dispose();
    _attribCtrl.dispose();
    super.dispose();
  }

  void _initLayers(Map<String, dynamic>? saved) {
    final len = _headlineCtrl.text.trim().length;
    final defaultHeadlineSize = len > 78 ? 52.0 : (len > 56 ? 60.0 : (len > 40 ? 68.0 : 76.0));
    final isCutout = (widget.post['image_prompt']?.toString() ?? '').contains('cutout');
    _layers = [
      PosterLayer.fromDefaults(
        'hero',
        'Hero Image / Cutout',
        isCutout ? 360 : 0,
        isCutout ? 650 : 650,
        1.0,
        saved,
        dMaxWidth: isCutout ? 720 : 1080,
        dRemoveBg: isCutout,
        dBlendTop: !isCutout,
      ),
      PosterLayer.fromDefaults('logo', 'PRIME KERALA 24x7 Logo', 52, 40, 1.0, saved),
      PosterLayer.fromDefaults('date', 'Date & Domain', 790, 52, 1.0, saved),
      PosterLayer.fromDefaults('kicker', 'Category Kicker', 60, 205, 1.0, saved, dFontSize: 36, dFontFamily: 'PK24Body'),
      PosterLayer.fromDefaults('headline', 'Headline (Malayalam)', 60, 268, 1.0, saved, dFontSize: defaultHeadlineSize, dMaxWidth: 940, dFontFamily: 'PK24Headline'),
      PosterLayer.fromDefaults('attrib', 'Attribution Line', 60, 558, 1.0, saved, dFontSize: 34, dFontFamily: 'PK24Body'),
      PosterLayer.fromDefaults('subcard', 'Subheadline Box', 60, 628, 1.0, saved, dFontSize: 30, dMaxWidth: 540, dFontFamily: 'PK24Body'),
    ];
  }

  PosterLayer get _selected => _layers.firstWhere((l) => l.id == _selectedId, orElse: () => _layers.first);

  TextEditingController? _controllerFor(String id) {
    switch (id) {
      case 'kicker':
        return _kickerCtrl;
      case 'headline':
        return _headlineCtrl;
      case 'subcard':
        return _subCtrl;
      case 'attrib':
        return _attribCtrl;
      default:
        return null;
    }
  }

  TextAlign _textAlignFrom(String a) {
    switch (a) {
      case 'center':
        return TextAlign.center;
      case 'right':
        return TextAlign.right;
      case 'justify':
        return TextAlign.justify;
      default:
        return TextAlign.left;
    }
  }

  Map<String, dynamic> _exportLayout() {
    final map = <String, dynamic>{for (final l in _layers) l.id: l.toJson()};
    map['attrib']['text'] = _attribCtrl.text.trim();
    return map;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.onSaveAndRender(
        _exportLayout(),
        {
          'category_badge': _kickerCtrl.text.trim(),
          'poster_headline': _headlineCtrl.text.trim(),
          'poster_subheadline': _subCtrl.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _buildLayerContent(PosterLayer layer) {
    final styleBase = TextStyle(
      fontFamily: layer.fontFamily,
      fontWeight: layer.bold ? FontWeight.w800 : FontWeight.w400,
      fontStyle: layer.italic ? FontStyle.italic : FontStyle.normal,
    );

    switch (layer.id) {
      case 'logo':
        return Opacity(
          opacity: layer.opacity.clamp(0.1, 1.0),
          child: Column(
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
          ),
        );
      case 'date':
        final now = DateTime.now();
        const months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
        final dd = now.day.toString().padLeft(2, '0');
        final mm = months[now.month - 1];
        return Opacity(
          opacity: layer.opacity.clamp(0.1, 1.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$dd | $mm ${now.year}', style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              const Text('primekerala24x7.com', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
            ],
          ),
        );
      case 'kicker':
        return Opacity(
          opacity: layer.opacity.clamp(0.1, 1.0),
          child: Text(
            _kickerCtrl.text.isNotEmpty ? _kickerCtrl.text : 'പ്രധാന വാർത്ത',
            textAlign: _textAlignFrom(layer.align),
            style: styleBase.copyWith(color: const Color(0xFFEFE5E5), fontSize: layer.fontSize ?? 36),
          ),
        );
      case 'headline':
        final text = _headlineCtrl.text.trim();
        final words = text.split(RegExp(r'\s+'));
        final split = words.length >= 4 ? words.length - 2 : (words.length > 1 ? words.length - 1 : words.length);
        return Opacity(
          opacity: layer.opacity.clamp(0.1, 1.0),
          child: SizedBox(
            width: layer.maxWidth ?? 940,
            child: RichText(
              textAlign: _textAlignFrom(layer.align),
              text: TextSpan(
                style: styleBase.copyWith(fontSize: layer.fontSize ?? 64, height: 1.2),
                children: [
                  TextSpan(text: '${words.take(split).join(' ')} ', style: const TextStyle(color: Colors.white)),
                  TextSpan(text: words.skip(split).join(' '), style: const TextStyle(color: Color(0xFFF04848))),
                ],
              ),
            ),
          ),
        );
      case 'attrib':
        return Opacity(
          opacity: layer.opacity.clamp(0.1, 1.0),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 44, height: 6, color: const Color(0xFFDC2626)),
              const SizedBox(width: 14),
              Text(
                _attribCtrl.text.isNotEmpty ? _attribCtrl.text : 'PRIME KERALA 24x7',
                style: styleBase.copyWith(color: Colors.white, fontSize: layer.fontSize ?? 32),
              ),
            ],
          ),
        );
      case 'subcard':
        return Opacity(
          opacity: layer.opacity.clamp(0.1, 1.0),
          child: Container(
            width: layer.maxWidth ?? 540,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
            decoration: const BoxDecoration(
              color: Color(0x9E080203),
              border: Border(left: BorderSide(color: Color(0xFFE5252A), width: 6)),
            ),
            child: Text(
              _subCtrl.text.isNotEmpty ? _subCtrl.text : 'വാർത്തയുടെ വിശദാംശങ്ങൾ',
              textAlign: _textAlignFrom(layer.align),
              style: styleBase.copyWith(color: Colors.white, fontSize: layer.fontSize ?? 28, height: 1.4),
            ),
          ),
        );
      case 'hero':
      default:
        final imgUrl = widget.heroImageUrl;
        Widget img = imgUrl != null && imgUrl.isNotEmpty
            ? Image.network(imgUrl, fit: BoxFit.contain, alignment: Alignment.topLeft, errorBuilder: (_, __, ___) => _heroPlaceholder())
            : _heroPlaceholder();

        if (layer.cropTop > 0 || layer.cropBottom > 0 || layer.cropLeft > 0 || layer.cropRight > 0) {
          img = ClipRect(
            clipper: _InsetRectClipper(
              topPct: layer.cropTop,
              rightPct: layer.cropRight,
              bottomPct: layer.cropBottom,
              leftPct: layer.cropLeft,
            ),
            child: img,
          );
        }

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
        height: 400,
        color: Colors.white10,
        alignment: Alignment.center,
        child: const Icon(Icons.person, size: 120, color: Colors.white38),
      );

  Widget _alignButton(String value, IconData icon, String tooltip) {
    final active = _selected.align == value;
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon, size: 18),
      style: IconButton.styleFrom(
        backgroundColor: active ? const Color(0xFFE11D48) : const Color(0xFF1E293B),
        foregroundColor: Colors.white,
      ),
      onPressed: () => setState(() => _selected.align = value),
    );
  }

  @override
  Widget build(BuildContext context) {
    const viewScale = 0.44;
    final editCtrl = _controllerFor(_selected.id);

    return Dialog(
      backgroundColor: const Color(0xFF090F1D),
      insetPadding: const EdgeInsets.all(14),
      child: SizedBox(
        width: 1180,
        height: 730,
        child: Column(
          children: [
            // Top bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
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
                    width: 225,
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
                                title: Text(l.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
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
                                      ? BoxDecoration(border: Border.all(color: Colors.cyanAccent, width: 2))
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
                  // Right: Full Inspector Panel
                  SizedBox(
                    width: 320,
                    child: Container(
                      color: const Color(0xFF0D1528),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(_selected.label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 12),

                            // Direct Text Editing Box
                            if (editCtrl != null) ...[
                              TextField(
                                controller: editCtrl,
                                maxLines: _selected.id == 'headline' || _selected.id == 'subcard' ? 3 : 1,
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Edit Text',
                                  isDense: true,
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],

                            // Font Family, Bold, Italic & Alignment Controls for Text Layers
                            if (_selected.isTextLayer) ...[
                              DropdownButtonFormField<String>(
                                value: _selected.fontFamily,
                                isDense: true,
                                decoration: const InputDecoration(
                                  labelText: 'Prime Kerala Sans Font',
                                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                ),
                                items: const [
                                  DropdownMenuItem(value: 'PK24Headline', child: Text('Headline')),
                                  DropdownMenuItem(value: 'PK24HeadlineWide', child: Text('Headline Wide')),
                                  DropdownMenuItem(value: 'PK24Body', child: Text('Bold')),
                                  DropdownMenuItem(value: 'PK24Regular', child: Text('Regular')),
                                ],
                                onChanged: (v) => setState(() => _selected.fontFamily = v ?? 'PK24Headline'),
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        backgroundColor: _selected.bold ? const Color(0xFFE11D48) : const Color(0xFF1E293B),
                                        foregroundColor: Colors.white,
                                      ),
                                      onPressed: () => setState(() => _selected.bold = !_selected.bold),
                                      child: const Text('B', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        backgroundColor: _selected.italic ? const Color(0xFFE11D48) : const Color(0xFF1E293B),
                                        foregroundColor: Colors.white,
                                      ),
                                      onPressed: () => setState(() => _selected.italic = !_selected.italic),
                                      child: const Text('I', style: TextStyle(fontStyle: FontStyle.italic, fontWeight: FontWeight.bold, fontSize: 15)),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  _alignButton('left', Icons.format_align_left, 'Align Left'),
                                  _alignButton('center', Icons.format_align_center, 'Align Center'),
                                  _alignButton('right', Icons.format_align_right, 'Align Right'),
                                  _alignButton('justify', Icons.format_align_justify, 'Justify'),
                                ],
                              ),
                              const Divider(height: 20, color: Colors.white12),
                            ],

                            // Position, Scale & Opacity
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
                                max: 1080,
                                value: _selected.maxWidth!.clamp(220, 1080),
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

                            // Image Effects + Crop Sliders
                            if (_selected.id == 'hero') ...[
                              const Divider(height: 20, color: Colors.white12),
                              const Text('IMAGE CROP (%)', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.white54)),
                              const SizedBox(height: 6),
                              Text('Crop Top: ${_selected.cropTop.round()}%', style: const TextStyle(fontSize: 11.5)),
                              Slider(min: 0, max: 45, value: _selected.cropTop.clamp(0, 45), onChanged: (v) => setState(() => _selected.cropTop = v)),
                              Text('Crop Bottom: ${_selected.cropBottom.round()}%', style: const TextStyle(fontSize: 11.5)),
                              Slider(min: 0, max: 45, value: _selected.cropBottom.clamp(0, 45), onChanged: (v) => setState(() => _selected.cropBottom = v)),
                              Text('Crop Left: ${_selected.cropLeft.round()}%', style: const TextStyle(fontSize: 11.5)),
                              Slider(min: 0, max: 45, value: _selected.cropLeft.clamp(0, 45), onChanged: (v) => setState(() => _selected.cropLeft = v)),
                              Text('Crop Right: ${_selected.cropRight.round()}%', style: const TextStyle(fontSize: 11.5)),
                              Slider(min: 0, max: 45, value: _selected.cropRight.clamp(0, 45), onChanged: (v) => setState(() => _selected.cropRight = v)),
                              const Divider(height: 16, color: Colors.white12),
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
                            ],

                            const Divider(height: 16, color: Colors.white12),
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
