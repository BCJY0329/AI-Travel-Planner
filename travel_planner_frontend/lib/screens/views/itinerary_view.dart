import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../config/app_theme.dart';
import '../../config/discover_content.dart';
import '../../models/itinerary_models.dart';
import '../../services/place_photos.dart';
import '../../widgets/focus_ring.dart';
import '../../widgets/gentle_reveal.dart';
import '../../widgets/hover_lift.dart';
import '../../widgets/lemon_motion.dart';
import '../../widgets/page_parts.dart';

// Lemon's tip colours: lemon sorbet with a sand edge and honey-brown text.
const _tipFill = AppTheme.sorbet;
const _tipNoteFill = Color(0xFFFFFDF6);
const _tipBorder = AppTheme.sandBorder;
const _tipInk = AppTheme.sorbetInk;

/// Each day gets its own soft colour (header tint, accent) so days are easy
/// to tell apart, as in the original itinerary.
const _dayTones = [
  (AppTheme.ctaSoft, AppTheme.cta),
  (AppTheme.peach, AppTheme.peachAccent),
  (AppTheme.sorbet, AppTheme.sand),
  (AppTheme.lilac, AppTheme.lilacAccent),
];

class ItineraryView extends StatefulWidget {
  final ItineraryResponse? itinerary;
  final VoidCallback onOpenLemon;

  /// Change one day (DECISIONS 069). Null hides the edit buttons; a demo
  /// plan never shows them, since real and demo days are never mixed.
  final ValueChanged<PlanEdit>? onEdit;

  /// Country photos for destinations without a bundled photo.
  /// Null (as in most tests) keeps the plain banner.
  final PlacePhotoSource? photos;

  /// Travel between a day's stops (DECISIONS 074 part A). Null (as in most
  /// tests) shows no travel rows; demo plans never ask.
  final Future<DayLegs> Function(ItineraryDay day)? legsFor;

  /// Moves a stop within its day: drag, or Move to… (DECISIONS 077). From
  /// and to are 0-based. Null (and demo plans) hides both.
  final void Function(int day, int from, int to)? onMove;

  /// "Change hotel…": another of the plan's nearby hotels, for every day
  /// (DECISIONS 078). Null (and demo plans) hides it.
  final ValueChanged<TripHotel>? onHotel;
  const ItineraryView(
      {super.key,
      required this.itinerary,
      required this.onOpenLemon,
      this.onEdit,
      this.photos,
      this.legsFor,
      this.onMove,
      this.onHotel});
  @override
  State<ItineraryView> createState() => _ItineraryViewState();
}

class _ItineraryViewState extends State<ItineraryView> {
  int _day = 0;
  final _banner = BannerPhoto();

  /// Travel legs per day, keyed by the day's contents so an edited day
  /// loads again and an unchanged one doesn't.
  final _legs = <String, Future<DayLegs>>{};

  /// Days load two at a time, so a long trip doesn't flood the backend's
  /// shared Geoapify limit and push later days past their 20 s.
  static const _parallelDays = 2;
  int _loading = 0;
  final _queued = <Completer<void>>[];

  String _legsKey(ItineraryDay day) =>
      '${day.day}|${jsonEncode(day.toJson())}';

  Future<DayLegs> _legsOf(ItineraryDay day) =>
      _legs.putIfAbsent(_legsKey(day), () => _loadLegs(day));

  Future<DayLegs> _loadLegs(ItineraryDay day) async {
    if (_loading >= _parallelDays) {
      final turn = Completer<void>();
      _queued.add(turn);
      await turn.future; // the finishing day hands over its slot
    } else {
      _loading++;
    }
    try {
      return await widget.legsFor!(day);
    } catch (_) {
      return const DayLegs(failed: true);
    } finally {
      if (_queued.isNotEmpty) {
        _queued.removeAt(0).complete();
      } else {
        _loading--;
      }
    }
  }

