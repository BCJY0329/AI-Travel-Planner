import 'dart:async';

import 'package:flutter/material.dart';
import '../config/app_theme.dart';
import 'lemon_avatar_image.dart';
import 'lemon_motion.dart';
import 'press_feedback.dart';

// Lemon.ai chat polish (DECISIONS 057): messages rise in, typing dots, the
// planning card and the option pills. Every animation is skipped when the
// reader turns animations off.

/// Fades [child] in while it rises a few pixels, once, when it first
/// appears. [play] false shows it at once (messages already on screen when
/// the panel opens), as does reduced motion.
class RiseIn extends StatefulWidget {
  final Widget child;
  final bool play;
  final Duration delay;
  final Alignment origin;

  /// A chat bubble's pop (DECISIONS 083): it grows out of [origin] from 70 %
  /// with a small overshoot, like a message arriving in a chat app, instead
  /// of the gentle rise.
  final bool pop;
  const RiseIn(
      {super.key,
      required this.child,
      this.play = true,
      this.delay = Duration.zero,
      this.origin = Alignment.topLeft,
      this.pop = false});
  @override
  State<RiseIn> createState() => _RiseInState();
}

class _RiseInState extends State<RiseIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 380));
  late final Animation<double> _t =
      CurvedAnimation(parent: _c, curve: const Cubic(.22, 1, .36, 1));
  Timer? _wait;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isAnimating || _c.isCompleted || _wait != null) return;
    if (!widget.play || MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _wait = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _wait?.cancel();
    _c.dispose();
    super.dispose();
  }

  // The pop: scale overshoots a little (easeOutBack), opacity is in fast.
  late final Animation<double> _grow =
      CurvedAnimation(parent: _c, curve: Curves.easeOutBack);
  late final Animation<double> _fade =
      CurvedAnimation(parent: _c, curve: const Interval(0, .45));

  @override
  Widget build(BuildContext context) => widget.pop
      ? AnimatedBuilder(
          animation: _c,
          builder: (context, child) => Opacity(
              opacity: _fade.value,
              child: Transform.scale(
                  scale: .7 + .3 * _grow.value,
                  alignment: widget.origin,
                  child: child)),
          child: widget.child)
      : AnimatedBuilder(
      animation: _t,
      builder: (context, child) => Opacity(
          opacity: _t.value,
          child: Transform.translate(
              offset: Offset(0, 12 * (1 - _t.value)),
              child: Transform.scale(
                  scale: .96 + .04 * _t.value,
                  alignment: widget.origin,
                  child: child))),
      child: widget.child);
}

/// Three dots that bob in turn inside Lemon's bubble while she works out a
/// reply. Screen readers hear [label] instead.
class TypingDots extends StatelessWidget {
  final String label;
  const TypingDots({super.key, required this.label});
  @override
  Widget build(BuildContext context) => Semantics(
      label: label,
      liveRegion: true,
      excludeSemantics: true,
      child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                const LemonAvatarImage(radius: 14),
                const SizedBox(width: 8),
                // Lemon's flat bubble (DECISIONS 080).
                Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                        color: AppTheme.lemonBubble,
                        borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(16),
                            topRight: Radius.circular(16),
                            bottomLeft: Radius.circular(4),
                            bottomRight: Radius.circular(16)),
                        boxShadow: [
                          BoxShadow(
                              color:
                                  AppTheme.bubbleShadow.withValues(alpha: .10),
                              blurRadius: 1,
                              offset: const Offset(0, 1)),
                          BoxShadow(
                              color:
                                  AppTheme.bubbleShadow.withValues(alpha: .08),
                              blurRadius: 6,
                              offset: const Offset(0, 2))
                        ]),
                    child: AmbientMotion(
                        period: const Duration(milliseconds: 1100),
                        reverse: false,
                        builder: (t, _) =>
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              for (var i = 0; i < 3; i++) ...[
                                if (i > 0) const SizedBox(width: 5),
                                _dot(t, i),
                              ]
                            ]),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          for (var i = 0; i < 3; i++) ...[
                            if (i > 0) const SizedBox(width: 5),
                            _dot(-1, i),
                          ]
                        ]))),
              ])));

  // t < 0 draws the still dots (reduced motion).
  static Widget _dot(double t, int i) {
    var lift = 0.0, alpha = .7;
    if (t >= 0) {
      // Each dot peaks 0.14 of the cycle after the one before.
      final p = ((t - i * .14) % 1 + 1) % 1;
      final wave = p < .3 ? Curves.easeInOut.transform(p / .3) : 0.0;
      final fall = p >= .3 && p < .6
          ? 1 - Curves.easeInOut.transform((p - .3) / .3)
          : 0.0;
      final h = p < .3 ? wave : fall;
      lift = 5 * h;
      alpha = .45 + .55 * h;
    }
    return Transform.translate(
        offset: Offset(0, -lift),
        child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
                color: const Color(0xFF9A7A4C).withValues(alpha: alpha),
                shape: BoxShape.circle)));
  }
}

