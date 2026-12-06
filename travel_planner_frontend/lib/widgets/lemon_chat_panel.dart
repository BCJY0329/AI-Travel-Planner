import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../chat/chat_message.dart';
import '../chat/lemon_chat_controller.dart';
import '../config/app_theme.dart';
import '../models/itinerary_models.dart';
import '../models/media_models.dart';
import '../services/photo_picker.dart';
import 'chat_bubble.dart';
import 'chat_parts.dart';
import 'chat_wallpaper.dart';
import 'trip_date_dialog.dart';
import 'lemon_avatar_image.dart';

class LemonChatPanel extends StatefulWidget {
  final LemonChatController controller;
  final VoidCallback onClose;
  final VoidCallback? onViewItinerary;
  final ValueChanged<Offset>? onResize;

  /// Picks photos for Lemon (DECISIONS 073); tests pass a fake.
  final PhotoPicker? photoPicker;
  const LemonChatPanel(
      {super.key,
      required this.controller,
      required this.onClose,
      this.onViewItinerary,
      this.onResize,
      this.photoPicker});
  @override
  State<LemonChatPanel> createState() => _LemonChatPanelState();
}

class _LemonChatPanelState extends State<LemonChatPanel> {
  late final TextEditingController _text;
  late final TextEditingController _other;
  final _scroll = ScrollController();
  LemonChatController get c => widget.controller;
  late final TextEditingController _travelers;
  String? _travelerError;
  String? _dateError;
  String? _lastField;
  bool _gripHover = false;
  // Messages already shown appear at once; later ones rise in (057).
  late int _seen;
  // Spot messages showing their whole list ("Show more").
  final Set<ChatMessage> _allSpots = {};
  final _textFocus = FocusNode();
  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: c.draft);
    _travelers = TextEditingController(text: '${c.travelers ?? 1}');
    _other = TextEditingController(text: c.otherInterests);
    _lastField = c.controlField;
    _seen = c.messages.length;
    _textFocus.addListener(() => setState(() {}));
    c.addListener(_update);
  }

  @override
  void dispose() {
    c.removeListener(_update);
    _text.dispose();
    _travelers.dispose();
    _other.dispose();
    _scroll.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  void _update() {
    if (_lastField != c.controlField) {
      _lastField = c.controlField;
      _other.text = c.otherInterests;
      _travelers.text = '${c.travelers ?? 1}';
      _travelerError = null;
    }
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 180), curve: Curves.easeOut);
      }
    });
  }

  void _send() {
    if (c.isBusy ||
        c.error != null ||
        (_text.text.trim().isEmpty && c.pendingPhotos.isEmpty)) {
      return;
    }
    if (_text.value.composing.isValid && !_text.value.composing.isCollapsed) {
      return;
    }
    if (_text.text.length > 600) return;
    final value = _text.text;
    _text.clear();
    c.draft = '';
    c.handleUserInput(value);
  }

  bool _picking = false;

  Future<void> _pickPhotos() async {
    final room = LemonChatController.maxPhotos - c.pendingPhotos.length;
    if (c.isBusy || _picking || room <= 0) return;
    setState(() => _picking = true);
    try {
      final picked =
          await (widget.photoPicker ?? PhotoPicker()).pick(limit: room);
      if (mounted) c.addPhotos(picked.photos, skipped: picked.skipped);
    } catch (_) {
      // A closed or failed picker leaves the message as it was.
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  void _submitTravelers() {
    final raw = _travelers.text.trim();
    final value = int.tryParse(raw);
    if (!RegExp(r'^\d+$').hasMatch(raw) ||
        value == null ||
        value < 1 ||
        value > 20) {
      setState(() => _travelerError = 'Enter a whole number from 1 to 20.');
      return;
    }
    setState(() => _travelerError = null);
    c.setTravelers(value);
  }

  Future<void> _pickDates() async {
    if (c.isBusy) return;
    final now = DateUtils.dateOnly(DateTime.now());
    final start = DateTime.tryParse(c.startDate ?? '');
    final end = DateTime.tryParse(c.endDate ?? '');
    final last = DateUtils.addDaysToDate(now, 730);
    final valid = start != null &&
        end != null &&
        !start.isBefore(now) &&
        !end.isBefore(start) &&
        !end.isAfter(last);
    final picked = await showDialog<DateTimeRange>(
        context: context,
        builder: (_) => TripDateDialog(
            today: now,
            initial: valid ? DateTimeRange(start: start, end: end) : null));
    if (!mounted || picked == null) return;
    if (picked.duration.inDays >= 30) {
      setState(() => _dateError = 'Choose a trip of 30 days or fewer.');
      return;
    }
    setState(() => _dateError = null);
    c.setDates(picked.start, picked.end);
  }

  /// Lemon's message just before [i] or after it, for grouping her bubbles
  /// (DECISIONS 080): her avatar shows beside the last one in a row.
  bool _botAt(int i) =>
      i >= 0 &&
      i < c.messages.length &&
      c.messages[i].sender == ChatSender.bot &&
      c.messages[i].photos.isEmpty;

  bool _sameSenderBefore(int i) =>
      i > 0 && c.messages[i - 1].sender == c.messages[i].sender;

  /// Whether Lemon's message [i] is the last of hers in a row. Her typing
  /// dots or a control below count as the next thing, so the avatar moves
  /// on to them.
  bool _lastOfRun(int i) =>
      !_botAt(i + 1) && !(i == c.messages.length - 1 && c.isBusy);

  @override
  Widget build(BuildContext context) => DecoratedBox(
      // One soft shadow lifts the panel over the page (DECISIONS 080).
      decoration:
          BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: [
        BoxShadow(
            color: const Color(0xFF141E2D).withValues(alpha: .28),
            blurRadius: 48,
            offset: const Offset(0, 20)),
      ]),
      child: Material(
        color: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: Stack(fit: StackFit.expand, children: [
          Column(children: [
            // A quiet white header: Lemon, what she is, and word buttons
            // (DECISIONS 080).
            Container(
                padding: EdgeInsets.fromLTRB(
                    widget.onResize == null ? 16 : 30, 12, 12, 12),
                decoration: const BoxDecoration(
                  color: AppTheme.surface,
                  border:
                      Border(bottom: BorderSide(color: AppTheme.chatDivider)),
                ),
                // Lemon on the left, the word buttons on the right; on a
                // narrow screen or with large text the buttons move under her
                // name instead of squeezing it.
                child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 8,
                    spacing: 8,
                    children: [
                      const Row(mainAxisSize: MainAxisSize.min, children: [
                        LemonAvatarImage(radius: 20),
                        SizedBox(width: 12),
                        Flexible(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                              Text('Lemon.ai',
                                  style: TextStyle(
                                      color: Color(0xFF2B3A4E),
                                      fontFamily: AppTheme.buttonFont,
                                      fontSize: 16.5,
                                      height: 1.2,
                                      fontWeight: FontWeight.w700)),
                              SizedBox(height: 2),
                              Row(mainAxisSize: MainAxisSize.min, children: [
                                _OnlineDot(),
                                SizedBox(width: 6),
                                // 5.1:1 on white.
                                Flexible(
                                    child: Text('Travel planner',
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color: Color(0xFF5F6E80),
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w500))),
                              ]),
                            ])),
                      ]),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        _SettingsMenu(controller: c),
                        _QuietButton(
                            label: 'Minimise', onPressed: widget.onClose),
                      ]),
                    ])),
            if (c.phase == ChatPhase.chatting)
              _StepProgress(steps: _progressSteps(), current: _progressNow()),
            Expanded(
                child: ChatWallpaper(
                    child: ListView(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                        children: [
                  for (final (i, message) in c.messages.indexed)
                    RiseIn(
                        key: ObjectKey(message),
                        play: i >= _seen,
                        origin: message.sender == ChatSender.bot
                            ? Alignment.topLeft
                            : Alignment.bottomRight,
                        child: switch (message.type) {
                          _ when message.photos.isNotEmpty =>
                            _photoMessage(message),
                          ChatMessageType.media => _mediaMessage(message, i),
                          ChatMessageType.spots => _spotMessage(message, i),
                          ChatMessageType.editPreview =>
                            _previewMessage(message, i),
                          _ => ChatBubbleWidget(
                              message: message,
                              showAvatar: _lastOfRun(i),
                              grouped: _sameSenderBefore(i),
                              onQuickReply: c.handleQuickReply,
                              onPickDate: (_) => _pickDates()),
                        }),
                  if (c.findingSpots && !c.isBusy)
                    const Padding(
                        padding: EdgeInsets.only(top: 6),
                        child: Align(
                            alignment: Alignment.centerLeft,
                            child: TypingDots(
                                label: 'Lemon is finding popular spots…'))),
                  if (c.isBusy)
                    RiseIn(
                        key: ValueKey(c.phase),
                        child: c.phase == ChatPhase.generating
                            ? const PlanningCard()
                            : Align(
                                alignment: Alignment.centerLeft,
                                child: TypingDots(
                                    label: c.busyLabel ??
                                        (c.phase == ChatPhase.done
                                            ? 'Lemon is reading your message…'
                                            : c.isFree
                                                ? 'Lemon is reading your trip…'
                                                : 'Lemon is finding your destination…')))),
                  if (c.error != null)
                    Container(
                        padding: const EdgeInsets.all(14),
                        margin: const EdgeInsets.only(top: 12),
                        decoration: BoxDecoration(
                            color: const Color(0xFFFFF0E9),
                            borderRadius: BorderRadius.circular(12)),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(c.error!),
                              const SizedBox(height: 12),
                              ..._spaced([
                                _primaryAction(
                                    'Retry', c.isBusy ? null : c.retry),
                                if (c.canRetryEdit)
                                  _secondaryAction('Keep my plan as it is',
                                      c.isBusy ? null : c.dismissError)
                                else
                                  _secondaryAction(
                                      c.canRetryPlan
                                          ? 'Edit trip details'
                                          : 'Change destination',
                                      c.isBusy
                                          ? null
                                          : () => c.editField(c.canRetryPlan
                                              ? 'confirm'
                                              : 'destination')),
                              ]),
                            ])),
                  if (!c.isBusy && c.error == null)
                    RiseIn(
                        key: ValueKey(
                            'controls-${c.controlField}-${c.switchOffer}-${c.destinationOptions.length}'),
                        delay: const Duration(milliseconds: 120),
                        child: _controlsCard(_controls())),
                ]))),
            if (c.showsChatBox) _chatBox(),
          ]),
          if (widget.onResize != null)
            Positioned(
              top: 0,
              left: 0,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeUpLeft,
                onEnter: (_) => setState(() => _gripHover = true),
                onExit: (_) => setState(() => _gripHover = false),
                child: Semantics(
                  label: 'Drag this corner to resize the chat',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanUpdate: (details) => widget.onResize!(details.delta),
                    child: Tooltip(
                      message: 'Drag to resize chat',
                      child: SizedBox(
                        width: 30,
                        height: 30,
                        child: CustomPaint(
                            painter: _CornerGripPainter(
                                color: AppTheme.primary.withValues(
                                    alpha: _gripHover ? 0.95 : 0.55))),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      ));

  /// Steps for the thin progress bar (DECISIONS 080): each mode's own.
  List<(String, String)> _progressSteps() => c.isFree
      ? const [
          ('destination', 'Where'),
          ('dates', 'When'),
          ('hotel', 'Hotel'),
          ('confirm', 'Brief'),
        ]
      : const [
          ('destination', 'Where'),
          ('dates', 'When'),
          ('travelers', 'Who'),
          ('budget_level', 'Budget'),
          ('hotel', 'Hotel'),
          ('interests', 'Loves'),
          ('pace', 'Pace'),
          ('must_visit', 'Spots'),
          ('confirm', 'Brief'),
        ];

  String _progressNow() => c.nextField ?? 'confirm';

  /// The current step's controls on a white card, so buttons never sit on
  /// the wallpaper (DECISIONS 080). Nothing to show: nothing drawn.
  Widget _controlsCard(List<Widget> children) {
    if (children.isEmpty) return const SizedBox.shrink();
    return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.chatDivider),
            boxShadow: [
              BoxShadow(
                  color: AppTheme.primaryDark.withValues(alpha: .05),
                  blurRadius: 8,
                  offset: const Offset(0, 2)),
            ]),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children));
  }

  /// The typing box: a white pill with the send button inside it and a soft
  /// sky glow while focused (DECISIONS 057).
  Widget _chatBox() {
    final focused = _textFocus.hasFocus;
    final canSend = !c.isBusy && c.error == null;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppTheme.motionFast;
    final canAddPhoto = canSend &&
        !_picking &&
        c.pendingPhotos.length < LemonChatController.maxPhotos;
    return Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: const BoxDecoration(
            color: AppTheme.surface,
            border: Border(top: BorderSide(color: AppTheme.borderLight))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (c.pendingPhotos.isNotEmpty || c.photoNote != null) _photoTray(),
          AnimatedContainer(
              duration: duration,
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.fromLTRB(6, 5, 5, 5),
              decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                      color: focused ? AppTheme.primary : AppTheme.ctaEdge,
                      width: 1.5),
                  boxShadow: [
                    if (focused)
                      BoxShadow(
                          color: AppTheme.cta.withValues(alpha: .7),
                          spreadRadius: 4),
                    BoxShadow(
                        color: AppTheme.ctaShadow
                            .withValues(alpha: focused ? .25 : .18),
                        blurRadius: 8,
                        offset: const Offset(0, 2)),
                  ]),
              child: Row(children: [
                // Words only (DECISIONS 080).
                Semantics(
                    label: 'Add photos, up to ${LemonChatController.maxPhotos}',
                    button: true,
                    excludeSemantics: true,
                    child: _QuietButton(
                        label: 'Add photos',
                        onPressed: canAddPhoto ? _pickPhotos : null)),
                const SizedBox(width: 8),
                Expanded(
                    child: CallbackShortcuts(
                        bindings: {
                      const SingleActivator(LogicalKeyboardKey.enter): _send,
                      const SingleActivator(LogicalKeyboardKey.numpadEnter):
                          _send,
                    },
                        child: _ChatTyping(
                            child: TextField(
                          controller: _text,
                          focusNode: _textFocus,
                          textInputAction: TextInputAction.send,
                          maxLength: 600,
                          buildCounter: (context,
                                  {required currentLength,
                                  required isFocused,
                                  maxLength}) =>
                              null,
                          minLines: 1,
                          maxLines: 3,
                          onChanged: (v) => c.draft = v,
                          onSubmitted: (_) => _send(),
                          decoration: InputDecoration(
                              isCollapsed: true,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              contentPadding:
                                  const EdgeInsets.symmetric(vertical: 10),
                              counterText: '',
                              semanticCounterText: '',
                              hintText: c.phase == ChatPhase.done
                                  ? 'Try “make day 2 more relaxed”'
                                  : c.controlField == 'hotel'
                                      ? 'Your hotel, like “Lotte Hotel, Myeongdong”'
                                      : c.isFree
                                          ? 'Try “5 days in Kyoto from Dec 3, two of us”'
                                          : 'Try Kyoto, or a beach trip in Bali'),
                        )))),
                const SizedBox(width: 6),
                ElevatedButton(
                    // An empty box sends nothing (see _send).
                    onPressed: canSend ? _send : null,
                    style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.cta,
                            foregroundColor: AppTheme.ctaInk,
                            disabledBackgroundColor: AppTheme.ctaSoft,
                            disabledForegroundColor: AppTheme.textSecondary,
                            shadowColor: AppTheme.ctaShadow,
                            minimumSize: const Size(64, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            shape: const StadiumBorder(),
                            textStyle: AppTheme.buttonText(size: 14.5))
                        .copyWith(
                            elevation:
                                AppTheme.solidElevation(rest: 2, hover: 4)),
                    child: const Text('Send')),
              ])),
        ]));
  }

  /// Photos waiting to be sent, each with a ✕, and the privacy note.
  Widget _photoTray() => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (c.pendingPhotos.isNotEmpty)
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (i, photo) in c.pendingPhotos.indexed)
              Column(mainAxisSize: MainAxisSize.min, children: [
                _thumbnail(photo, 60),
                const SizedBox(height: 4),
                Semantics(
                    label: 'Remove photo ${i + 1}',
                    button: true,
                    excludeSemantics: true,
                    child: _QuietButton(
                        label: 'Remove',
                        small: true,
                        onPressed: c.isBusy ? null : () => c.removePhoto(i))),
              ]),
          ]),
        const SizedBox(height: 6),
        Text(
            c.photoNote ??
                'Photos are only used to find places and aren\'t kept.',
            style: const TextStyle(
                fontFamily: AppTheme.chatFont,
                fontSize: 12,
                color: AppTheme.textSecondary)),
      ]));

  Widget _thumbnail(PickedPhoto photo, double size) => ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.memory(photo.bytes,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          semanticLabel: 'Your photo',
          errorBuilder: (_, __, ___) => Container(
              width: size,
              height: size,
              color: AppTheme.sandBorder,
              child: const Icon(Icons.image_outlined,
                  color: AppTheme.textSecondary))));

  /// The traveller's message with its photos.
  Widget _photoMessage(ChatMessage message) =>
      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final photo in message.photos) _thumbnail(photo, 96)
                ])),
        if ((message.text ?? '').isNotEmpty)
          ChatBubbleWidget(
              message: ChatMessage.text(ChatSender.user, message.text!),
              onQuickReply: c.handleQuickReply,
              onPickDate: (_) {}),
      ]);

  static String _whereLine(MediaCandidate c) {
    final city = [c.city, c.country]
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .join(', ');
    return switch (c.status) {
      'not_found' => "Couldn't find this on the map",
      'unchecked' => "Couldn't check the map just now",
      _ when c.isDayTrip =>
        'In ${c.city ?? city} · ${c.distanceKm?.round() ?? '?'} km away, day trip',
      _ when c.matchedName != null => 'On the map as ${c.matchedName}',
      _ => city.isEmpty ? 'On the map' : 'On the map · $city',
    };
  }

  /// Places found in photos or links: a checklist and one "Add selected"
  /// (DECISIONS 073). Map-confirmed places in the destination start ticked.
  Widget _mediaMessage(ChatMessage message, int index) {
    final finding = message.finding!;
    final editable = c.canEditFinding(finding);
    final asking = finding.suggestedDestination != null &&
        !finding.offerAnswered &&
        c.placeName == null;
    final count = finding.selected.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ChatBubbleWidget(
          message: ChatMessage.text(ChatSender.bot, message.text ?? ''),
          showAvatar: _lastOfRun(index),
          grouped: _sameSenderBefore(index),
          onQuickReply: c.handleQuickReply,
          onPickDate: (_) {}),
      Container(
          margin: const EdgeInsets.only(
              left: ChatBubbleWidget.avatarSpace, top: 6, bottom: 4),
          padding: const EdgeInsets.fromLTRB(6, 8, 14, 14),
          decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.sandBorder)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, cand) in finding.candidates.indexed)
              _candidateRow(finding, i, cand, editable),
            if (asking && !c.isBusy) ...[
              const SizedBox(height: 8),
              Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _spaced([
                        _primaryAction('Yes, plan ${finding.suggestedCity}',
                            () => c.acceptSuggestedDestination(finding)),
                        _secondaryAction('No thanks',
                            () => c.declineSuggestedDestination(finding)),
                      ]))),
            ] else if (editable && c.placeName == null)
              const Padding(
                  padding: EdgeInsets.fromLTRB(8, 8, 0, 0),
                  child: Text(
                      'Tell me where you\'re going first, then add these.',
                      style: TextStyle(
                          fontFamily: AppTheme.chatFont,
                          fontSize: 13,
                          color: AppTheme.textSecondary)))
            else if (editable) ...[
              const SizedBox(height: 8),
              Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: _primaryAction(
                      count == 0 ? 'Add selected' : 'Add selected ($count)',
                      count == 0 ? null : () => c.addSelected(finding))),
            ] else if (finding.state == 'added')
              const Padding(
                  padding: EdgeInsets.fromLTRB(8, 8, 0, 0),
                  child: Row(children: [
                    Icon(Icons.check_circle_rounded,
                        size: 18, color: AppTheme.primary),
                    SizedBox(width: 6),
                    Flexible(
                        child: Text('Added to your trip brief',
                            style: TextStyle(
                                fontFamily: AppTheme.chatFont,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPrimary))),
                  ])),
          ])),
    ]);
  }

  Widget _candidateRow(
      MediaFinding finding, int i, MediaCandidate cand, bool editable) {
    final usable = cand.canAdd;
    final ink = usable ? AppTheme.textPrimary : AppTheme.textSecondary;
    return Semantics(
        label: '${cand.name}, ${_whereLine(cand)}',
        child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap:
                editable && usable ? () => c.toggleCandidate(finding, i) : null,
            child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Checkbox(
                          value: finding.selected.contains(i),
                          onChanged: editable && usable
                              ? (_) => c.toggleCandidate(finding, i)
                              : null),
                      Expanded(
                          child: Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(cand.name,
                                              style: TextStyle(
                                                  fontFamily: AppTheme.chatFont,
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: ink)),
                                          _BriefTag(cand.confidence == 'high'
                                              ? 'High'
                                              : 'Maybe'),
                                        ]),
                                    const SizedBox(height: 2),
                                    Text(_whereLine(cand),
                                        style: const TextStyle(
                                            fontFamily: AppTheme.chatFont,
                                            fontSize: 12.5,
                                            color: AppTheme.textSecondary)),
                                    if (cand.evidence.isNotEmpty)
                                      Text('Seen: ${cand.evidence}',
                                          style: const TextStyle(
                                              fontFamily: AppTheme.chatFont,
                                              fontSize: 12.5,
                                              fontStyle: FontStyle.italic,
                                              color: AppTheme.textSecondary)),
                                  ]))),
                    ]))));
  }

  /// The step's main action: solid sky blue, words only (DECISIONS 080).
  Widget _primaryAction(String label, VoidCallback? onPressed) =>
      ElevatedButton(
          onPressed: onPressed,
          style: ElevatedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
              shape: const StadiumBorder(),
              textStyle: AppTheme.buttonText(size: 15)),
          child: Text(label, textAlign: TextAlign.center));

  /// Other choices: the same sky blue family, paler, so the pair reads as one
  /// set rather than two competing colours.
  Widget _secondaryAction(
          String label, VoidCallback? onPressed) =>
      OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: const StadiumBorder(),
              textStyle:
                  AppTheme.buttonText(size: 14.5, weight: FontWeight.w700)),
          child: Text(label, textAlign: TextAlign.center));

  /// Puts a 10px gap between stacked buttons so they never touch.
  List<Widget> _spaced(List<Widget> buttons) => [
        for (var i = 0; i < buttons.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          buttons[i],
        ]
      ];

  List<Widget> _controls() => [
        if (c.destinationOptions.isNotEmpty) ...[
          const SizedBox(height: 14),
          ..._spaced([
            for (final option in c.destinationOptions)
              _secondaryAction(option, () => c.pickDestination(option)),
          ]),
        ],
        if (c.switchOffer != null) ...[
          const SizedBox(height: 14),
          ..._spaced([
            _primaryAction('Switch to guided', c.acceptSwitch),
            _secondaryAction('Keep typing', c.declineSwitch),
          ]),
        ],
        ..._fieldControls(),
        // Free mode: a brief item opened for editing can be closed unchanged.
        if (c.isFree &&
            c.editingField != null &&
            c.editingField != 'must_visit') ...[
          const SizedBox(height: 10),
          _secondaryAction('Keep it as is', c.cancelEdit),
        ],
      ];

  List<Widget> _fieldControls() {
    switch (c.controlField) {
      case 'chat':
        return const [];
      case 'dates':
        return [
          const SizedBox(height: 14),
          _primaryAction('Pick my travel dates', _pickDates),
          if (_dateError != null)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_dateError!,
                    style: const TextStyle(color: AppTheme.error)))
        ];
      case 'travelers':
        return [
          const SizedBox(height: 12),
          _ChatTyping(
              child: TextField(
                  controller: _travelers,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submitTravelers(),
                  decoration: InputDecoration(
                      labelText: 'Number of travelers',
                      helperText: 'Enter a whole number from 1 to 20',
                      errorText: _travelerError))),
          const SizedBox(height: 14),
          _primaryAction('Continue', _submitTravelers)
        ];
      case 'budget_level':
        return [
          const SizedBox(height: 14),
          // Word-only option cards with a hint each (DECISIONS 080).
          ..._spaced([
            for (final (value, label, hint) in const [
              (
                'low',
                'Budget-friendly',
                'Simple stays, local food, free sights'
              ),
              ('medium', 'Comfortable', 'Mid-range stays and a few treats'),
              ('high', 'Premium', 'Top hotels and special experiences'),
            ])
              OptionPill(
                  label: label,
                  hint: hint,
                  selected: c.budgetLevel == value,
                  onPressed: () => c.setBudget(value)),
          ])
        ];
      case 'interests':
        final ready =
            c.selectedInterests.isNotEmpty || _other.text.trim().isNotEmpty;
        return [
          const SizedBox(height: 12),
          // Word pills that fill sky blue when picked (DECISIONS 080).
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final interest in LemonChatController.interestOptions)
              InterestPill(
                  label: interest,
                  selected: c.selectedInterests.contains(interest),
                  onChanged: (selected) => setState(() {
                        if (selected) {
                          c.selectedInterests.add(interest);
                        } else {
                          c.selectedInterests.remove(interest);
                        }
                      })),
          ]),
          if (c.selectedInterests.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                    '${c.selectedInterests.length} picked · tap again to remove',
                    style: const TextStyle(
                        fontFamily: AppTheme.chatFont,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary))),
          const SizedBox(height: 12),
          // Keyed so it keeps focus when the picked count and the hint
          // above and below it come and go.
          _ChatTyping(
              key: const ValueKey('other-interests'),
              child: TextField(
                  controller: _other,
                  maxLength: 120,
                  onChanged: (v) {
                    c.otherInterests = v;
                    setState(() {});
                  },
                  decoration: const InputDecoration(
                      labelText: 'Other interests or preferences',
                      hintText:
                          'For example, vegetarian food or gentle walks'))),
          if (!ready)
            const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('Pick at least one, or let Lemon surprise you.',
                    style: TextStyle(
                        fontFamily: AppTheme.chatFont,
                        color: AppTheme.textSecondary))),
          ..._spaced([
            _primaryAction(
                'Go with these interests',
                ready
                    ? () {
                        c.setInterests([
                          ...c.selectedInterests,
                          if (_other.text.trim().isNotEmpty) _other.text.trim()
                        ]);
                        _other.clear();
                      }
                    : null),
            _secondaryAction('Surprise me', () {
              c.setInterests([]);
              _other.clear();
            }),
          ])
        ];
      case 'held_plan':
        return [
          const SizedBox(height: 14),
          ..._spaced([
            _primaryAction('Yes, show my plan', c.continueWithoutMissing),
            _secondaryAction('No, stop here', c.stopHere),
          ]),
        ];
      case 'unfound':
        // A must-visit the map couldn't find (DECISIONS 071).
        return [
          if (c.swappingUnfound) ...[
            if (c.spots.isNotEmpty) ...[
              const SizedBox(height: 12),
              _spotPills(c.spots, all: true),
            ],
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                    c.spots.isEmpty
                        ? 'Type the name of another place below.'
                        : 'Or type the name of another place below.',
                    style: const TextStyle(
                        fontFamily: AppTheme.chatFont,
                        color: AppTheme.textSecondary))),
            const SizedBox(height: 14),
            _secondaryAction('Continue without it', c.continueWithoutUnfound),
          ] else ...[
            const SizedBox(height: 14),
            ..._spaced([
              _primaryAction('Swap it', c.swapUnfound),
              _secondaryAction('Continue without it', c.continueWithoutUnfound),
            ]),
          ],
        ];
      case 'pace':
        return [
          const SizedBox(height: 14),
          ..._spaced([
            for (final (value, hint) in const [
              ('relaxed', 'Two or three things a day, with time to linger'),
              ('balanced', 'A comfortable mix of sights and breaks'),
              ('packed', 'As much as each day comfortably holds'),
            ])
              OptionPill(
                  label: LemonChatController.paceName(value),
                  hint: hint,
                  selected: c.pace == value,
                  onPressed: () => c.setPace(value)),
          ])
        ];
      case 'hotel':
        // DECISIONS 079: the traveller's own hotel (Lemon checks it on the
        // map) or Lemon's pick after planning.
        return [
          const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                  "Type your hotel's name below, with the area if you know "
                  "it. I'll check it on the map before adding it.",
                  style: TextStyle(
                      fontFamily: AppTheme.chatFont,
                      color: AppTheme.textSecondary))),
          const SizedBox(height: 14),
          _primaryAction(
              'Let Lemon pick', c.isBusy ? null : c.leaveHotelToLemon),
        ];
      case 'must_visit':
        final guided = !c.isFree && c.nextField == 'must_visit';
        return [
          if (!guided && c.spots.isNotEmpty) ...[
            const SizedBox(height: 12),
            _spotPills(c.spots, all: true),
          ],
          if (!guided && c.spots.isEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                    c.spotsStatus == 'loading'
                        ? 'Lemon is still finding popular spots…'
                        : 'Tell me any place you\'d love to visit, and I\'ll add it.',
                    style: const TextStyle(
                        fontFamily: AppTheme.chatFont,
                        color: AppTheme.textSecondary))),
          const SizedBox(height: 14),
          ..._spaced([
            if (guided)
              _primaryAction(
                  c.mustVisit.isEmpty
                      ? 'Skip for now'
                      : 'Continue with ${c.mustVisit.length} spot${c.mustVisit.length == 1 ? '' : 's'}',
                  c.confirmSpots)
            else
              _primaryAction('Done', c.cancelEdit),
            if (c.spotsStatus == 'ready' || c.spotsStatus == 'loading')
              _secondaryAction('Surprise me', c.surpriseSpots),
          ]),
        ];
      case 'confirm':
        return [
          _brief(),
          const SizedBox(height: 14),
          _primaryAction('Generate my itinerary', c.confirmTrip)
        ];
      default:
        return [
          if (c.latestItinerary != null) ...[
            const SizedBox(height: 14),
            ..._spaced([
              _primaryAction('View my itinerary', widget.onViewItinerary),
              if (c.latestItinerary!.providerUsed == 'mock')
                // Wording matches the mock itinerary's own note.
                _secondaryAction('Retry personalized generation', c.retry),
              _secondaryAction(
                  'Edit trip details', () => c.editField('confirm')),
              _secondaryAction('Plan another trip', c.startOver),
            ]),
          ]
        ];
    }
  }

  Widget _brief() => Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: AppTheme.lavenderSubtle,
          borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('YOUR TRIP BRIEF',
            style: TextStyle(
                fontFamily: AppTheme.headingFont,
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppTheme.primary)),
        for (final item in [
          // The exact place, so a wrong guess is easy to spot (DECISIONS 068).
          ('destination', 'Destination', c.placeName ?? ''),
          ('dates', 'Dates', '${c.startDate} → ${c.endDate}'),
          // Free mode shows defaults for details left out (DECISIONS 059).
          ('travelers', 'Travelers', '${c.travelers ?? 1}'),
          ('budget_level', 'Budget', _budgetName(c.budgetLevel ?? 'medium')),
          ('hotel', 'Hotel', _hotelText()),
          (
            'interests',
            'Interests',
            c.interests.isEmpty ? 'Surprise me' : c.interests.join(', ')
          ),
          ('pace', 'Pace', LemonChatController.paceName(c.pace)),
          (
            'must_visit',
            'Must-visit',
            c.mustVisit.isEmpty ? 'None yet, Lemon will choose freely' : ''
          ),
        ])
          // A row per detail with its Change button (DECISIONS 080); a
          // plain row, so a long label or tag wraps instead of overflowing.
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(item.$2,
                                style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondary)),
                            if (_briefTag(item.$1) case final tag?)
                              _BriefTag(tag),
                          ]),
                      const SizedBox(height: 2),
                      Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (item.$1 == 'must_visit' &&
                                c.mustVisit.isNotEmpty)
                              Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        for (final place in c.mustVisit)
                                          _MustVisitChip(
                                              place: place,
                                              onRemove: c.isBusy
                                                  ? null
                                                  : () =>
                                                      c.removeMustVisit(place)),
                                      ]))
                            else
                              Text(item.$3,
                                  style: const TextStyle(
                                      color: AppTheme.textPrimary,
                                      fontWeight: FontWeight.w600)),
                            // Only when other places share the name (DECISIONS 068).
                            if (item.$1 == 'destination' &&
                                c.destinationAlternatives.isNotEmpty)
                              Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton(
                                      onPressed:
                                          c.isBusy ? null : _chooseOtherPlace,
                                      style: TextButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 4, vertical: 4),
                                          minimumSize: const Size(48, 40),
                                          textStyle: AppTheme.buttonText(
                                              size: 13.5,
                                              weight: FontWeight.w700)),
                                      child: const Text('Not this one?'))),
                          ]),
                      // A word button per row (DECISIONS 080); screen readers
                      // hear which detail it changes.,
                    ])),
                const SizedBox(width: 8),
                Semantics(
                    label: item.$1 == 'must_visit'
                        ? 'Change must-visit spots'
                        : 'Change ${item.$2.toLowerCase()}',
                    button: true,
                    excludeSemantics: true,
                    child: _QuietButton(
                        label: 'Change',
                        small: true,
                        onPressed: () => c.editField(item.$1))),
              ])),
      ]));

  /// Lemon's popular spots as tappable pills; a tap adds or removes a
  /// must-visit (DECISIONS 069).
  Widget _spotPills(List<PopularSpot> spots, {required bool all}) {
    final active = !c.isBusy && c.phase == ChatPhase.chatting;
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final spot in all ? spots : spots.take(10))
        InterestPill(
            label: spot.name,
            selected: c.isMustVisit(spot),
            onChanged: active ? (_) => c.toggleSpot(spot) : (_) {}),
    ]);
  }

  Widget _spotMessage(ChatMessage message, int index) {
    final all = _allSpots.contains(message) || message.spots.length <= 10;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ChatBubbleWidget(
          message: ChatMessage.text(ChatSender.bot, message.text ?? ''),
          showAvatar: _lastOfRun(index),
          grouped: _sameSenderBefore(index),
          onQuickReply: c.handleQuickReply,
          onPickDate: (_) {}),
      Padding(
          padding: const EdgeInsets.only(
              left: ChatBubbleWidget.avatarSpace, top: 6, bottom: 4),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _spotPills(message.spots, all: all),
            if (!all)
              TextButton(
                  onPressed: () => setState(() => _allSpots.add(message)),
                  style: TextButton.styleFrom(
                      textStyle: AppTheme.buttonText(
                          size: 13.5, weight: FontWeight.w700)),
                  child: Text('Show ${message.spots.length - 10} more')),
          ])),
    ]);
  }

  /// A changed day to accept or turn down (DECISIONS 069).
  Widget _previewMessage(ChatMessage message, int index) {
    final preview = message.preview!;
    final day = preview.newDay;
    final pending =
        preview.state == 'pending' && identical(c.pendingPreview, preview);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ChatBubbleWidget(
          message: ChatMessage.text(ChatSender.bot, message.text ?? ''),
          showAvatar: _lastOfRun(index),
          grouped: _sameSenderBefore(index),
          onQuickReply: c.handleQuickReply,
          onPickDate: (_) {}),
      Container(
          margin: const EdgeInsets.only(
              left: ChatBubbleWidget.avatarSpace, top: 6, bottom: 4),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppTheme.sandBorder)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                  child: Text(
                      'Day ${day.day}${day.date == null ? '' : ' · ${day.date}'}',
                      style: const TextStyle(
                          fontFamily: AppTheme.headingFont,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary))),
              if (preview.isDemo) const _BriefTag('Demo'),
            ]),
            const SizedBox(height: 8),
            for (final (i, a) in day.activities.indexed)
              Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                            width: 50,
                            child: Text(a.time,
                                style: const TextStyle(
                                    fontFamily: AppTheme.chatFont,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textSecondary))),
                        Expanded(
                            child: Text(
                                '${a.activity}${a.location == null || a.location == a.activity ? '' : ' · ${a.location}'}',
                                style: TextStyle(
                                    fontFamily: AppTheme.chatFont,
                                    fontSize: 13.5,
                                    fontWeight: preview.edit.action ==
                                                'swap_activity' &&
                                            i + 1 == preview.edit.stop
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: AppTheme.textPrimary))),
                      ])),
            if (preview.missingMustVisits.isNotEmpty)
              Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 4),
                  child: Row(children: [
                    const Icon(Icons.info_outline_rounded,
                        size: 16, color: AppTheme.sorbetInk),
                    const SizedBox(width: 6),
                    Expanded(
                        child: Text(
                            "Not on this day any more: ${preview.missingMustVisits.join(', ')}",
                            style: const TextStyle(
                                fontFamily: AppTheme.chatFont,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.sorbetInk))),
                  ])),
            if (pending) ...[
              const SizedBox(height: 8),
              ..._spaced([
                _primaryAction('Use this', c.isBusy ? null : c.acceptEdit),
                _secondaryAction('Keep old', c.isBusy ? null : c.keepOldDay),
              ]),
            ] else
              Text(
                  preview.state == 'accepted'
                      ? 'Added to your itinerary'
                      : 'Kept the old day',
                  style: const TextStyle(
                      fontFamily: AppTheme.chatFont,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary)),
          ])),
    ]);
  }

  /// "Not this one?": the other places with the same name, plus a way to
  /// type a different place (DECISIONS 068).
  Future<void> _chooseOtherPlace() async {
    final current = c.placeName ?? '';
    final picked = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
              title: Text('Which $current did you mean?',
                  style: const TextStyle(
                      fontFamily: AppTheme.headingFont,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary)),
              children: [
                for (final option in c.destinationAlternatives)
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(context, option),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 24, vertical: 14),
                      child: Text(option)),
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, ''),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 14),
                    child: const Text('Somewhere else…')),
              ],
            ));
    if (!mounted || picked == null) return;
    if (picked.isEmpty) {
      c.editField('destination');
    } else {
      c.pickDestination(picked);
    }
  }

  /// 'Default' for a detail the traveller left out, 'Assumed' for one Lemon
  /// guessed from their wording.
  String? _briefTag(String field) {
    if (c.isDefaulted(field)) return 'Default';
    final key = field == 'dates' ? 'end_date' : field;
    return c.inferredFields.contains(key) ? 'Assumed' : null;
  }

  /// The brief's hotel row (DECISIONS 079).
  String _hotelText() {
    final own = c.hotelChoice == 'own' ? c.tripHotel : null;
    if (own == null) return 'Lemon picks one near your must-visit spots';
    return own.address == null
        ? '${own.name} · checked on the map'
        : '${own.name}, ${own.address} · checked on the map';
  }

  String _budgetName(String? value) => switch (value) {
        'low' => 'Budget-friendly',
        'medium' => 'Comfortable',
        'high' => 'Premium',
        _ => value ?? '',
      };
}