  void _retryLegs(ItineraryDay day) {
    _legs.remove(_legsKey(day));
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant ItineraryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.itinerary, widget.itinerary)) _day = 0;
  }

  String _date(String? value) {
    final date = DateTime.tryParse(value ?? '');
    if (date == null) return value ?? '';
    return MaterialLocalizations.of(context).formatMediumDate(date);
  }

  /// "Nov 12 – Nov 14" from the first and last dated days, if any.
  String? _dateRange(ItineraryResponse trip) {
    final dates = [
      for (final day in trip.days)
        if (DateTime.tryParse(day.date ?? '') case final date?) date
    ];
    if (dates.isEmpty) return null;
    final format = MaterialLocalizations.of(context).formatShortMonthDay;
    final first = format(dates.first), last = format(dates.last);
    return first == last ? first : '$first – $last';
  }

  Future<void> _copy(ItineraryResponse trip) async {
    final text = StringBuffer(
        '${trip.destination} itinerary${trip.providerUsed == 'mock' ? ' (DEMO)' : ''}\n${trip.summary ?? ''}\n');
    for (final day in trip.days) {
      text.writeln('\nDay ${day.day} ${day.date ?? ''}');
      if (day.hotel != null) text.writeln('Start at ${day.hotel!.name}');
      for (final activity in day.activities) {
        text.writeln('${activity.time} ${activity.activity}');
        if (activity.location != null) text.writeln(activity.location);
        if (activity.notes != null) text.writeln(activity.notes);
      }
      if (day.hotel != null) text.writeln('Back to ${day.hotel!.name}');
    }
    try {
      await Clipboard.setData(ClipboardData(text: text.toString()));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Full itinerary copied')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not copy. Please try again.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.itinerary;
    if (trip == null) return _PrePlan(onOpenLemon: widget.onOpenLemon);
    final demo = trip.providerUsed == 'mock';
    final photo = _banner.resolve(widget.photos, trip.destination.trim(), () {
      if (mounted) setState(() {});
    });
    return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 120),
        child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1320),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _TripBanner(
                          trip: trip,
                          photo: photo,
                          demo: demo,
                          dateRange: _dateRange(trip),
                          onCopy: () => _copy(trip),
                          onOpenLemon: widget.onOpenLemon),
                      if (demo)
                        Container(
                            margin: const EdgeInsets.only(top: 16),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 14),
                            decoration: BoxDecoration(
                                color: AppTheme.sorbet,
                                borderRadius: BorderRadius.circular(18)),
                            child: const Row(children: [
                              Icon(Icons.info_outline_rounded, color: _tipInk),
                              SizedBox(width: 10),
                              Expanded(
                                  child: Text(
                                      'This is a sample plan, not a personalized itinerary for your dates. Open Lemon to retry generation.',
                                      style: TextStyle(
                                          color: _tipInk,
                                          fontWeight: FontWeight.w600))),
                            ])),
                      if (trip.summary?.isNotEmpty == true)
                        Padding(
                            padding: const EdgeInsets.only(top: 22),
                            child: GentleReveal(
                                child: _Overview(summary: trip.summary!))),
                      const SizedBox(height: 18),
                      HowToSteps(tints: const [
                        AppTheme.ctaSoft,
                        AppTheme.peach,
                        AppTheme.lilac
                      ], steps: [
                        if (trip.days.length > 1)
                          (
                            'Pick a day to focus',
                            'Or keep All days to see the whole trip.'
                          ),
                        (
                          "Open Lemon's tips",
                          'Little bits of local advice for each stop.'
                        ),
                        (
                          'Copy and share',
                          'Send the whole plan to your travel buddies.'
                        ),
                      ]),
                      const SizedBox(height: 30),
                      if (trip.days.length > 1)
                        Padding(
                            padding: const EdgeInsets.only(bottom: 18),
                            child: Wrap(spacing: 8, runSpacing: 8, children: [
                              ChoiceChip(
                                  label: const Text('All days'),
                                  showCheckmark: false,
                                  selected: _day == 0,
                                  onSelected: (_) => setState(() => _day = 0)),
                              for (final day in trip.days)
                                ChoiceChip(
                                    label: Text('Day ${day.day}'),
                                    showCheckmark: false,
                                    selected: _day == day.day,
                                    onSelected: (_) =>
                                        setState(() => _day = day.day)),
                            ])),
                      if (!demo &&
                          widget.legsFor != null &&
                          trip.days.any((d) => d.activities
                              .any((a) => a.placeStatus == 'verified')))
                        const Padding(
                            padding: EdgeInsets.only(bottom: 14),
                            child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(Icons.info_outline_rounded,
                                      size: 17, color: AppTheme.textSecondary),
                                  SizedBox(width: 6),
                                  Expanded(
                                      child: Text(
                                          'All travel times are estimates from map data and may differ on the day.',
                                          style: TextStyle(
                                              color: AppTheme.textSecondary,
                                              fontSize: 13.5))),
                                ])),
                      LayoutBuilder(builder: (context, box) {
                        final days = trip.days
                            .where((d) => _day == 0 || d.day == _day)
                            .toList();
                        final columns = box.maxWidth >= 1050 &&
                                days.length > 1 &&
                                MediaQuery.textScalerOf(context).scale(16) <= 22
                            ? 2
                            : 1;
                        final width =
                            (box.maxWidth - (columns - 1) * 20) / columns;
                        return Wrap(spacing: 20, runSpacing: 20, children: [
                          for (var i = 0; i < days.length; i++)
                            SizedBox(
                                width: width,
                                child: GentleReveal(
                                    delay: Duration(
                                        milliseconds: 90 * (i < 6 ? i : 6)),
                                    child: _dayCard(days[i],
                                        editable:
                                            !demo && widget.onEdit != null,
                                        travel: !demo &&
                                            widget.legsFor != null,
                                        movable: !demo &&
                                            widget.onMove != null))),
                        ]);
                      }),
                      const SizedBox(height: 28),
                      PhotoCredits(photos: [photo]),
                    ]))));
  }

  /// "Adjust day": what to change, in the traveller's words.
  Future<void> _adjust(ItineraryDay day) async {
    final instruction = await showDialog<String>(
        context: context, builder: (_) => _AdjustDialog(day: day.day));
    final text = instruction?.trim() ?? '';
    if (!mounted || text.isEmpty) return;
    widget.onEdit?.call(
        PlanEdit(action: 'adjust_day', day: day.day, instruction: text));
  }

  /// "Move to…" on stop [from] (0-based) of [day].
  Future<void> _moveTo(ItineraryDay day, int from) async {
    final to = await showDialog<int>(
        context: context,
        builder: (_) => _MoveDialog(
            day: day, from: from, onAskLemon: widget.onOpenLemon));
    if (!mounted || to == null || to == from) return;
    widget.onMove?.call(day.day, from, to);
  }

  Widget _dayCard(ItineraryDay day,
      {bool editable = false, bool travel = false, bool movable = false}) {
    final (tint, accent) = _dayTones[(day.day - 1).abs() % _dayTones.length];
    final count = day.activities.length;
    // A day of one stop has nothing to reorder.
    final canMove = movable && count > 1;
    // Travel rows only for a grounded day with two or more places to link,
    // or one and the day's hotel (DECISIONS 078).
    final placed = day.activities.where(hasSetPlace).length;
    final grounded = day.activities.any((a) => a.placeStatus == 'verified');
    if (!travel || !grounded || placed < (day.hotel != null ? 1 : 2)) {
      return _dayCardWith(day, tint, accent, count, editable,
          travel && grounded, null, false, canMove);
    }
    return FutureBuilder<DayLegs>(
        future: _legsOf(day),
        builder: (context, snap) => _dayCardWith(
            day,
            tint,
            accent,
            count,
            editable,
            true,
            // While a moved or edited day reloads, FutureBuilder still
            // holds the old order's legs; they'd sit on the wrong stops.
            snap.connectionState == ConnectionState.done ? snap.data : null,
            snap.connectionState != ConnectionState.done,
            canMove));
  }

  /// [grounded]: the day's places were checked, so a stop with no place is
  /// a meal or free time and gets its "No set place" note.
  Widget _dayCardWith(
      ItineraryDay day,
      Color tint,
      Color accent,
      int count,
      bool editable,
      bool grounded,
      DayLegs? legs,
      bool loadingLegs,
      bool canMove) {
    // Real route times replace the plan's estimates once they load.
    final warnings =
        legs != null && !legs.failed ? legs.warnings : day.warnings;
    bool warned(TravelLeg leg) => warnings.any((w) =>
        w.isTravel && w.fromStop == leg.fromStop && w.toStop == leg.toStop);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.black.withValues(alpha: .05))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          color: tint,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
          child: Row(children: [
            Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: accent, borderRadius: BorderRadius.circular(14)),
                child: Text('${day.day}',
                    style: tripHeading.copyWith(
                        color: AppTheme.lemonInk, fontSize: 17))),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text('Day ${day.day}',
                      style: tripHeading.copyWith(
                          color: AppTheme.textPrimary, fontSize: 17)),
                  if (day.date != null)
                    Text(_date(day.date),
                        style: const TextStyle(
                            color: AppTheme.textSecondary, fontSize: 13.5)),
                ])),
            Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(999)),
                child: Text('$count stop${count == 1 ? '' : 's'}',
                    style: const TextStyle(
                        color: AppTheme.primary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700))),
          ]),
        ),
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (editable)
                    Padding(
                        padding: const EdgeInsets.fromLTRB(22, 6, 22, 4),
                        child: Wrap(spacing: 10, runSpacing: 8, children: [
                          _EditButton(
                              label: 'Regenerate day',
                              icon: Icons.refresh_rounded,
                              onPressed: () => widget.onEdit!(PlanEdit(
                                  action: 'regenerate_day', day: day.day))),
                          _EditButton(
                              label: 'Adjust day',
                              icon: Icons.tune_rounded,
                              onPressed: () => _adjust(day)),
                        ])),
                  if (warnings.isNotEmpty)
                    _WarningBox(
                        warnings: warnings,
                        onFix: editable
                            ? () => widget.onEdit!(
                                PlanEdit(action: 'fix_day', day: day.day))
                            : null),
                  if (day.activities.isEmpty)
                    const Padding(
                        padding: EdgeInsets.all(22),
                        child: Text('No activities planned for this day.')),
                  if (loadingLegs)
                    const _TravelNote(
                        icon: Icons.route_rounded,
                        text: 'Working out travel times between stops…'),
                  if (legs?.failed == true)
                    _TravelNote(
                        icon: Icons.route_rounded,
                        text: "Couldn't load travel times.",
                        onRetry: () => _retryLegs(day)),
                  if (grounded && day.hotel == null && editable)
                    const _TravelNote(
                        icon: Icons.hotel_rounded,
                        text: "Lemon couldn't find a hotel near your stops. "
                            "Tell her in the chat where you're staying."),
                  _stopList(day, tint, accent, editable, grounded, legs,
                      warned, canMove),
                ])),
      ]),
    );
  }

  /// The day's stops, each with the travel row leading into it. When stops
  /// can move (DECISIONS 077) it is a reorderable list: drag the ⠿ handle,
  /// or long-press a stop on a touch screen.
  Widget _stopList(
      ItineraryDay day,
      Color tint,
      Color accent,
      bool editable,
      bool grounded,
      DayLegs? legs,
      bool Function(TravelLeg) warned,
      bool canMove) {
    final stops = day.activities;
    final hotel = day.hotel;
    final indent = canMove ? handleIndent : 0.0;
    final options = widget.itinerary?.hotelOptions ?? const <TripHotel>[];
    final canChange = widget.onHotel != null &&
        widget.itinerary?.providerUsed != 'mock' &&
        options.any((h) => !h.sameAs(hotel));
    // The day starts and ends at its hotel (DECISIONS 078); these rows
    // aren't stops, so they never move.
    final start = hotel == null
        ? null
        : _HotelRow(
            hotel: hotel,
            start: true,
            accent: accent,
            indent: indent,
            onChange: canChange ? () => _changeHotel(hotel, options) : null);
    final out = legs?.fromHotel;
    final back = legs?.toHotel;
    final end = hotel == null
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
                if (back != null)
                  _TravelRow(
                      leg: back,
                      accent: accent,
                      from: back.via.isEmpty || back.fromStop < 1
                          ? null
                          : _stopName(stops[back.fromStop - 1]),
                      toName: hotel.name,
                      indent: indent,
                      onRetry: () => _retryLegs(day)),
                _HotelRow(
                    hotel: hotel, start: false, accent: accent, indent: indent),
              ]);
    Widget item(int i) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (out != null && hotel != null && out.toStop == i + 1)
                _TravelRow(
                    leg: out,
                    accent: accent,
                    from: out.via.isEmpty ? null : hotel.name,
                    indent: indent,
                    onRetry: () => _retryLegs(day)),
              if (legs?.into(i + 1) case final leg?)
                _TravelRow(
                    leg: leg,
                    accent: accent,
                    from: leg.via.isEmpty
                        ? null
                        : _stopName(stops[leg.fromStop - 1]),
                    warned: warned(leg),
                    indent: canMove ? handleIndent : 0,
                    onRetry: () => _retryLegs(day)),
              _Stop(
                  activity: stops[i],
                  day: day.day,
                  number: i + 1,
                  tint: tint,
                  accent: accent,
                  last: i == stops.length - 1 && hotel == null,
                  noPlaceNote: grounded && !hasSetPlace(stops[i])
                      ? noPlaceNote(stops[i])
                      : null,
                  handle: canMove
                      ? ReorderableDragStartListener(
                          index: i,
                          child: Tooltip(
                              message: 'Drag to move stop ${i + 1}',
                              child: const MouseRegion(
                                  cursor: SystemMouseCursors.grab,
                                  child: SizedBox(
                                      height: 44,
                                      child: Icon(Icons.drag_indicator_rounded,
                                          color: Color(0xFF7A8798))))))
                      : null,
                  onMoveTo: canMove ? () => _moveTo(day, i) : null,
                  onSwap: editable
                      ? () => widget.onEdit!(PlanEdit(
                          action: 'swap_activity', day: day.day, stop: i + 1))
                      : null),
            ]);
    if (!canMove) {
      return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (start != null) start,
            for (var i = 0; i < stops.length; i++) item(i),
            if (end != null) end,
          ]);
    }
    return ReorderableListView(
        header: start,
        footer: end,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        // The target is already counted with the dragged stop removed.
        onReorderItem: (from, to) {
          if (to != from) widget.onMove?.call(day.day, from, to);
        },
        children: [
          for (var i = 0; i < stops.length; i++)
            ReorderableDelayedDragStartListener(
                key: ValueKey('stop-${day.day}-$i-${stops[i].time}-${stops[i].activity}'),
                index: i,
                child: item(i)),
        ]);
  }

  static String _stopName(ItineraryActivity stop) =>
      stop.location?.isNotEmpty == true ? stop.location! : stop.activity;

  /// "Change hotel…" (DECISIONS 078): one of the plan's nearby hotels.
  Future<void> _changeHotel(TripHotel current, List<TripHotel> options) async {
    final picked = await showDialog<TripHotel>(
        context: context,
        builder: (_) => _HotelDialog(
            current: current,
            options: options,
            onAskLemon: widget.onOpenLemon));
    if (!mounted || picked == null || picked.sameAs(current)) return;
    widget.onHotel?.call(picked);
  }
}

