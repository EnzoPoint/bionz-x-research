import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../models/look_models.dart';
import '../models/sync_models.dart';
import '../ui/lab_widgets.dart';
import '../ui/local_assets.dart';
import '../ui/photo_widgets.dart';
import '../ui/tokens.dart';

/// Monitor, Film Sim and the LUT loader button are mock-ups with no camera
/// link yet, so users do not see them. Build with
/// `--dart-define=LOOKLAB_PREVIEW_SCREENS=true` to show them while working
/// on them.
const kShowPreviewScreens = bool.fromEnvironment('LOOKLAB_PREVIEW_SCREENS');

/// Looks: 3-mode camera & look studio:
/// 1) Live ISP (camera ISP color tuning, look/LUT loading, auto-apply & recent edits)
/// 2) Monitor (CinemaHUD-style live monitor placeholder with guides & scopes)
/// 3) Film Sim (analog film camera simulation mode placeholder)
/// Modes 2 and 3 and the LUT loader only show with [showPreviewScreens].
class LooksTab extends StatefulWidget {
  const LooksTab({
    super.key,
    required this.catalog,
    required this.files,
    required this.gradedNames,
    required this.thumbFor,
    required this.onSelectAutoApply,
    required this.onOpenPhoto,
    required this.onPhotoActions,
    this.snapshot,
    this.showPreviewScreens = kShowPreviewScreens,
  });

  final LookCatalog catalog;
  final List<SyncedFile> files;
  final Set<String> gradedNames;
  final ThumbLookup thumbFor;
  final ValueChanged<String?> onSelectAutoApply;
  final ValueChanged<SyncedFile> onOpenPhoto;
  final ValueChanged<SyncedFile> onPhotoActions;
  final SyncSnapshot? snapshot;
  final bool showPreviewScreens;

  @override
  State<LooksTab> createState() => _LooksTabState();
}

class _LooksTabState extends State<LooksTab> {
  static const _tilts = [-0.08, 0.06, -0.045, 0.07, -0.06, 0.05];

  int _mode = 0; // 0 = Live ISP, 1 = Monitor, 2 = Film Sim

  // Live ISP staged controls & real-time camera sync
  double _ispWarmth = 0;
  double _ispTint = 0;
  double _ispSaturation = 0;
  double _ispContrast = 0;
  double _ispHighlights = 0;
  double _ispShadows = 0;
  String? _loadedLutName;
  bool _ispSupported = false;
  bool _ispActive = false;
  bool _ispBusy = false;
  /// The last ISP status, worded when built so it follows the language.
  String Function(AppLocalizations l)? _ispStatus;
  List<int> _stockA0 = const [1024, 0, 0, 0, 1024, 0, 0, 0, 1024];
  Timer? _pushTimer;
  bool _pushInFlight = false;
  bool _pushPending = false;

  @override
  void initState() {
    super.initState();
    _syncIspStatus();
  }