/// Where / When / Who / Budget / Loves, filled up to the current guided step.
/// Puts a chat typing box in the chat font, Lexend (DECISIONS 057): the
/// typed text at 600 so it never looks slim, and its label, hint, helper and
/// error text.
class _ChatTyping extends StatelessWidget {
  final Widget child;
  const _ChatTyping({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    TextStyle? nunito(TextStyle? s) =>
        (s ?? const TextStyle()).copyWith(fontFamily: AppTheme.chatFont);
    final typed = nunito(theme.textTheme.bodyLarge)!
        .copyWith(fontWeight: FontWeight.w600);
    final input = theme.inputDecorationTheme;
    return Theme(
        data: theme.copyWith(
            // TextField draws typed text in bodyLarge (Material 3) and its
            // label and hint from the decoration theme.
            textTheme:
                theme.textTheme.copyWith(bodyLarge: typed, titleMedium: typed),
            inputDecorationTheme: input.copyWith(
                labelStyle: nunito(input.labelStyle),
                floatingLabelStyle: nunito(input.floatingLabelStyle),
                hintStyle: nunito(input.hintStyle),
                helperStyle: nunito(input.helperStyle),
                errorStyle: nunito(input.errorStyle))),
        child: child);
  }
}

/// A must-visit on the brief, with Lemon's tag when she picked it and a way
/// to take it off (DECISIONS 069).
class _MustVisitChip extends StatelessWidget {
  final MustVisitPlace place;
  final VoidCallback? onRemove;
  const _MustVisitChip({required this.place, this.onRemove});
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.fromLTRB(10, 2, 2, 2),
      decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: AppTheme.skyBlue)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(
            child: Text(place.name,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontFamily: AppTheme.chatFont,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPrimary))),
        if (place.byLemon) ...[
          const SizedBox(width: 6),
          const _BriefTag("Lemon's pick"),
        ] else if (place.status != 'verified') ...[
          const SizedBox(width: 6),
          const _BriefTag('Unverified'),
        ],
        const SizedBox(width: 6),
        Semantics(
            label: 'Remove ${place.name}',
            button: true,
            excludeSemantics: true,
            child: _QuietButton(
                label: 'Remove', small: true, onPressed: onRemove)),
      ]));
}