/// Where the day starts ([start]) or ends: its hotel (DECISIONS 078). Not a
/// stop: no number, no time, never moved. There are no prices or ratings, so
/// a suggestion says to check them before booking.
class _HotelRow extends StatelessWidget {
  final TripHotel hotel;
  final bool start;
  final Color accent;
  final double indent;
  final VoidCallback? onChange;
  const _HotelRow(
      {required this.hotel,
      required this.start,
      required this.accent,
      this.indent = 0,
      this.onChange});

  @override
  Widget build(BuildContext context) {
    const label = TextStyle(
        fontSize: 11.5,
        letterSpacing: 1,
        fontWeight: FontWeight.w700,
        color: AppTheme.textSecondary);
    final tag = Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
            color: hotel.isUsers ? AppTheme.ctaSoft : _tipFill,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
                color: hotel.isUsers ? AppTheme.border : _tipBorder)),
        child: Text(
            hotel.isUsers
                ? 'Your hotel'
                : hotel.reason != null
                    ? "Lemon's pick"
                    : 'Suggested by Lemon',
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: hotel.isUsers ? AppTheme.primary : _tipInk)));
    return Semantics(
        container: true,
        label: start
            ? 'Start the day at ${hotel.name}'
            : 'End the day back at ${hotel.name}',
        child: Padding(
            padding: EdgeInsets.fromLTRB(16 + indent, start ? 10 : 4, 8, 10),
            child: Stack(clipBehavior: Clip.none, children: [
              // The timeline leaves the hotel and comes back to it.
              Positioned(
                  left: 11,
                  top: start ? 24 : -14,
                  bottom: start ? -30 : null,
                  height: start ? null : 18,
                  child: Container(width: 2, color: accent)),
              ExcludeSemantics(
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                            color: AppTheme.surface,
                            shape: BoxShape.circle,
                            border: Border.all(color: AppTheme.primary, width: 2)),
                        child: const Icon(Icons.hotel_rounded,
                            size: 13, color: AppTheme.primary)),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(start ? 'START OF THE DAY' : 'END OF THE DAY',
                                    style: label),
                                if (start) tag,
                              ]),
                          const SizedBox(height: 4),
                          Text(start ? hotel.name : 'Back to ${hotel.name}',
                              style: const TextStyle(
                                  color: AppTheme.textPrimary,
                                  fontSize: 15.5,
                                  height: 1.35,
                                  fontWeight: FontWeight.w700)),
                          if (start && hotel.address?.isNotEmpty == true)
                            Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(hotel.address!,
                                    style: const TextStyle(
                                        color: AppTheme.textSecondary,
                                        fontSize: 13.5,
                                        height: 1.35))),
                          if (start && !hotel.isUsers)
                            Padding(
                                padding: const EdgeInsets.only(top: 4),
                                // Lemon's reason for her pick (DECISIONS 079).
                                child: Text(
                                    '${hotel.reason ?? 'Close to your stops.'} '
                                    'Check prices and reviews before booking.',
                                    style: const TextStyle(
                                        color: AppTheme.textSecondary,
                                        fontSize: 12.5,
                                        fontStyle: FontStyle.italic,
                                        height: 1.35))),
                        ])),
                  ])),
              if (onChange != null)
                Positioned(
                    right: 0,
                    top: -4,
                    child: IconButton(
                        tooltip: 'Change hotel',
                        onPressed: onChange,
                        icon: const Icon(Icons.edit_location_alt_rounded,
                            color: AppTheme.primary))),
            ])));
  }
}

/// "Change hotel": another of the plan's nearby hotels, for every day
/// (DECISIONS 078). Some days only, or a hotel not listed, go through Lemon
/// in the chat. Pops the chosen hotel, or null.
class _HotelDialog extends StatefulWidget {
  final TripHotel current;
  final List<TripHotel> options;
  final VoidCallback onAskLemon;
  const _HotelDialog(
      {required this.current, required this.options, required this.onAskLemon});
  @override
  State<_HotelDialog> createState() => _HotelDialogState();
}

class _HotelDialogState extends State<_HotelDialog> {
  TripHotel? _picked;