/// Shown while Lemon builds the itinerary, in place of a spinner: her full
/// face floating in a lemon ring, a status line that changes every few
/// seconds and a sliding bar. The lines move on a timer, not on real
/// progress (the backend sends none), so they stay general and the last
/// one holds.
class PlanningCard extends StatefulWidget {
  static const lines = [
    'Checking the weather…',
    'Finding places worth visiting…',
    'Writing your days…',
    "Adding Lemon's tips…",
    'Almost there…',
  ];
  const PlanningCard({super.key});
  @override
  State<PlanningCard> createState() => _PlanningCardState();
}

class _PlanningCardState extends State<PlanningCard> {
  int _line = 0;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tests turn endless motion off; the first line then stays.
    if (_timer == null &&
        AmbientMotion.loopForever &&
        !MediaQuery.disableAnimationsOf(context)) {
      _timer = Timer.periodic(const Duration(milliseconds: 2500), (_) {
        if (_line >= PlanningCard.lines.length - 1) {
          _timer?.cancel();
          return;
        }
        setState(() => _line++);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const status = TextStyle(
        fontFamily: AppTheme.chatFont,
        color: AppTheme.sorbetInk,
        fontSize: 14,
        height: 1.4,
        fontWeight: FontWeight.w600);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: AppTheme.sorbet,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.sandBorder),
            boxShadow: [
              BoxShadow(
                  color: AppTheme.bubbleShadow.withValues(alpha: .08),
                  blurRadius: 14,
                  offset: const Offset(0, 4))
            ]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            SizedBox(
                width: 64,
                height: 64,
                child: Stack(alignment: Alignment.center, children: [
                  const PulseRing(
                      size: 62, color: AppTheme.accentLemon, width: 2),
                  LemonFloat(
                      distance: 5,
                      child: Container(
                          padding: const EdgeInsets.all(2),
                          decoration: const BoxDecoration(
                              color: AppTheme.accentLemon,
                              shape: BoxShape.circle),
                          child: const CircleAvatar(
                              radius: 26,
                              backgroundColor: AppTheme.surface,
                              child: LemonAvatarImage(radius: 26)))),
                ])),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text('Lemon is planning your trip',
                      style: AppTheme.buttonText(size: 15.5)
                          .copyWith(color: AppTheme.sandInk)),
                  const SizedBox(height: 4),
                  Semantics(
                      liveRegion: true,
                      child: AnimatedSwitcher(
                          duration: reduced
                              ? Duration.zero
                              : const Duration(milliseconds: 320),
                          transitionBuilder: (child, a) => FadeTransition(
                              opacity: a,
                              child: SlideTransition(
                                  position: Tween(
                                          begin: const Offset(0, .4),
                                          end: Offset.zero)
                                      .animate(a),
                                  child: child)),
                          layoutBuilder: (current, previous) => Stack(
                                  alignment: Alignment.centerLeft,
                                  children: [
                                    ...previous,
                                    if (current != null) current
                                  ]),
                          child: Text(PlanningCard.lines[_line],
                              key: ValueKey(_line), style: status))),
                ])),
          ]),
          const SizedBox(height: 14),
          const _SlidingBar(),
          const SizedBox(height: 10),
          const Text(
              'Longer trips can take over a minute. You can keep browsing while you wait.',
              style: TextStyle(
                  fontFamily: AppTheme.chatFont,
                  color: AppTheme.sorbetInk,
                  fontSize: 12.5,
                  height: 1.45,
                  fontWeight: FontWeight.w400)),
        ]));
  }
}

class _SlidingBar extends StatelessWidget {
  const _SlidingBar();
  @override
  Widget build(BuildContext context) {
    const segment = DecoratedBox(
        decoration: BoxDecoration(
            borderRadius: BorderRadius.all(Radius.circular(99)),
            gradient:
                LinearGradient(colors: [AppTheme.accentLemon, AppTheme.cta])));
    return ExcludeSemantics(
        child: ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: Container(
                height: 6,
                color: AppTheme.sand,
                child: AmbientMotion(
                    period: const Duration(milliseconds: 1800),
                    reverse: false,
                    builder: (t, child) => Align(
                        // From fully off the left edge to off the right.
                        alignment: Alignment(
                            -2.4 + 4.8 * Curves.easeInOut.transform(t), 0),
                        child: child),
                    child: const FractionallySizedBox(
                        widthFactor: .4, child: segment)))));
  }
}