/// A small label on a brief row: 'Default', 'Assumed', "Lemon's pick",
/// 'Unverified' or 'Demo'.
class _BriefTag extends StatelessWidget {
  final String text;
  const _BriefTag(this.text);
  // Lemon's own guesses and picks wear her lemon tint; the rest are sand.
  bool get _lemon => text == 'Assumed' || text == "Lemon's pick";
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
          color: _lemon ? AppTheme.lemonTint : AppTheme.sand,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
              color: _lemon ? AppTheme.lemonAccent : AppTheme.sandBorder)),
      child: Text(text,
          style: const TextStyle(
              fontFamily: AppTheme.chatFont,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppTheme.sandInk)));
}

/// The gear in the chat header. Holds the chat mode now; more settings can
/// join it later (DECISIONS 059).
class _SettingsMenu extends StatelessWidget {
  final LemonChatController controller;
  const _SettingsMenu({required this.controller});
  @override
  Widget build(BuildContext context) {
    final c = controller;
    return PopupMenuButton<ChatMode>(
        tooltip: 'Chat settings',
        enabled: !c.isBusy,
        onSelected: c.setMode,
        position: PopupMenuPosition.under,
        // Words only (DECISIONS 080); the popup button's own tap target.
        child: const _QuietLabel('Settings'),
        itemBuilder: (_) => [
              const PopupMenuItem<ChatMode>(
                  enabled: false,
                  height: 32,
                  child: Text('CHAT MODE',
                      style: TextStyle(
                          fontFamily: AppTheme.headingFont,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.primary))),
              for (final (mode, label, hint) in const [
                (
                  ChatMode.free,
                  'Free text',
                  'Tell Lemon everything in your own words'
                ),
                (ChatMode.guided, 'Guided', 'Pick each detail step by step'),
              ])
                CheckedPopupMenuItem<ChatMode>(
                    value: mode,
                    checked: c.mode == mode,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(label,
                              style: const TextStyle(
                                  fontFamily: AppTheme.chatFont,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textPrimary)),
                          Text(hint,
                              style: const TextStyle(
                                  fontFamily: AppTheme.chatFont,
                                  fontSize: 12,
                                  color: AppTheme.textSecondary)),
                        ])),
            ]);
  }
}