  @override
  Widget build(BuildContext context) {
    final options = [
      for (final h in widget.options)
        if (h.name != widget.current.name || h.lat != widget.current.lat) h
    ];
    return AlertDialog(
      title: Text('Change hotel', style: tripHeading.copyWith(fontSize: 20)),
      scrollable: true,
      content: SizedBox(
          width: 420,
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Now: ${widget.current.name}',
                    style: const TextStyle(color: AppTheme.textSecondary)),
                const SizedBox(height: 14),
                const Text('Other hotels near your stops, nearest first',
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary)),
                const SizedBox(height: 4),
                const Text(
                    'For every day of the trip. Lemon has no prices or ratings, '
                    'so check them before booking.',
                    style: TextStyle(
                        color: AppTheme.textSecondary, fontSize: 13, height: 1.4)),
                const SizedBox(height: 8),
                for (final h in options)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: _HotelOption(
                          hotel: h,
                          selected: identical(_picked, h),
                          onTap: () => setState(() => _picked = h))),
                const SizedBox(height: 4),
                Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('Staying somewhere else, or only some days? ',
                          style: TextStyle(
                              color: AppTheme.textSecondary, fontSize: 13.5)),
                      TextButton(
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onAskLemon();
                          },
                          child: const Text('Tell Lemon in the chat')),
                    ]),
              ])),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
            onPressed:
                _picked == null ? null : () => Navigator.pop(context, _picked),
            child: const Text('Use this hotel')),
      ],
    );
  }
}

/// One hotel in the Change hotel dialog: a real, selectable button.
class _HotelOption extends StatelessWidget {
  final TripHotel hotel;
  final bool selected;
  final VoidCallback onTap;
  const _HotelOption(
      {required this.hotel, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
          color: selected ? AppTheme.ctaSoft : AppTheme.surface,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                  color: selected ? AppTheme.primary : AppTheme.border,
                  width: selected ? 2 : 1)),
          child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      child: Row(children: [
                        Icon(
                            selected
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 20,
                            color: AppTheme.primary),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(hotel.name,
                                  style: const TextStyle(
                                      fontSize: 14,
                                      height: 1.35,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimary)),
                              if (hotel.address?.isNotEmpty == true)
                                Text(hotel.address!,
                                    style: const TextStyle(
                                        fontSize: 12.5,
                                        height: 1.35,
                                        color: AppTheme.textSecondary)),
                            ])),
                      ]))))));
}

/// A stop at a named place, confirmed or not. Meals and free time with no
/// place are bridged over by the travel row (DECISIONS 074 part A).
bool hasSetPlace(ItineraryActivity stop) =>
    stop.placeStatus == 'unverified' ||
    (stop.placeStatus == 'verified' && stop.lat != null && stop.lon != null);

final _mealWords = RegExp(
    r'\b(breakfast|brunch|lunch|dinner|supper|meal|eat|food|snack|cafe|coffee|street food)\b',
    caseSensitive: false);

/// What a stop with no set place says, on a grounded day.
String noPlaceNote(ItineraryActivity stop) =>
    _mealWords.hasMatch('${stop.activity} ${stop.location ?? ''}')
        ? 'No set place — walk around the area to find somewhere to eat'
        : 'No set place — explore the area at your own pace';

/// "12 min", "1 h", "1 h 20 min".
String travelMinutes(int minutes) {
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60, m = minutes % 60;
  return m == 0 ? '$h h' : '$h h $m min';
}

/// "900 m", "1.4 km", "23 km".
String travelDistance(int metres) {
  if (metres < 1000) return '$metres m';
  final km = metres / 1000;
  return km < 10 ? '${km.toStringAsFixed(1)} km' : '${km.round()} km';
}

/// A one-line note in the stop list: travel times loading, or failed.
class _TravelNote extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback? onRetry;
  const _TravelNote({required this.icon, required this.text, this.onRetry});
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.fromLTRB(22, 6, 22, 2),
      child: Wrap(
          spacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(icon, size: 16, color: AppTheme.textSecondary),
            Text(text,
                style: const TextStyle(
                    color: AppTheme.textSecondary, fontSize: 13.5)),
            if (onRetry != null)
              TextButton(onPressed: onRetry, child: const Text('Try again')),
          ]));
}

/// Walks under this are what Lemon recommends (DECISIONS 074 B).
const walkRecommendMetres = 2000;

/// Travel from the stop before to the next one, on the day's timeline.
/// Under 2 km Lemon recommends walking and puts taxi and bus/subway under
/// "Other ways"; further, taxi and bus/subway show and walking is the other
/// way. Bus/subway is an estimate (DECISIONS 075).
class _TravelRow extends StatefulWidget {
  final TravelLeg leg;
  final Color accent;

  /// The stop it starts from, named when stops without a place sit between.
  final String? from;

  /// This hop has a reachability warning (shown on the day).
  final bool warned;

  /// Extra left space when the stops have drag handles, so the thread lines up.
  final double indent;
  final VoidCallback onRetry;

  /// Where it goes when that isn't a stop: the hotel (DECISIONS 078).
  final String? toName;
  const _TravelRow(
      {required this.leg,
      required this.accent,
      required this.from,
      required this.onRetry,
      this.warned = false,
      this.indent = 0,
      this.toName});

  @override
  State<_TravelRow> createState() => _TravelRowState();
}

class _TravelRowState extends State<_TravelRow> {
  bool _more = false;

  static const _ink = TextStyle(
      color: AppTheme.textSecondary, fontSize: 13.5, height: 1.3);

  Widget _mode(IconData icon, String tip, String label) => Tooltip(
      message: tip,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: AppTheme.primary),
        const SizedBox(width: 4),
        // Wraps on a narrow phone or with large text.
        Flexible(child: Text(label, style: _ink)),
      ]));

  @override
  Widget build(BuildContext context) {
    final leg = widget.leg;
    final shown = <Widget>[], hidden = <Widget>[];
    final spoken = <String>[], spokenMore = <String>[];
    var recommendWalk = false;

    switch (leg.status) {
      case 'ready':
        final walk = leg.walk, drive = leg.drive, transit = leg.transit;
        final walkIt = walk != null &&
            (walk.metres < walkRecommendMetres ||
                (drive == null && transit == null));
        recommendWalk = walk != null && walk.metres < walkRecommendMetres;
        if (walk != null) {
          final w = _mode(Icons.directions_walk_rounded, 'On foot',
              '${travelMinutes(walk.minutes)} · ${travelDistance(walk.metres)}');
          final said =
              'walk ${travelMinutes(walk.minutes)}, ${travelDistance(walk.metres)}';
          (walkIt ? shown : hidden).add(w);
          (walkIt ? spoken : spokenMore).add(said);
        }
        final rides = walkIt ? hidden : shown;
        final ridesSaid = walkIt ? spokenMore : spoken;
        if (drive != null) {
          rides.add(_mode(Icons.local_taxi_rounded, 'By taxi',
              travelMinutes(drive.minutes)));
          ridesSaid.add('taxi ${travelMinutes(drive.minutes)}');
        }
        if (transit != null) {
          rides.add(_mode(
              Icons.directions_subway_rounded,
              'Bus/subway (estimate: no timetables or lines)',
              '${travelMinutes(transit.minutes)} (est.)'));
          ridesSaid.add('bus or subway about ${travelMinutes(transit.minutes)}');
        }
      case 'same_place':
        shown.add(const Text('Same spot — no travel needed', style: _ink));
        spoken.add('same spot, no travel needed');
      case 'unconfirmed':
        shown.add(
            const Text('Route unavailable — place not confirmed', style: _ink));
        spoken.add('route unavailable, place not confirmed');
      case 'no_route':
        shown.add(const Text('No route found between these stops', style: _ink));
        spoken.add('no route found');
      default:
        shown.add(const Text('Travel time unavailable', style: _ink));
        spoken.add('travel time unavailable');
    }
    if (recommendWalk) {
      shown.add(Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          decoration: BoxDecoration(
              color: AppTheme.lemonTint,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: AppTheme.lemonAccent)),
          child: const Text('🍋 Lemon recommends walking',
              style: TextStyle(
                  color: AppTheme.sorbetInk,
                  fontSize: 12,
                  fontWeight: FontWeight.w600))));
      spoken.add('Lemon recommends walking');
    }
    if (widget.warned) {
      shown.insert(
          0,
          const Tooltip(
              message: 'This hop may not fit. See the note on this day.',
              child: Icon(Icons.warning_amber_rounded,
                  size: 17, color: AppTheme.sandInk)));
      spoken.insert(0, 'may not fit in time');
    }
    if (_more) spoken.addAll(spokenMore);

    return Semantics(
        container: true,
        label:
            'Travel to ${widget.toName ?? 'stop ${leg.toStop}'}${widget.from != null ? ' from ${widget.from}' : ''}: ${spoken.join('; ')}',
        child: Padding(
            padding: EdgeInsets.fromLTRB(22 + widget.indent, 0, 22, 0),
            child: Stack(clipBehavior: Clip.none, children: [
              // The day's timeline runs on through the travel row.
              Positioned(
                  left: 5,
                  top: 0,
                  bottom: -20,
                  child: Container(width: 2, color: widget.accent)),
              Padding(
                  padding: const EdgeInsets.fromLTRB(26, 4, 0, 4),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ExcludeSemantics(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              if (widget.from != null)
                                Padding(
                                    padding: const EdgeInsets.only(bottom: 2),
                                    child: Text('From ${widget.from}',
                                        style: _ink.copyWith(
                                            fontSize: 12.5,
                                            fontStyle: FontStyle.italic))),
                              Wrap(
                                  spacing: 14,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: shown),
                              if (_more && hidden.isNotEmpty)
                                Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Wrap(
                                        spacing: 14,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: hidden)),
                            ])),
                        if (hidden.isNotEmpty)
                          TextButton.icon(
                              onPressed: () => setState(() => _more = !_more),
                              icon: Icon(
                                  _more
                                      ? Icons.expand_less_rounded
                                      : Icons.expand_more_rounded,
                                  size: 18),
                              label: Text(_more ? 'Fewer ways' : 'Other ways')),
                        if (leg.status == 'unavailable')
                          TextButton(
                              onPressed: widget.onRetry,
                              child: const Text('Try again')),
                      ])),
            ])));
  }
}

