import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'avatar_renderer.dart';
import 'avatar_state.dart';
import 'illustrated_avatar_renderer.dart';

class AvatarView extends StatefulWidget {
  const AvatarView({
    super.key,
    required this.activity,
    required this.preferences,
    this.expression = AvatarExpression.neutral,
    this.renderer = IllustratedAvatarRenderer.new,
    this.compactSize = 56,
    this.largeSize = 88,
  });

  final AvatarActivity activity;
  final AvatarPreferences preferences;
  final AvatarExpression expression;
  final AvatarRenderer Function() renderer;
  final double compactSize;
  final double largeSize;

  @override
  State<AvatarView> createState() => _AvatarViewState();
}

class _AvatarViewState extends State<AvatarView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final _animation = AnimationController(vsync: this);

  /// Eases the face from the previous activity to the current one.
  late final _change = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    value: 1,
  );
  AvatarActivity? _previous;
  AvatarRenderer? _renderer;
  Timer? _idle;
  bool _ready = false;
  bool _resumed = false;
  bool _allowMotion = false;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    final lifecycle = binding.lifecycleState;
    _resumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _animation.addStatusListener((status) {
      if (status == AnimationStatus.completed &&
          widget.activity == AvatarActivity.idle) {
        _scheduleBlink();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
    _updateMotion();
  }

  @override
  void didUpdateWidget(AvatarView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.renderer != widget.renderer || !widget.preferences.visible) {
      _releaseRenderer();
    }
    _load();
    if (oldWidget.activity != widget.activity ||
        oldWidget.preferences.animate != widget.preferences.animate ||
        oldWidget.preferences.reducedMotion !=
            widget.preferences.reducedMotion ||
        oldWidget.preferences.visible != widget.preferences.visible) {
      _updateMotion();
    }
    if (_allowMotion && oldWidget.activity != widget.activity) {
      _previous = oldWidget.activity;
      _change.forward(from: 0);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _updateMotion();
  }

  void _load() {
    if (!widget.preferences.visible || _renderer != null) return;
    final renderer = widget.renderer();
    _renderer = renderer;
    unawaited(_initialize(renderer, DefaultAssetBundle.of(context)));
  }

  Future<void> _initialize(AvatarRenderer renderer, AssetBundle bundle) async {
    try {
      await renderer.initialize(bundle);
      if (!mounted || !identical(_renderer, renderer)) return;
      setState(() => _ready = true);
      _updateMotion();
    } on Object {
      // Keep the fallback visible for this renderer instance.
    }
  }

  void _releaseRenderer() {
    _renderer?.dispose();
    _renderer = null;
    _ready = false;
  }

  void _updateMotion() {
    _idle?.cancel();
    _animation.reset();
    final preferences = widget.preferences;
    _allowMotion =
        _ready &&
        _resumed &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true) &&
        preferences.visible &&
        preferences.animate &&
        !preferences.reducedMotion &&
        !MediaQuery.disableAnimationsOf(context) &&
        !MediaQuery.accessibleNavigationOf(context);
    if (!_allowMotion) {
      _change.value = 1;
      return;
    }
    switch (widget.activity) {
      case AvatarActivity.idle:
        _scheduleBlink();
      case AvatarActivity.listening || AvatarActivity.thinking:
        _animation.duration = const Duration(milliseconds: 460);
        _animation.forward();
      case AvatarActivity.speaking:
        _animation.repeat(period: const Duration(milliseconds: 3600));
      default:
        break;
    }
  }

  void _scheduleBlink() {
    if (!_allowMotion) return;
    _idle = Timer(const Duration(milliseconds: 4700), () {
      _animation.duration = const Duration(milliseconds: 300);
      _animation.forward(from: 0);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idle?.cancel();
    _animation.dispose();
    _change.dispose();
    _releaseRenderer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.preferences.visible && widget.preferences.large
        ? widget.largeSize
        : widget.compactSize;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: _ready
            ? RepaintBoundary(
                child: CustomPaint(
                  key: const ValueKey('avatar-portrait'),
                  painter: _AvatarPainter(
                    _renderer!,
                    widget.activity,
                    widget.expression,
                    _animation,
                    _change,
                    _previous,
                  ),
                ),
              )
            : Center(
                child: Icon(
                  key: const ValueKey('avatar-fallback'),
                  switch (widget.activity) {
                    AvatarActivity.listening => Icons.mic_none,
                    AvatarActivity.transcribing => Icons.subtitles_outlined,
                    AvatarActivity.thinking => Icons.more_horiz,
                    AvatarActivity.speaking => Icons.volume_up_outlined,
                    AvatarActivity.muted => Icons.mic_off_outlined,
                    AvatarActivity.offline => Icons.cloud_off_outlined,
                    AvatarActivity.error => Icons.error_outline,
                    AvatarActivity.interrupted => Icons.pause,
                    AvatarActivity.idle => Icons.auto_awesome_outlined,
                  },
                  size: size * .45,
                ),
              ),
      ),
    );
  }
}

class _AvatarPainter extends CustomPainter {
  _AvatarPainter(
    this.renderer,
    this.activity,
    this.expression,
    this.animation,
    this.change,
    this.previous,
  ) : super(repaint: Listenable.merge([animation, change]));

  final AvatarRenderer renderer;
  final AvatarActivity activity;
  final AvatarExpression expression;
  final Animation<double> animation;
  final Animation<double> change;
  final AvatarActivity? previous;

  @override
  void paint(Canvas canvas, Size size) => renderer.paint(
    canvas,
    size,
    AvatarFrame(
      activity: activity,
      expression: expression,
      phase: animation.value,
      previous: change.value < 1 ? previous : null,
      blend: change.value,
    ),
  );

  @override
  bool shouldRepaint(_AvatarPainter oldDelegate) =>
      !identical(renderer, oldDelegate.renderer) ||
      activity != oldDelegate.activity ||
      expression != oldDelegate.expression;
}