/// A thin segmented bar with "Step 3 of 5 · Hotel" (DECISIONS 080),
/// following the mode's own steps.
class _StepProgress extends StatelessWidget {
  final List<(String, String)> steps;
  final String current;
  const _StepProgress({required this.steps, required this.current});
  @override
  Widget build(BuildContext context) {
    final found = steps.indexWhere((s) => s.$1 == current);
    final now = found < 0 ? steps.length - 1 : found;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : AppTheme.motionStandard;
    const label = TextStyle(
        fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF5F6E80));
    return Semantics(
      label: 'Step ${now + 1} of ${steps.length}: ${steps[now].$2}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
        decoration: const BoxDecoration(
            color: AppTheme.surface,
            border: Border(bottom: BorderSide(color: AppTheme.chatDivider))),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Expanded(
                child: Text('Planning your trip',
                    overflow: TextOverflow.ellipsis, style: label)),
            const SizedBox(width: 8),
            Flexible(
                child: Text(
                    'Step ${now + 1} of ${steps.length} · ${steps[now].$2}',
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: label)),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            for (var i = 0; i < steps.length; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                  child: AnimatedContainer(
                      duration: duration,
                      height: 4,
                      decoration: BoxDecoration(
                          color: i < now
                              ? AppTheme.progressDone
                              : i == now
                                  ? AppTheme.cta
                                  : AppTheme.progressTodo,
                          borderRadius: BorderRadius.circular(2)))),
            ],
          ]),
        ]),
      ),
    );
  }
}