/// What a warning says (DECISIONS 074 B). Travel times are estimates, so
/// they say "about".
String reachMessage(ReachWarning w) {
  final by = switch (w.mode) {
    'walk' => 'on foot',
    'transit' => 'by bus/subway',
    _ => 'by taxi',
  };
  return switch (w.kind) {
    'too_far' =>
      'You may not make it from ${w.fromName} to ${w.toName} by ${w.toTime} '
          '(about ${travelMinutes(w.neededMinutes ?? 0)} $by).',
    'no_route' => "There's no route from ${w.fromName} to ${w.toName}.",
    _ => switch (w.clash) {
        'same' => 'Stops ${w.fromStop} and ${w.toStop} are both at ${w.toTime}.',
        'order' =>
          'Stop ${w.toStop} (${w.toTime}) is earlier than stop ${w.fromStop} (${w.fromTime}).',
        _ => 'Stop ${w.fromStop}’s time (“${w.fromTime}”) isn’t a clock time.',
      },
  };
}

/// The day's reachability and time-clash warnings (DECISIONS 074 B).
class _WarningBox extends StatelessWidget {
  final List<ReachWarning> warnings;

  /// "Fix this day"; null on demo plans or without editing.
  final VoidCallback? onFix;
  const _WarningBox({required this.warnings, this.onFix});

  static const _ink = TextStyle(
      color: AppTheme.sandInk, fontSize: 14, height: 1.4);

  Widget _group(String title, List<ReachWarning> items, List<Widget> after) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.warning_amber_rounded,
              size: 18, color: AppTheme.sandInk),
          const SizedBox(width: 6),
          Expanded(
              child: Text(title,
                  style: _ink.copyWith(fontWeight: FontWeight.w700))),
        ]),
        for (final w in items)
          Padding(
              padding: const EdgeInsets.only(top: 4, left: 24),
              child: Text(reachMessage(w), style: _ink)),
        ...after,
      ]);

  @override
  Widget build(BuildContext context) {
    final travel = warnings.where((w) => w.isTravel).toList();
    final clashes = warnings.where((w) => !w.isTravel).toList();
    return Container(
        margin: const EdgeInsets.fromLTRB(22, 8, 22, 6),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
            color: AppTheme.peach,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.peachAccent)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (travel.isNotEmpty)
            _group('Travel may not fit', travel, [
              if (onFix != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8, left: 24),
                    child: _EditButton(
                        label: 'Fix this day',
                        icon: Icons.auto_fix_high_rounded,
                        compact: true,
                        tooltip: 'Ask Lemon to rework this day so every stop fits',
                        onPressed: onFix!)),
            ]),
          if (travel.isNotEmpty && clashes.isNotEmpty)
            const SizedBox(height: 12),
          if (clashes.isNotEmpty)
            _group('Times clash on this day', clashes, [
              const Padding(
                  padding: EdgeInsets.only(top: 6, left: 24),
                  child: Text(
                      'You can go ahead with this plan as it is, or regenerate this day later.',
                      style: _ink)),
            ]),
        ]));
  }
}

/// Photo header with the trip's name, facts and main actions.
class _TripBanner extends StatelessWidget {
  final ItineraryResponse trip;
  final DiscoverPhoto? photo;
  final bool demo;
  final String? dateRange;
  final VoidCallback onCopy, onOpenLemon;
  const _TripBanner(
      {required this.trip,
      required this.photo,
      required this.demo,
      required this.dateRange,
      required this.onCopy,
      required this.onOpenLemon});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 820;
        final stops =
            trip.days.fold<int>(0, (sum, day) => sum + day.activities.length);
        final days = trip.days.length;
        Widget fact(String text) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .18),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Colors.white.withValues(alpha: .35))),
            child: Text(text,
                style: const TextStyle(color: Colors.white, fontSize: 14)));
        return ClipRRect(
            borderRadius: BorderRadius.circular(30),
            child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: wide ? 340 : 300),
                child: Stack(alignment: Alignment.bottomLeft, children: [
                  Positioned.fill(
                      child: Stack(fit: StackFit.expand, children: [
                    const _PlainBanner(),
                    if (photo != null) SlowZoom(child: BannerImage(photo!)),
                  ])),
                  const Positioned.fill(
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              gradient: LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.topCenter,
                                  colors: [
                        Color(0xD1141C24),
                        Color(0x59141C24),
                        Color(0x26141C24)
                      ],
                                  stops: [
                        0,
                        .55,
                        1
                      ])))),
                  Padding(
                      padding: EdgeInsets.symmetric(
                          horizontal: wide ? 44 : 22, vertical: wide ? 40 : 26),
                      child: SizedBox(
                          width: double.infinity,
                          child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.end,
                              spacing: 20,
                              runSpacing: 20,
                              children: [
                                ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 680),
                                    child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          GentleReveal(
                                              child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 12,
                                                      vertical: 5),
                                                  decoration: BoxDecoration(
                                                      color: demo
                                                          ? AppTheme.sand
                                                          : AppTheme.sorbet,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              999)),
                                                  child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                            demo
                                                                ? Icons
                                                                    .info_outline
                                                                : Icons
                                                                    .route_rounded,
                                                            size: 15,
                                                            color: AppTheme
                                                                .sorbetInk),
                                                        const SizedBox(
                                                            width: 6),
                                                        Text(
                                                            demo
                                                                ? 'Demo itinerary'
                                                                : 'Planned by Lemon',
                                                            style: const TextStyle(
                                                                color: AppTheme
                                                                    .sorbetInk,
                                                                fontSize: 13,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700)),
                                                      ]))),
                                          const SizedBox(height: 12),
                                          GentleReveal(
                                              delay: const Duration(
                                                  milliseconds: 80),
                                              child: Text(
                                                  '${trip.destination} itinerary',
                                                  style: tripHeading.copyWith(
                                                      color: Colors.white,
                                                      fontSize: wide ? 42 : 28,
                                                      height: 1.12,
                                                      letterSpacing: -1))),
                                          const SizedBox(height: 14),
                                          GentleReveal(
                                              delay: const Duration(
                                                  milliseconds: 160),
                                              child: Wrap(
                                                  spacing: 8,
                                                  runSpacing: 8,
                                                  children: [
                                                    fact(
                                                        '$days day${days == 1 ? '' : 's'}'),
                                                    if (dateRange != null)
                                                      fact(dateRange!),
                                                    fact(
                                                        '$stops stop${stops == 1 ? '' : 's'}'),
                                                  ])),
                                        ])),
                                GentleReveal(
                                    delay: const Duration(milliseconds: 240),
                                    child: Wrap(
                                        spacing: 10,
                                        runSpacing: 10,
                                        children: [
                                          HoverLift(
                                              child: OutlinedButton.icon(
                                                  onPressed: onCopy,
                                                  style: OutlinedButton.styleFrom(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 20,
                                                          vertical: 17),
                                                      textStyle:
                                                          AppTheme.buttonText(
                                                              size: 15,
                                                              weight: FontWeight
                                                                  .w700)),
                                                  icon: const Icon(
                                                      Icons.copy_outlined,
                                                      size: 18),
                                                  label: const Text(
                                                      'Copy itinerary'))),
                                          HoverLift(
                                              child: ElevatedButton(
                                                  onPressed: onOpenLemon,
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                                  horizontal:
                                                                      20,
                                                                  vertical:
                                                                      17)),
                                                  child: const Text(
                                                      'Change with Lemon'))),
                                        ])),
                              ]))),
                ])));
      });
}

