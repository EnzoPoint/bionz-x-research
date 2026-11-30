import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'camera_catalog.dart';

/// What the first-run setup has saved.
@immutable
class SetupState {
  const SetupState({
    required this.completed,
    this.cameraModel,
    this.wifiPending = false,
  });

  /// Already set up: what tests and previews start with.
  static const done = SetupState(completed: true);

  /// Never set up (first launch).
  static const fresh = SetupState(completed: false);

  final bool completed;

  /// [CameraModel.id] of the chosen camera, or null if none was chosen.
  final String? cameraModel;

  /// The camera Wi-Fi was left for later and has not connected since:
  /// Home shows "Connect your camera".
  final bool wifiPending;
}

/// Where the setup answers are kept.
abstract class SetupStore {
  Future<SetupState> load();
  Future<void> saveCompleted(bool completed);
  Future<void> saveCameraModel(String? id);
  Future<void> saveWifiPending(bool pending);
}

/// The phone: the app's own Android preferences, through the method channel
/// the language and the sync settings already use (no extra plugin).
class ChannelSetupStore implements SetupStore {
  static const _channel = MethodChannel('com.bionz.looklab/sync');

  @override
  Future<SetupState> load() async {
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'getSetupState',
      );
      return SetupState(
        completed: raw?['completed'] == true,
        cameraModel: raw?['cameraModel'] as String?,
        wifiPending: raw?['wifiPending'] == true,
      );
    } on MissingPluginException {
      // No native side (tests, previews): behave as already set up.
      return SetupState.done;
    }
  }

  @override
  Future<void> saveCompleted(bool completed) =>
      _invoke('setOnboardingCompleted', {'completed': completed});

  @override
  Future<void> saveCameraModel(String? id) =>
      _invoke('setCameraModel', {'model': id});

  @override
  Future<void> saveWifiPending(bool pending) =>
      _invoke('setWifiPending', {'pending': pending});

  Future<void> _invoke(String method, Map<String, Object?> args) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // No native side: the answer lasts for this run.
    }
  }
}

/// Tests and previews: kept in memory only.
class MemorySetupStore implements SetupStore {
  MemorySetupStore([SetupState initial = SetupState.done])
    : completed = initial.completed,
      cameraModel = initial.cameraModel,
      wifiPending = initial.wifiPending;

  bool completed;
  String? cameraModel;
  bool wifiPending;

  @override
  Future<SetupState> load() async => SetupState(
    completed: completed,
    cameraModel: cameraModel,
    wifiPending: wifiPending,
  );

  @override
  Future<void> saveWifiPending(bool pending) async => wifiPending = pending;

  @override
  Future<void> saveCompleted(bool value) async => completed = value;

  @override
  Future<void> saveCameraModel(String? id) async => cameraModel = id;
}

/// The saved setup. A store that fails must not trap the app in the setup
/// at every start, so errors count as already set up.
Future<SetupState> loadSetupState(SetupStore store) async {
  try {
    return await store.load();
  } catch (_) {
    return SetupState.done;
  }
}

/// Holds the setup answers for the whole app: whether the setup is showing,
/// and the chosen camera (its name and picture on Home and Device).
class SetupController extends ChangeNotifier {
  SetupController({required this.store, SetupState initial = SetupState.done})
    : _completed = initial.completed,
      _wifiPending = initial.wifiPending,
      _cameraId = CameraCatalog.byId(initial.cameraModel)?.id;

  final SetupStore store;
  bool _completed;
  bool _replaying = false;
  bool _wifiPending;
  String? _cameraId;

  bool get completed => _completed;

  /// The setup was opened again from Settings.
  bool get replaying => _replaying;

  bool get showSetup => !_completed || _replaying;

  /// The camera Wi-Fi was left for later and has not connected since.
  bool get wifiPending => _wifiPending;

  /// The chosen camera, or the one WiFiSync supports when none was chosen.
  CameraModel get camera =>
      CameraCatalog.byId(_cameraId) ?? CameraCatalog.defaultModel;

  void selectCamera(String id) {
    final model = CameraCatalog.byId(id);
    if (model == null || model.id == _cameraId) return;
    _cameraId = model.id;
    store.saveCameraModel(model.id);
    notifyListeners();
  }

  /// Ends the setup and opens the app. The camera is saved explicitly, so
  /// a later default change does not move it. [wifiLater]: the camera
  /// Wi-Fi was left for later.
  void finish({bool wifiLater = false}) {
    _completed = true;
    _replaying = false;
    _wifiPending = wifiLater;
    store.saveCompleted(true);
    store.saveWifiPending(wifiLater);
    if (_cameraId == null) {
      _cameraId = camera.id;
      store.saveCameraModel(_cameraId);
    }
    notifyListeners();
  }

  /// The phone reached the camera: no more "Connect your camera".
  void connectionSucceeded() {
    if (!_wifiPending) return;
    _wifiPending = false;
    store.saveWifiPending(false);
    notifyListeners();
  }

  /// Opens the setup again (Settings).
  void replay() {
    _replaying = true;
    notifyListeners();
  }

  /// Leaves a replayed setup; what was already changed stays changed.
  void close() {
    if (!_replaying) return;
    _replaying = false;
    notifyListeners();
  }
}

/// Gives the screens the setup controller.
class SetupScope extends InheritedNotifier<SetupController> {
  const SetupScope({
    super.key,
    required SetupController controller,
    required super.child,
  }) : super(notifier: controller);

  static SetupController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SetupScope>()?.notifier;

  static SetupController of(BuildContext context) => maybeOf(context)!;

  /// The camera to name and draw. Without a scope (a screen pumped on its
  /// own in a test), the default camera.
  static CameraModel cameraOf(BuildContext context) =>
      maybeOf(context)?.camera ?? CameraCatalog.defaultModel;
}
