import 'package:flutter/widgets.dart';

/// Motion tokens. Calm and short; everything collapses to no animation when
/// the system asks for it (MediaQuery.disableAnimations).
abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration base = Duration(milliseconds: 240);
  static const Duration slow = Duration(milliseconds: 380);
  static const Curve curve = Curves.easeOutCubic;

  /// True when the system asks for no animations.
  static bool still(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true;

  /// [d], or zero when animations are disabled.
  static Duration of(BuildContext context, Duration d) =>
      still(context) ? Duration.zero : d;

  /// [tag], or null when animations are disabled, so no Hero flies.
  static Object? heroTag(BuildContext context, Object? tag) =>
      still(context) ? null : tag;
}

/// The moment this app session started. Photos synced after it fade in when
/// they first appear; photos already there at launch do not.
final int sessionStartMs = DateTime.now().millisecondsSinceEpoch;

/// Fades and scales a child in the first time an [id] is shown, when
/// [enabled]. Never replays for the same id, even if the widget is rebuilt
/// in another place of the tree (the masonry reshuffles columns).
class AppearIn extends StatefulWidget {
  const AppearIn({
    super.key,
    required this.id,
    required this.enabled,
    required this.child,
  });

  final String id;
  final bool enabled;
  final Widget child;

  static final Set<String> _seen = {};

  @override
  State<AppearIn> createState() => _AppearInState();
}

class _AppearInState extends State<AppearIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.slow,
    value: 1,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final first = AppearIn._seen.add(widget.id);
    final d = Motion.of(context, Motion.slow);
    if (first && widget.enabled && d > Duration.zero && _c.value == 1) {
      _c.duration = d;
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = CurvedAnimation(parent: _c, curve: Motion.curve);
    return FadeTransition(
      opacity: t,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.94, end: 1).animate(t),
        child: widget.child,
      ),
    );
  }
}

/// Subtle press feedback: the child sinks a little while touched.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.scale = 0.97});

  final Widget child;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: Motion.of(context, Motion.fast),
        curve: Motion.curve,
        child: widget.child,
      ),
    );
  }
}

/// Text that slides up and fades when its value changes (counts).
class AnimatedValueText extends StatelessWidget {
  const AnimatedValueText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: Motion.of(context, Motion.base),
      switchInCurve: Motion.curve,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.35),
            end: Offset.zero,
          ).animate(anim),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.centerRight,
        children: [...previous, ?current],
      ),
      child: Text(text, key: ValueKey(text), style: style),
    );
  }
}

/// A progress value that eases to its new value instead of jumping.
class EasedProgress extends StatelessWidget {
  const EasedProgress({super.key, required this.value, required this.builder});

  final double value;
  final Widget Function(BuildContext context, double value) builder;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value.clamp(0.0, 1.0)),
      duration: Motion.of(context, Motion.slow),
      curve: Motion.curve,
      builder: (ctx, v, _) => builder(ctx, v),
    );
  }
}

/// Eases size changes of [child] on the motion tokens. With animations off
/// it is the plain child: a zero-length AnimatedSize re-dirties its own
/// layout and trips a framework assertion.
class EasedSize extends StatelessWidget {
  const EasedSize({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Motion.still(context)
      ? child
      : AnimatedSize(
          duration: Motion.base,
          curve: Motion.curve,
          alignment: Alignment.topCenter,
          child: child,
        );
}
