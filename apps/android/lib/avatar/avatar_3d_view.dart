import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'avatar_state.dart';

/// Shows the 3D character, or [fallback] when this build or phone cannot.
class Avatar3DView extends StatefulWidget {
  const Avatar3DView({
    super.key,
    required this.activity,
    required this.preferences,
    required this.fallback,
    this.platformView = _androidView,
  });

  final AvatarActivity activity;
  final AvatarPreferences preferences;

  /// The 2D portrait. It stays in view until the 3D character is ready.
  final Widget fallback;

  /// Builds the native view and reports its ID.
  final Widget Function(ValueChanged<int> onCreated) platformView;

  static const _channel = MethodChannel('avenelle/avatar3d');
  static const _height = 320.0;
  static const _largeHeight = 400.0;
  static const _loadLimit = Duration(seconds: 15);

  static Widget _androidView(ValueChanged<int> onCreated) => AndroidView(
    viewType: 'avenelle/avatar3d',
    onPlatformViewCreated: onCreated,
  );

  /// Whether this build contains the 3D character and the phone can show it.
  static Future<bool> available() async {
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } on Object {
      return false;
    }
  }

  @override
  State<Avatar3DView> createState() => _Avatar3DViewState();
}

class _Avatar3DViewState extends State<Avatar3DView>
    with WidgetsBindingObserver {
  MethodChannel? _view;
  Timer? _loading;
  bool _available = false;
  bool _ready = false;
  bool _failed = false;
  bool _resumed = true;

  bool get _shown =>
      _available &&
      !_failed &&
      widget.preferences.visible &&
      widget.preferences.threeD;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance..addObserver(this);
    final lifecycle = binding.lifecycleState;
    _resumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    unawaited(_check());
  }

  Future<void> _check() async {
    final available = await Avatar3DView.available();
    if (mounted && available) setState(() => _available = true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _send();
  }

  @override
  void didUpdateWidget(Avatar3DView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_shown) _release();
    _send();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _send();
  }

  void _created(int id) {
    if (!mounted) return;
    _release();
    _view = MethodChannel('avenelle/avatar3d/$id')
      ..setMethodCallHandler(_reported);
    _loading = Timer(Avatar3DView._loadLimit, _giveUp);
  }

  Future<void> _reported(MethodCall call) async {
    if (!mounted || call.method != 'state') return;
    if (call.arguments != 'ready') return _giveUp();
    _loading?.cancel();
    setState(() => _ready = true);
    _send(greet: true);
  }

  /// Returns to the 2D portrait until this screen is opened again.
  void _giveUp() {
    if (!mounted) return;
    _release();
    setState(() => _failed = true);
  }

  void _release() {
    _loading?.cancel();
    _view?.setMethodCallHandler(null);
    _view = null;
    _ready = false;
  }

  void _send({bool greet = false}) {
    final view = _view;
    if (view == null || !_ready) return;
    final preferences = widget.preferences;
    final state = jsonEncode({
      'activity': widget.activity.name,
      'motion':
          preferences.animate &&
          !preferences.reducedMotion &&
          !MediaQuery.disableAnimationsOf(context) &&
          !MediaQuery.accessibleNavigationOf(context),
      'running':
          _resumed &&
          TickerMode.valuesOf(context).enabled &&
          (ModalRoute.isCurrentOf(context) ?? true),
      if (greet) 'greet': true,
    });
    unawaited(
      view.invokeMethod<void>('set', state).catchError((Object _) => _giveUp()),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shown) return widget.fallback;
    return ExcludeSemantics(
      child: SizedBox(
        height: widget.preferences.large
            ? Avatar3DView._largeHeight
            : Avatar3DView._height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // Behind the 3D view, which is transparent until she is drawn.
            if (!_ready) widget.fallback,
            Positioned.fill(
              // Touches scroll the page instead of reaching the 3D view.
              child: IgnorePointer(child: widget.platformView(_created)),
            ),
          ],
        ),
      ),
    );
  }
}