/// A small soft-grey word button: the header's Minimise, Add photos, the
/// brief's Change and Remove (DECISIONS 080).
class _QuietButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool small;
  const _QuietButton(
      {required this.label, required this.onPressed, this.small = false});
  @override
  Widget build(BuildContext context) => TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
          backgroundColor: AppTheme.quietButton,
          foregroundColor: AppTheme.ctaInk,
          disabledForegroundColor: AppTheme.textSecondary,
          minimumSize: Size(small ? 48 : 56, small ? 32 : 36),
          padding: EdgeInsets.symmetric(horizontal: small ? 10 : 14),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: const StadiumBorder(),
          textStyle: AppTheme.buttonText(
              size: small ? 12.5 : 13.5, weight: FontWeight.w700)),
      child: Text(label));
}

/// The same look for a widget that brings its own tap (the Settings menu).
class _QuietLabel extends StatelessWidget {
  final String text;
  const _QuietLabel(this.text);
  @override
  Widget build(BuildContext context) => Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: const ShapeDecoration(
          color: AppTheme.quietButton, shape: StadiumBorder()),
      child: Center(
          widthFactor: 1,
          child: Text(text,
              style: AppTheme.buttonText(size: 13.5, weight: FontWeight.w700)
                  .copyWith(color: AppTheme.ctaInk))));
}

class _OnlineDot extends StatelessWidget {
  const _OnlineDot();
  @override
  Widget build(BuildContext context) => Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
          color: AppTheme.success,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
                color: AppTheme.success.withValues(alpha: 0.45),
                blurRadius: 4,
                spreadRadius: 1)
          ]));
}

/// Six dots stacked as a triangle that tucks into the panel's rounded
/// top-left corner, so every dot stays inside the 24px corner radius.
class _CornerGripPainter extends CustomPainter {
  final Color color;
  const _CornerGripPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const origin = 9.0, step = 5.0;
    for (var row = 0; row < 3; row++) {
      for (var col = 0; col < 3 - row; col++) {
        canvas.drawCircle(
            Offset(origin + col * step, origin + row * step), 1.6, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_CornerGripPainter old) => old.color != color;
}
