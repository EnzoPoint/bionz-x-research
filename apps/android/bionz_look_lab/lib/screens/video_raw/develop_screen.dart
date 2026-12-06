import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../../models/raw_video.dart';
import '../../ui/bench_widgets.dart';
import '../../ui/raw_scopes.dart';
import '../../ui/tokens.dart';
import 'export_screen.dart';
import 'video_gallery.dart';
import 'video_raw_controller.dart';

/// Develop a clip on the phone (design A): the developed preview, histogram
/// and waveform, the render curve (Standard, Log, HDR), exposure, white
/// balance and tint in figures, and a tone curve. Each change asks the
/// engine for a new preview (the last one wins).
class DevelopScreen extends StatefulWidget {
  const DevelopScreen({
    super.key,
    required this.controller,
    required this.clipId,
  });

  final VideoRawController controller;
  final String clipId;

  @override
  State<DevelopScreen> createState() => _DevelopScreenState();
}

class _DevelopScreenState extends State<DevelopScreen> {
  DevelopSettings _s = const DevelopSettings();
  int _frame = 0;
  PreviewFrame? _preview;
  ui.Image? _image;
  String? _error;
  bool _busy = false;
  int _gen = 0;
  Timer? _debounce;

  RawClip? get _clip => widget.controller.clipById(widget.clipId);

  @override
  void initState() {
    super.initState();
    _request();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _image?.dispose();
    super.dispose();
  }

