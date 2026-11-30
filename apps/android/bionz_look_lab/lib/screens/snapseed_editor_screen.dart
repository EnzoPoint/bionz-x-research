import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/look_models.dart';
import '../models/sync_models.dart';
import '../services/sync_bridge.dart';
import '../ui/camera_art.dart';
import '../ui/lab_icons.dart';
import '../ui/lab_widgets.dart';
import '../ui/local_assets.dart';
import '../ui/motion.dart';
import '../ui/photo_widgets.dart';
import '../ui/shader_maps.dart';
import '../ui/tokens.dart';

/// The editor photo on the GPU, with its halation and Structure maps.
class _GpuPhoto {
  const _GpuPhoto(this.photo, this.glow, this.mean);

  final ui.Image photo;
  final ui.Image glow;
  final ui.Image mean;

  void dispose() {
    photo.dispose();
    glow.dispose();
    mean.dispose();
  }
}

class _ShaderRenderState {
  const _ShaderRenderState({
    required this.preset,
    required this.splitMode,
    required this.splitPos,
    required this.isLog2,
  });

  final LookPreset preset;
  final int splitMode; // 0 = graded, 1 = split, 2 = original
  final double splitPos;
  final bool isLog2;
}

/// Zero-lag GPU Impeller GLSL + 14-bit RAW Develop & SpektraFilm studio editor.
class SnapseedEditorScreen extends StatefulWidget {
  const SnapseedEditorScreen({
    super.key,
    required this.bridge,
    required this.file,
    required this.initialCatalog,
    this.initialPreset,
    this.onCatalogChanged,
    this.placeholder,
    this.heroTag,
  });

  final SyncBridge bridge;
  final SyncedFile file;
  final LookCatalog initialCatalog;
  final LookPreset? initialPreset;
  final ValueChanged<LookCatalog>? onCatalogChanged;

  /// Grid thumbnail shown while the photo loads, and the hero tag it shares
  /// with the grid so the photo flies into the editor.
  final Uint8List? placeholder;
  final String? heroTag;

  @override
  State<SnapseedEditorScreen> createState() => _SnapseedEditorScreenState();
}

class _SnapseedEditorScreenState extends State<SnapseedEditorScreen> {
  late LookCatalog _catalog;
  late LookPreset _preset;
  late SyncedFile _liveFile;

  ToolCategory _category = ToolCategory.light;
  AdjustParam _activeParam = AdjustParam.exposure;

  final List<LookPreset> _history = [];
  int _historyIdx = -1;

  // GPU Shader session state
  ui.FragmentProgram? _shaderProgram;
  RawEditorSession? _rawSession;
  _GpuPhoto? _gpu;
  late final ValueNotifier<_ShaderRenderState> _shaderState;

  // Headless test / fallback state
  Uint8List? _originalBytes;
  Uint8List? _previewBytes;
  HistogramData? _histogram;

  bool _loading = true;
  bool _exporting = false;
  bool _comparingOriginal = false;
  bool _splitCompare = false;
  double _splitPos = 0.5;
  bool _showHistogram = true;

  Timer? _histThrottle;
  Timer? _fallbackDebounce;
  StreamSubscription<SyncSnapshot>? _eventSub;
  int _loadTicket = 0;

  @override
  void initState() {
    super.initState();
    _liveFile = widget.file;
    _catalog = widget.initialCatalog;
    final auto = _catalog.findPreset(_catalog.autoApplyPresetId);
    _preset = (widget.initialPreset ??
            auto ??
            (_catalog.presets.isNotEmpty
                ? _catalog.presets.first
                : const LookPreset(
                    id: 'builtin_portra_400',
                    name: 'Kodak Portra 400',
                  )))
        .copyWith();
    _shaderState = ValueNotifier<_ShaderRenderState>(
      _ShaderRenderState(
        preset: _preset,
        splitMode: 0,
        splitPos: _splitPos,
        isLog2: false,
      ),
    );
    _pushHistory(_preset);

    _eventSub = widget.bridge.events.listen((snap) {
      for (final f in snap.recentFiles) {
        // The same camera file: a preview opened from a camera tile is
        // named by folder and card name, its full file by its shown name.
        if (f.cardKey == _liveFile.cardKey) {
          final upgraded = _liveFile.isPreview && !f.isPreview;
          if (f.crc32Hex != _liveFile.crc32Hex || f.sizeBytes != _liveFile.sizeBytes) {
            if (!mounted) return;
            setState(() => _liveFile = f);
            if (upgraded) {
              _loadInitialFrames();
            }
          }
          break;
        }
      }
    });

    _initAndLoad();
  }

  @override
  void dispose() {
    _histThrottle?.cancel();
    _fallbackDebounce?.cancel();
    _eventSub?.cancel();
    _shaderState.dispose();
    _gpu?.dispose();
    super.dispose();
  }

  Future<void> _initAndLoad() async {
    try {
      _shaderProgram ??= await ui.FragmentProgram.fromAsset(
        'shaders/spektrafilm_raw.frag',
      );
    } catch (_) {
      // Headless widget tests without compiled shader asset use fallback path.
      _shaderProgram = null;
    }
    await _loadInitialFrames();
  }

  void _syncShaderNotifier() {
    final mode = _comparingOriginal ? 2 : (_splitCompare ? 1 : 0);
    _shaderState.value = _ShaderRenderState(
      preset: _preset,
      splitMode: mode,
      splitPos: _splitPos,
      isLog2: _rawSession?.isLog2 ?? false,
    );
  }

  void _pushHistory(LookPreset p) {
    if (_historyIdx >= 0 && _historyIdx < _history.length - 1) {
      _history.removeRange(_historyIdx + 1, _history.length);
    }
    if (_history.isEmpty || _history.last.toMap().toString() != p.toMap().toString()) {
      _history.add(p.copyWith());
      _historyIdx = _history.length - 1;
    }
  }

  bool get _canUndo => _historyIdx > 0;
  bool get _canRedo => _historyIdx >= 0 && _historyIdx < _history.length - 1;

  void _undo() {
    if (!_canUndo) return;
    setState(() {
      _historyIdx--;
      _preset = _history[_historyIdx].copyWith();
    });
    _onLookMutated(immediateHist: true);
  }

  void _redo() {
    if (!_canRedo) return;
    setState(() {
      _historyIdx++;
      _preset = _history[_historyIdx].copyWith();
    });
    _onLookMutated(immediateHist: true);
  }

  void _resetAll() {
    final next = _preset.resetAdjustments(
      keepStockId: 'neutral',
      keepPaperId: 'neutral_scan',
    );
    setState(() => _preset = next);
    _pushHistory(next);
    _onLookMutated(immediateHist: true);
  }