/// The sky blue banner used when a destination has no photo.
class _PlainBanner extends StatelessWidget {
  const _PlainBanner();
  @override
  Widget build(BuildContext context) => const DecoratedBox(
      decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppTheme.primaryLight, AppTheme.primaryDark])));
}

/// Lemon's summary of the whole trip.
class _Overview extends StatelessWidget {
  final String summary;
  const _Overview({required this.summary});
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
      decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.black.withValues(alpha: .05))),
      child: Row(children: [
        const LemonCircle(size: 72, background: AppTheme.surface),
        const SizedBox(width: 18),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text("LEMON'S OVERVIEW",
              style: TextStyle(
                  color: AppTheme.primary,
                  fontSize: 14,
                  letterSpacing: 1.4,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(summary,
              style: lemonNote.copyWith(
                  color: AppTheme.textPrimary, fontSize: 17.5)),
        ])),
      ]));
}

// Lemon's invitations to open a tip.
const _tipLabels = [
  'A little tip from Lemon',
  'Psst! Lemon has an idea',
  'Ooh, Lemon’s secret for this one',
  'Lemon’s happy hint',
];

/// Every ordering of [_tipLabels], shuffled once with a fixed seed so a plan
/// looks the same on every rebuild. Day n takes ordering n, so no two days in
/// a row share an order, and no label repeats within a day's first four stops.
final List<List<String>> _tipOrders = () {
  List<List<String>> permute(List<String> items) => items.length <= 1
      ? [items]
      : [
          for (final head in items)
            for (final rest in permute([...items]..remove(head)))
              [head, ...rest]
        ];
  return permute(_tipLabels)..shuffle(math.Random(7));
}();

/// The tip label for stop [number] (1-based) on day [day].
/// The map place a verified stop was matched to, when its name is not just
/// the stop's own name (DECISIONS 071), so a wrong match is easy to spot.
String? matchedPlaceLabel(ItineraryActivity activity) {
  final matched = activity.placeName?.trim() ?? '';
  if (activity.placeStatus != 'verified' || matched.isEmpty) return null;
  String fold(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');
  final a = fold(activity.location ?? ''), b = fold(matched);
  if (b.isEmpty || a.contains(b) || (a.isNotEmpty && b.contains(a))) {
    return null;
  }
  return 'Matched: $matched';
}

String tipLabelFor(int day, int number) {
  final order = _tipOrders[(day - 1) % _tipOrders.length];
  return order[(number - 1) % order.length];
}

/// One stop on a day's timeline, with Lemon's tip behind a toggle.
class _Stop extends StatefulWidget {
  final ItineraryActivity activity;
  final int day, number;
  final Color tint, accent;
  final bool last;

  /// "Swap": replace this one stop (DECISIONS 069).
  final VoidCallback? onSwap;

  /// "No set place — …" for a meal or free time on a grounded day.
  final String? noPlaceNote;

  /// The ⠿ drag handle, when stops can be moved (DECISIONS 077).
  final Widget? handle;

  /// "Move to…" in the stop's menu (DECISIONS 077).
  final VoidCallback? onMoveTo;
  const _Stop(
      {required this.activity,
      required this.day,
      required this.number,
      required this.tint,
      required this.accent,
      required this.last,
      this.onSwap,
      this.noPlaceNote,
      this.handle,
      this.onMoveTo});
  @override
  State<_Stop> createState() => _StopState();
}

class _StopState extends State<_Stop> {
  bool _hover = false, _open = false;
  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final motion = reduced ? Duration.zero : AppTheme.motionStandard;
    final activity = widget.activity;
    final hasTip = activity.notes?.isNotEmpty == true;
    return MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: AnimatedContainer(
            duration: motion,
            color: _hover ? const Color(0xFFF7FAFE) : const Color(0x00FFFFFF),
            // With a handle the dot moves right by handleIndent; the travel
            // rows move their thread by the same amount.
            padding: EdgeInsets.fromLTRB(
                widget.handle != null ? 22 + handleIndent - _handleWidth : 22,
                12,
                widget.onSwap != null || widget.onMoveTo != null ? 8 : 22,
                12),
            child: Stack(clipBehavior: Clip.none, children: [
              // The timeline thread, running on to the next stop's dot.
              if (!widget.last)
                Positioned(
                    left: 5 + (widget.handle != null ? _handleWidth : 0),
                    top: 18,
                    bottom: -30,
                    child: Container(width: 2, color: widget.accent)),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (widget.handle != null)
                  SizedBox(width: _handleWidth, child: widget.handle),
                Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: AnimatedScale(
                        scale: _hover && !reduced ? 1.3 : 1,
                        duration: motion,
                        curve: Curves.easeOutBack,
                        child: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                                color: AppTheme.primary,
                                shape: BoxShape.circle,
                                border: Border.all(
                                    color: AppTheme.surface, width: 2))))),
                const SizedBox(width: 14),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 9, vertical: 2),
                                decoration: BoxDecoration(
                                    color: widget.tint,
                                    borderRadius: BorderRadius.circular(8)),
                                child: Text(activity.time,
                                    style: const TextStyle(
                                        color: AppTheme.textPrimary,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700))),
                            Text('STOP ${widget.number}',
                                style: const TextStyle(
                                    fontSize: 11.5,
                                    letterSpacing: 1,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textSecondary)),
                          ]),
                      const SizedBox(height: 6),
                      Text(activity.activity,
                          style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 16.5,
                              height: 1.35,
                              fontWeight: FontWeight.w700)),
                      if (activity.location?.isNotEmpty == true)
                        Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: _placeIcon(activity.placeStatus)),
                                  const SizedBox(width: 5),
                                  Expanded(
                                      child: Wrap(
                                          spacing: 8,
                                          runSpacing: 4,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                        Text(activity.location!,
                                            style: const TextStyle(
                                                color: AppTheme.textSecondary,
                                                fontSize: 14,
                                                height: 1.4)),
                                        if (activity.placeStatus ==
                                            'unverified')
                                          const _UnverifiedTag(),
                                      ])),
                                ])),
                      if (matchedPlaceLabel(activity) case final matched?)
                        Padding(
                            padding: const EdgeInsets.only(top: 2, left: 21),
                            child: Text(matched,
                                style: const TextStyle(
                                    color: AppTheme.textSecondary,
                                    fontSize: 12.5,
                                    fontStyle: FontStyle.italic,
                                    height: 1.4))),
                      if (widget.noPlaceNote case final note?)
                        Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Padding(
                                      padding: EdgeInsets.only(top: 2),
                                      child: Icon(Icons.explore_outlined,
                                          size: 16,
                                          color: AppTheme.textSecondary)),
                                  const SizedBox(width: 5),
                                  Expanded(
                                      child: Text(note,
                                          style: const TextStyle(
                                              color: AppTheme.textSecondary,
                                              fontSize: 13.5,
                                              height: 1.4))),
                                ])),
                      if (hasTip) ...[
                        const SizedBox(height: 10),
                        _tipToggle(),
                        AnimatedSize(
                            duration: motion,
                            curve: AppTheme.motionCurve,
                            alignment: Alignment.topLeft,
                            child: _open
                                ? Container(
                                    width: double.infinity,
                                    margin: const EdgeInsets.only(top: 10),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 16, vertical: 14),
                                    decoration: BoxDecoration(
                                        color: _tipNoteFill,
                                        borderRadius: const BorderRadius.only(
                                            topLeft: Radius.circular(6),
                                            topRight: Radius.circular(18),
                                            bottomLeft: Radius.circular(18),
                                            bottomRight: Radius.circular(18)),
                                        border: Border.all(color: _tipBorder)),
                                    child: Text(activity.notes!,
                                        style: lemonNote.copyWith(
                                            color: _tipInk, fontSize: 16)))
                                : const SizedBox(width: double.infinity)),
                      ],
                    ])),
                if (widget.onSwap != null || widget.onMoveTo != null)
                  _StopMenu(
                      number: widget.number,
                      onSwap: widget.onSwap,
                      onMoveTo: widget.onMoveTo),
              ]),
            ])));
  }

  /// A filled pin for a place checked on the map; the plain outline
  /// otherwise (DECISIONS 069).
  Widget _placeIcon(String? status) => switch (status) {
        'verified' => const Tooltip(
            message: 'Checked on the map',
            child: Icon(Icons.place_rounded,
                size: 16,
                color: AppTheme.primary,
                semanticLabel: 'Checked on the map')),
        'unverified' => const Icon(Icons.place_outlined,
            size: 16, color: AppTheme.textSecondary),
        _ => const Icon(Icons.place_outlined, size: 16, color: AppTheme.primary),
      };

  Widget _tipToggle() => Semantics(
      button: true,
      expanded: _open,
      child: HoverLift(
          child: FocusRing(
        borderRadius: BorderRadius.circular(14),
        child: Material(
          color: _tipFill,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: _tipBorder)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
              onTap: () => setState(() => _open = !_open),
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const LemonCircle(
                        size: 30, background: _tipFill, float: false),
                    const SizedBox(width: 8),
                    Flexible(
                        child: Text(
                            _open
                                ? 'Hide Lemon’s tip'
                                : tipLabelFor(widget.day, widget.number),
                            style: lemonNote.copyWith(
                                color: _tipInk,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600))),
                    const SizedBox(width: 4),
                    AnimatedRotation(
                        turns: _open ? .5 : 0,
                        duration: AppTheme.motionStandard,
                        child: const Icon(Icons.expand_more_rounded,
                            size: 20, color: _tipInk)),
                  ]))),
        ),
      )));
}

