import 'package:flutter/material.dart';
import '../config/app_theme.dart';

/// How a button moves under the pointer (DECISIONS 089): it rises 1 px on
/// hover and shrinks to 97% while pressed, then springs back. The colour
/// change comes from the button's own style. Visual only: the child keeps
/// its tap, focus and semantics. Nothing moves when animations are off.
class PressFeedback extends StatefulWidget {
  final Widget child;

  /// False for a disabled button: it neither rises nor shrinks.
  final bool enabled;
  const PressFeedback({super.key, required this.child, this.enabled = true});

  @override
  State<PressFeedback> createState() => _PressFeedbackState();
}

class _PressFeedbackState extends State<PressFeedback> {
  bool _hover = false, _pressed = false;

  @override
  Widget build(BuildContext context) {
    final still =
        MediaQuery.disableAnimationsOf(context) || !widget.enabled;
    return MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() {
              _hover = false;
              _pressed = false;
            }),
        child: Listener(
            onPointerDown: (_) => setState(() => _pressed = true),
            onPointerUp: (_) => setState(() => _pressed = false),
            onPointerCancel: (_) => setState(() => _pressed = false),
            child: AnimatedSlide(
                // 1 px up, as a fraction of a typical 48 px button.
                offset: still || _pressed || !_hover
                    ? Offset.zero
                    : const Offset(0, -1 / 48),
                duration: still ? Duration.zero : AppTheme.motionHover,
                curve: AppTheme.motionCurve,
                child: AnimatedScale(
                    scale: still || !_pressed ? 1 : .97,
                    duration: still ? Duration.zero : AppTheme.motionPress,
                    curve: Curves.easeOut,
                    child: widget.child))));
  }
}