  @override
  void didUpdateWidget(covariant LooksTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.snapshot?.host != oldWidget.snapshot?.host && !_ispSupported) {
      _syncIspStatus();
    }
  }

  @override
  void dispose() {
    _pushTimer?.cancel();
    super.dispose();
  }

  (String host, int port) _cameraEndpoint() {
    final s = widget.snapshot;
    final rawHost = s?.host ?? '';
    final host = (rawHost.isNotEmpty && rawHost != '127.0.0.1')
        ? rawHost
        : '192.168.122.1';
    final port = (s != null && s.port > 0) ? s.port : 8765;
    return (host, port);
  }

  Future<void> _syncIspStatus() async {
    final (host, port) = _cameraEndpoint();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client.get(host, port, '/isp/status');
      req.headers.set(HttpHeaders.connectionHeader, 'close');
      final res = await req.close();
      final body = await res.transform(utf8.decoder).join();
      final end = body.indexOf('}');
      final clean = end >= 0 ? body.substring(0, end + 1) : body;
      final decoded = jsonDecode(clean);
      if (!mounted || decoded is! Map) return;
      final sup = decoded['supported'] == true;
      final act = decoded['active'] == true;
      final stA0 = decoded['stock_a0'];
      final curA0 = decoded['a0'];
      List<int>? parsedStock;
      final src = (stA0 is List && stA0.length == 9) ? stA0 : curA0;
      if (src is List && src.length == 9) {
        final vals = src.map((e) => (e as num).round()).toList(growable: false);
        if (vals.any((v) => v != 0)) parsedStock = vals;
      }
      setState(() {
        _ispSupported = sup;
        _ispActive = act;
        if (parsedStock != null) _stockA0 = parsedStock;
        _ispStatus = sup
            ? (l) => l.ispStatusReady
            : (l) => l.ispStatusUnsupported;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _ispStatus = (l) => l.ispStatusOffline('$host:$port'));
      }
    } finally {
      client.close(force: true);
    }
  }

  List<int> _computeLiveA0(LookPreset? active) {
    final stockMat = active != null
        ? FilmStockShaderSpec.of(active.stockId).matrix
        : const [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0];
    final w = _ispWarmth / 100.0;
    final t = _ispTint / 100.0;
    final s = (1.0 + _ispSaturation / 100.0 * 0.75).clamp(0.0, 2.2);

    final wbR = (1.0 + w * 0.25 + t * 0.06).clamp(0.55, 1.8);
    final wbG = (1.0 - w.abs() * 0.03 - t * 0.14).clamp(0.55, 1.8);
    final wbB = (1.0 - w * 0.25 + t * 0.06).clamp(0.55, 1.8);

    const lr = 0.2126, lg = 0.7152, lb = 0.0722;
    final satMat = <double>[
      lr + (1.0 - lr) * s, lg * (1.0 - s), lb * (1.0 - s),
      lr * (1.0 - s), lg + (1.0 - lg) * s, lb * (1.0 - s),
      lr * (1.0 - s), lg * (1.0 - s), lb + (1.0 - lb) * s,
    ];

    final comb = List<double>.filled(9, 0.0);
    for (var r = 0; r < 3; r++) {
      final gain = r == 0 ? wbR : (r == 1 ? wbG : wbB);
      for (var c = 0; c < 3; c++) {
        var sum = 0.0;
        for (var k = 0; k < 3; k++) {
          sum += satMat[r * 3 + k] * stockMat[k * 3 + c];
        }
        comb[r * 3 + c] = sum * gain;
      }
    }

    final out = List<int>.filled(9, 0);
    for (var r = 0; r < 3; r++) {
      for (var c = 0; c < 3; c++) {
        var acc = 0.0;
        for (var k = 0; k < 3; k++) {
          acc += comb[r * 3 + k] * _stockA0[k * 3 + c];
        }
        out[r * 3 + c] = acc.round().clamp(-4096, 4096);
      }
    }
    return out;
  }

  void _scheduleLivePush(LookPreset? active) {
    _pushTimer?.cancel();
    _pushTimer = Timer(const Duration(milliseconds: 55), () {
      _pushIspNow(active, silent: true);
    });
  }

  Future<void> _pushIspNow(LookPreset? active, {bool silent = false}) async {
    if (_pushInFlight) {
      _pushPending = true;
      return;
    }
    _pushInFlight = true;
    final (host, port) = _cameraEndpoint();
    final a0 = _computeLiveA0(active);
    final payload = jsonEncode({
      'a0': a0,
      'contrast': _ispContrast.round(),
      'highlights': _ispHighlights.round(),
      'shadows': _ispShadows.round(),
    });
    final bytes = utf8.encode(payload);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client.post(host, port, '/isp/matrix');
      req.headers.contentType = ContentType.json;
      req.headers.set(HttpHeaders.connectionHeader, 'close');
      req.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close();
      await res.drain<void>();
      if (mounted) {
        setState(() {
          _ispActive = res.statusCode == 200;
          _ispSupported = res.statusCode != 501;
          _ispStatus = res.statusCode == 200
              ? (l) => l.ispStatusUpdated
              : (l) => l.ispStatusHttp(res.statusCode);
        });
        if (!silent) {
          _showNote(res.statusCode == 200
              ? context.l10n.ispNoteApplied
              : context.l10n.ispNoteHttp(res.statusCode));
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _ispStatus = (l) => l.ispStatusOffline('$host:$port'));
        if (!silent) _showNote(context.l10n.ispNoteUnreachable('$host:$port'));
      }
    } finally {
      client.close(force: true);
      _pushInFlight = false;
      if (_pushPending) {
        _pushPending = false;
        _pushIspNow(
          widget.catalog.findPreset(widget.catalog.autoApplyPresetId),
          silent: true,
        );
      }
    }
  }

  // Monitor (CinemaHUD placeholder)
  String _monitorAspect = '16:9';
  final Set<String> _monitorTools = {'LUT'};

  // Film Simulation Mode (placeholder)
  int _rollExposures = 36;
  int _framesShot = 0;
  bool _lockIsoToBoxSpeed = true;
  bool _blindShoot = true;
  bool _rollLoaded = true;

  String _stockName(String id) {
    for (final s in widget.catalog.stocks) {
      if (s.id == id) return s.name;
    }
    return id;
  }

  String _paperName(String id) {
    for (final p in widget.catalog.papers) {
      if (p.id == id) return p.name;
    }
    return id;
  }

  void _showNote(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _resetIsp() async {
    _pushTimer?.cancel();
    setState(() {
      _ispWarmth = 0;
      _ispTint = 0;
      _ispSaturation = 0;
      _ispContrast = 0;
      _ispHighlights = 0;
      _ispShadows = 0;
      _loadedLutName = null;
      _ispBusy = true;
    });
    final (host, port) = _cameraEndpoint();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client.post(host, port, '/isp/reset');
      req.headers.set(HttpHeaders.connectionHeader, 'close');
      req.contentLength = 0;
      final res = await req.close();
      await res.drain<void>();
      if (mounted) {
        setState(() {
          _ispActive = false;
          _ispStatus = (l) => l.ispStatusRestored;
        });
        _showNote(context.l10n.ispNoteRestored);
      }
    } catch (_) {
      if (mounted) _showNote(context.l10n.ispNoteResetOffline);
    } finally {
      client.close(force: true);
      if (mounted) setState(() => _ispBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeId = widget.catalog.autoApplyPresetId;
    final active = widget.catalog.findPreset(activeId);
    final thumbs = widget.files
        .map((f) => widget.thumbFor(f.dcfName))
        .nonNulls
        .toList();
    final edited = widget.files
        .where((f) => widget.gradedNames.contains(f.dcfName))
        .toList(growable: false);

    return LayoutBuilder(
      builder: (ctx, c) {
        final wide = c.maxWidth >= Breakpoints.wide;
        final l = ctx.l10n;
        final column = wide ? 980.0 : Breakpoints.column;
        final inset = ((c.maxWidth - column) / 2).clamp(0.0, double.infinity);

        return ListView(
          padding: const EdgeInsets.only(top: Space.sm, bottom: Space.xl),
          children: [
            MaxWidth(
              maxWidth: column,
              child: Gutter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.looksTitle, style: LabType.headline),
                    const SizedBox(height: Space.xxs),
                    Text(
                      l.looksSubtitle(
                        widget.catalog.stocks.length,
                        widget.catalog.papers.length,
                      ),
                      style: LabType.caption,
                    ),
                    if (widget.showPreviewScreens) ...[
                      const SizedBox(height: Space.md),
                      _ModeSwitcher(
                        selected: _mode,
                        onChanged: (m) => setState(() => _mode = m),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (_mode == 0 || !widget.showPreviewScreens) ...[
              _buildLiveIspSection(l, column, inset, activeId, active, thumbs, edited, wide),
            ] else if (_mode == 1) ...[
              _buildMonitorPlaceholder(column),
            ] else ...[
              _buildFilmSimPlaceholder(column, active),
            ],
          ],
        );
      },
    );
  }

  Widget _buildLiveIspSection(
    AppLocalizations l,
    double column,
    double inset,
    String? activeId,
    LookPreset? active,
    List<Uint8List> thumbs,
    List<SyncedFile> edited,
    bool wide,
  ) {
    final snap = widget.snapshot;
    final online = snap != null && snap.powerState != 'OFF';
    final camLabel = (snap != null && snap.wifiSyncModel.isNotEmpty)
        ? '${snap.wifiSyncModel} (${snap.host})'
        : l.ispCameraFallback;
    final activeLookLabel = _loadedLutName ?? active?.name ?? l.ispStockLook;
    final liveA0 = _computeLiveA0(active);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: Space.md),
        MaxWidth(
          maxWidth: column,
          child: Gutter(
            child: Container(
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                color: LabColors.surface,
                borderRadius: Radii.mdAll,
                border: Border.all(color: LabColors.line),
              ),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: online ? LabColors.accent : LabColors.muted,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(camLabel, style: LabType.label),
                        Text(
                          '${_ispStatus?.call(l) ?? (online ? snap.powerState : l.ispStandby)}  •  $activeLookLabel',
                          style: LabType.caption,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: l.ispSyncTooltip,
                    onPressed: _syncIspStatus,
                    icon: const Icon(Icons.sync_rounded, size: 18),
                  ),
                  LabBadge(
                    _ispActive
                        ? l.ispBadgeOn
                        : (_ispSupported
                            ? l.ispBadgeReady
                            : (online ? l.ispBadgeLive : l.ispBadgeIdle)),
                    background: _ispActive ? LabColors.accent : LabColors.sunken,
                    color: _ispActive ? LabColors.onAccent : LabColors.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
        SizedBox(
          height: 262,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.fromLTRB(
              inset + Space.gutter + Space.xs,
              Space.lg,
              Space.gutter + Space.xs,
              Space.md,
            ),
            children: [
              for (var i = 0; i <= widget.catalog.presets.length; i++)
                Align(
                  widthFactor: 0.84,
                  child: _albumAt(l, i, activeId, thumbs),
                ),
            ],
          ),
        ),
        MaxWidth(
          maxWidth: column,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Gutter(
                child: Text(
                  active == null
                      ? l.autoApplyOffCaption
                      : l.autoApplyCaption(
                          _stockName(active.stockId),
                          _paperName(active.paperId),
                          active.dirCouplers,
                          active.halation,
                          active.grain,
                        ),
                  style: LabType.caption.copyWith(
                    fontFeatures: LabType.tabular,
                  ),
                ),
              ),
              const SizedBox(height: Space.md),
              Gutter(
                child: Wrap(
                  spacing: Space.sm,
                  runSpacing: Space.sm,
                  children: [
                    if (widget.showPreviewScreens)
                      FilledButton.icon(
                        onPressed: () {
                          setState(() => _loadedLutName = 'Custom_33pt.cube');
                          _showNote('LUT loader staged: Custom_33pt.cube (ISP bridge pending)');
                        },
                        icon: const Icon(Icons.upload_file_rounded, size: 18),
                        label: const Text('Load .cube / .bzlook LUT'),
                      ),
                    OutlinedButton.icon(
                      onPressed: _resetIsp,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(l.ispReset),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.md),
              Gutter(
                child: Container(
                  padding: const EdgeInsets.all(Space.md),
                  decoration: BoxDecoration(
                    color: LabColors.surface,
                    borderRadius: Radii.mdAll,
                    border: Border.all(color: LabColors.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(l.ispBlockTitle, style: LabType.label),
                          ),
                          Text(
                            l.ispRealtime,
                            style: LabType.caption.copyWith(color: LabColors.accent),
                          ),
                        ],
                      ),
                      const SizedBox(height: Space.xxs),
                      Text(l.ispBlockHelp, style: LabType.caption),
                      const SizedBox(height: Space.xs),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.sm,
                          vertical: Space.xs,
                        ),
                        decoration: BoxDecoration(
                          color: LabColors.sunken,
                          borderRadius: Radii.smAll,
                        ),
                        child: Text(
                          'A0: [${liveA0.sublist(0, 3).join(', ')} | ${liveA0.sublist(3, 6).join(', ')} | ${liveA0.sublist(6, 9).join(', ')}]',
                          style: LabType.caption.copyWith(
                            fontSize: 11,
                            fontFeatures: LabType.tabular,
                          ),
                        ),
                      ),
                      const SizedBox(height: Space.xs),
                      _IspSlider(
                        label: l.ispWarmth,
                        value: _ispWarmth,
                        onChanged: (v) {
                          setState(() => _ispWarmth = v);
                          _scheduleLivePush(active);
                        },
                      ),
                      _IspSlider(
                        label: l.paramTint,
                        value: _ispTint,
                        onChanged: (v) {
                          setState(() => _ispTint = v);
                          _scheduleLivePush(active);
                        },
                      ),
                      _IspSlider(
                        label: l.paramSaturation,
                        value: _ispSaturation,
                        onChanged: (v) {
                          setState(() => _ispSaturation = v);
                          _scheduleLivePush(active);
                        },
                      ),
                      _IspSlider(
                        label: l.paramContrast,
                        value: _ispContrast,
                        onChanged: (v) {
                          setState(() => _ispContrast = v);
                          _scheduleLivePush(active);
                        },
                      ),
                      _IspSlider(
                        label: l.paramHighlights,
                        value: _ispHighlights,
                        onChanged: (v) {
                          setState(() => _ispHighlights = v);
                          _scheduleLivePush(active);
                        },
                      ),
                      _IspSlider(
                        label: l.paramShadows,
                        value: _ispShadows,
                        onChanged: (v) {
                          setState(() => _ispShadows = v);
                          _scheduleLivePush(active);
                        },
                      ),
                      const SizedBox(height: Space.xs),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(
                          onPressed: _ispBusy ? null : () => _pushIspNow(active),
                          child: Text(l.ispApply),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Space.xl),
              Text(
                l.recentEdits,
                textAlign: TextAlign.center,
                style: LabType.heading,
              ),
              const SizedBox(height: 2),
              Text(
                l.recentEditsSubtitle,
                textAlign: TextAlign.center,
                style: LabType.caption,
              ),
              const SizedBox(height: Space.md),
              Gutter(
                child: edited.isEmpty
                    ? Text(
                        l.recentEditsEmpty,
                        textAlign: TextAlign.center,
                        style: LabType.body,
                      )
                    : _EditsGrid(
                        files: edited,
                        columns: wide ? 4 : 2,
                        thumbFor: widget.thumbFor,
                        onTap: widget.onOpenPhoto,
                        onLongPress: widget.onPhotoActions,
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMonitorPlaceholder(double column) {
    const aspects = ['16:9', '2.39:1', '4:3', '1:1'];
    const tools = ['LUT', 'Peaking', 'Zebras', 'False Color', 'Waveform'];
    return MaxWidth(
      maxWidth: column,
      child: Gutter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: Space.md),
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Container(
                decoration: BoxDecoration(
                  color: const Color(0xFF101114),
                  borderRadius: Radii.mdAll,
                  border: Border.all(color: LabColors.line),
                ),
                child: Stack(
                  children: [
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.videocam_outlined,
                            size: 42,
                            color: LabColors.muted.withValues(alpha: 0.7),
                          ),
                          const SizedBox(height: Space.xs),
                          Text(
                            'CinemaHUD Live Monitor (Placeholder)',
                            style: LabType.label.copyWith(color: Colors.white),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Aspect: $_monitorAspect  •  Tools: ${_monitorTools.isEmpty ? 'None' : _monitorTools.join(', ')}',
                            style: LabType.caption.copyWith(color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: Space.sm,
                      right: Space.sm,
                      top: Space.sm,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          LabBadge(
                            'HUD • PLACEHOLDER',
                            background: const Color(0xAA000000),
                            color: Colors.white,
                          ),
                          Text(
                            '1/125   F2.8   ISO 400   5600K',
                            style: LabType.caption.copyWith(
                              color: Colors.white70,
                              fontFeatures: LabType.tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: Space.md),
            Text('Frame Guides', style: LabType.label),
            const SizedBox(height: Space.xs),
            Wrap(
              spacing: Space.xs,
              runSpacing: Space.xs,
              children: [
                for (final a in aspects)
                  ChoiceChip(
                    label: Text(a),
                    selected: _monitorAspect == a,
                    onSelected: (_) => setState(() => _monitorAspect = a),
                  ),
              ],
            ),
            const SizedBox(height: Space.md),
            Text('CinemaHUD Overlays', style: LabType.label),
            const SizedBox(height: Space.xs),
            Wrap(
              spacing: Space.xs,
              runSpacing: Space.xs,
              children: [
                for (final t in tools)
                  FilterChip(
                    label: Text(t),
                    selected: _monitorTools.contains(t),
                    onSelected: (on) => setState(() {
                      if (on) {
                        _monitorTools.add(t);
                      } else {
                        _monitorTools.remove(t);
                      }
                    }),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilmSimPlaceholder(double column, LookPreset? active) {
    final stockTitle = active != null ? _stockName(active.stockId) : 'Kodak Portra 400';
    return MaxWidth(
      maxWidth: column,
      child: Gutter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: Space.md),
            Container(
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                color: LabColors.surface,
                borderRadius: Radii.mdAll,
                border: Border.all(color: LabColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Film Simulation Mode', style: LabType.heading),
                      LabBadge(
                        'PLACEHOLDER',
                        background: LabColors.sunken,
                        color: LabColors.muted,
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    'Turns the camera into an analog film body: fixed roll capacity, locked box-speed ISO, and delayed develop until the roll finishes.',
                    style: LabType.caption,
                  ),
                  const SizedBox(height: Space.md),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Loaded Film Stock', style: LabType.caption),
                          Text(stockTitle, style: LabType.label),
                        ],
                      ),
                      Text(
                        '${_framesShot.toString().padLeft(2, '0')} / $_rollExposures',
                        style: LabType.product.copyWith(
                          fontSize: 28,
                          fontFeatures: LabType.tabular,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.md),
                  Text('Roll Capacity', style: LabType.label),
                  const SizedBox(height: Space.xs),
                  Wrap(
                    spacing: Space.xs,
                    children: [
                      for (final exp in [8, 24, 36])
                        ChoiceChip(
                          label: Text(exp == 8 ? '8 exp (Instant)' : '$exp exp'),
                          selected: _rollExposures == exp,
                          onSelected: (_) => setState(() {
                            _rollExposures = exp;
                            if (_framesShot > exp) _framesShot = exp;
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: Space.sm),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Lock ISO to Film Box Speed'),
                    subtitle: const Text('Prevents changing ISO mid-roll'),
                    value: _lockIsoToBoxSpeed,
                    onChanged: (v) => setState(() => _lockIsoToBoxSpeed = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Hide Image Review (Blind Shoot)'),
                    subtitle: const Text('Photos stay hidden until the roll is developed'),
                    value: _blindShoot,
                    onChanged: (v) => setState(() => _blindShoot = v),
                  ),
                  const SizedBox(height: Space.sm),
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: [
                      FilledButton.icon(
                        onPressed: () {
                          setState(() {
                            _rollLoaded = true;
                            _framesShot = 0;
                          });
                          _showNote('Loaded new $_rollExposures-exp $stockTitle roll');
                        },
                        icon: const Icon(Icons.camera_roll_outlined, size: 18),
                        label: Text(_rollLoaded ? 'Reload Fresh Roll' : 'Load Roll'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          setState(() => _framesShot = (_framesShot + 1).clamp(0, _rollExposures));
                        },
                        icon: const Icon(Icons.camera_alt_outlined, size: 18),
                        label: const Text('Simulate Shot'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          _showNote('Develop Roll queued ($stockTitle, $_framesShot frames)');
                        },
                        icon: const Icon(Icons.auto_fix_high_outlined, size: 18),
                        label: const Text('Develop Roll'),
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
  }

  Widget _albumAt(
    AppLocalizations l,
    int i,
    String? activeId,
    List<Uint8List> thumbs,
  ) {
    final tilt = _tilts[i % _tilts.length];
    if (i == 0) {
      return _Album(
        tilt: tilt,
        title: l.autoApplyOff,
        tag: null,
        selected: activeId == null,
        cover: const _BoxCover(label: 'RAW'),
        darkCover: false,
        onTap: () {
          widget.onSelectAutoApply(null);
          _resetIsp();
        },
      );
    }
    final p = widget.catalog.presets[i - 1];
    final stock = _stockName(p.stockId);
    final thumb = thumbs.isEmpty ? null : thumbs[(i - 1) % thumbs.length];
    final fallback = thumb != null
        ? PhotoThumb(bytes: thumb)
        : _BoxCover(label: filmSpeed(stock));
    return _Album(
      tilt: tilt,
      title: p.name,
      tag: p.builtIn ? filmSpeed(stock) : l.tagCustom,
      selected: activeId == p.id,
      cover: LocalAssetImage(lookReferenceAsset(p.stockId), fallback: fallback),
      darkCover: true,
      onTap: () {
        widget.onSelectAutoApply(p.id);
        setState(() {
          _ispWarmth = p.warmth.toDouble();
          _ispTint = p.tint.toDouble();
          _ispSaturation = p.saturation.toDouble();
          _ispContrast = p.contrast.toDouble();
          _ispHighlights = p.highlights.toDouble();
          _ispShadows = p.shadows.toDouble();
          _loadedLutName = null;
        });
        _pushIspNow(p, silent: true);
      },
    );
  }
}

class _ModeSwitcher extends StatelessWidget {
  const _ModeSwitcher({required this.selected, required this.onChanged});

  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final labels = [l.looksModeLiveIsp, l.looksModeMonitor, l.looksModeFilmSim];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: LabColors.sunken,
        borderRadius: Radii.mdAll,
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: Space.xs + 2),
                  decoration: BoxDecoration(
                    color: selected == i ? LabColors.surface : Colors.transparent,
                    borderRadius: Radii.smAll,
                  ),
                  child: Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    style: LabType.label.copyWith(
                      color: selected == i ? LabColors.ink : LabColors.muted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _IspSlider extends StatelessWidget {
  const _IspSlider({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 78,
          child: Text(label, style: LabType.caption),
        ),
        Expanded(
          child: Slider(
            value: value,
            min: -100,
            max: 100,
            divisions: 200,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 36,
          child: Text(
            value.round().toString(),
            textAlign: TextAlign.right,
            style: LabType.caption.copyWith(fontFeatures: LabType.tabular),
          ),
        ),
      ],
    );
  }
}

class _Album extends StatelessWidget {
  const _Album({
    required this.tilt,
    required this.title,
    required this.tag,
    required this.selected,
    required this.cover,
    required this.darkCover,
    required this.onTap,
  });

  final double tilt;
  final String title;
  final String? tag;
  final bool selected;
  final Widget cover;

  /// Photo covers get a shade at the top so the white title stays legible.
  /// Text sits at the top so credits printed at the bottom of a reference
  /// photo stay visible.
  final bool darkCover;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: tilt,
      child: Semantics(
        button: true,
        selected: selected,
        label: title,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 158,
            height: 198,
            decoration: BoxDecoration(
              color: LabColors.surface,
              borderRadius: Radii.mdAll,
              border: Border.all(
                color: selected ? LabColors.accent : LabColors.surface,
                width: 3,
              ),
            ),
            child: ClipRRect(
              borderRadius: const BorderRadius.all(
                Radius.circular(Radii.md - 3),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  cover,
                  if (darkCover)
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment(0, 0.05),
                          colors: [Color(0x99000000), Color(0x00000000)],
                        ),
                      ),
                    ),
                  if (selected || tag != null)
                    Positioned(
                      left: Space.xs,
                      top: Space.xs,
                      child: selected
                          ? LabBadge(
                              context.l10n.tagAutoApply,
                              background: LabColors.accent,
                              color: LabColors.onAccent,
                            )
                          : LabBadge(
                              tag!,
                              background: darkCover
                                  ? const Color(0x99000000)
                                  : LabColors.surface,
                              color: darkCover
                                  ? LabColors.surface
                                  : LabColors.ink,
                            ),
                    ),
                  Positioned(
                    left: Space.sm - 2,
                    right: Space.sm - 2,
                    top: Space.xl + 2,
                    child: Text(
                      title,
                      maxLines: 2,
                      style: LabType.label.copyWith(
                        fontSize: 16,
                        height: 1.1,
                        letterSpacing: -0.3,
                        color: darkCover ? LabColors.surface : LabColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cover used without any photo: the film speed set like the number on a
/// film box.
class _BoxCover extends StatelessWidget {
  const _BoxCover({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: LabColors.sunken,
      padding: const EdgeInsets.fromLTRB(Space.sm, 0, Space.sm, Space.xs),
      alignment: Alignment.bottomLeft,
      child: Text(
        label,
        maxLines: 1,
        style: LabType.product.copyWith(fontSize: 44, color: LabColors.tick),
      ),
    );
  }
}

class _EditsGrid extends StatelessWidget {
  const _EditsGrid({
    required this.files,
    required this.columns,
    required this.thumbFor,
    required this.onTap,
    required this.onLongPress,
  });

  final List<SyncedFile> files;
  final int columns;
  final ThumbLookup thumbFor;
  final ValueChanged<SyncedFile> onTap;
  final ValueChanged<SyncedFile> onLongPress;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < files.length; i += columns) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: Space.md));
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var j = 0; j < columns; j++) ...[
              if (j > 0) const SizedBox(width: Space.sm),
              Expanded(
                child: i + j < files.length
                    ? _tile(files[i + j])
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
    }
    return Column(children: rows);
  }

  Widget _tile(SyncedFile f) => PhotoTile(
    heroTag: photoHeroTag(f.dcfName),
    file: f,
    bytes: thumbFor(f.dcfName),
    graded: true,
    aspectRatio: 4 / 5,
    caption: f.dcfName,
    borderRadius: Radii.smAll,
    onTap: () => onTap(f),
    onLongPress: () => onLongPress(f),
  );
}