  void _change(DevelopSettings s) {
    setState(() => _s = s);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 80), _request);
  }

  Future<void> _request() async {
    final clip = _clip;
    if (clip == null) return;
    final gen = ++_gen;
    setState(() => _busy = true);
    try {
      final p = await widget.controller.engine.preview(clip, _frame, _s);
      if (!mounted || gen != _gen) return;
      setState(() {
        _preview = p;
        _error = null;
        _busy = false;
      });
      final img = await _decode(p);
      if (!mounted || gen != _gen) {
        img?.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = img;
      });
    } on VideoRawError catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _error = e.code;
        _busy = false;
      });
    }
  }

  Future<ui.Image?> _decode(PreviewFrame p) {
    if (p.width <= 0 || p.rgba.length < p.width * p.height * 4) {
      return Future.value(null);
    }
    final done = Completer<ui.Image?>();
    ui.decodeImageFromPixels(
      p.rgba,
      p.width,
      p.height,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  String _signed(double v, int digits) =>
      '${v >= 0 ? '+' : ''}${v.toStringAsFixed(digits).replaceAll('.', ',')}';

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final clip = _clip;
    final frames = _preview?.frames ?? clip?.frameCount ?? 0;
    return BenchPage(
      title: l.vrDevelopTitle,
      actions: [
        TextButton(
          key: const ValueKey('vrToExport'),
          onPressed: clip == null
              ? null
              : () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => ExportScreen(
                      controller: widget.controller,
                      clipId: widget.clipId,
                      settings: _s,
                    ),
                  ),
                ),
          child: Text(
            l.vrExport,
            style: LabType.label.copyWith(color: LabColors.accent),
          ),
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          Space.gutter,
          0,
          Space.gutter,
          Space.xl,
        ),
        children: [
          ClipRRect(
            borderRadius: Radii.smAll,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_image case final img?)
                    RawImage(image: img, fit: BoxFit.cover)
                  else
                    const ClipPlaceholder(),
                  if (_busy)
                    const Positioned(
                      right: 6,
                      top: 6,
                      child: SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Text(
                      clip == null ? '' : _timecode(_frame, clip),
                      style: LabType.badge.copyWith(
                        color: Colors.white,
                        fontFeatures: LabType.tabular,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: BenchStatus(
                videoErrorText(l, _error),
                color: BenchColors.warning,
              ),
            ),
          if (frames > 1)
            Slider(
              key: const ValueKey('vrFrame'),
              value: _frame.toDouble().clamp(0, (frames - 1).toDouble()),
              max: (frames - 1).toDouble(),
              onChanged: (v) => setState(() => _frame = v.round()),
              onChangeEnd: (_) => _request(),
            ),
          const SizedBox(height: Space.xs),
          SizedBox(
            height: 70,
            child: Row(
              children: [
                Expanded(
                  child: HistogramView(
                    label: l.vrHistogram,
                    bins: _preview?.histogram,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: WaveformView(
                    label: l.vrWaveform,
                    counts: _preview?.waveform,
                    columns: _preview?.columns ?? 0,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.sm),
          BenchSegments<RenderCurve>(
            values: RenderCurve.values,
            selected: _s.render,
            labelOf: (r) => switch (r) {
              RenderCurve.standard => l.vrRenderStandard,
              RenderCurve.log => l.vrRenderLog,
              RenderCurve.hdr => l.vrRenderHdr,
            },
            onChanged: (r) => _change(_s.copyWith(render: r)),
          ),
          const SizedBox(height: Space.sm),
          _Knob(
            keyName: 'vrExposure',
            label: l.vrExposure,
            value: _s.exposureEv,
            min: -2,
            max: 2,
            divisions: 40,
            text: '${_signed(_s.exposureEv, 1)} EV',
            onChanged: (v) => _change(_s.copyWith(exposureEv: v)),
          ),
          _Knob(
            keyName: 'vrKelvin',
            label: l.vrBalance,
            value: _s.kelvin.toDouble(),
            min: 2500,
            max: 10000,
            divisions: 75,
            text: '${_s.kelvin} K',
            onChanged: (v) => _change(_s.copyWith(kelvin: v.round())),
          ),
          _Knob(
            keyName: 'vrTint',
            label: l.vrTint,
            value: _s.tint.toDouble(),
            min: -50,
            max: 50,
            divisions: 100,
            text: _signed(_s.tint.toDouble(), 0),
            onChanged: (v) => _change(_s.copyWith(tint: v.round())),
          ),
          const SizedBox(height: Space.sm),
          Row(
            children: [
              BenchLabel(l.vrCurve),
              const SizedBox(width: Space.xs),
              Expanded(
                child: Text(
                  l.vrCurveHint,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LabType.caption.copyWith(color: BenchColors.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.xxs),
          AspectRatio(
            aspectRatio: 2,
            child: ToneCurveEditor(
              label: l.vrCurve,
              points: _s.curve,
              onChanged: (pts) => _change(_s.copyWith(curve: pts)),
            ),
          ),
          const SizedBox(height: Space.sm),
          BenchLabel(l.vrLens),
          _LensSwitch(
            keyName: 'vrLensVignetting',
            label: l.vrLensVignetting,
            value: _s.lensVignetting,
            onChanged: (v) => _change(_s.copyWith(lensVignetting: v)),
          ),
          _LensSwitch(
            keyName: 'vrLensDistortion',
            label: l.vrLensDistortion,
            value: _s.lensDistortion,
            onChanged: (v) => _change(_s.copyWith(lensDistortion: v)),
          ),
          _LensSwitch(
            keyName: 'vrLensCa',
            label: l.vrLensCa,
            value: _s.lensCa,
            onChanged: (v) => _change(_s.copyWith(lensCa: v)),
          ),
        ],
      ),
    );
  }

  static String _timecode(int frame, RawClip clip) {
    final rate = clip.kind == ClipKind.burst ? 4.7 : clip.fps;
    final secs = frame / rate;
    final f = (frame % rate.round()).toString().padLeft(2, '0');
    final s = secs.floor() % 60, m = secs ~/ 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}:$f';
  }
}

/// One lens correction on or off (it acts only when the clip has lens parameters).
class _LensSwitch extends StatelessWidget {
  const _LensSwitch({
    required this.keyName,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String keyName;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: LabType.caption.copyWith(color: BenchColors.inkSoft),
          ),
        ),
        Switch(key: Key(keyName), value: value, onChanged: onChanged),
      ],
    );
  }
}

class _Knob extends StatelessWidget {
  const _Knob({
    required this.keyName,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.text,
    required this.onChanged,
  });

  final String keyName;
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String text;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 74,
          child: Text(
            label,
            style: LabType.caption.copyWith(color: BenchColors.inkSoft),
          ),
        ),
        Expanded(
          child: Slider(
            key: ValueKey(keyName),
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 70,
          child: Text(
            text,
            textAlign: TextAlign.right,
            style: LabType.code.copyWith(
              color: BenchColors.ink,
              fontWeight: FontWeight.w700,
              fontFeatures: LabType.tabular,
            ),
          ),
        ),
      ],
    );
  }
}
