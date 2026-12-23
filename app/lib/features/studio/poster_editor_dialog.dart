import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Represents a single draggable, resizable, rotatable, styleable layer on the 1080x1350 PK24 poster canvas.
class PosterLayer {
  PosterLayer({
    required this.id,
    required this.label,
    required this.x,
    required this.y,
    required this.scale,
    this.rotation = 0.0,
    this.visible = true,
    this.fontSize,
    this.maxWidth,
    this.opacity = 1.0,
    this.fontFamily = 'PK24Headline',
    this.bold = true,
    this.italic = false,
    this.align = 'left',
    this.removeBg = false,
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
  double rotation; // degrees -180 .. 180
  bool visible;
  double? fontSize;
  double? maxWidth;
  double opacity; // 0.05 .. 1.0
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
  bool get isBgElement =>
      id == 'glow' || id == 'beam' || id == 'beam2' || id == 'slice3' || id == 'dots' || id == 'dots2' || id == 'frame';

  Map<String, dynamic> toJson() => {
        'x': x.round(),
        'y': y.round(),
        'scale': double.parse(scale.toStringAsFixed(3)),
        'rotation': double.parse(rotation.toStringAsFixed(1)),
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
    double dRotation = 0.0,
    bool dVisible = true,
    double? dFontSize,
    double? dMaxWidth,
    String dFontFamily = 'PK24Headline',
    bool dBold = true,
    bool dItalic = false,
    String dAlign = 'left',
    bool dRemoveBg = false,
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
      rotation: (s?['rotation'] as num?)?.toDouble() ?? dRotation,
      visible: s?['visible'] == null ? dVisible : s!['visible'] == true,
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

/// Custom painter rendering halftone dot clusters & fading dot strips matching Playwright CSS.
class _HalftoneDotsPainter extends CustomPainter {
  const _HalftoneDotsPainter({
    required this.dotColor,
    required this.spacing,
    required this.radius,
    required this.radialMask,
  });

  final Color dotColor;
  final double spacing;
  final double radius;
  final bool radialMask;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    final cx = size.width * 0.6;
    final cy = size.height * 0.5;
    final maxR = math.max(size.width, size.height) * 0.48;

    for (double y = spacing / 2; y < size.height; y += spacing) {
      for (double x = spacing / 2; x < size.width; x += spacing) {
        double alpha = 1.0;
        if (radialMask) {
          final dx = (x - cx) / maxR;
          final dy = (y - cy) / (maxR * 0.85);
          final d = math.sqrt(dx * dx + dy * dy);
          alpha = (1.0 - d).clamp(0.0, 1.0);
        } else {
          alpha = (1.0 - (x / size.width)).clamp(0.0, 1.0);
        }
        if (alpha <= 0.03) continue;
        paint.color = dotColor.withOpacity(dotColor.opacity * alpha);
        canvas.drawCircle(Offset(x, y), radius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HalftoneDotsPainter oldDelegate) =>
      oldDelegate.dotColor != dotColor ||
      oldDelegate.spacing != spacing ||
      oldDelegate.radius != radius ||
      oldDelegate.radialMask != radialMask;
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
      // Background graphic elements (bottom z-order)
      PosterLayer.fromDefaults('glow', 'Radial Crimson Glow', -140, -100, 1.0, saved),
      PosterLayer.fromDefaults('beam', 'Main Diagonal Slice', 515, -80, 1.0, saved, dRotation: 28),
      PosterLayer.fromDefaults('beam2', 'Lower-Right Slice', 970, 520, 1.0, saved, dRotation: -32),
      PosterLayer.fromDefaults('slice3', 'Top Accent Razor', 860, -60, 1.0, saved, dRotation: 28, dVisible: false),
      PosterLayer.fromDefaults('dots', 'Halftone Dot Cluster', 690, 520, 1.0, saved),
      PosterLayer.fromDefaults('dots2', 'Micro Dot Strip', 48, 158, 1.0, saved, dVisible: false),
      PosterLayer.fromDefaults('frame', 'Border Frame Accent', 36, 30, 1.0, saved, dVisible: false),
      // Content layers
      PosterLayer.fromDefaults(
        'hero',
        'Hero Image / Cutout',
        isCutout ? 360 : 0,
        isCutout ? 650 : 650,
        1.0,
        saved,
        dMaxWidth: isCutout ? 720 : 1080,
        dRemoveBg: false,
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
      case 'glow':
        return Opacity(
          opacity: layer.opacity.clamp(0.05, 1.0),
          child: Container(
            width: 780,
            height: 780,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  Color(0x94A5101A),
                  Color(0x406E0A12),
                  Color(0x00000000),
                ],
                stops: [0.0, 0.42, 0.72],
              ),
            ),
          ),
        );
      case 'beam':
        return Opacity(
          opacity: layer.opacity.clamp(0.05, 1.0),
          child: Container(
            width: 92,
            height: 1180,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x00DC141C),
                  Color(0x85DC141C),
                  Color(0x6BBE121A),
                  Color(0x00780A10),
                ],
                stops: [0.0, 0.22, 0.55, 1.0],
              ),
            ),
          ),
        );
      case 'beam2':
        return Opacity(
          opacity: layer.opacity.clamp(0.05, 1.0),
          child: Container(
            width: 56,
            height: 680,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x00DC141C),
                  Color(0x6BDC141C),
                  Color(0x146E0C10),
                ],
                stops: [0.0, 0.45, 1.0],
              ),
            ),
          ),
        );
      case 'slice3':
        return Opacity(
          opacity: layer.opacity.clamp(0.05, 1.0),
          child: Container(
            width: 24,
            height: 540,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xD9F04848),
                  Color(0x59DC141C),
                  Color(0x00DC141C),
                ],
                stops: [0.0, 0.65, 1.0],
              ),
            ),
          ),
        );
      case 'dots':
        return Opacity(
          opacity: layer.opacity.clamp(0.05, 1.0),
          child: const SizedBox(
            width: 360,
            height: 300,
            child: CustomPaint(
              painter: _HalftoneDotsPainter(
                dotColor: Color(0x8CEB262E),
                spacing: 18,
                radius: 3.0,
                radialMask: true,
              ),
            ),
          ),
        );
      case 'dots2':
        return Opacity(
          opacity: layer.opacity.clamp(0.05, 1.0),
          child: const SizedBox(
            width: 440,
            height: 56,
            child: CustomPaint(
              painter: _HalftoneDotsPainter(
                dotColor: Color(0x47FFFFFF),
                spacing: 16,
                radius: 2.2,
                radialMask: false,
              ),
            ),
          ),
        );
      case 'frame':
        return Opacity(
          opacity: layer.opacity.clamp(0.05, 1.0),
          child: Container(
            width: 1008,
            height: 1290,
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0x6BEB262E), width: 2),
            ),
          ),
        );
      case 'logo':
        return Opacity(
          opacity: layer.opacity.clamp(0.1, 1.0),
          child: SizedBox(
            width: 280,
            child: Image.asset(
              'assets/images/pk24_official_logo.png',
              fit: BoxFit.contain,
            ),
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
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => setState(() => _selected.align = value),
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? const Color(0xFFE11D48) : const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: active ? const Color(0xFFF43F5E) : Colors.white12),
          ),
          child: Icon(icon, size: 17, color: Colors.white),
        ),
      ),
    );
  }

  Widget _styleToggle(String label, bool active, TextStyle textStyle, VoidCallback onTap, String tooltip) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? const Color(0xFFE11D48) : const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: active ? const Color(0xFFF43F5E) : Colors.white12),
          ),
          child: Text(label, style: textStyle.copyWith(color: Colors.white, fontSize: 14)),
        ),
      ),
    );
  }

  IconData _layerIcon(String id) {
    switch (id) {
      case 'glow':
        return Icons.blur_on;
      case 'beam':
      case 'beam2':
      case 'slice3':
        return Icons.polyline;
      case 'dots':
      case 'dots2':
        return Icons.grain;
      case 'frame':
        return Icons.crop_free;
      case 'hero':
        return Icons.image_outlined;
      case 'logo':
        return Icons.branding_watermark_outlined;
      case 'date':
        return Icons.calendar_today_outlined;
      case 'kicker':
        return Icons.label_outline;
      case 'headline':
        return Icons.title;
      case 'attrib':
        return Icons.short_text;
      case 'subcard':
        return Icons.subtitles_outlined;
      default:
        return Icons.layers_outlined;
    }
  }

  Widget _layerRowTile(PosterLayer l) {
    final isSel = l.id == _selectedId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Material(
        color: isSel ? const Color(0xFF1A2742) : const Color(0xFF111B33),
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => _selectedId = l.id),
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: isSel ? const Color(0xFFE11D48) : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              children: [
                Icon(
                  _layerIcon(l.id),
                  size: 15,
                  color: isSel ? const Color(0xFFFDA4AF) : Colors.white54,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                          color: l.visible ? Colors.white : Colors.white38,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'x:${l.x.round()} y:${l.y.round()} ${l.rotation.round()}°',
                        style: const TextStyle(fontSize: 9.5, color: Colors.white38),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  constraints: const BoxConstraints.tightFor(width: 26, height: 26),
                  padding: EdgeInsets.zero,
                  tooltip: l.visible ? 'Hide layer' : 'Show layer',
                  icon: Icon(
                    l.visible ? Icons.visibility : Icons.visibility_off,
                    size: 15,
                    color: l.visible ? Colors.white70 : Colors.white30,
                  ),
                  onPressed: () => setState(() => l.visible = !l.visible),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionCard({required String title, Widget? trailing, required List<Widget> children}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF111B33),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: Colors.white60,
                ),
              ),
              const Spacer(),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _compactSlider({
    required String label,
    required String valueLabel,
    required double min,
    required double max,
    required double value,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: 11, color: Colors.white70), overflow: TextOverflow.ellipsis),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: const Color(0xFF090F1D),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(valueLabel, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.white)),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            activeTrackColor: const Color(0xFFE11D48),
            inactiveTrackColor: Colors.white12,
            thumbColor: const Color(0xFFFDA4AF),
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          ),
          child: Slider(
            min: min,
            max: max,
            value: value.clamp(min, max),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _compactSwitch({
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
                if (subtitle != null)
                  Text(subtitle, style: const TextStyle(fontSize: 10, color: Colors.white54)),
              ],
            ),
          ),
          Transform.scale(
            scale: 0.82,
            child: Switch(
              value: value,
              activeColor: const Color(0xFFE11D48),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editCtrl = _controllerFor(_selected.id);
    final screenSize = MediaQuery.of(context).size;
    final dialogW = (screenSize.width - 36).clamp(900.0, 1260.0);
    final dialogH = (screenSize.height - 36).clamp(580.0, 780.0);
    final hasCrop = _selected.cropTop > 0 || _selected.cropBottom > 0 || _selected.cropLeft > 0 || _selected.cropRight > 0;

    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: const Color(0xFF090F1D),
        insetPadding: const EdgeInsets.all(14),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Colors.white12),
        ),
        child: SizedBox(
          width: dialogW,
          height: dialogH,
          child: Column(
            children: [
              // Top bar with dedicated X close button on top-right
              Container(
                height: 54,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: const BoxDecoration(
                  color: Color(0xFF0F172A),
                  border: Border(bottom: BorderSide(color: Colors.white12)),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE11D48).withOpacity(0.18),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.layers, color: Color(0xFFE11D48), size: 18),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'Poster Layer Editor',
                      style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white10,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        '4:5 • 1080×1350',
                        style: TextStyle(fontSize: 11, color: Colors.white70, fontWeight: FontWeight.w500),
                      ),
                    ),
                    const Spacer(),
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _initLayers(null)),
                      icon: const Icon(Icons.restart_alt, size: 16),
                      label: const Text('Reset Layout', style: TextStyle(fontSize: 12.5)),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: const BorderSide(color: Colors.white24),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.check, size: 17),
                      label: const Text('Save & Render Poster', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 1,
                      height: 24,
                      color: Colors.white12,
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Close Editor',
                      child: IconButton(
                        onPressed: _saving ? null : () => Navigator.pop(context),
                        icon: const Icon(Icons.close, size: 20),
                        style: IconButton.styleFrom(
                          foregroundColor: Colors.white70,
                          hoverColor: const Color(0xFFE11D48).withOpacity(0.22),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Row(
                  children: [
                    // Left Panel: Layers stack
                    Container(
                      width: 235,
                      decoration: const BoxDecoration(
                        color: Color(0xFF0D1528),
                        border: Border(right: BorderSide(color: Colors.white10)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                            child: Row(
                              children: [
                                const Text(
                                  'LAYERS',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: Colors.white54),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: Colors.white10,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text('${_layers.length}', style: const TextStyle(fontSize: 10, color: Colors.white70)),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              children: [
                                ..._layers.where((l) => !l.isBgElement).toList().reversed.map(_layerRowTile),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
                                  child: Row(
                                    children: [
                                      const Text(
                                        'BACKGROUND ELEMENTS',
                                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.7, color: Colors.white54),
                                      ),
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: Colors.white10,
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          '${_layers.where((l) => l.isBgElement).length}',
                                          style: const TextStyle(fontSize: 9.5, color: Colors.white70),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                ..._layers.where((l) => l.isBgElement).toList().reversed.map(_layerRowTile),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Center Panel: Responsive live draggable 1080x1350 canvas
                    Expanded(
                      child: Container(
                        color: const Color(0xFF050811),
                        padding: const EdgeInsets.all(18),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final maxW = constraints.maxWidth;
                            final maxH = (constraints.maxHeight - 30).clamp(240.0, 900.0);
                            final viewScale = (maxW / _canvasW < maxH / _canvasH ? maxW / _canvasW : maxH / _canvasH).clamp(0.28, 0.56);
                            return Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: _canvasW * viewScale,
                                  height: _canvasH * viewScale,
                                  decoration: BoxDecoration(
                                    gradient: const RadialGradient(
                                      center: Alignment(-0.5, -0.7),
                                      radius: 1.2,
                                      colors: [Color(0xFF52090F), Color(0xFF2B0407), Color(0xFF0C0102)],
                                    ),
                                    border: Border.all(color: Colors.white24),
                                    boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 32, spreadRadius: 2)],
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
                                              child: Transform.rotate(
                                                angle: l.rotation * math.pi / 180.0,
                                                alignment: Alignment.topLeft,
                                                child: _buildLayerContent(l),
                                              ),
                                            ),
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                const Text(
                                  'Click a layer to select  •  Drag directly on canvas to reposition',
                                  style: TextStyle(fontSize: 11, color: Colors.white38),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),
                    // Right Panel: Grouped, scannable Inspector
                    Container(
                      width: 345,
                      decoration: const BoxDecoration(
                        color: Color(0xFF0D1528),
                        border: Border(left: BorderSide(color: Colors.white10)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Selected layer header with quick Visibility toggle
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: const BoxDecoration(
                              color: Color(0xFF111B33),
                              border: Border(bottom: BorderSide(color: Colors.white10)),
                            ),
                            child: Row(
                              children: [
                                Icon(_layerIcon(_selected.id), size: 17, color: const Color(0xFFFDA4AF)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _selected.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
                                  ),
                                ),
                                const Text('Show', style: TextStyle(fontSize: 11, color: Colors.white54)),
                                const SizedBox(width: 4),
                                Transform.scale(
                                  scale: 0.78,
                                  child: Switch(
                                    value: _selected.visible,
                                    activeColor: const Color(0xFFE11D48),
                                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    onChanged: (v) => setState(() => _selected.visible = v),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Text Content & Typography Card
                                  if (editCtrl != null || _selected.isTextLayer)
                                    _sectionCard(
                                      title: 'TEXT & TYPOGRAPHY',
                                      children: [
                                        if (editCtrl != null) ...[
                                          TextField(
                                            controller: editCtrl,
                                            maxLines: _selected.id == 'headline' || _selected.id == 'subcard' ? 3 : 1,
                                            onChanged: (_) => setState(() {}),
                                            style: const TextStyle(fontSize: 13),
                                            decoration: const InputDecoration(
                                              labelText: 'Content',
                                              isDense: true,
                                              contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                        ],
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
                                              _styleToggle(
                                                'B',
                                                _selected.bold,
                                                const TextStyle(fontWeight: FontWeight.w900),
                                                () => setState(() => _selected.bold = !_selected.bold),
                                                'Bold',
                                              ),
                                              const SizedBox(width: 6),
                                              _styleToggle(
                                                'I',
                                                _selected.italic,
                                                const TextStyle(fontStyle: FontStyle.italic, fontWeight: FontWeight.bold),
                                                () => setState(() => _selected.italic = !_selected.italic),
                                                'Italic',
                                              ),
                                              const Spacer(),
                                              _alignButton('left', Icons.format_align_left, 'Align Left'),
                                              const SizedBox(width: 4),
                                              _alignButton('center', Icons.format_align_center, 'Align Center'),
                                              const SizedBox(width: 4),
                                              _alignButton('right', Icons.format_align_right, 'Align Right'),
                                              const SizedBox(width: 4),
                                              _alignButton('justify', Icons.format_align_justify, 'Justify'),
                                            ],
                                          ),
                                          if (_selected.fontSize != null || _selected.maxWidth != null) ...[
                                            const SizedBox(height: 10),
                                            Row(
                                              children: [
                                                if (_selected.fontSize != null)
                                                  Expanded(
                                                    child: _compactSlider(
                                                      label: 'Font Size',
                                                      valueLabel: '${_selected.fontSize!.round()} px',
                                                      min: 18,
                                                      max: 110,
                                                      value: _selected.fontSize!,
                                                      onChanged: (v) => setState(() => _selected.fontSize = v),
                                                    ),
                                                  ),
                                                if (_selected.fontSize != null && _selected.maxWidth != null) const SizedBox(width: 10),
                                                if (_selected.maxWidth != null)
                                                  Expanded(
                                                    child: _compactSlider(
                                                      label: 'Box Width',
                                                      valueLabel: '${_selected.maxWidth!.round()} px',
                                                      min: 220,
                                                      max: 1080,
                                                      value: _selected.maxWidth!,
                                                      onChanged: (v) => setState(() => _selected.maxWidth = v),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ],
                                      ],
                                    ),

                                  // Transform Card (2-column compact sliders + Rotation)
                                  _sectionCard(
                                    title: 'TRANSFORM & OPACITY',
                                    trailing: _selected.rotation.abs() > 0.1
                                        ? InkWell(
                                            onTap: () => setState(() => _selected.rotation = 0),
                                            child: const Text(
                                              'Reset 0°',
                                              style: TextStyle(fontSize: 10.5, color: Color(0xFFFDA4AF), fontWeight: FontWeight.w600),
                                            ),
                                          )
                                        : null,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: _compactSlider(
                                              label: 'Position X',
                                              valueLabel: '${_selected.x.round()} px',
                                              min: -300,
                                              max: 1080,
                                              value: _selected.x,
                                              onChanged: (v) => setState(() => _selected.x = v),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: _compactSlider(
                                              label: 'Position Y',
                                              valueLabel: '${_selected.y.round()} px',
                                              min: -200,
                                              max: 1350,
                                              value: _selected.y,
                                              onChanged: (v) => setState(() => _selected.y = v),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: _compactSlider(
                                              label: 'Scale',
                                              valueLabel: '${(_selected.scale * 100).round()}%',
                                              min: 0.35,
                                              max: 2.2,
                                              value: _selected.scale,
                                              onChanged: (v) => setState(() => _selected.scale = v),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: _compactSlider(
                                              label: 'Opacity',
                                              valueLabel: '${(_selected.opacity * 100).round()}%',
                                              min: 0.05,
                                              max: 1.0,
                                              value: _selected.opacity,
                                              onChanged: (v) => setState(() => _selected.opacity = v),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      _compactSlider(
                                        label: 'Rotate',
                                        valueLabel: '${_selected.rotation.round()}°',
                                        min: -180,
                                        max: 180,
                                        value: _selected.rotation,
                                        onChanged: (v) => setState(() => _selected.rotation = v),
                                      ),
                                      if (!_selected.isTextLayer && _selected.maxWidth != null) ...[
                                        const SizedBox(height: 4),
                                        _compactSlider(
                                          label: 'Image Width',
                                          valueLabel: '${_selected.maxWidth!.round()} px',
                                          min: 220,
                                          max: 1080,
                                          value: _selected.maxWidth!,
                                          onChanged: (v) => setState(() => _selected.maxWidth = v),
                                        ),
                                      ],
                                    ],
                                  ),

                                  // Image Crop Card (2x2 grid)
                                  if (_selected.id == 'hero') ...[
                                    _sectionCard(
                                      title: 'IMAGE CROP (%)',
                                      trailing: hasCrop
                                          ? InkWell(
                                              onTap: () => setState(() {
                                                _selected.cropTop = 0;
                                                _selected.cropBottom = 0;
                                                _selected.cropLeft = 0;
                                                _selected.cropRight = 0;
                                              }),
                                              child: const Text(
                                                'Reset Crop',
                                                style: TextStyle(fontSize: 10.5, color: Color(0xFFFDA4AF), fontWeight: FontWeight.w600),
                                              ),
                                            )
                                          : null,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: _compactSlider(
                                                label: 'Top',
                                                valueLabel: '${_selected.cropTop.round()}%',
                                                min: 0,
                                                max: 45,
                                                value: _selected.cropTop,
                                                onChanged: (v) => setState(() => _selected.cropTop = v),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: _compactSlider(
                                                label: 'Bottom',
                                                valueLabel: '${_selected.cropBottom.round()}%',
                                                min: 0,
                                                max: 45,
                                                value: _selected.cropBottom,
                                                onChanged: (v) => setState(() => _selected.cropBottom = v),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: _compactSlider(
                                                label: 'Left',
                                                valueLabel: '${_selected.cropLeft.round()}%',
                                                min: 0,
                                                max: 45,
                                                value: _selected.cropLeft,
                                                onChanged: (v) => setState(() => _selected.cropLeft = v),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: _compactSlider(
                                                label: 'Right',
                                                valueLabel: '${_selected.cropRight.round()}%',
                                                min: 0,
                                                max: 45,
                                                value: _selected.cropRight,
                                                onChanged: (v) => setState(() => _selected.cropRight = v),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),

                                    // Image Effects Card
                                    _sectionCard(
                                      title: 'IMAGE EFFECTS',
                                      children: [
                                        _compactSwitch(
                                          title: 'Remove BG (Cutout)',
                                          subtitle: 'Off by default • best for portraits',
                                          value: _selected.removeBg,
                                          onChanged: (v) => setState(() => _selected.removeBg = v),
                                        ),
                                        const Divider(height: 8, color: Colors.white10),
                                        _compactSwitch(
                                          title: 'Blend Top Edge',
                                          subtitle: 'Fade top smoothly into poster backdrop',
                                          value: _selected.blendTop,
                                          onChanged: (v) => setState(() => _selected.blendTop = v),
                                        ),
                                        const Divider(height: 8, color: Colors.white10),
                                        _compactSwitch(
                                          title: 'Blend Bottom Edge',
                                          subtitle: 'Fade bottom smoothly into poster backdrop',
                                          value: _selected.blendBottom,
                                          onChanged: (v) => setState(() => _selected.blendBottom = v),
                                        ),
                                      ],
                                    ),
                                  ],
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
            ],
          ),
        ),
      ),
    );
  }
}