/// A fixed choice (budget, pace) with a hint line: words only (DECISIONS
/// 080). A white card with a grey edge, sky blue with a sky edge once picked.
class OptionPill extends StatefulWidget {
  final String label, hint;
  final bool selected;
  final VoidCallback onPressed;
  const OptionPill(
      {super.key,
      required this.label,
      required this.hint,
      required this.selected,
      required this.onPressed});
  @override
  State<OptionPill> createState() => _OptionPillState();
}

class _OptionPillState extends State<OptionPill> {
  bool _hover = false, _focus = false;
  @override
  Widget build(BuildContext context) {
    final on = widget.selected;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppTheme.motionFast;
    return Semantics(
        inMutuallyExclusiveGroup: true,
        checked: on,
        child: AnimatedContainer(
            duration: duration,
            curve: AppTheme.motionCurve,
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                      color: AppTheme.primaryDark
                          .withValues(alpha: on || _hover ? .14 : .08),
                      blurRadius: on || _hover ? 6 : 3,
                      offset: const Offset(0, 1))
                ]),
            child: Material(
                color: on ? AppTheme.skyBlue : AppTheme.surface,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: _focus && AppTheme.showFocus
                        ? AppTheme.focusSide
                        : BorderSide(
                            color: on
                                ? AppTheme.ctaEdge
                                : _hover
                                    ? AppTheme.skyBlue
                                    : const Color(0xFFD6DEE8),
                            width: 1.5)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                    onTap: widget.onPressed,
                    onHover: (v) => setState(() => _hover = v),
                    onFocusChange: (v) => setState(() => _focus = v),
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 56),
                        child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 10),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(widget.label,
                                      style: AppTheme.buttonText(size: 15)
                                          .copyWith(
                                              color: AppTheme.ctaInk,
                                              height: 1.25)),
                                  const SizedBox(height: 2),
                                  // 6.4:1 on white, 5.6:1 on skyBlue.
                                  Text(widget.hint,
                                      style: const TextStyle(
                                          fontFamily: AppTheme.chatFont,
                                          color: Color(0xFF44566E),
                                          fontSize: 13,
                                          height: 1.35)),
                                ])))))));
  }
}

/// A small multi-choice pill (interests, popular spots): words only
/// (DECISIONS 080). Picked pills turn navy with bold white words (089).
class InterestPill extends StatefulWidget {
  final String label;
  final bool selected;
  final ValueChanged<bool> onChanged;
  const InterestPill(
      {super.key,
      required this.label,
      required this.selected,
      required this.onChanged});
  @override
  State<InterestPill> createState() => _InterestPillState();
}

class _InterestPillState extends State<InterestPill> {
  bool _hover = false, _focus = false;
  @override
  Widget build(BuildContext context) {
    final on = widget.selected;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppTheme.motionFast;
    return Semantics(
        toggled: on,
        child: AnimatedContainer(
            duration: duration,
            curve: AppTheme.motionCurve,
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                      color: AppTheme.primaryDark
                          .withValues(alpha: on || _hover ? .14 : .07),
                      blurRadius: on || _hover ? 6 : 3,
                      offset: const Offset(0, 1))
                ]),
            child: Material(
                color: on ? AppTheme.mainButton : AppTheme.surface,
                shape: StadiumBorder(
                    side: _focus && AppTheme.showFocus
                        ? AppTheme.focusSide
                        : BorderSide(
                            color: on
                                ? AppTheme.mainButton
                                : _hover
                                    ? AppTheme.skyBlue
                                    : const Color(0xFFD6DEE8),
                            width: 1.5)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                    onTap: () => widget.onChanged(!on),
                    onHover: (v) => setState(() => _hover = v),
                    onFocusChange: (v) => setState(() => _focus = v),
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 8),
                            // Spot names can be long (DECISIONS 069): the
                            // label shrinks rather than overflow a phone.
                            child: Center(
                                widthFactor: 1,
                                child: Text(widget.label,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: AppTheme.buttonText(
                                            size: 14,
                                            weight: on
                                                ? FontWeight.w800
                                                : FontWeight.w600)
                                        .copyWith(
                                            color: on
                                                ? Colors.white
                                                : AppTheme.textPrimary)))))))));
  }
}

/// One of Lemon's suggested replies (DECISIONS 088): a soft pale-blue pill
/// with navy words under her latest question, like a chat app's quick
/// replies. Tapping it sends the words as the traveller's own message.
/// Words only, a shade deeper on hover and another on press.
class SuggestedReply extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;
  const SuggestedReply(
      {super.key, required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) => PressFeedback(
      child: TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
                  foregroundColor: AppTheme.ctaInk,
                  minimumSize: const Size(48, 40),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  shape: const StadiumBorder(),
                  textStyle:
                      AppTheme.buttonText(size: 14.5, weight: FontWeight.w700))
              .copyWith(
                  backgroundColor: AppTheme.partnerFill(),
                  overlayColor: AppTheme.quietOverlay,
                  side: AppTheme.focusOutline()),
          child: Text(label)));
}