/// The drag handle's width, and how far the timeline moves right for it.
const _handleWidth = 36.0;
const handleIndent = 20.0;

/// The ⋮ button on a stop: Swap and Move to… (DECISIONS 077).
class _StopMenu extends StatelessWidget {
  final int number;
  final VoidCallback? onSwap, onMoveTo;
  const _StopMenu({required this.number, this.onSwap, this.onMoveTo});

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
      tooltip: 'More for stop $number',
      icon: const Icon(Icons.more_vert_rounded, color: AppTheme.primary),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      onSelected: (choice) =>
          choice == 'swap' ? onSwap?.call() : onMoveTo?.call(),
      itemBuilder: (_) => [
            if (onSwap != null)
              const PopupMenuItem(
                  value: 'swap',
                  child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.swap_horiz_rounded,
                          color: AppTheme.primary),
                      title: Text('Swap for something else'))),
            if (onMoveTo != null)
              const PopupMenuItem(
                  value: 'move',
                  child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading:
                          Icon(Icons.swap_vert_rounded, color: AppTheme.primary),
                      title: Text('Move to…'))),
          ]);
}

/// Where a stop at [from] (0-based) lands at [to], said for the dialog.
String moveSlotLabel(List<ItineraryActivity> stops, int from, int to) {
  String name(int i) => stops[i].location?.isNotEmpty == true
      ? stops[i].location!
      : stops[i].activity;
  if (to == from) return 'Where it is now';
  if (to == 0) return 'First, before ${name(0)}';
  if (to == stops.length - 1) return 'Last, after ${name(to)}';
  return to < from ? 'Before ${name(to)}' : 'After ${name(to)}';
}

/// "Move to…": pick a slot on the same day (DECISIONS 077). Times stay with
/// the slots; another day goes through Lemon in the chat. Pops the new
/// 0-based position, or null.
class _MoveDialog extends StatefulWidget {
  final ItineraryDay day;
  final int from;
  final VoidCallback onAskLemon;
  const _MoveDialog(
      {required this.day, required this.from, required this.onAskLemon});
  @override
  State<_MoveDialog> createState() => _MoveDialogState();
}

class _MoveDialogState extends State<_MoveDialog> {
  int? _to;

  @override
  Widget build(BuildContext context) {
    final stops = widget.day.activities;
    final stop = stops[widget.from];
    final name =
        stop.location?.isNotEmpty == true ? stop.location! : stop.activity;
    final preview = _to == null
        ? null
        : moveWithinDay(widget.day, widget.from, _to!).activities;
    const ink = TextStyle(color: AppTheme.sorbetInk, fontSize: 13.5, height: 1.5);
    return AlertDialog(
      title: Text('Move stop ${widget.from + 1}',
          style: tripHeading.copyWith(fontSize: 20)),
      scrollable: true,
      content: SizedBox(
          width: 420,
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('$name · now at ${stop.time}',
                    style: const TextStyle(color: AppTheme.textSecondary)),
                const SizedBox(height: 14),
                Text('Where should it go on Day ${widget.day.day}?',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary)),
                const SizedBox(height: 8),
                for (var i = 0; i < stops.length; i++)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: _SlotOption(
                          time: stops[i].time,
                          label: moveSlotLabel(stops, widget.from, i),
                          selected: _to == i,
                          current: i == widget.from,
                          onTap: () => setState(() => _to = i))),
                if (preview != null)
                  Container(
                      margin: const EdgeInsets.only(top: 6),
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      decoration: BoxDecoration(
                          color: AppTheme.sorbet,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppTheme.sandBorder)),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('New order · times stay with their slots',
                                style:
                                    ink.copyWith(fontWeight: FontWeight.w700)),
                            for (final a in preview)
                              Text(
                                  '${a.time}  ${a.location?.isNotEmpty == true ? a.location! : a.activity}',
                                  style: identical(a.activity, stop.activity)
                                      ? ink.copyWith(fontWeight: FontWeight.w700)
                                      : ink),
                          ])),
                const SizedBox(height: 10),
                Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('Want it on another day? ',
                          style: TextStyle(
                              color: AppTheme.textSecondary, fontSize: 13.5)),
                      TextButton(
                          onPressed: () {
                            Navigator.pop(context);
                            widget.onAskLemon();
                          },
                          child: const Text('Ask Lemon in the chat')),
                    ]),
              ])),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
            onPressed: _to == null || _to == widget.from
                ? null
                : () => Navigator.pop(context, _to),
            child: const Text('Move')),
      ],
    );
  }
}

/// One slot in the Move to… dialog: a real, selectable button.
class _SlotOption extends StatelessWidget {
  final String time, label;
  final bool selected, current;
  final VoidCallback onTap;
  const _SlotOption(
      {required this.time,
      required this.label,
      required this.selected,
      required this.current,
      required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Material(
          color: selected
              ? AppTheme.ctaSoft
              : current
                  ? const Color(0xFFF4F5F7)
                  : AppTheme.surface,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(
                  color: selected ? AppTheme.primary : AppTheme.border,
                  width: selected ? 2 : 1)),
          child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: current ? null : onTap,
              child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      child: Row(children: [
                        Icon(
                            selected
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 20,
                            color: current
                                ? const Color(0xFFB8C0CC)
                                : AppTheme.primary),
                        const SizedBox(width: 10),
                        Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                                color: AppTheme.ctaSoft,
                                borderRadius: BorderRadius.circular(8)),
                            child: Text(time,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                    color: AppTheme.textPrimary))),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Text(label,
                                style: TextStyle(
                                    fontSize: 13.5,
                                    height: 1.35,
                                    color: current
                                        ? const Color(0xFF5B6270)
                                        : AppTheme.textPrimary))),
                      ]))))));
}