  Future<ui.Image> _decodeRgbaImage(Uint8List bytes, int w, int h) {
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      bytes,
      w,
      h,
      ui.PixelFormat.rgba8888,
      c.complete,
    );
    return c.future;
  }

  Future<void> _loadInitialFrames() async {
    final ticket = ++_loadTicket;
    if (_shaderProgram != null) {
      final session = await widget.bridge.loadRawEditorSession(_liveFile.dcfName);
      if (!mounted || ticket != _loadTicket) return;
      if (session != null) {
        final maps = await ShaderMaps.buildInBackground(
          session.rgbaBytes,
          session.width,
          session.height,
          isLog2: session.isLog2,
        );
        final gpu = _GpuPhoto(
          await _decodeRgbaImage(session.rgbaBytes, session.width, session.height),
          await _decodeRgbaImage(maps.glow, maps.width, maps.height),
          await _decodeRgbaImage(maps.mean, maps.width, maps.height),
        );
        if (!mounted || ticket != _loadTicket) {
          gpu.dispose();
          return;
        }
        final old = _gpu;
        setState(() {
          _rawSession = session;
          _gpu = gpu;
          _loading = false;
        });
        old?.dispose();
        _syncShaderNotifier();
        _updateSampleHistogramNow();
        return;
      }
    }

    // Fallback (headless tests or unexpected platform failure)
    const neutral = LookPreset(
      id: '__neutral__',
      name: 'Original',
      stockId: 'neutral',
      paperId: 'neutral_scan',
      dirCouplers: 0,
      halation: 0,
      grain: 0,
    );
    final results = await Future.wait([
      widget.bridge.renderPhotoPreview(_liveFile.dcfName, neutral),
      _fetchFallbackRender(_liveFile.dcfName, _preset),
    ]);
    if (!mounted || ticket != _loadTicket) return;
    final orig = results[0] as Uint8List?;
    final graded = results[1] as PreviewRenderResult?;
    setState(() {
      if (orig != null) _originalBytes = orig;
      if (graded != null) {
        _previewBytes = graded.jpegBytes;
        _histogram = graded.histogram;
      } else if (orig != null) {
        _previewBytes ??= orig;
      }
      _loading = false;
    });
  }

  Future<PreviewRenderResult?> _fetchFallbackRender(String dcfName, LookPreset p) async {
    final withHist = await widget.bridge.renderPhotoPreviewWithHistogram(dcfName, p);
    if (withHist != null) return withHist;
    final bytes = await widget.bridge.renderPhotoPreview(dcfName, p);
    if (bytes == null) return null;
    return PreviewRenderResult(jpegBytes: bytes);
  }

  void _onLookMutated({bool immediateHist = false}) {
    if (_gpu != null && _shaderProgram != null) {
      _syncShaderNotifier();
      if (immediateHist) {
        _histThrottle?.cancel();
        _updateSampleHistogramNow();
      } else {
        _scheduleSampleHistogram();
      }
      return;
    }

    _fallbackDebounce?.cancel();
    _fallbackDebounce = Timer(const Duration(milliseconds: 45), () async {
      final res = await _fetchFallbackRender(_liveFile.dcfName, _preset);
      if (!mounted || res == null) return;
      setState(() {
        _previewBytes = res.jpegBytes;
        if (res.histogram != null) _histogram = res.histogram;
      });
    });
  }

  void _scheduleSampleHistogram() {
    if (!_showHistogram || _rawSession == null) return;
    if (_histThrottle?.isActive ?? false) return;
    _histThrottle = Timer(const Duration(milliseconds: 80), () {
      if (mounted) _updateSampleHistogramNow();
    });
  }

  void _updateSampleHistogramNow() {
    final s = _rawSession;
    if (s == null || s.histRgb.isEmpty || !_showHistogram) return;
    final hist = _computeFastSampleHistogram(s, _preset);
    if (!mounted) return;
    setState(() => _histogram = hist);
  }

  void _selectCategory(ToolCategory cat) {
    setState(() {
      _category = cat;
      final params = AdjustParam.forCategory(cat);
      if (params.isNotEmpty && !params.contains(_activeParam)) {
        _activeParam = params.first;
      }
    });
  }

  void _applyStock(FilmStockInfo stock) {
    final next = _preset.copyWith(
      stockId: stock.id,
      dirCouplers: stock.defaultDirCouplers,
      halation: stock.defaultHalation,
      grain: stock.defaultGrain,
    );
    setState(() => _preset = next);
    _pushHistory(next);
    _onLookMutated(immediateHist: true);
  }

  void _applyPaper(PrintPaperInfo paper) {
    final next = _preset.copyWith(paperId: paper.id);
    setState(() => _preset = next);
    _pushHistory(next);
    _onLookMutated(immediateHist: true);
  }

  void _applyPreset(LookPreset p) {
    final next = p.copyWith();
    setState(() => _preset = next);
    _pushHistory(next);
    _onLookMutated(immediateHist: true);
  }

  void _updateSliderLive(int newValue) {
    if (newValue == _preset.valueOf(_activeParam)) return;
    setState(() {
      _preset = _preset.withParam(_activeParam, newValue);
    });
    _onLookMutated(immediateHist: false);
  }

  void _commitSlider() {
    _pushHistory(_preset);
    _updateSampleHistogramNow();
  }

  void _resetActiveParam() {
    final next = _preset.withParam(_activeParam, 0);
    setState(() => _preset = next);
    _pushHistory(next);
    _onLookMutated(immediateHist: true);
  }

  Future<void> _exportPhoto() async {
    if (_exporting) return;
    // Opened on the camera's preview: the full photo is not on the phone yet,
    // and a low-resolution export must not pass for the final one.
    if (_liveFile.isPreview) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.exportNeedsFullPhoto)),
        );
      return;
    }
    setState(() => _exporting = true);
    try {
      final res = await widget.bridge.exportGradedPhoto(
        _liveFile.dcfName,
        _preset,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.localPath.isNotEmpty
                ? context.l10n.savedPhoto(res.localPath, res.elapsedMs)
                : context.l10n.gradedExported,
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _exporting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.exportFailed('$e'))),
      );
    }
  }

  Future<void> _promptSavePreset() async {
    final l = context.l10n;
    final nameCtrl = TextEditingController(
      text: _preset.builtIn ? l.presetCopyName(_preset.name) : _preset.name,
    );
    bool setAuto = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(l.savePresetTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: l.presetNameLabel,
                  hintText: l.presetNameHint,
                ),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l.presetAutoApply),
                value: setAuto,
                onChanged: (v) => setDialogState(() => setAuto = v ?? true),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l.save),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    final customName =
        nameCtrl.text.trim().isEmpty ? l.presetDefaultName : nameCtrl.text.trim();
    final newId = _preset.builtIn
        ? 'custom_${DateTime.now().millisecondsSinceEpoch}'
        : _preset.id;
    final toSave = _preset.copyWith(
      id: newId,
      name: customName,
      builtIn: false,
    );

    var nextCatalog = await widget.bridge.saveLookPreset(toSave);
    if (setAuto) {
      nextCatalog = await widget.bridge.setAutoApplyPreset(toSave.id);
    }
    if (!mounted) return;
    setState(() {
      _catalog = nextCatalog;
      _preset = toSave;
    });
    _pushHistory(toSave);
    widget.onCatalogChanged?.call(nextCatalog);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          setAuto ? l.presetSavedAuto(customName) : l.presetSaved(customName),
        ),
      ),
    );
  }

  /// Preset actions: the former Presets dock (Save Preset, Reset), in the
  /// mockup's floating sheet.
  Future<void> _openPresetsSheet() async {
    final auto = _catalog.findPreset(_catalog.autoApplyPresetId);
    final l = context.l10n;
    final action = await showFloatingSheet<String>(
      context,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.md,
          Space.lg,
          Space.md,
          Space.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 72,
                height: 72,
                decoration: const BoxDecoration(
                  color: LabColors.background,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: const BoxDecoration(
                    color: LabColors.ink,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: const ApertureIcon(
                    size: 22,
                    color: LabColors.surface,
                    strokeWidth: 1.6,
                  ),
                ),
              ),
            ),
            const SizedBox(height: Space.md),
            Text(
              l.presetsSheetTitle,
              textAlign: TextAlign.center,
              style: LabType.heading.copyWith(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: Space.xxs),
            Text(
              l.presetsSheetBody,
              textAlign: TextAlign.center,
              style: LabType.body.copyWith(fontSize: 13, color: LabColors.muted),
            ),
            const SizedBox(height: Space.md),
            DividerLabel(l.presetsSheetDivider),
            const SizedBox(height: Space.sm),
            SheetOption(
              glyph: LabGlyph.bookmarkPlus,
              title: l.savePreset,
              detail: l.savePresetDetail,
              onTap: () => Navigator.of(ctx).pop('save'),
            ),
            const SizedBox(height: Space.xs),
            SheetOption(
              glyph: LabGlyph.reset,
              title: l.reset,
              detail: l.resetDetail,
              onTap: () => Navigator.of(ctx).pop('reset'),
            ),
            const SizedBox(height: Space.md),
            Text(
              auto == null
                  ? l.autoApplyOffShort
                  : l.autoApplyOnArrival(auto.name),
              textAlign: TextAlign.center,
              style: LabType.caption,
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'save') {
      await _promptSavePreset();
    } else if (action == 'reset') {
      _resetAll();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (ctx, c) {
            // Unfolded phone in landscape: photo on the left, tools in a
            // side panel.
            if (c.maxWidth >= Breakpoints.wide && c.maxWidth > c.maxHeight) {
              return Column(
                children: [
                  _buildTopBar(),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: Space.md),
                            child: _buildCanvas(),
                          ),
                        ),
                        SizedBox(
                          width: 390,
                          child: Column(
                            children: [
                              const Spacer(),
                              _buildInfoRow(),
                              _buildLooksRow(),
                              _buildCategoryPanel(),
                              _buildToolBar(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }
            // Phone, and portrait tablets with the tools kept to a column.
            Widget limit(Widget w) => c.maxWidth >= Breakpoints.medium
                ? MaxWidth(child: w)
                : w;
            return Column(
              children: [
                _buildTopBar(),
                Expanded(child: _buildCanvas()),
                limit(_buildInfoRow()),
                limit(_buildLooksRow()),
                limit(_buildCategoryPanel()),
                _buildToolBar(),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.xs,
        Space.gutter,
        Space.sm,
      ),
      child: Row(
        children: [
          RoundIconButton(
            glyph: LabGlyph.close,
            tooltip: context.l10n.editorCancel,
            onPressed: _exporting ? null : () => Navigator.pop(context),
          ),
          const SizedBox(width: Space.xs),
          RoundIconButton(
            glyph: LabGlyph.undo,
            tooltip: context.l10n.editorUndo,
            onPressed: _canUndo ? _undo : null,
          ),
          const SizedBox(width: Space.xs),
          RoundIconButton(
            glyph: LabGlyph.redo,
            tooltip: context.l10n.editorRedo,
            onPressed: _canRedo ? _redo : null,
          ),
          const Spacer(),
          OutlinedButton(
            onPressed: _exporting ? null : _exportPhoto,
            style: OutlinedButton.styleFrom(
              backgroundColor: LabColors.surface,
              shape: const StadiumBorder(),
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: Space.lg - 2),
            ),
            child: Text(context.l10n.editorExport),
          ),
        ],
      ),
    );
  }

  /// "PORTRA 400" from "Kodak Portra 400".
  String get _filmTag =>
      _stockDisplayName(_preset.stockId).replaceFirst('Kodak ', '').toUpperCase();

  Widget _hero(Widget child) {
    final tag = Motion.heroTag(context, widget.heroTag);
    return tag == null ? child : Hero(tag: tag, child: child);
  }

  /// Photo with crop-corner marks and the film tag hugging its real bounds.
  Widget _framed(Widget photo) {
    return Stack(
      children: [
        _hero(ClipRRect(borderRadius: Radii.mdAll, child: photo)),
        const Positioned.fill(
          child: IgnorePointer(child: CustomPaint(painter: _CropCornersPainter())),
        ),
        if (!_comparingOriginal)
          Positioned(
            top: Space.sm,
            left: 0,
            right: 0,
            child: IgnorePointer(child: Center(child: _tag(_filmTag))),
          ),
      ],
    );
  }

  Widget _buildCanvas() {
    final hasGpu = _gpu != null && _shaderProgram != null;
    final shownBytes = _comparingOriginal ? _originalBytes : _previewBytes;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.gutter - Space.xs),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_loading && widget.placeholder != null)
            Padding(
              padding: const EdgeInsets.all(Space.xs),
              child: Center(
                child: _hero(
                  ClipRRect(
                    borderRadius: Radii.mdAll,
                    child: Image.memory(
                      widget.placeholder!,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
              ),
            )
          else if (_loading)
            const Center(
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (hasGpu)
            _buildGpuCanvas(_gpu!, _shaderProgram!)
          else if (shownBytes == null)
            const Center(
              child: LabIcon(LabGlyph.gallery, size: 40, color: LabColors.tick),
            )
          else if (_splitCompare && _originalBytes != null && _previewBytes != null)
            _buildFallbackSplitCompare(_originalBytes!, _previewBytes!)
          else
            InteractiveViewer(
              minScale: 1.0,
              maxScale: 4.5,
              child: Padding(
                padding: const EdgeInsets.all(Space.xs),
                child: Center(
                  child: _framed(
                    Image.memory(
                      shownBytes,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
              ),
            ),
          if (_comparingOriginal)
            Positioned(
              top: Space.md,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: _tag(
                    (_rawSession?.isTrueRaw ?? false)
                        ? context.l10n.tagOriginalRaw
                        : context.l10n.tagOriginal,
                    strong: true,
                  ),
                ),
              ),
            ),
          if (_exporting)
            const Positioned(
              top: Space.md,
              left: Space.md,
              child: SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: LabColors.surface,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildGpuCanvas(_GpuPhoto gpu, ui.FragmentProgram program) {
    final aspect = gpu.photo.width / math.max(1, gpu.photo.height);
    Widget painted = AspectRatio(
      aspectRatio: aspect,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _SpektraShaderPainter(
            program: program,
            gpu: gpu,
            stateNotifier: _shaderState,
          ),
        ),
      ),
    );

    if (_splitCompare) {
      return Padding(
        padding: const EdgeInsets.all(Space.xs),
        child: Center(
          child: AspectRatio(
            aspectRatio: aspect,
            child: LayoutBuilder(
              builder: (ctx, constraints) {
                final w = constraints.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragUpdate: (d) {
                    if (w <= 0) return;
                    _splitPos = (_splitPos + d.delta.dx / w).clamp(0.06, 0.94);
                    _syncShaderNotifier();
                    setState(() {});
                  },
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(borderRadius: Radii.mdAll, child: painted),
                      ..._splitOverlay(w, constraints.maxHeight, 10),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    return InteractiveViewer(
      minScale: 1.0,
      maxScale: 5.0,
      child: Padding(
        padding: const EdgeInsets.all(Space.xs),
        child: Center(child: _framed(painted)),
      ),
    );
  }

  Widget _buildFallbackSplitCompare(Uint8List original, Uint8List graded) {
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final w = constraints.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (d) {
            if (w <= 0) return;
            setState(() {
              _splitPos = (_splitPos + d.delta.dx / w).clamp(0.08, 0.92);
            });
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Padding(
                padding: const EdgeInsets.all(Space.xs),
                child: Center(
                  child: Image.memory(graded, fit: BoxFit.contain, gaplessPlayback: true),
                ),
              ),
              ClipRect(
                clipper: _LeftSplitClipper(_splitPos),
                child: Padding(
                  padding: const EdgeInsets.all(Space.xs),
                  child: Center(
                    child: Image.memory(original, fit: BoxFit.contain, gaplessPlayback: true),
                  ),
                ),
              ),
              ..._splitOverlay(w, constraints.maxHeight, 14),
            ],
          ),
        );
      },
    );
  }

  /// Divider line, drag handle and the two labels of the split view.
  List<Widget> _splitOverlay(double w, double h, double inset) {
    return [
      Positioned(
        left: w * _splitPos - 1,
        top: 0,
        bottom: 0,
        child: Container(width: 2, color: LabColors.surface),
      ),
      Positioned(
        left: (w * _splitPos - 15).clamp(0.0, math.max(0.0, w - 30)),
        top: h * 0.5 - 15,
        child: Container(
          width: 30,
          height: 30,
          decoration: const BoxDecoration(
            color: LabColors.surface,
            shape: BoxShape.circle,
          ),
          child: const Center(child: LabIcon(LabGlyph.split, size: 16)),
        ),
      ),
      Positioned(
        bottom: inset,
        left: inset,
        child: _tag(context.l10n.tagOriginal),
      ),
      Positioned(bottom: inset, right: inset, child: _tag('SPEKTRAFILM')),
    ];
  }

  Widget _tag(String text, {bool strong = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.xs, vertical: 4),
      decoration: BoxDecoration(
        color: LabColors.ink.withValues(alpha: strong ? 0.85 : 0.5),
        borderRadius: Radii.pillAll,
      ),
      child: Text(
        text,
        style: LabType.badge.copyWith(
          color: LabColors.surface,
          letterSpacing: 1.0,
        ),
      ),
    );
  }

  Widget _buildInfoRow() {
    final bool trueRaw = _rawSession?.isTrueRaw ?? false;
    final badgeText = _liveFile.isPreview
        ? context.l10n.badgePreviewRaw
        : (_liveFile.isRaw ? (trueRaw ? '14-BIT RAW' : 'RAW') : 'JPG');

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.gutter,
        Space.sm,
        Space.gutter,
        Space.xxs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _liveFile.dcfName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LabType.code.copyWith(
                    fontSize: 13,
                    color: LabColors.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    LabBadge(
                      badgeText,
                      outlined: true,
                      background: LabColors.surface,
                      color: _liveFile.isPreview ? LabColors.warning : LabColors.ink,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        _stockDisplayName(_preset.stockId),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: LabType.caption,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_showHistogram && _histogram != null && !_loading) ...[
            const SizedBox(width: Space.xs),
            SizedBox(
              width: 56,
              height: 28,
              child: IgnorePointer(
                child: CustomPaint(painter: _HistogramPainter(_histogram!)),
              ),
            ),
          ],
          const SizedBox(width: Space.sm),
          RoundIconButton(
            glyph: LabGlyph.histogram,
            tooltip: context.l10n.tooltipHistogram,
            active: _showHistogram,
            size: 36,
            onPressed: () {
              setState(() => _showHistogram = !_showHistogram);
              if (_showHistogram) _updateSampleHistogramNow();
            },
          ),
          const SizedBox(width: 6),
          RoundIconButton(
            glyph: LabGlyph.split,
            tooltip: context.l10n.tooltipSplit,
            active: _splitCompare,
            size: 36,
            onPressed: () {
              setState(() => _splitCompare = !_splitCompare);
              _syncShaderNotifier();
            },
          ),
          const SizedBox(width: 6),
          Listener(
            onPointerDown: (_) {
              setState(() => _comparingOriginal = true);
              _syncShaderNotifier();
            },
            onPointerUp: (_) {
              setState(() => _comparingOriginal = false);
              _syncShaderNotifier();
            },
            onPointerCancel: (_) {
              setState(() => _comparingOriginal = false);
              _syncShaderNotifier();
            },
            child: Tooltip(
              message: context.l10n.tooltipHoldOriginal,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: _comparingOriginal ? LabColors.ink : LabColors.surface,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: _comparingOriginal ? LabColors.ink : LabColors.line,
                  ),
                ),
                child: Center(
                  child: LabIcon(
                    LabGlyph.eye,
                    size: 18,
                    color: _comparingOriginal ? LabColors.surface : LabColors.ink,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Round swatches, as in the mockup: the saved looks (presets), or the
  /// film stocks while the Film tool is open. Each shows the stock's
  /// reference photo when one is bundled, its film speed otherwise.
  Widget _buildLooksRow() {
    final film = _category == ToolCategory.film;
    final count = film ? _catalog.stocks.length : _catalog.presets.length;
    return SizedBox(
      height: 90,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(Space.gutter, Space.xs, Space.gutter, 0),
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(width: Space.xxs),
        itemBuilder: (ctx, idx) {
          if (film) {
            final stock = _catalog.stocks[idx];
            final speed = filmSpeed(stock.name);
            return _LookSwatch(
              name: _swatchName(stock.name, speed),
              speed: speed,
              asset: lookReferenceAsset(stock.id),
              selected: stock.id == _preset.stockId,
              autoApply: false,
              onTap: () => _applyStock(stock),
            );
          }
          final p = _catalog.presets[idx];
          final speed = filmSpeed(_stockDisplayName(p.stockId));
          return _LookSwatch(
            name: _swatchName(p.name, speed),
            speed: speed,
            asset: lookReferenceAsset(p.stockId),
            selected: p.id == _preset.id,
            autoApply: p.id == _catalog.autoApplyPresetId,
            onTap: () => _applyPreset(p),
          );
        },
      ),
    );
  }

  Widget _buildCategoryPanel() {
    final film = _category == ToolCategory.film;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.xxs),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (film)
            _tabStrip(prefix: context.l10n.paperLabel, [
              for (final paper in _catalog.papers)
                TextTab(
                  label: paper.name,
                  selected: paper.id == _preset.paperId,
                  onTap: () => _applyPaper(paper),
                ),
            ]),
          _buildParamSelectorAndSlider(AdjustParam.forCategory(_category)),
        ],
      ),
    );
  }

  Widget _tabStrip(List<Widget> tabs, {String? prefix}) {
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.gutter - Space.xs),
        children: [
          if (prefix != null)
            Padding(
              padding: const EdgeInsets.only(left: Space.xs, right: Space.xxs, bottom: 7),
              child: Center(child: Text(prefix, style: LabType.divider)),
            ),
          ...tabs,
        ],
      ),
    );
  }

  Widget _buildParamSelectorAndSlider(List<AdjustParam> params) {
    final val = _preset.valueOf(_activeParam);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _tabStrip([
          for (final p in params)
            TextTab(
              label: _preset.valueOf(p) == 0
                  ? context.l10n.param(p)
                  : '${context.l10n.param(p)} ${p.formatValue(_preset.valueOf(p))}',
              selected: p == _activeParam,
              onTap: () => setState(() => _activeParam = p),
            ),
        ]),
        const SizedBox(height: Space.xs),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.gutter),
          child: Row(
            children: [
              Text(
                '${context.l10n.param(_activeParam)} ${_activeParam.formatValue(val)}',
                style: LabType.label.copyWith(fontFeatures: LabType.tabular),
              ),
              const Spacer(),
              TextLink(context.l10n.resetZero, onTap: _resetActiveParam),
            ],
          ),
        ),
        GestureDetector(
          onDoubleTap: _resetActiveParam,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.md),
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 16,
                trackShape: _DialTrackShape(
                  min: _activeParam.min,
                  max: _activeParam.max,
                ),
                thumbShape: const _DialThumbShape(),
                overlayShape: SliderComponentShape.noOverlay,
                activeTrackColor: LabColors.ink,
                inactiveTrackColor: LabColors.tick,
                thumbColor: LabColors.ink,
              ),
              child: Slider(
                min: _activeParam.min.toDouble(),
                max: _activeParam.max.toDouble(),
                value: val.toDouble(),
                onChanged: (d) => _updateSliderLive(d.round()),
                onChangeEnd: (_) => _commitSlider(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildToolBar() {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return SizedBox(
      height: 78 + bottomInset,
      child: Stack(
        children: [
          const Positioned(
            left: 0,
            right: 0,
            top: 20,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: LabColors.surface,
                border: Border(top: BorderSide(color: LabColors.line)),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(bottom: bottomInset),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _toolItem(ToolCategory.film),
                _toolItem(ToolCategory.light),
                Expanded(child: _presetsButton()),
                _toolItem(ToolCategory.color),
                _toolItem(ToolCategory.detail),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolItem(ToolCategory cat) {
    final selected = cat == _category;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: context.l10n.tool(cat),
        excludeSemantics: true,
        child: Tooltip(
          message: context.l10n.tool(cat),
          excludeFromSemantics: true,
          child: InkResponse(
            onTap: () => _selectCategory(cat),
            radius: 26,
            child: SizedBox(
              height: 58,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  LabIcon(
                    _categoryGlyph(cat),
                    size: 22,
                    color: selected ? LabColors.ink : LabColors.muted,
                    strokeWidth: selected ? 2.0 : 1.7,
                  ),
                  const SizedBox(height: 6),
                  StatusDot(
                    color: selected ? LabColors.ink : Colors.transparent,
                    size: 4,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Raised black aperture button: opens the preset actions.
  Widget _presetsButton() {
    return Semantics(
      button: true,
      label: context.l10n.toolPresets,
      excludeSemantics: true,
      child: Tooltip(
        message: context.l10n.toolPresets,
        excludeFromSemantics: true,
        child: Center(
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.only(bottom: Space.sm + 2),
            child: Material(
              color: LabColors.ink,
              shape: const CircleBorder(
                side: BorderSide(color: LabColors.background, width: 4),
              ),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _openPresetsSheet,
                child: const SizedBox.square(
                  dimension: 60,
                  child: Center(
                    child: ApertureIcon(
                      size: 24,
                      color: LabColors.surface,
                      strokeWidth: 1.6,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  LabGlyph _categoryGlyph(ToolCategory cat) {
    switch (cat) {
      case ToolCategory.presets:
        return LabGlyph.canister;
      case ToolCategory.film:
        return LabGlyph.film;
      case ToolCategory.light:
        return LabGlyph.sun;
      case ToolCategory.color:
        return LabGlyph.circles;
      case ToolCategory.detail:
        return LabGlyph.sliders;
    }
  }

  String _stockDisplayName(String stockId) {
    for (final s in _catalog.stocks) {
      if (s.id == stockId) return s.name;
    }
    return stockId;
  }

  /// The circle already shows the speed, so the name drops it and the
  /// brand: "Kodak Portra 400" -> "Portra", "Ilford HP5 Plus 400" ->
  /// "HP5 Plus", "Neutral Digital" -> "Neutral".
  static String _swatchName(String name, String speed) {
    if (!speed.contains(RegExp(r'\d'))) return name.split(' ').first;
    var n = name;
    for (final brand in const ['Kodak ', 'Fujichrome ', 'Fuji ', 'Ilford ']) {
      if (n.startsWith(brand)) n = n.substring(brand.length);
    }
    if (n.endsWith(' $speed')) n = n.substring(0, n.length - speed.length - 1);
    return n;
  }
}

/// A look as a round swatch: its reference photo (or the film speed) in the
/// circle, the name below. Ink double ring when selected, as in the mockup;
/// "AUTO" tag when it is the auto-apply look.
class _LookSwatch extends StatelessWidget {
  const _LookSwatch({
    required this.name,
    required this.speed,
    required this.asset,
    required this.selected,
    required this.autoApply,
    required this.onTap,
  });

  final String name;
  final String speed;
  final String asset;
  final bool selected;
  final bool autoApply;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: LabColors.surface,
      child: Center(
        child: Text(
          speed,
          style: LabType.label.copyWith(
            fontSize: speed.length > 3 ? 11.5 : 13.5,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            fontFeatures: LabType.tabular,
          ),
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 72,
          child: Column(
            children: [
              SizedBox(
                width: 54,
                height: 54,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      padding: EdgeInsets.all(selected ? 2.5 : 0),
                      decoration: BoxDecoration(
                        color: LabColors.surface,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? LabColors.ink : LabColors.line,
                          width: selected ? 2 : 1,
                        ),
                      ),
                      child: ClipOval(
                        child: LocalAssetImage(asset, fallback: fallback),
                      ),
                    ),
                    if (autoApply)
                      Positioned(
                        bottom: -5,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: LabBadge(
                            context.l10n.tagAuto,
                            background: LabColors.ink,
                            color: LabColors.surface,
                            fontSize: 8,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: Space.xs),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: LabType.caption.copyWith(
                  fontSize: 11,
                  color: selected ? LabColors.ink : LabColors.muted,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpektraShaderPainter extends CustomPainter {
  _SpektraShaderPainter({
    required this.program,
    required this.gpu,
    required this.stateNotifier,
  }) : super(repaint: stateNotifier);

  final ui.FragmentProgram program;
  final _GpuPhoto gpu;
  final ValueNotifier<_ShaderRenderState> stateNotifier;

  @override
  void paint(Canvas canvas, Size size) {
    final image = gpu.photo;
    final s = stateNotifier.value;
    final p = s.preset;
    final stock = FilmStockShaderSpec.of(p.stockId);
    final paper = PrintPaperShaderSpec.of(p.paperId);
    final shader = program.fragmentShader();

    int idx = 0;
    shader.setFloat(idx++, size.width);
    shader.setFloat(idx++, size.height);
    shader.setFloat(idx++, image.width.toDouble());
    shader.setFloat(idx++, image.height.toDouble());
    shader.setFloat(idx++, s.isLog2 ? 1.0 : 0.0);
    shader.setFloat(idx++, s.splitMode.toDouble());
    shader.setFloat(idx++, s.splitPos);

    shader.setFloat(idx++, p.exposure * 2.0 / 100.0);
    shader.setFloat(idx++, p.contrast / 100.0);
    shader.setFloat(idx++, p.highlights / 100.0);
    shader.setFloat(idx++, p.shadows / 100.0);
    shader.setFloat(idx++, p.whites / 100.0);
    shader.setFloat(idx++, p.blacks / 100.0);
    shader.setFloat(idx++, p.warmth / 100.0);
    shader.setFloat(idx++, p.tint / 100.0);
    shader.setFloat(idx++, p.vibrance / 100.0);
    shader.setFloat(idx++, p.saturation / 100.0);
    shader.setFloat(idx++, p.dirCouplers / 100.0);
    shader.setFloat(idx++, p.halation / 100.0);
    shader.setFloat(idx++, p.grain / 100.0);
    shader.setFloat(idx++, p.fade / 100.0);
    shader.setFloat(idx++, p.structure / 100.0);
    shader.setFloat(idx++, p.clarity / 100.0);
    shader.setFloat(idx++, p.sharpen / 100.0);
    shader.setFloat(idx++, p.vignette / 100.0);

    shader.setFloat(idx++, stock.id == 'neutral' ? 1.0 : 0.0);
    shader.setFloat(idx++, stock.isMono ? 1.0 : 0.0);
    for (final mv in stock.matrix) {
      shader.setFloat(idx++, mv);
    }
    shader.setFloat(idx++, stock.gammaR);
    shader.setFloat(idx++, stock.gammaG);
    shader.setFloat(idx++, stock.gammaB);
    shader.setFloat(idx++, stock.toe);
    shader.setFloat(idx++, stock.shoulder);
    for (final dv in stock.dirOffDiag) {
      shader.setFloat(idx++, dv);
    }
    shader.setFloat(idx++, stock.chromaGain);
    shader.setFloat(idx++, stock.grainSize);

    shader.setFloat(idx++, paper.contrast);
    shader.setFloat(idx++, paper.dMinR);
    shader.setFloat(idx++, paper.dMinG);
    shader.setFloat(idx++, paper.dMinB);
    shader.setFloat(idx++, paper.gainR);
    shader.setFloat(idx++, paper.gainG);
    shader.setFloat(idx++, paper.gainB);

    shader.setImageSampler(0, image);
    shader.setImageSampler(1, gpu.glow, filterQuality: FilterQuality.low);
    shader.setImageSampler(2, gpu.mean, filterQuality: FilterQuality.low);

    final paint = Paint()..shader = shader;
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), paint);
  }

  @override
  bool shouldRepaint(covariant _SpektraShaderPainter old) =>
      old.gpu != gpu || old.program != program;
}

HistogramData _computeFastSampleHistogram(RawEditorSession session, LookPreset p) {
  const bins = 64;
  final rCnt = List<int>.filled(bins, 0);
  final gCnt = List<int>.filled(bins, 0);
  final bCnt = List<int>.filled(bins, 0);
  final lCnt = List<int>.filled(bins, 0);

  final rgb = session.histRgb;
  if (rgb.length < 3) {
    return HistogramData(r: rCnt, g: gCnt, b: bCnt, l: lCnt);
  }

  final stock = FilmStockShaderSpec.of(p.stockId);
  final paper = PrintPaperShaderSpec.of(p.paperId);
  final bypass = stock.id == 'neutral';

  final evGain = math.pow(2.0, p.exposure * 2.0 / 100.0).toDouble();
  final warmth = p.warmth / 100.0;
  final tint = p.tint / 100.0;
  final wbR = evGain * (1.0 + warmth * 0.28 + tint * 0.08).clamp(0.45, 2.2);
  final wbG = evGain * (1.0 - warmth.abs() * 0.03 - tint * 0.16).clamp(0.45, 2.2);
  final wbB = evGain * (1.0 - warmth * 0.28 + tint * 0.08).clamp(0.45, 2.2);

  final hi = p.highlights / 100.0;
  final sh = p.shadows / 100.0;
  final wh = p.whites / 100.0;
  final bl = p.blacks / 100.0;
  final vib = p.vibrance / 100.0;
  final fadeLift = (p.fade / 100.0) * 0.085;
  final dirK = (p.dirCouplers / 100.0) * 0.65;
  final paperC = paper.contrast * (1.0 + p.contrast * 0.45 / 100.0);
  final satMul = stock.isMono
      ? 0.0
      : (stock.chromaGain * (1.0 + p.saturation * 0.70 / 100.0)).clamp(0.0, 2.2);

  double decodeByte(int b) {
    final c = b / 255.0;
    if (session.isLog2) {
      return (math.pow(2.0, c * 8.0) - 1.0) / 16.0;
    }
    return c <= 0.04045 ? (c / 12.92) : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  double hd(double x, double g) {
    if (x <= 0.0001) return 0.0;
    final boosted = x * (1.0 + stock.shoulder * 0.6);
    final comp = boosted / (boosted + 0.42 + stock.shoulder * 0.55);
    final mid = (comp * (1.42 + stock.shoulder * 0.55)).clamp(0.0, 1.35);
    final curved = (g - 1.0).abs() > 0.005 ? math.pow(mid, g).toDouble() : mid;
    return (curved + stock.toe * 0.025 * (1.0 - math.min(1.0, curved))).clamp(0.0, 1.35);
  }

  double paperMap(double v, double c, double g, double dMin) {
    final cc = c.clamp(0.55, 1.75);
    const pivot = 0.22;
    final x = v > 0.0001 ? pivot * math.pow(v / pivot, cc).toDouble() : 0.0;
    final soft = (x / (x + 0.85)) * 1.85;
    return (soft * g + dMin).clamp(0.0, 1.25);
  }

  int toBin(double lin) {
    final c = lin.clamp(0.0, 1.0);
    final s = c <= 0.0031308 ? 12.92 * c : (1.055 * math.pow(c, 1.0 / 2.4) - 0.055);
    return (s * 63.0 + 0.5).toInt().clamp(0, 63);
  }

  final m = stock.matrix;
  final dm = stock.dirOffDiag;
  for (var i = 0; i + 2 < rgb.length; i += 6) {
    var r = decodeByte(rgb[i]) * wbR;
    var g = decodeByte(rgb[i + 1]) * wbG;
    var b = decodeByte(rgb[i + 2]) * wbB;

    if (session.isLog2 && (hi < -0.01 || wh < -0.01)) {
      final rawLum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
      if (rawLum > 0.70) {
        final pull = (-hi * 0.55 - wh * 0.40).clamp(0.0, 0.95);
        final knee = 0.70 + (rawLum - 0.70) / (1.0 + pull * 2.4 * (rawLum - 0.70));
        final ks = knee / rawLum;
        r *= ks;
        g *= ks;
        b *= ks;
      }
    }

    if (!bypass) {
      final sr = math.max(0.0, m[0] * r + m[1] * g + m[2] * b);
      final sg = math.max(0.0, m[3] * r + m[4] * g + m[5] * b);
      final sb = math.max(0.0, m[6] * r + m[7] * g + m[8] * b);
      var dr = hd(sr, stock.gammaR);
      var dg = hd(sg, stock.gammaG);
      var db = hd(sb, stock.gammaB);
      if (dirK > 0.001 && !stock.isMono) {
        final inhR = dm[0] * dg + dm[1] * db;
        final inhG = dm[2] * dr + dm[3] * db;
        final inhB = dm[4] * dr + dm[5] * dg;
        dr = (dr - dirK * (inhR - dr * 0.25)).clamp(0.0, 1.35);
        dg = (dg - dirK * (inhG - dg * 0.25)).clamp(0.0, 1.35);
        db = (db - dirK * (inhB - db * 0.25)).clamp(0.0, 1.35);
      }
      r = paperMap(dr, paperC, paper.gainR, paper.dMinR);
      g = paperMap(dg, paperC, paper.gainG, paper.dMinG);
      b = paperMap(db, paperC, paper.gainB, paper.dMinB);
    } else {
      final nc = 1.0 + p.contrast * 0.45 / 100.0;
      r = paperMap(r.clamp(0.0, 1.35), nc, 1.0, 0.0);
      g = paperMap(g.clamp(0.0, 1.35), nc, 1.0, 0.0);
      b = paperMap(b.clamp(0.0, 1.35), nc, 1.0, 0.0);
    }

    final lum = (0.2126 * r + 0.7152 * g + 0.0722 * b).clamp(0.0, 1.5);
    if (lum > 0.0005 && (hi.abs() > 0.005 || sh.abs() > 0.005 || wh.abs() > 0.005 || bl.abs() > 0.005)) {
      final t = lum.clamp(0.0, 1.0);
      final omt = 1.0 - t;
      final shM = omt * omt;
      final hiM = t * t;
      final target = math.max(0.0, lum + sh * 0.24 * shM + hi * 0.22 * hiM + bl * 0.16 * shM * shM + wh * 0.20 * hiM * t);
      final sc = (target / lum).clamp(0.28, 2.8);
      r *= sc;
      g *= sc;
      b *= sc;
    }

    final postLum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    var effSat = satMul;
    if (!stock.isMono && vib.abs() > 0.005) {
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final satEst = maxC > 0.001 ? ((maxC - minC) / maxC).clamp(0.0, 1.0) : 0.0;
      final skin = (r > g && g > b) ? 0.55 : 1.0;
      effSat = (satMul * (1.0 + vib * 0.65 * (1.0 - satEst) * skin)).clamp(0.0, 2.4);
    }
    if (effSat != 1.0) {
      r = postLum + (r - postLum) * effSat;
      g = postLum + (g - postLum) * effSat;
      b = postLum + (b - postLum) * effSat;
    }
    if (fadeLift > 0.0) {
      final comp = 1.0 - fadeLift;
      r = r * comp + fadeLift * (1.0 + paper.dMinR * 4.0);
      g = g * comp + fadeLift * (1.0 + paper.dMinG * 4.0);
      b = b * comp + fadeLift * (1.0 + paper.dMinB * 4.0);
    }

    final ri = toBin(r);
    final gi = toBin(g);
    final bi = toBin(b);
    final li = toBin(0.2126 * r.clamp(0.0, 1.0) + 0.7152 * g.clamp(0.0, 1.0) + 0.0722 * b.clamp(0.0, 1.0));
    rCnt[ri]++;
    gCnt[gi]++;
    bCnt[bi]++;
    lCnt[li]++;
  }

  int peak = 1;
  for (var i = 1; i < bins - 1; i++) {
    if (rCnt[i] > peak) peak = rCnt[i];
    if (gCnt[i] > peak) peak = gCnt[i];
    if (bCnt[i] > peak) peak = bCnt[i];
    if (lCnt[i] > peak) peak = lCnt[i];
  }
  for (var i = 0; i < bins; i++) {
    rCnt[i] = ((rCnt[i] * 255) ~/ peak).clamp(0, 255);
    gCnt[i] = ((gCnt[i] * 255) ~/ peak).clamp(0, 255);
    bCnt[i] = ((bCnt[i] * 255) ~/ peak).clamp(0, 255);
    lCnt[i] = ((lCnt[i] * 255) ~/ peak).clamp(0, 255);
  }
  return HistogramData(r: rCnt, g: gCnt, b: bCnt, l: lCnt);
}

class _LeftSplitClipper extends CustomClipper<Rect> {
  const _LeftSplitClipper(this.fraction);
  final double fraction;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, 0, size.width * fraction.clamp(0.0, 1.0), size.height);

  @override
  bool shouldReclip(covariant _LeftSplitClipper old) => old.fraction != fraction;
}

class _HistogramPainter extends CustomPainter {
  const _HistogramPainter(this.hist);
  final HistogramData hist;

  @override
  void paint(Canvas canvas, Size size) {
    void drawChannel(List<int> bins, Color color) {
      if (bins.length < 2) return;
      final path = Path()..moveTo(0, size.height);
      final dx = size.width / (bins.length - 1);
      for (var i = 0; i < bins.length; i++) {
        final y = size.height - (bins[i] / 255.0) * (size.height - 2);
        path.lineTo(i * dx, y);
      }
      path.lineTo(size.width, size.height);
      path.close();
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill,
      );
    }

    drawChannel(hist.r, const Color(0x77EF4444));
    drawChannel(hist.g, const Color(0x7722C55E));
    drawChannel(hist.b, const Color(0x773B82F6));
    drawChannel(hist.l, const Color(0x55FFFFFF));
  }

  @override
  bool shouldRepaint(covariant _HistogramPainter old) => old.hist != hist;
}

/// L-shaped crop marks in the four corners of the photo.
class _CropCornersPainter extends CustomPainter {
  const _CropCornersPainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const inset = 8.0;
    final arm = math.min(16.0, size.shortestSide / 6);
    final p = Paint()
      ..color = LabColors.surface.withValues(alpha: 0.92)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.square;
    final l = inset, t = inset, r = size.width - inset, b = size.height - inset;
    canvas
      ..drawPath(
        Path()
          ..moveTo(l, t + arm)
          ..lineTo(l, t)
          ..lineTo(l + arm, t),
        p,
      )
      ..drawPath(
        Path()
          ..moveTo(r - arm, t)
          ..lineTo(r, t)
          ..lineTo(r, t + arm),
        p,
      )
      ..drawPath(
        Path()
          ..moveTo(l, b - arm)
          ..lineTo(l, b)
          ..lineTo(l + arm, b),
        p,
      )
      ..drawPath(
        Path()
          ..moveTo(r - arm, b)
          ..lineTo(r, b)
          ..lineTo(r, b - arm),
        p,
      );
  }

  @override
  bool shouldRepaint(covariant _CropCornersPainter old) => false;
}

/// Graduated ruler drawn as the slider track. Ticks between zero and the
/// current value are ink, the rest grey; the parameter's real scale is
/// printed under the five major ticks.
class _DialTrackShape extends SliderTrackShape with BaseSliderTrackShape {
  const _DialTrackShape({required this.min, required this.max});

  final int min;
  final int max;

  static const _ticks = 40;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final canvas = context.canvas;
    final zeroX = min < 0 ? rect.center.dx : rect.left;
    final lo = math.min(zeroX, thumbCenter.dx) - 0.5;
    final hi = math.max(zeroX, thumbCenter.dx) + 0.5;
    final on = Paint()..color = sliderTheme.activeTrackColor ?? LabColors.ink;
    final off = Paint()
      ..color = sliderTheme.inactiveTrackColor ?? LabColors.tick;

    for (var i = 0; i <= _ticks; i++) {
      final x = rect.left + rect.width * i / _ticks;
      final major = i % 10 == 0;
      final h = major
          ? rect.height
          : (i % 5 == 0 ? rect.height * 0.7 : rect.height * 0.42);
      final inRange = x >= lo && x <= hi;
      final t = i / _ticks;
      final edge = ((t < 0.5 ? t : 1 - t) / 0.18).clamp(0.0, 1.0);
      final base = inRange ? on.color : off.color;
      final paint = Paint()
        ..color = base.withValues(alpha: inRange ? 1.0 : 0.35 + 0.65 * edge)
        ..strokeWidth = major ? 1.6 : 1.1;
      canvas.drawLine(
        Offset(x, rect.bottom - h),
        Offset(x, rect.bottom),
        paint,
      );

      if (major) {
        final v = (min + (max - min) * i / _ticks).round();
        final text = (min < 0 && v > 0) ? '+$v' : '$v';
        final tp = TextPainter(
          text: TextSpan(
            text: text,
            style: LabType.caption.copyWith(
              fontSize: 10,
              color: v == 0 && min < 0 ? LabColors.ink : LabColors.muted,
              fontWeight: v == 0 && min < 0 ? FontWeight.w700 : FontWeight.w500,
              fontFeatures: LabType.tabular,
            ),
          ),
          textDirection: textDirection,
        )..layout();
        tp.paint(canvas, Offset(x - tp.width / 2, rect.bottom + 5));
      }
    }
  }
}

/// Dial needle: a thin ink line with a caret above the ruler.
class _DialThumbShape extends SliderComponentShape {
  const _DialThumbShape();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(14, 60);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final color = sliderTheme.thumbColor ?? LabColors.ink;
    final canvas = context.canvas;
    canvas.drawLine(
      center.translate(0, -14),
      center.translate(0, 9),
      Paint()
        ..color = color
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      Path()
        ..moveTo(center.dx - 5, center.dy - 22)
        ..lineTo(center.dx + 5, center.dy - 22)
        ..lineTo(center.dx, center.dy - 16)
        ..close(),
      Paint()..color = color,
    );
  }
}