/// "Adjust day": the traveller's words for what to change. It owns its text
/// controller, so the field outlives the closing animation.
class _AdjustDialog extends StatefulWidget {
  final int day;
  const _AdjustDialog({required this.day});
  @override
  State<_AdjustDialog> createState() => _AdjustDialogState();
}

class _AdjustDialogState extends State<_AdjustDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Adjust day ${widget.day}',
            style: tripHeading.copyWith(fontSize: 19)),
        content: TextField(
            controller: _text,
            autofocus: true,
            maxLength: 300,
            minLines: 1,
            maxLines: 3,
            onSubmitted: (v) => Navigator.pop(context, v),
            decoration: const InputDecoration(
                labelText: 'What should Lemon change?',
                hintText: 'For example, more food stops, or a slower morning')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, _text.text),
              child: const Text('Ask Lemon')),
        ],
      );
}

/// "Unverified": Lemon named this place but couldn't match it on the map.
class _UnverifiedTag extends StatelessWidget {
  const _UnverifiedTag();
  @override
  Widget build(BuildContext context) => Tooltip(
      message: "Lemon couldn't confirm this place on the map. Worth double-checking.",
      child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          decoration: BoxDecoration(
              color: const Color(0xFFF1F2F4),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: const Color(0xFFD5D8DE))),
          child: const Text('Unverified',
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF5B6270)))));
}

/// The day and stop edit buttons: solid, in the sky family (DECISIONS 056).
class _EditButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool compact;
  final String? tooltip;
  const _EditButton(
      {required this.label,
      required this.icon,
      required this.onPressed,
      this.compact = false,
      this.tooltip});
  @override
  Widget build(BuildContext context) {
    final button = OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: compact ? 16 : 18),
        label: Text(label),
        style: OutlinedButton.styleFrom(
            visualDensity: compact ? VisualDensity.compact : null,
            minimumSize: Size(compact ? 44 : 48, compact ? 34 : 42),
            padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 16, vertical: compact ? 4 : 10),
            textStyle: AppTheme.buttonText(
                size: compact ? 12.5 : 14, weight: FontWeight.w700)));
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// The itinerary page before a plan exists: the sand page (DECISIONS 044).
/// Lemon invites the traveller in, lists her five questions and shows where
/// the days will appear.
class _PrePlan extends StatelessWidget {
  final VoidCallback onOpenLemon;
  const _PrePlan({required this.onOpenLemon});

  static const _tone = PagePalette.sand;
  static const _questions = [
    ('Where', 'A city, region or country.'),
    ('When', 'Up to 30 days.'),
    ('Who', 'How many are travelling.'),
    ('Budget', 'Budget-friendly, comfortable or premium.'),
    ('Loves', 'Food, culture, nature and more.'),
  ];

  @override
  Widget build(BuildContext context) => PageTone(
      palette: _tone,
      child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 120),
          child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: LayoutBuilder(builder: (context, box) {
                    final wide = box.maxWidth >= 820;
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          GentleReveal(child: _hero(wide)),
                          const SizedBox(height: 30),
                          _heading('What Lemon will ask'),
                          const SizedBox(height: 14),
                          _grid(box.maxWidth, wide ? 5 : 2, [
                            for (var i = 0; i < _questions.length; i++)
                              _question(i + 1, _questions[i]),
                          ]),
                          const SizedBox(height: 30),
                          _heading('Your days will appear here'),
                          const SizedBox(height: 14),
                          ExcludeSemantics(
                              child: _grid(box.maxWidth, wide ? 4 : 2, [
                            for (var i = 0; i < 4; i++) _ghostDay(i),
                          ])),
                        ]);
                  })))));

  Widget _hero(bool wide) {
    final copy = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                  color: _tone.tint, borderRadius: BorderRadius.circular(999)),
              child: Text('MY ITINERARY',
                  style: TextStyle(
                      color: _tone.ink,
                      fontSize: 12.5,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w800))),
          const SizedBox(height: 14),
          Text('Your next adventure starts here',
              style: tripHeading.copyWith(
                  color: _tone.ink,
                  fontSize: wide ? 38 : 26,
                  height: 1.18,
                  letterSpacing: -1)),
          const SizedBox(height: 14),
          ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Text(
                  'Tell Lemon where you want to go. Choose your dates and interests, then build a day-by-day plan.',
                  style:
                      TextStyle(color: _tone.body, fontSize: 17, height: 1.6))),
          const SizedBox(height: 20),
          HoverLift(
              child: ElevatedButton.icon(
                  onPressed: onOpenLemon,
                  style: planWithLemonStyle(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 26, vertical: 18)),
                  icon: const Icon(Icons.luggage_rounded, size: 20),
                  label: const Text('Plan with Lemon'))),
        ]);
    final lemon = Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          decoration: BoxDecoration(
              color: AppTheme.surface,
              border: Border.all(color: AppTheme.accentLemon, width: 2),
              borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(20),
                  topRight: Radius.circular(20),
                  bottomRight: Radius.circular(20),
                  bottomLeft: Radius.circular(4))),
          child: Text(
              "Five quick questions and I'll sketch out every day for you.",
              style: lemonNote.copyWith(color: _tone.ink, fontSize: 16.5))),
      const SizedBox(height: 14),
      LemonCircle(
          size: wide ? 150 : 110,
          background: _tone.tint,
          ring: AppTheme.accentLemon),
    ]);
    return Container(
        padding: EdgeInsets.all(wide ? 44 : 24),
        decoration: BoxDecoration(
            color: _tone.mid,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: _tone.accent)),
        child: wide
            ? Row(children: [
                Expanded(child: copy),
                const SizedBox(width: 40),
                lemon,
              ])
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [copy, const SizedBox(height: 24), lemon]));
  }

  Widget _heading(String text) => Text(text,
      style: tripHeading.copyWith(color: _tone.ink, fontSize: 20, height: 1.3));

  Widget _grid(double width, int columns, List<Widget> children) {
    final cell = (width - (columns - 1) * 12) / columns;
    return Wrap(spacing: 12, runSpacing: 12, children: [
      for (final child in children) SizedBox(width: cell, child: child),
    ]);
  }

  Widget _question(int number, (String, String) q) => Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: _tone.tint,
          border: Border.all(color: _tone.accent),
          borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration:
                BoxDecoration(color: _tone.deep, shape: BoxShape.circle),
            child: Text('$number',
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w700))),
        const SizedBox(height: 8),
        Text(q.$1,
            style: TextStyle(
                color: _tone.ink, fontSize: 15.5, fontWeight: FontWeight.w700)),
        Text(q.$2,
            style: TextStyle(color: _tone.body, fontSize: 14, height: 1.4)),
      ]));

  /// A placeholder day in that day's colour, the order the plan will use.
  Widget _ghostDay(int index) {
    final (tint, accent) = _dayTones[index % _dayTones.length];
    Widget bar(double widthFactor) => FractionallySizedBox(
        widthFactor: widthFactor,
        alignment: Alignment.centerLeft,
        child: Container(
            height: 10,
            decoration: BoxDecoration(
                color: accent.withValues(alpha: .6),
                borderRadius: BorderRadius.circular(99))));
    return Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
            color: tint.withValues(alpha: .7),
            border: Border.all(color: accent, width: 2),
            borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Day ${index + 1}',
              style: const TextStyle(
                  color: AppTheme.textPrimary, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          bar(.8),
          const SizedBox(height: 12),
          bar(.6),
          const SizedBox(height: 12),
          bar(.7),
        ]));
  }
}
