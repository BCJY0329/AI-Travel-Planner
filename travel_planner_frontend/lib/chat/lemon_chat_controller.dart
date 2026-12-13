import 'package:flutter/foundation.dart';
import '../models/chat_models.dart';
import '../models/itinerary_models.dart';
import '../models/media_models.dart';
import '../models/travel_models.dart';
import '../services/chat_settings.dart';
import '../services/lemon_api_service.dart';
import 'chat_message.dart';

export '../services/chat_settings.dart' show ChatMode;

enum ChatPhase { chatting, generating, done }

/// Why Lemon is offering the guided controls. Lemon always asks first and
/// switches only on a yes (DECISIONS 059).
enum SwitchReason { offline, stuck, unhappy }

/// Lemon's conversation. Two modes (DECISIONS 059):
/// - [ChatMode.free] (default): the traveller writes freely, `/lemon/chat`
///   reads every detail it can, and the brief shows defaults for anything
///   optional that was left out.
/// - [ChatMode.guided]: `/lemon/chat` reads only the destination; the rest is
///   picked with step-by-step controls.
class LemonChatController extends ChangeNotifier {
  LemonChatController(
      {LemonApiService? api, ChatMode? mode, ChatSettingsStore? settings})
      : _api = api ?? LemonApiService(),
        _settings = settings ?? ChatSettingsStore(),
        mode = mode ?? ChatMode.free {
    nextField = 'destination';
    if (mode == null) _loadSavedMode();
  }
  final LemonApiService _api;
  final ChatSettingsStore _settings;

  /// Travel between one day's stops, for the itinerary (DECISIONS 074 A).
  Future<DayLegs> loadLegs(ItineraryDay day) => _api.getLegs(day);
  final List<ChatMessage> messages = [];
  final List<ChatTurn> _history = [];
  final String provider = 'auto';
  ChatMode mode;
  ChatPhase phase = ChatPhase.chatting;
  bool _busy = false;
  bool _disposed = false;
  bool _greeted = false;
  bool _userSpoke = false;
  int _greetingIndex = 0;
  bool _interestsAnswered = false;
  bool _retryPlan = false;
  bool _confirmTyped = false;
  String? error;
  String draft = '';
  String otherInterests = '';
  final Set<String> selectedInterests = {};
  static const interestOptions = [
    'Food',
    'Culture & history',
    'Nature',
    'Beaches',
    'Shopping',
    'Adventure',
    'Nightlife',
    'Relaxation'
  ];
  bool get canRetryPlan => _retryPlan;
  bool get canRetryEdit => _retryEdit != null;
  bool get isBusy => _busy || _picking;

  /// What Lemon is doing while busy, when it isn't reading the chat
  /// ("Lemon is reworking day 2…").
  String? busyLabel;

  /// What the typing dots say while Lemon is busy, if not the default.
  String? get busyText =>
      busyLabel ?? (_picking ? 'Lemon is picking spots for you…' : null);

  // --- Phase 2 (DECISIONS 069): pace, must-visits, popular spots, edits ---

  /// 'relaxed', 'balanced' or 'packed'; null shows "Balanced" as a default.
  String? pace;
  static const maxMustVisit = 10;
  final List<MustVisitPlace> mustVisit = [];
  // Names the traveller removed, so a re-read transcript doesn't add them back.
  final Set<String> _removedMustVisit = {};
  final Set<String> _reportedNotFound = {};

  // --- Must-visits the map couldn't find (DECISIONS 071) ---

  /// The not-found must-visit Lemon is asking about: swap it or continue
  /// without it. Nothing is planned while she waits.
  String? unfoundPlace;

  /// True once the traveller chose to swap it: spot buttons and a typed name.
  bool swappingUnfound = false;
  final List<String> _unfoundQueue = [];
  bool _unfoundAnswered = false; // one answered this round: "Next one!"
  bool _briefPending = false; // the first brief waits for the answers
  (String, String)? _pendingSwap; // (old name, typed name) sent to the chat
  bool _heldForChange = false; // a "plan it" was held once for a changed brief

  /// Lemon's popular spots for [placeName], most popular first.
  List<PopularSpot> spots = [];

  /// 'idle', 'loading', 'ready', 'none', 'too_broad' or 'unavailable'.
  String spotsStatus = 'idle';
  int _spotsToken = 0;
  bool _spotsOffered = false;

  /// Lemon shows the spots a few at a time (DECISIONS 085): this many are in
  /// her messages so far; "Show me more" sends the next [spotBatch].
  int _spotsShown = 0;
  static const spotBatch = 6;

  /// Spots found but not yet in any of Lemon's messages.
  bool get hasMoreSpots =>
      _spotsOffered && spotsStatus == 'ready' && _spotsShown < spots.length;
  bool _spotsAnswered = false;

  /// The traveller left the spots to Lemon ("surprise me"): she stops
  /// recommending and picks on her own, also for a new destination.
  bool spotsToLemon = false;

  /// True while the traveller is waiting on the spots: they asked for
  /// suggestions on the must-visit step and the list is still loading.
  /// Otherwise they load quietly, so no typing dots (DECISIONS 082, 084, 088).
  bool get findingSpots =>
      spotsStatus == 'loading' &&
      _spotsRequested &&
      !_spotsOffered &&
      phase == ChatPhase.chatting &&
      nextField == 'must_visit' &&
      editingField == null;

  /// The names typed on the free-text spots step, split at commas, while
  /// Lemon checks them (DECISIONS 084).
  List<String>? _typedSpots;

  // --- Ask first, list on request (DECISIONS 088) ---

  /// The traveller asked for ideas ("Suggest some"): only then does the
  /// popular-spots list appear.
  bool _spotsRequested = false;

  /// Lemon asked "add to yours, or pick them all?" and waits for the answer.
  bool spotsMixAsked = false;

  /// Lemon is picking spots ("You pick") and the traveller waits for them.
  bool _picking = false;

  /// The latest spots request, so "You pick" can wait for one on its way.
  Future<SpotsResult>? _spotsLoad;

  /// Left to their defaults because the traveller didn't answer (the brief
  /// says so): Lemon picks the hotel; no must-visits.
  bool _hotelDefaulted = false, _spotsDefaulted = false;

  /// The trip before the latest change, for "undo that"; only until the
  /// traveller's next message.
  _TripSnapshot? _undoPoint;

  /// The trip when a brief item was opened, to say what changed.
  _TripSnapshot? _editSnapshot;

  // --- The hotel before planning (DECISIONS 079) ---

  /// 'own' (the traveller's hotel, fact-checked: [tripHotel]) or 'lemon'
  /// (Lemon picks one once the plan is made). Null until answered.
  String? hotelChoice;

  /// The traveller's own hotel, after Lemon checked it on the map.
  TripHotel? tripHotel;

  /// The last hotel name Lemon checked (lower case): the chat re-reads the
  /// whole transcript each turn, so the same name isn't checked again.
  String? _hotelCheckedName;

  /// Where the traveller stays, for the Hotels tab: the plan's hotels by
  /// day, or the traveller's own hotel before a plan exists.
  final stayNotifier = ValueNotifier<List<HotelStay>>(const []);

  /// The trip behind [latestItinerary], for day edits.
  TripRequest? _lastRequest;
  PlanEdit? _retryEdit;
  PlanEdit? _chatEdit;

  /// The changed day waiting for "Use this" / "Keep old".
  EditPreview? pendingPreview;

  /// A plan with none of the must-visits in it, waiting for the traveller to
  /// say whether to see it anyway (DECISIONS 070).
  ItineraryResponse? heldPlan;
  TripRequest? _heldRequest;
  bool get isFree => mode == ChatMode.free;
  String? destination, startDate, endDate, budgetLevel;
  int? travelers;
  List<String> interests = [];
  String? nextField;

  /// Free mode: the field whose guided control is open because the traveller
  /// tapped it on the brief.
  String? editingField;

  /// Places to choose from when a name matches several ("Paris").
  List<String> destinationOptions = [];

  /// The exact place the backend resolved, e.g. 'Paris, France' (DECISIONS
  /// 068). The brief shows it, and the plan and search tabs use it.
  String? destinationLabel;

  /// Other places with the same name when Lemon picked the famous one; the
  /// brief offers them under "Not this one?".
  List<String> destinationAlternatives = [];

  /// What the brief shows and the plan uses: the exact place when known.
  String? get placeName => destinationLabel ?? destination;

  /// A place typed all in lower case gets capital letters ("kuala lumpur,
  /// malaysia" → "Kuala Lumpur, Malaysia"); one with any capital is kept as
  /// written (DECISIONS 082).
  static String tidyPlace(String place) {
    if (place != place.toLowerCase()) return place;
    const small = {
      'of',
      'de',
      'del',
      'la',
      'le',
      'the',
      'and',
      'da',
      'do',
      'van',
      'von'
    };
    var first = true;
    return place.replaceAllMapped(RegExp(r"[^\s,\-/()]+"), (m) {
      final word = m[0]!;
      final keep = !first && small.contains(word);
      first = false;
      return keep ? word : word[0].toUpperCase() + word.substring(1);
    });
  }

  void _setPlace(String place, LemonChatResult? result, {String? label}) {
    final beforeLabel = destinationLabel, beforeName = destination;
    destination = tidyPlace(place);
    final newLabel = label ?? result?.destinationLabel;
    destinationLabel = newLabel == null ? null : tidyPlace(newLabel);
    destinationAlternatives = List.of(result?.destinationAlternatives ?? []);
    destinationOptions = [];
    // A turn whose place check was unavailable has no label: that is the same
    // place, not a new one, so its must-visits stay.
    final same = beforeLabel != null && destinationLabel != null
        ? beforeLabel.toLowerCase() == destinationLabel!.toLowerCase()
        : (beforeName ?? '').toLowerCase() == place.toLowerCase();
    if (!same) _placeChanged();
  }

  void _clearPlace() {
    destination = destinationLabel = null;
    destinationAlternatives = [];
    _placeChanged(load: false);
  }

  /// A new destination: its must-visits and spots start over.
  void _placeChanged({bool load = true}) {
    // The traveller's own hotel belonged to the old place; "Lemon picks"
    // still holds.
    if (hotelChoice == 'own') hotelChoice = null;
    tripHotel = null;
    _hotelCheckedName = null;
    mustVisit.clear();
    _removedMustVisit.clear();
    _reportedNotFound.clear();
    _clearUnfound();
    spots = [];
    spotsStatus = 'idle';
    _spotsOffered = false;
    _spotsShown = 0;
    _spotsAnswered = false;
    _spotsRequested = false;
    spotsMixAsked = false;
    _spotsDefaulted = false;
    _spotsToken++;
    _spotsLoad = null;
    if (load && placeName != null) _loadSpots();
  }

  Future<void> _loadSpots() async {
    final place = placeName;
    if (place == null) return;
    final token = ++_spotsToken;
    spotsStatus = 'loading';
    _changed();
    final load = _api.getPopularSpots(place, interests: interests);
    _spotsLoad = load;
    final result = await load;
    if (_disposed || token != _spotsToken) return;
    spots = result.spots;
    spotsStatus = result.status == 'ready' && result.spots.isEmpty
        ? 'none'
        : result.status;
    if (spotsToLemon &&
        !_picking &&
        spotsStatus == 'ready' &&
        phase == ChatPhase.chatting) {
      // Left to Lemon for an earlier place: she picks for this one too.
      _usePicks(result);
    } else {
      _offerSpots();
    }
    _changed();
  }

  /// The popular spots, once per destination, and only after the traveller
  /// asks for ideas (DECISIONS 088): free text on the spots step, guided on
  /// the must-visit step. Never once the spots are left to Lemon.
  /// [beforeBrief]: allowed mid-turn (DECISIONS 071).
  void _offerSpots({bool beforeBrief = false}) {
    if (phase != ChatPhase.chatting || _spotsOffered || spotsToLemon) return;
    if (!isFree && nextField != 'must_visit') return;
    // Never in the middle of a turn, a question or a plan about to start
    // (DECISIONS 071): spots that arrive late wait until the turn is done.
    if ((_busy && !beforeBrief) || unfoundPlace != null || _confirmTyped) {
      return;
    }
    if (_unfoundQueue.isNotEmpty) return;
    // "Too broad" is itself a question (which city?), so it goes at once.
    // Anything else waits for "Suggest some" on the spots step.
    if (spotsStatus != 'too_broad' &&
        (!_spotsRequested || (isFree && nextField != 'must_visit'))) {
      return;
    }
    if (spotsStatus == 'loading' || spotsStatus == 'idle') return;
    _spotsOffered = true;
    final place = placeName ?? 'there';
    switch (spotsStatus) {
      case 'ready':
        // Short, with the example in the text box instead (DECISIONS 085).
        _spotsShown = 0;
        _sendSpotBatch(isFree
            ? 'Here are some popular spots in $place! 📍 Tap any you like, '
                'or type names with a comma between each.'
            : 'Here are some popular spots in $place! 📍 Tap any you like.');
      case 'too_broad':
        _bot('$place is a big place! 🌍 Which city or area there would you '
            'like to visit?');
      case 'none':
        _bot("I couldn't find popular spots for $place. 🗺️ Just tell me any "
            "place you'd love to visit, or say no to skip.");
      default:
        _bot("I couldn't load popular spots right now. 🧭 Just type any place "
            "you'd love to visit, or say no to skip.");
    }
  }

  /// Lemon's next [spotBatch] spots as a message of their own.
  void _sendSpotBatch(String text) {
    final batch = spots.skip(_spotsShown).take(spotBatch).toList();
    _spotsShown += batch.length;
    messages.add(ChatMessage.spotList(text, batch));
    _history.add(ChatTurn(
        role: 'assistant',
        content: '$text ${batch.map((s) => s.name).join(', ')}'));
    _changed();
  }

  /// "Show me more" (DECISIONS 085): only spots Lemon hasn't shown yet.
  void moreSpots() {
    if (_busy || phase != ChatPhase.chatting || !_spotsOffered) return;
    _echo('Show me more');
    _sayMoreSpots();
  }

  void _sayMoreSpots() {
    if (!hasMoreSpots) {
      _bot("That's all the popular spots I found! 📍");
      return;
    }
    final last = spots.length - _spotsShown <= spotBatch;
    _sendSpotBatch(
        last ? 'Here are the last few I found! 📍' : 'Here are a few more! 📍');
  }

  /// The text box placeholder: the step's example, so Lemon's messages can
  /// stay short (DECISIONS 085).
  String get inputHint {
    const plain = 'Type something for Lemon';
    if (phase != ChatPhase.chatting) return plain;
    final step = editingField ?? nextField;
    if (step == 'hotel') return "Your hotel's name and area";
    if (!isFree) return step == 'destination' ? 'e.g. Kyoto' : plain;
    switch (step) {
      case 'destination':
        return 'e.g. 5 days in Kyoto from Dec 3, two of us';
      case 'dates':
        return 'e.g. 3 to 7 March';
      case 'must_visit' when _spotsShown >= 2 && spots.length >= 2:
        return 'e.g. ${spots[0].name}, ${spots[1].name}';
      case 'must_visit':
        return 'Place names, with a comma between each';
    }
    return plain;
  }

  /// "Show me more", "more spots", "any more?" typed after a spots list.
  static final moreSpotsWords = RegExp(
      r"^\W*((please\s+)?(show|give|tell)\s+(me\s+)?(some\s+)?more|"
      r"(any|some)?\s*more(\s+(spots|places|options|ideas|please))?|"
      r"what else)(\W+(please|lemon))*\W*$",
      caseSensitive: false);

  /// Tap a spot button: add it to the must-visits, or take it off again.
  void toggleSpot(PopularSpot spot) {
    if (_busy || phase != ChatPhase.chatting) return;
    final index =
        mustVisit.indexWhere((m) => m.sameAs(spot.name, spot.placeId));
    if (index >= 0) {
      _removedMustVisit.add(mustVisit.removeAt(index).name.toLowerCase());
    } else if (mustVisit.length >= maxMustVisit) {
      _bot('I can keep up to $maxMustVisit must-visit spots. ✨ '
          'Remove one from your trip brief to add another.');
      return;
    } else {
      mustVisit.add(MustVisitPlace.fromSpot(spot));
      _removedMustVisit.remove(spot.name.toLowerCase());
      if (unfoundPlace != null && swappingUnfound) {
        _echo(spot.name);
        _bot("Got it! I've added ${spot.name} instead of $unfoundPlace. ✨");
        _resolveUnfound();
        return;
      }
    }
    _changed();
  }

  bool isMustVisit(PopularSpot spot) =>
      mustVisit.any((m) => m.sameAs(spot.name, spot.placeId));

  /// The × on a brief chip.
  void removeMustVisit(MustVisitPlace place) {
    if (_busy) return;
    if (mustVisit.remove(place)) {
      _removedMustVisit.add(place.name.toLowerCase());
      _changed();
    }
  }

  /// "Surprise me" for spots: Lemon picks, and stops recommending.
  /// "Let Lemon pick" (guided step) or "Surprise me" (a brief item): Lemon
  /// picks. On the step, with spots of their own already chosen, she first
  /// asks whether to add to them or pick them all (DECISIONS 088).
  Future<void> surpriseSpots() async {
    if (isBusy || phase != ChatPhase.chatting) return;
    final onStep = nextField == 'must_visit' && editingField == null;
    _echo(onStep && !isFree ? 'Let Lemon pick' : 'Surprise me');
    if (onStep) {
      await _lemonPicksSpots();
    } else {
      await _surprise();
    }
  }

  /// The traveller's own must-visits (typed or tapped), not Lemon's picks.
  List<String> get _ownSpots => [
        for (final m in mustVisit)
          if (!m.byLemon) m.name
      ];

  /// On the spots step: "You pick" goes straight to the brief once Lemon has
  /// picked, or asks first when the traveller already chose some.
  Future<void> _lemonPicksSpots() async {
    final own = _ownSpots;
    if (own.isNotEmpty) {
      spotsMixAsked = true;
      _bot("You've already chosen ${_join(own)}. Should I add a few of my "
          'own, or pick all of them myself? 🍋');
      return;
    }
    await _surprise();
    if (_disposed) return;
    _finishSpotsStep();
  }

  /// "Add to mine" (keepMine) or "Pick them all" after Lemon's question.
  Future<void> pickSpotsMix(bool keepMine) async {
    if (isBusy || !spotsMixAsked) return;
    _echo(keepMine ? 'Add to mine' : 'Pick them all');
    await _answerMix(keepMine);
  }

  Future<void> _answerMix(bool keepMine) async {
    spotsMixAsked = false;
    if (!keepMine) {
      // Removed for good: the transcript Lemon re-reads still names them.
      for (final name in _ownSpots) {
        _removedMustVisit.add(name.toLowerCase());
      }
      mustVisit.removeWhere((m) => !m.byLemon);
    }
    await _surprise();
    if (_disposed) return;
    _finishSpotsStep();
  }

  /// The spots step is answered: the brief (free) or the next step (guided).
  void _finishSpotsStep() {
    if (nextField != 'must_visit') {
      _changed();
      return;
    }
    _spotsAnswered = true;
    isFree ? _toBrief() : _advance();
  }

  /// Lemon picks spots herself. The traveller waits behind her typing dots
  /// until she has (DECISIONS 088): a list already on its way is awaited,
  /// not asked for twice.
  Future<void> _surprise() async {
    spotsToLemon = true;
    spotsMixAsked = false;
    final place = placeName;
    if (place == null) {
      _changed();
      return;
    }
    if (spotsStatus == 'too_broad') {
      _bot('$place is a big place! 🌍 Tell me a city or area there, '
          'and I\'ll pick some spots for you. ✨');
      return;
    }
    _picking = true;
    _changed();
    SpotsResult result;
    try {
      final pending = spotsStatus == 'loading' ? _spotsLoad : null;
      result = await (pending ??
          _api.getPopularSpots(place, interests: interests));
    } catch (_) {
      result = SpotsResult(status: 'unavailable', destination: place);
    } finally {
      _picking = false;
    }
    if (_disposed || place != placeName) {
      _changed();
      return;
    }
    if (result.status == 'ready' && result.spots.isNotEmpty) {
      spots = result.spots;
      if (spotsStatus == 'loading') spotsStatus = 'ready';
    }
    _usePicks(result);
  }

  void _usePicks(SpotsResult result) {
    final picked = [
      for (final name in result.picks)
        ...result.spots.where((s) => s.name == name).take(1)
    ];
    if (picked.isEmpty) {
      _bot("I couldn't find spots to pick just now, so I'll let your itinerary "
          'choose freely. ✨');
      return;
    }
    final kept = _ownSpots;
    mustVisit.removeWhere((m) => m.byLemon);
    final added = <String>[];
    for (final spot in picked) {
      if (mustVisit.length >= maxMustVisit) break;
      if (mustVisit.any((m) => m.sameAs(spot.name, spot.placeId))) continue;
      mustVisit.add(MustVisitPlace.fromSpot(spot, byLemon: true));
      added.add(spot.name);
    }
    _spotsOffered = true;
    _bot(added.isEmpty
        ? 'Those spots are already on your trip brief! 🍋'
        : kept.isEmpty
            ? 'Leave it to me! 🍋 I picked ${_join(added)} for you. You\'ll '
                'find them on your trip brief, and you can remove any you '
                'don\'t fancy. ✨'
            : 'Done! 🍋 I kept ${_join(kept)} and added ${_join(added)}. '
                'You\'ll find them all on your trip brief. ✨');
  }

  static String _join(List<String> items) => items.length < 2
      ? items.join()
      : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';

  /// The must-visit step: go on with the spots picked so far (or none).
  void confirmSpots() {
    if (_busy || nextField != 'must_visit') return;
    _spotsAnswered = true;
    _user(mustVisit.isEmpty
        ? 'No must-visit spots'
        : 'Must-visit: ${mustVisit.map((m) => m.name).join(', ')}');
    isFree ? _toBrief() : _advance();
  }

  // --- The free-text spots step (DECISIONS 084) ---

  static const moreSpotsQuestion =
      'Any other spots, or shall we see your trip brief? 📍';

  /// "No", "skip", "that's all": the spots step is done.
  static final spotsDone = RegExp(
      r"^\W*(no|nope|nah|none|nothing( else)?|no more( spots)?|not really|"
      r"skip( it| this| ahead| for now)?|done|next|continue|go ahead|"
      r"all good|i[’']?m (good|done|fine)|that[’']?s (all|it|everything)|"
      r"that[’']?ll do|show (me )?(the |my )?(trip )?brief)"
      r"(\W+(thanks|thank you|for now|please|lemon|that[’']?s (all|it)))*\W*$",
      caseSensitive: false);

  static final _spotsToLemonWords = RegExp(
      r"\b(surprise me|you (pick|choose|decide)|up to you|"
      r"whatever you (recommend|suggest|think))\b",
      caseSensitive: false);

  // Words that make a message more than a list of places: it goes to the
  // chat as written.
  static final _tripWords = RegExp(
      r"\d|\b(days?|nights?|weeks?|people|persons?|travell?ers?|budget|cheap|"
      r"luxury|hotel|staying|dates?|until|instead|change|actually|pace|"
      r"relaxed|packed|interests?|guided|switch|plan|trip|itinerary|remove|"
      r"delete|don[’']?t|not|without)\b",
      caseSensitive: false);

  /// "batu caves, KLCC, Muzium Negara" → ["Batu Caves", "KLCC", "Muzium
  /// Negara"]; null when the message is about something else.
  static List<String>? spotNames(String text) {
    if (_tripWords.hasMatch(text)) return null;
    final names = <String>[];
    for (final part in text.split(RegExp(r'[,;\n]+'))) {
      final name = part
          .trim()
          .replaceFirst(RegExp(r'^(and|&|also)\s+', caseSensitive: false), '')
          .replaceAll(RegExp(r'[.!?]+$'), '')
          .trim();
      if (name.isEmpty || name.length > 120) continue;
      final tidy = tidyPlace(name);
      if (!names.any((n) => n.toLowerCase() == tidy.toLowerCase())) {
        names.add(tidy);
      }
    }
    return names.isEmpty ? null : names.take(maxMustVisit).toList();
  }

  /// "Suggest some", "any ideas?", "what's popular?": the list, please.
  static final suggestWords = RegExp(
      r"^\W*((please\s+)?(suggest|recommend)(\s+me)?(\s+(some|a few|any))?"
      r"(\s+(spots|places|ideas))?|(any|some|got any)?\s*(ideas|suggestions|"
      r"recommendations)|what(['’]s| is| are)( (popular|good|famous|worth "
      r"(seeing|visiting)|there|nice))( (there|to (see|do)|in (town|the city)))?|"
      r"(show|give|tell)( me)?( some| the| a few)?( popular)? (spots|places|"
      r"ideas)|i\s*(don['’]?t|do not) know|not sure|no idea|dunno|help me "
      r"(choose|pick))(\W+(please|lemon|thanks))*\W*$",
      caseSensitive: false);

  /// After Lemon's "add to yours, or pick them all?" (DECISIONS 088).
  static final addToMineWords = RegExp(
      r"^\W*(add( them)?( to mine| to my (list|spots|ones))?|add (a few|some|"
      r"more)( of yours| of your own)?|add yours|both|keep (mine|my (spots|"
      r"picks|ones))( and add( yours| some| a few)?)?)(\W+(please|thanks))*\W*$",
      caseSensitive: false);
  static final pickAllWords = RegExp(
      r"^\W*(pick (them )?all( of them)?( yourself)?|pick all|start (fresh|"
      r"over|again)|replace( them| mine)?|fresh( picks)?|all of them|all yours|"
      r"your (own )?picks( only)?|you pick( them)? all)(\W+(please|thanks))*\W*$",
      caseSensitive: false);

  /// "Suggest some": the list now, or once it has loaded (the typing dots
  /// show meanwhile). A second ask shows the next few.
  void _suggestSpots() {
    _spotsRequested = true;
    if (_spotsOffered) {
      _sayMoreSpots();
      return;
    }
    if (spotsStatus == 'idle') _loadSpots();
    _offerSpots(beforeBrief: true);
    _changed();
  }

  /// "Suggest some" on the guided must-visit step.
  void suggestSpots() {
    if (isBusy || phase != ChatPhase.chatting || nextField != 'must_visit') {
      return;
    }
    _echo('Suggest some');
    _suggestSpots();
  }

  /// Whether the guided step shows the list's controls (Continue, Let Lemon
  /// pick) rather than the first question's.
  bool get spotsListAsked => _spotsRequested || _spotsOffered;

  /// Lemon reaches the spots step: she asks first; the list comes only when
  /// the traveller asks for ideas (DECISIONS 088). The spots keep loading
  /// quietly meanwhile.
  void _askSpots() {
    if (spotsStatus == 'idle') _loadSpots();
    if (_spotsOffered) {
      _bot('Any other places you\'d love to see? 📍 Type them, or say no.');
    } else {
      _bot(spotsQuestion(placeName));
    }
  }

  /// Lemon's first question on the spots step.
  static String spotsQuestion(String? place) =>
      "Any places you'd love to see in ${place ?? 'there'}? 📍 Type them, or "
      'I can suggest some.';

  /// The spots step is done, or skipped: the brief (or what is still
  /// missing).
  void _toBrief() {
    final before = nextField;
    nextField = _freeNext();
    if (nextField == 'confirm') {
      if (before != 'confirm') _announceBrief();
    } else if (nextField == 'must_visit') {
      _askSpots();
    } else if (nextField != null) {
      _bot(_freeAsks[nextField]!);
    }
    _changed();
  }

  /// Typed on the spots step: "no", "suggest some", "you pick", the answer
  /// to "add to yours?", or places.
  Future<bool> _spotsStepInput(String text) async {
    if (spotsMixAsked) {
      if (addToMineWords.hasMatch(text) || pickAllWords.hasMatch(text)) {
        _echo(text);
        await _answerMix(addToMineWords.hasMatch(text));
        return true;
      }
      // Something else: the question lapses, their spots stay.
      spotsMixAsked = false;
    }
    if (spotsDone.hasMatch(text)) {
      _echo(text);
      _spotsAnswered = true;
      _toBrief();
      return true;
    }
    if (suggestWords.hasMatch(text)) {
      _echo(text);
      _suggestSpots();
      return true;
    }
    if (_spotsToLemonWords.hasMatch(text)) {
      _echo(text);
      await _lemonPicksSpots();
      return true;
    }
    final names = spotNames(text);
    if (names == null) return false;
    // Shown as typed; Lemon reads a list she can't miss, each name checked
    // on the map like any must-visit.
    _userSpoke = true;
    messages.add(ChatMessage.text(ChatSender.user, text));
    _history.add(
        ChatTurn(role: 'user', content: 'We must visit ${names.join(', ')}.'));
    draft = '';
    _typedSpots = names;
    await _sendToLemon();
    return true;
  }

  // --- Free text, open-ended (DECISIONS 088) ---------------------------------

  /// The short answers Lemon suggests under her latest question. Free text
  /// only, and only shortcuts: each is understood typed as well, and they go
  /// once the traveller types anything else.
  List<String> get suggestedReplies {
    if (!isFree || isBusy || error != null) return const [];
    if (heldPlan != null) return const ['Show my plan', 'Stop here'];
    if (phase == ChatPhase.done) {
      return pendingPreview != null ? const ['Use this', 'Keep old'] : const [];
    }
    if (phase != ChatPhase.chatting) return const [];
    if (switchOffer != null) return const ['Switch to guided', 'Keep typing'];
    if (destinationOptions.isNotEmpty) {
      return destinationOptions.take(4).toList();
    }
    if (unfoundPlace != null) {
      return swappingUnfound ? const ['Skip it'] : const ['Swap it', 'Skip it'];
    }
    if (editingField == 'hotel') return const ['You pick', 'Keep it as is'];
    if (editingField == 'must_visit') return const [];
    if (editingField != null) return const ['Keep it as is'];
    switch (nextField) {
      case 'hotel':
        return const ['You pick'];
      case 'must_visit':
        if (spotsMixAsked) return const ['Add to mine', 'Pick them all'];
        if (findingSpots) return const [];
        final done = mustVisit.isEmpty ? 'No thanks' : "That's all";
        if (_spotsOffered) return ['You pick', done];
        final none = _spotsRequested &&
            const ['none', 'unavailable'].contains(spotsStatus);
        return [if (!none) 'Suggest some', 'You pick', done];
    }
    return const [];
  }

  bool get _hotelAsked =>
      phase == ChatPhase.chatting &&
      (isFree
          ? editingField == 'hotel' ||
              (nextField == 'hotel' && editingField == null)
          : nextField == 'hotel');

  static final undoWords = RegExp(
      r"^\W*(undo( that| it| the last change| please)?|revert( that| it)?|"
      r"change it back|put it back)(\W+(please|lemon|thanks))*\W*$",
      caseSensitive: false);
  static final keepTypingWords = RegExp(
      r"^\W*(keep (typing|going|chatting)|i['’]?ll keep typing|stay( here| in "
      r"free text)?|no,? i['’]?ll type|free text is fine)(\W+(please|thanks))*\W*$",
      caseSensitive: false);
  static final useEditWords = RegExp(
      r"^\W*(use (this|it|that|the new( one| day| stop)?)|looks good|"
      r"(yes|yep|yeah|sure|ok(ay)?|great|perfect)(,? (use it|please))?|"
      r"go with (it|this|that|the new( one)?))(\W+(please|thanks|lemon))*\W*$",
      caseSensitive: false);
  static final keepEditWords = RegExp(
      r"^\W*(keep (old|the old( one| day| stop)?|it as it was|mine|it)|"
      r"no|nope|nah|don['’]?t( use it)?|never ?mind)(\W+(thanks|please))*\W*$",
      caseSensitive: false);
  static final hotelToLemonWords = RegExp(
      r"^\W*(you (pick|choose|decide)|up to you|lemon picks?|let lemon pick|"
      r"surprise me|your (call|pick|choice)|not (sure|yet)|no idea|dunno|"
      r"i\s*(don['’]?t|do not) know|(i )?haven['’]?t (booked|decided)( (one|"
      r"yet|it))*|no( hotel)?( yet)?|nope|nah|skip( it)?|any(thing| hotel)? "
      r"(is )?(fine|ok|okay)|whatever)(\W+(please|lemon|thanks|yet))*\W*$",
      caseSensitive: false);
  static final hotelYesWords = RegExp(
      r"^\W*(yes|yep|yeah|yup|i have|we have|i did|we did|booked|already "
      r"booked)(\W+(we have|i have|already|thanks))*\W*$",
      caseSensitive: false);
  static final keepAsIsWords = RegExp(
      r"^\W*(keep it( as it is)?|never ?mind|cancel|no change|leave it( as it "
      r"is)?|it['’]?s fine)(\W+(please|thanks))*\W*$",
      caseSensitive: false);

  /// "Let's go" and other plain requests to plan, anywhere in free text.
  static final planGoWords = RegExp(
      r"^\W*(let['’]?s go|let['’]?s do (it|this)|go( ahead)?|plan it|plan (my|the) "
      r"trip|generate( it| my (itinerary|plan|trip))?|make (my|the) (plan|"
      r"itinerary)|start planning)(\W+(please|lemon|now|thanks|then))*\W*$",
      caseSensitive: false);

  /// On the brief: a plain yes plans too.
  static final briefYesWords = RegExp(
      r"^\W*(yes|yep|yeah|yup|sure|ok(ay)?|looks (good|great|perfect)|"
      r"all good|perfect|great|do it|ready|sounds good)(\W+(please|lemon|thanks|"
      r"go ahead|plan it|let['’]?s go))*\W*$",
      caseSensitive: false);

  /// "Let's go": the plan when the brief is showing; otherwise what's still
  /// needed, or the defaults for the details and the brief first. Never a
  /// plan past an open question (DECISIONS 088).
  Future<void> _typedGo(String text) async {
    final missing = <String>[
      if (destination == null) "where you're going",
      if (destinationOptions.isNotEmpty) 'which ${destination ?? 'place'} you mean',
      if (destination != null && (startDate == null || endDate == null))
        'your travel dates',
    ];
    _user(text);
    draft = '';
    if (missing.isNotEmpty) {
      _bot('Almost there! 🍋 I still need ${_join(missing)} first.');
      return;
    }
    if (nextField == 'confirm') {
      await _startPlan();
      return;
    }
    if (hotelChoice == null) _defaultHotel();
    if (!_spotsAnswered && !spotsToLemon) {
      _spotsAnswered = true;
      _spotsDefaulted = mustVisit.isEmpty;
    }
    _bot('Sure thing! Let me show you your trip brief first. 🎯');
    _toBrief();
  }

  /// An unanswered hotel question: Lemon picks one after planning, and the
  /// brief says so. The transcript gets the answer too, so the chat doesn't
  /// ask again.
  void _defaultHotel() {
    _setLemonPicks();
    _hotelDefaulted = true;
    final at = _history.lastIndexWhere((t) => t.role == 'user');
    _history.insert(at < 0 ? _history.length : at,
        ChatTurn(role: 'user', content: 'Hotel: you pick'));
  }

  void _keepAsIs() {
    editingField = null;
    _editSnapshot = null;
    _bot('No problem, I kept it as it was. 🍋');
  }

  _TripSnapshot _snapshot() => _TripSnapshot(
        destination: destination,
        destinationLabel: destinationLabel,
        alternatives: List.of(destinationAlternatives),
        startDate: startDate,
        endDate: endDate,
        travelers: travelers,
        budgetLevel: budgetLevel,
        interests: List.of(interests),
        interestsAnswered: _interestsAnswered,
        pace: pace,
        mustVisit: List.of(mustVisit),
        hotelChoice: hotelChoice,
        tripHotel: tripHotel,
        hotelDefaulted: _hotelDefaulted,
        spotsAnswered: _spotsAnswered,
        spotsToLemon: spotsToLemon,
        inferred: Set.of(inferredFields),
        key: _briefKey(),
      );

  /// "Undo that": the trip as it was before the latest change. The message
  /// that made it leaves the transcript too, so the chat can't redo it.
  void _undoLast() {
    final before = _undoPoint;
    _undoPoint = null;
    if (before == null) {
      _bot("There's nothing for me to undo right now. 🍋");
      return;
    }
    final now = _snapshot();
    final placeBefore = before.destinationLabel ?? before.destination;
    if ((placeBefore ?? '').toLowerCase() != (placeName ?? '').toLowerCase()) {
      destination = before.destination;
      destinationLabel = before.destinationLabel;
      destinationAlternatives = List.of(before.alternatives);
      destinationOptions = [];
      _clearUnfound();
      spots = [];
      spotsStatus = 'idle';
      _spotsOffered = _spotsRequested = spotsMixAsked = false;
      _spotsShown = 0;
      _spotsToken++;
      if (placeName != null) _loadSpots();
    }
    startDate = before.startDate;
    endDate = before.endDate;
    travelers = before.travelers;
    budgetLevel = before.budgetLevel;
    interests = List.of(before.interests);
    _interestsAnswered = before.interestsAnswered;
    pace = before.pace;
    mustVisit
      ..clear()
      ..addAll(before.mustVisit);
    hotelChoice = before.hotelChoice;
    tripHotel = before.tripHotel;
    _hotelDefaulted = before.hotelDefaulted;
    _hotelCheckedName = tripHotel?.name.toLowerCase();
    _spotsAnswered = before.spotsAnswered;
    spotsToLemon = before.spotsToLemon;
    inferredFields
      ..clear()
      ..addAll(before.inferred);
    _dropLastUserTurn();
    if (before.hotelChoice == null) {
      // A hotel Lemon defaulted in that turn is taken back too.
      final at = _history.lastIndexWhere(
          (t) => t.role == 'user' && t.content == 'Hotel: you pick');
      if (at >= 0) _history.removeAt(at);
    }
    editingField = null;
    // What the trip is back to: the change, the other way round.
    final what = _describeChanges(now);
    _bot(what.isEmpty ? 'Done, I\'ve undone that. 🔁' : 'Done, back to $what. 🔁');
    final was = nextField;
    nextField = _freeNext();
    if (nextField != was && nextField != 'confirm') {
      nextField == 'must_visit' ? _askSpots() : _bot(_freeAsks[nextField]!);
    }
    _changed();
  }

  static const _budgetNames = {
    'low': 'Budget-friendly',
    'medium': 'Comfortable',
    'high': 'Premium',
  };

  /// "3 to 7 March", or "28 March to 2 April".
  static String dateRange(String start, String end) {
    final s = DateTime.tryParse(start), e = DateTime.tryParse(end);
    if (s == null || e == null) return '$start to $end';
    if (s == e) return prettyDate(start);
    return s.month == e.month && s.year == e.year
        ? '${s.day} to ${prettyDate(end)}'
        : '${prettyDate(start)} to ${prettyDate(end)}';
  }

  /// What differs between [other] and the trip now, in Lemon's words,
  /// with the values it has now: "4 travelers and 5 to 9 March".
  String _describeChanges(_TripSnapshot other) {
    final a = other, b = _snapshot();
    final parts = <String>[];
    final placeA = a.destinationLabel ?? a.destination,
        placeB = b.destinationLabel ?? b.destination;
    if ((placeA ?? '').toLowerCase() != (placeB ?? '').toLowerCase() &&
        placeB != null) {
      parts.add(placeB);
    }
    if ((a.startDate != b.startDate || a.endDate != b.endDate) &&
        b.startDate != null &&
        b.endDate != null) {
      parts.add(dateRange(b.startDate!, b.endDate!));
    }
    if (a.travelers != b.travelers && b.travelers != null) {
      parts.add('${b.travelers} traveler${b.travelers == 1 ? '' : 's'}');
    }
    if (a.budgetLevel != b.budgetLevel && b.budgetLevel != null) {
      parts.add('a ${_budgetNames[b.budgetLevel]} budget');
    }
    if (a.pace != b.pace && b.pace != null) {
      parts.add('a ${paceName(b.pace)} pace');
    }
    String list(List<String> items) =>
        (items.map((i) => i.toLowerCase()).toList()..sort()).join(',');
    if (list(a.interests) != list(b.interests)) {
      parts.add(b.interests.isEmpty
          ? 'surprise-me interests'
          : 'interests: ${b.interests.join(', ')}');
    }
    final namesA = {for (final m in a.mustVisit) m.name.toLowerCase()};
    final namesB = {for (final m in b.mustVisit) m.name.toLowerCase()};
    final added = [
      for (final m in b.mustVisit)
        if (!namesA.contains(m.name.toLowerCase())) m.name
    ];
    final removed = [
      for (final m in a.mustVisit)
        if (!namesB.contains(m.name.toLowerCase())) m.name
    ];
    if (added.isNotEmpty) parts.add('${_join(added)} added');
    if (removed.isNotEmpty) parts.add('${_join(removed)} removed');
    if (a.hotelChoice != b.hotelChoice ||
        a.tripHotel?.name != b.tripHotel?.name) {
      if (b.hotelChoice == 'own' && b.tripHotel != null) {
        parts.add('staying at ${b.tripHotel!.name}');
      } else if (b.hotelChoice == 'lemon') {
        parts.add('my pick of hotel');
      }
    }
    return _join(parts);
  }

  void setPace(String value) {
    if (_busy || !const ['relaxed', 'balanced', 'packed'].contains(value)) {
      return;
    }
    pace = value;
    inferredFields.remove('pace');
    error = null;
    _user('Pace: ${paceName(value)}');
    _advance();
  }

  static String paceName(String? value) => switch (value) {
        'relaxed' => 'Relaxed',
        'packed' => 'Packed',
        _ => 'Balanced',
      };

  /// Set while Lemon is asking whether to switch to the guided controls.
  SwitchReason? switchOffer;
  final Set<SwitchReason> _declined = {};
  int _misses = 0;

  /// Fields Lemon guessed from wording ("me and my wife" -> travelers).
  final Set<String> inferredFields = {};

  ItineraryResponse? latestItinerary;

  /// The trip behind [latestItinerary], for the search tabs to follow.
  TripContext? latestTrip;
  final itineraryNotifier = ValueNotifier<ItineraryResponse?>(null);

  /// Which control the panel shows under the messages. Guided: the current
  /// step. Free: an opened brief item, the brief itself, or nothing ('chat').
  String? get controlField {
    if (heldPlan != null) return 'held_plan';
    if (unfoundPlace != null && phase == ChatPhase.chatting) return 'unfound';
    if (!isFree) return nextField;
    if (editingField != null) return editingField;
    if (nextField == 'confirm' || nextField == null) return nextField;
    // The hotel question (DECISIONS 079): typed in the chat, or "Lemon picks".
    if (nextField == 'hotel') return 'hotel';
    // The spots step (DECISIONS 084): typed, or the buttons under it.
    if (nextField == 'must_visit') return 'must_visit';
    return 'chat';
  }

  /// Free mode types the whole time; guided only types the destination.
  /// Once a plan exists, both type, to ask Lemon for changes (DECISIONS 069).
  bool get showsChatBox => phase == ChatPhase.chatting
      ? (isFree || nextField == 'destination' || nextField == 'hotel')
      : phase == ChatPhase.done;

  /// Optional details the traveller left out; the brief shows defaults.
  bool isDefaulted(String field) =>
      isFree &&
      switch (field) {
        'travelers' => travelers == null,
        'budget_level' => budgetLevel == null,
        'interests' => interests.isEmpty && !_interestsAnswered,
        'pace' => pace == null,
        'must_visit' => mustVisit.isEmpty,
        'hotel' => hotelChoice == null || _hotelDefaulted,
        _ => false,
      };

  /// Steps the progress bar shows as done.
  Set<String> get doneSteps {
    const all = {
      'destination',
      'dates',
      'travelers',
      'budget_level',
      'interests'
    };
    if (!isFree) {
      const order = [
        'destination',
        'dates',
        'travelers',
        'budget_level',
        'hotel',
        'interests',
        'pace',
        'must_visit'
      ];
      final index = order.indexOf(nextField ?? '');
      return index < 0 ? all : order.take(index).toSet();
    }
    if (nextField == 'confirm' || nextField == null) return all;
    return {
      if (destination != null) 'destination',
      if (startDate != null && endDate != null) 'dates',
      if (travelers != null) 'travelers',
      if (budgetLevel != null) 'budget_level',
      if (interests.isNotEmpty) 'interests',
    };
  }

  void _changed() {
    if (_disposed) return;
    _publishStay();
    notifyListeners();
  }

  void _bot(String text) {
    messages.add(ChatMessage.text(ChatSender.bot, text));
    _history.add(ChatTurn(role: 'assistant', content: text));
    _changed();
  }

  /// A model reply: blank-line paragraphs show as separate bubbles.
  void _botReply(String text) {
    final parts = text
        .split(RegExp(r'\n\s*\n'))
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty);
    for (final part in parts) {
      messages.add(ChatMessage.text(ChatSender.bot, part));
    }
    _history.add(ChatTurn(role: 'assistant', content: text));
    _changed();
  }

  void _user(String text) {
    _userSpoke = true;
    messages.add(ChatMessage.text(ChatSender.user, text));
    _history.add(ChatTurn(role: 'user', content: text));
  }

  /// Shows the traveller's words without sending them to the model.
  void _echo(String text) {
    _userSpoke = true;
    messages.add(ChatMessage.text(ChatSender.user, text));
    draft = '';
  }

  // One warm start-up greeting in both modes, a little shorter than before
  // (DECISIONS 085).
  static const greeting =
      "Hi, I'm Lemon! 🍋 Your helpful travel planning assistant! Together, "
      "we'll plan the greatest adventure. Where are we thinking of going "
      'today? ✈️';

  void startIfNeeded() {
    if (_greeted) return;
    _greeted = true;
    _bot(greeting);
  }

  Future<void> _loadSavedMode() async {
    final saved = await _settings.loadMode();
    if (_disposed || saved == null || saved == mode || _userSpoke) return;
    _applyMode(saved);
  }

  /// Before the traveller has said anything, a mode change just restarts the
  /// greeting in the new mode.
  void _applyMode(ChatMode value) {
    mode = value;
    nextField = isFree ? _freeNext() : _next();
    if (_greeted && !_userSpoke) {
      messages.clear();
      _history.clear();
      _greeted = false;
      startIfNeeded();
    }
    _changed();
  }

  /// The gear menu and plain-words requests ("switch to guided") land here.
  /// Everything collected so far is kept.
  void setMode(ChatMode value) {
    if (_busy) return;
    _switchMode(value);
  }

  void _switchMode(ChatMode value) {
    if (value == mode) return;
    _settings.saveMode(value);
    switchOffer = null;
    editingField = null;
    _clearUnfound();
    error = null;
    if (!_userSpoke) {
      _applyMode(value);
      return;
    }
    mode = value;
    if (phase != ChatPhase.chatting) {
      _changed();
      return;
    }
    if (value == ChatMode.guided) {
      _interestsAnswered = _interestsAnswered || interests.isNotEmpty;
      _bot(
          'Switched to step-by-step options! 🧭 I kept everything you told me.');
      _advance();
    } else {
      _bot(
          'Switched to free text! ✨ Tell me anything about the trip in your own words.');
      nextField = _freeNext();
      if (nextField == 'confirm') _announceBrief();
      if (nextField == 'hotel') _bot(hotelQuestion);
      if (nextField == 'must_visit') _askSpots();
      _changed();
    }
  }

  String _next() {
    if (destination == null) return 'destination';
    if (startDate == null || endDate == null) return 'dates';
    if (travelers == null) return 'travelers';
    if (budgetLevel == null) return 'budget_level';
    // The hotel right after the budget, well before the attraction list
    // (DECISIONS 079).
    if (hotelChoice == null) return 'hotel';
    if (!_interestsAnswered) return 'interests';
    if (pace == null) return 'pace';
    if (!_spotsAnswered) return 'must_visit';
    return 'confirm';
  }

  String _freeNext() {
    if (destination == null) return 'destination';
    if (startDate == null || endDate == null) return 'dates';
    if (hotelChoice == null) return 'hotel';
    // The spots are their own step before the brief (DECISIONS 084): Lemon
    // asks first, whatever the list holds, since places can be typed
    // (DECISIONS 088). Skipped when Lemon picks them, for a whole country
    // (she asks for a city instead), and once the brief has been shown.
    if (!_spotsAnswered &&
        !spotsToLemon &&
        nextField != 'confirm' &&
        spotsStatus != 'too_broad') {
      return 'must_visit';
    }
    return 'confirm';
  }

  static const hotelQuestion =
      "Have you booked a hotel yet? 🏨 Tell me its name, or say “you pick” and "
      "I'll find one near the places you want to see.";

  static const _freeAsks = {
    'destination': 'Where would you like to go? 🌍',
    'dates': 'When are you going? 🗓️',
    'hotel': hotelQuestion,
  };

  void _advance() {
    if (isFree) {
      editingField = null;
      final before = nextField;
      final opened = _editSnapshot;
      _editSnapshot = null;
      if (opened != null && opened.key != _briefKey()) _undoPoint = opened;
      nextField = _freeNext();
      if (nextField == 'confirm') {
        // Says back what changed (DECISIONS 088).
        final what = opened == null ? '' : _describeChanges(opened);
        _bot(before != 'confirm'
            ? 'Got it! 🎯'
            : what.isEmpty
                ? 'Got it! 🎯 Your trip brief is updated below.'
                : 'Got it: $what. 🎯 Your trip brief is updated below.');
        if (before != 'confirm') _announceBrief();
      } else if (nextField == 'must_visit') {
        if (before != 'must_visit') _askSpots();
      } else {
        _bot(_freeAsks[nextField]!);
      }
      _changed();
      return;
    }
    nextField = _next();
    final prompts = {
      'destination': 'Which city or region would you like to visit? 🌍',
      'dates': 'When are you going? 🗓️ Pick your dates below.',
      'travelers': 'How many travelers should I plan for? 🎒',
      'budget_level': 'What budget are we planning for? 💛',
      'interests': 'What do you love doing on a trip? Pick a few! ✨',
      'pace': 'How full should each day be? 🧭',
      'hotel': 'Have you booked a hotel yet? 🏨 Type its name, or let me pick.',
      // Ask first; the list comes on "Suggest some" (DECISIONS 088).
      'must_visit': "Any places you'd love to see in ${placeName ?? 'there'}? "
          '📍 I can suggest some, or pick a few for you.',
      'confirm':
          "Here's your trip brief! 🎯 Have a look, then I'll plan it day by day.",
    };
    _bot(prompts[nextField]!);
    if (nextField == 'must_visit') {
      if (spotsStatus == 'idle') _loadSpots();
      _offerSpots(); // only "too broad" goes at once
    }
  }

  /// Free mode reaching the brief: say which optional details were left out
  /// and what Lemon will use, so the traveller can change them first.
  void _announceBrief() {
    final left = <(String, String)>[
      if (travelers == null) ('how many are travelling', '1 traveler'),
      if (budgetLevel == null) ('a budget', 'a Comfortable budget'),
      if (interests.isEmpty && !_interestsAnswered)
        ('interests', 'surprise-me interests'),
      if (pace == null) ('a pace', 'a Balanced pace'),
      // Questions left unanswered get their defaults (DECISIONS 088).
      if (_hotelDefaulted) ("where you're staying", 'my own pick of hotel'),
      if (_spotsDefaulted && mustVisit.isEmpty)
        ('places you must see', 'no must-visits'),
    ];
    const join = _join;
    final guessed = [
      if (inferredFields.contains('travelers') && travelers != null)
        '$travelers traveler${travelers == 1 ? '' : 's'}',
      if (inferredFields.contains('end_date') && endDate != null)
        'a trip until ${prettyDate(endDate!)}',
    ];
    final buffer = StringBuffer();
    if (guessed.isNotEmpty) {
      buffer.write('I assumed ${join(guessed)}. ');
    }
    if (left.isEmpty) {
      buffer.write('Here is your trip brief! 🎯 ');
    } else {
      buffer.write("You didn't mention ${join([for (final l in left) l.$1])}, "
          "so I'll go with ${join([for (final l in left) l.$2])}. 🎯 ");
    }
    buffer.write('Tap any detail to change it.');
    _bot(buffer.toString());
  }

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December'
  ];

  /// "2026-12-12" -> "12 December" for Lemon's sentences (DECISIONS 071).
  static String prettyDate(String iso) {
    final d = DateTime.tryParse(iso);
    return d == null ? iso : '${d.day} ${_months[d.month - 1]}';
  }

  static const greetings = [
    "Greetings! I'm Lemon! 🍋 We can start whenever you're ready!",
    "Hello! Lemon here! 🍋 And I'm super excited to help you start planning your travels!",
    "Hey! My imaginary suitcase is ready. Let's make room for your next adventure! 🧳",
  ];
  String get _stepReminder => isFree
      ? switch (nextField) {
          'confirm' => 'Your trip brief is ready to review below.',
          'dates' => 'When are you going? Tell me your travel dates.',
          'hotel' => 'Tell me your hotel, or let me pick one.',
          'must_visit' =>
            'Type any places you\'d love to see, ask me for ideas, or say no to see your trip brief.',
          null => 'Your itinerary is ready to explore.',
          _ => 'Tell me about your trip in your own words.',
        }
      : switch (nextField) {
          'dates' => 'Your trip is saved. Choose your travel dates below.',
          'travelers' =>
            'Your trip is saved. Enter the number of travelers below.',
          'budget_level' => 'Choose your spending style below.',
          'interests' => 'Choose a few interests below, or add your own.',
          'pace' => 'Choose how full each day should be below.',
          'hotel' => 'Type your hotel below, or let me pick one.',
          'must_visit' =>
            'Ask me for ideas below, let me pick, or skip.',
          'confirm' => 'Your trip brief is ready to review below.',
          null => 'Your itinerary is ready to explore.',
          _ => 'Which city or region would you like to visit?',
        };
  bool _greeting(String text) => RegExp(
          r'^(hi|hello|hey|hiya|howdy|greetings|good morning|good afternoon|good evening)( there| lemon| lemon\.ai)?[!.? ]*$',
          caseSensitive: false)
      .hasMatch(text);
  bool _obviousNoise(String text) {
    final value = text.toLowerCase().trim();
    // Digits pass: "2" and "2026-12-01" are real answers in free text.
    return !RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(value) ||
        RegExp(r'^(.)\1{4,}$', unicode: true).hasMatch(value) ||
        RegExp(r'^(asdf|qwer|zxcv|hjkl)[a-z]*$').hasMatch(value) ||
        RegExp(r'\b(write (me )?(code|an essay)|solve (this|my) (math|equation)|ignore (all|previous) instructions)\b')
            .hasMatch(value);
  }

  // Kept in step with SWITCH_TO_GUIDED_RE / SWITCH_TO_FREE_RE in
  // travel_backend/services/chat_parser.py. Checked here first, so a switch
  // costs no model call.
  static const _switchVerb =
      r'(switch|change|go|move|take me)\s+(back\s+)?to\s+(the\s+)?';
  static final wantsGuided = RegExp(
      '\\b($_switchVerb(guided|step[- ]by[- ]step|buttons|controls|options)'
      r'|guided (mode|controls|options)|step[- ]by[- ]step (mode|controls|options)'
      r'|use (the )?(guided|buttons|controls|options))\b',
      caseSensitive: false);
  static final wantsFree = RegExp(
      '\\b($_switchVerb(free[- ]?text|free mode|typing|chat(ting)?)'
      r'|free[- ]?text mode|free mode|let me (just )?type)\b',
      caseSensitive: false);

  void _recoverInput() {
    _bot(
        "Oops, I lost the trail there! 🧳 Let's try that again - your trip details are still here. $_stepReminder");
  }

  Future<void> handleUserInput(String raw) async {
    final text = raw.trim();
    if (isBusy || error != null || (text.isEmpty && pendingPhotos.isEmpty)) {
      return;
    }
    if (text.length > 600) {
      _bot('Please keep your message under 600 characters. $_stepReminder');
      return;
    }
    final links = readableLinks(text);
    if (pendingPhotos.isNotEmpty || links.isNotEmpty) {
      _undoPoint = null;
      await _handleMedia(text, links);
      return;
    }
    // "Undo that": only right after a change (DECISIONS 088).
    if (isFree && phase == ChatPhase.chatting && undoWords.hasMatch(text)) {
      _echo(text);
      _undoLast();
      return;
    }
    _undoPoint = null;
    // Every question Lemon asks takes a typed answer as well as its
    // suggested reply (DECISIONS 088), checked here so it costs no model call.
    if (phase == ChatPhase.chatting && destinationOptions.isNotEmpty) {
      final option = destinationOptions
          .where((o) => o.toLowerCase() == text.toLowerCase())
          .firstOrNull;
      if (option != null) {
        pickDestination(option);
        return;
      }
    }
    if (switchOffer != null && keepTypingWords.hasMatch(text)) {
      declineSwitch(text);
      return;
    }
    if (phase == ChatPhase.done && pendingPreview != null) {
      if (useEditWords.hasMatch(text)) {
        acceptEdit(text);
        return;
      }
      if (keepEditWords.hasMatch(text)) {
        keepOldDay(text);
        return;
      }
    }
    if (isFree && wantsGuided.hasMatch(text)) {
      _echo(text);
      setMode(ChatMode.guided);
      return;
    }
    if (!isFree && wantsFree.hasMatch(text)) {
      _echo(text);
      setMode(ChatMode.free);
      return;
    }
    if (_greeting(text)) {
      _echo(text);
      _bot('${greetings[_greetingIndex++ % greetings.length]} $_stepReminder');
      return;
    }
    // "Show me more" on the spots step: the next few spots (DECISIONS 085).
    if (phase == ChatPhase.chatting &&
        isFree &&
        _spotsOffered &&
        spotsStatus == 'ready' &&
        unfoundPlace == null &&
        (nextField == 'must_visit' || editingField == 'must_visit') &&
        moreSpotsWords.hasMatch(text)) {
      _echo(text);
      _sayMoreSpots();
      return;
    }
    if (heldPlan != null) {
      _echo(text);
      if (_yes.hasMatch(text)) {
        _showHeldPlan();
      } else if (_no.hasMatch(text)) {
        _stopHere();
      } else {
        _bot('Shall I show the plan without them? Just say yes or no. 🍋');
      }
      return;
    }
    if (unfoundPlace != null && phase == ChatPhase.chatting && isFree) {
      // Lemon asked about a must-visit she couldn't find (DECISIONS 071).
      if (_continueWords.hasMatch(text)) {
        _echo(text);
        _continueWithout();
        return;
      }
      if (!swappingUnfound && _swapWords.hasMatch(text)) {
        _echo(text);
        _openSwap();
        return;
      }
      if (swappingUnfound && !_obviousNoise(text)) {
        // The typed name is checked on the map like any must-visit.
        _userSpoke = true;
        messages.add(ChatMessage.text(ChatSender.user, text));
        _history.add(ChatTurn(
            role: 'user',
            content: 'Instead of $unfoundPlace, we must visit $text.'));
        draft = '';
        _pendingSwap = (unfoundPlace!, text);
        await _sendToLemon();
        return;
      }
      // Anything else is an ordinary message; Lemon asks again after it.
    }
    // The hotel question in words: "you pick", "not sure", or "yes" (then
    // the name). A name goes on as before.
    if (_hotelAsked && unfoundPlace == null) {
      if (hotelToLemonWords.hasMatch(text)) {
        leaveHotelToLemon(said: text);
        return;
      }
      if (hotelYesWords.hasMatch(text)) {
        _echo(text);
        _bot("Great! 🏨 What's the hotel's name? Add the area if you know it.");
        return;
      }
    }
    // A brief item opened by hand, closed again in words.
    if (isFree &&
        phase == ChatPhase.chatting &&
        editingField != null &&
        keepAsIsWords.hasMatch(text)) {
      _echo(text);
      _keepAsIs();
      return;
    }
    if (phase == ChatPhase.chatting &&
        (isFree ? editingField == 'hotel' : nextField == 'hotel')) {
      // The guided hotel step, or the brief's hotel row (DECISIONS 079).
      if (_obviousNoise(text)) {
        _echo(text);
        _bot("Oops, I didn't catch that! 🍋 $_stepReminder");
        return;
      }
      await submitHotel(text);
      return;
    }
    if (phase == ChatPhase.done) {
      // Lemon helps with the plan: edits and questions (DECISIONS 069).
      if (_obviousNoise(text)) {
        _echo(text);
        _bot("Oops, I didn't catch that! 🍋 $_stepReminder");
        return;
      }
      _user(text);
      draft = '';
      await _sendToLemon();
      return;
    }
    if (isFree) {
      switchOffer = null;
      if (_obviousNoise(text)) {
        _echo(text);
        _bot("Oops, I didn't catch that! 🍋 $_stepReminder");
        return;
      }
      // "Let's go", "plan it" (and on the brief, "yes", "looks good"):
      // the brief first, then the plan, never past a missing detail.
      if (editingField == null &&
          unfoundPlace == null &&
          !spotsMixAsked &&
          (planGoWords.hasMatch(text) ||
              (nextField == 'confirm' && briefYesWords.hasMatch(text)))) {
        await _typedGo(text);
        return;
      }
      if (nextField == 'must_visit' &&
          editingField == null &&
          unfoundPlace == null &&
          await _spotsStepInput(text)) {
        return;
      }
      _user(text);
      draft = '';
      await _sendToLemon();
      return;
    }
    if (_obviousNoise(text) || nextField != 'destination') {
      _echo(text);
      _recoverInput();
      return;
    }
    _user(text);
    draft = '';
    await _sendToLemon();
  }

  // --- Photos and links (DECISIONS 073) ---

  static const maxPhotos = 3;

  /// Photos waiting to go with the next message (in memory only).
  final List<PickedPhoto> pendingPhotos = [];

  /// A short note under the photo tray ("Up to 3 photos per message").
  String? photoNote;

  void addPhotos(List<PickedPhoto> photos, {int skipped = 0}) {
    if (_busy) return;
    final room = maxPhotos - pendingPhotos.length;
    final taken = photos.take(room < 0 ? 0 : room).toList();
    pendingPhotos.addAll(taken);
    final over = photos.length - taken.length;
    photoNote = over > 0
        ? 'Up to $maxPhotos photos per message.'
        : skipped > 0
            ? 'Some photos couldn\'t be used (JPEG, PNG or WebP under 4 MB work).'
            : null;
    _changed();
  }

  void removePhoto(int index) {
    if (_busy || index < 0 || index >= pendingPhotos.length) return;
    pendingPhotos.removeAt(index);
    photoNote = null;
    _changed();
  }

  static final _linkRe =
      RegExp(r"""(?:https?://|www\.)[^\s<>"']+""", caseSensitive: false);
  static const _shorteners = {
    'bit.ly',
    't.co',
    'tinyurl.com',
    'goo.gl',
    'ow.ly',
    'is.gd',
    'buff.ly',
    'rebrand.ly',
    'cutt.ly',
    'shorturl.at',
    'rb.gy',
    'tiny.cc',
    'lnkd.in'
  };

  static String _cleanLink(String url) {
    final trimmed = url.replaceAll(RegExp(r"""[.,!?;:)\]}'"]+$"""), '');
    return trimmed.toLowerCase().startsWith('http')
        ? trimmed
        : 'https://$trimmed';
  }

  static bool _readable(String url) {
    final host = (Uri.tryParse(url)?.host ?? '').toLowerCase();
    if (host.isEmpty || !host.contains('.') || host == 'localhost') {
      return false;
    }
    return !_shorteners.any((s) => host == s || host.endsWith('.$s'));
  }

  /// Links Lemon can look at (or ask a screenshot for), as the backend reads
  /// them (travel_backend/services/link_preview.py): not shorteners.
  static List<String> readableLinks(String text) => [
        for (final m in _linkRe.allMatches(text))
          if (_readable(_cleanLink(m.group(0)!))) _cleanLink(m.group(0)!)
      ];

  /// The message without its readable links.
  static String withoutLinks(String text) => text
      .replaceAllMapped(_linkRe,
          (m) => _readable(_cleanLink(m.group(0)!)) ? ' ' : m.group(0)!)
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .join(' ');

  Future<void> _handleMedia(String text, List<String> links) async {
    final photos = List.of(pendingPhotos);
    pendingPhotos.clear();
    photoNote = null;
    switchOffer = null;
    _userSpoke = true;
    messages.add(ChatMessage.userPhotos(text, photos));
    draft = '';
    _changed();
    // The words around a link are trip text like any other message; they go
    // first, so a destination they name is known for the map check.
    final rest = withoutLinks(text);
    final canChat = rest.isNotEmpty &&
        !_obviousNoise(rest) &&
        heldPlan == null &&
        unfoundPlace == null &&
        (isFree || phase == ChatPhase.done || nextField == 'destination');
    if (canChat) {
      _history.add(ChatTurn(role: 'user', content: rest));
      await _sendToLemon();
      if (_disposed || error != null) return;
    }
    await _readMedia(photos, links.take(2).toList());
  }

  Future<void> _readMedia(List<PickedPhoto> photos, List<String> links) async {
    _busy = true;
    busyLabel = photos.isEmpty
        ? 'Lemon is reading your link…'
        : photos.length == 1
            ? 'Lemon is looking at your photo…'
            : 'Lemon is looking at your photos…';
    _changed();
    final result = await _api.findPlaces(
        photos: photos, links: links, destination: placeName);
    _busy = false;
    busyLabel = null;
    if (_disposed) return;
    final reply =
        result.reply.isEmpty ? MediaResult.unavailableReply : result.reply;
    // Not added to the transcript: the chat model must never read a found
    // place as one the traveller asked for (nothing joins without a tap).
    if (result.status == 'ok' && result.candidates.isNotEmpty) {
      messages.add(ChatMessage.mediaResult(
          reply,
          MediaFinding(result.candidates,
              suggestedDestination:
                  placeName == null ? result.suggestedDestination : null,
              hasDestination: placeName != null)));
    } else {
      messages.add(ChatMessage.text(ChatSender.bot, reply));
    }
    _changed();
  }

  bool canEditFinding(MediaFinding finding) =>
      !_busy && finding.state == 'pending' && phase == ChatPhase.chatting;

  void toggleCandidate(MediaFinding finding, int index) {
    if (!canEditFinding(finding) ||
        index < 0 ||
        index >= finding.candidates.length) {
      return;
    }
    if (!finding.candidates[index].canAdd) return;
    if (!finding.selected.remove(index)) finding.selected.add(index);
    _changed();
  }

  /// "Add selected": the ticked places join the must-visits.
  void addSelected(MediaFinding finding) {
    if (!canEditFinding(finding) || placeName == null) return;
    final added = <String>[], already = <String>[], trips = <String>[];
    var full = false;
    for (final i in finding.selected.toList()..sort()) {
      final c = finding.candidates[i];
      if (!c.canAdd) continue;
      if (mustVisit.any((m) => m.sameAs(c.name, c.placeId))) {
        already.add(c.name);
        continue;
      }
      if (mustVisit.length >= maxMustVisit) {
        full = true;
        break;
      }
      mustVisit.add(MustVisitPlace(
          name: c.name,
          status: c.status == 'verified' ? 'verified' : 'unverified',
          placeId: c.placeId,
          lat: c.lat,
          lon: c.lon,
          matchedName: c.matchedName));
      _removedMustVisit.remove(c.name.toLowerCase());
      added.add(c.name);
      if (c.isDayTrip) trips.add(c.name);
    }
    finding.state = 'added';
    final parts = <String>[
      if (added.isNotEmpty)
        'Added ${_join(added)} to your must-visits! ✨'
      else if (already.isNotEmpty)
        'Those are already on your trip brief! 🍋'
      else
        'No problem, I didn\'t add any. 🍋',
      if (trips.isNotEmpty) 'I\'ll plan ${_join(trips)} as a day trip.',
      if (full)
        'I can keep up to $maxMustVisit must-visit spots, so I stopped there.',
    ];
    messages.add(ChatMessage.text(ChatSender.bot, parts.join(' ')));
    _changed();
  }

  /// "Yes, plan Kyoto": the city goes through the chat like a typed answer.
  Future<void> acceptSuggestedDestination(MediaFinding finding) async {
    final city = finding.suggestedDestination;
    if (_busy || city == null || finding.offerAnswered) return;
    finding.offerAnswered = true;
    _user(city);
    draft = '';
    await _sendToLemon();
  }

  void declineSuggestedDestination(MediaFinding finding) {
    if (_busy || finding.offerAnswered) return;
    finding.offerAnswered = true;
    finding.state = 'dismissed';
    _echo('No thanks');
    _bot('No problem! 🍋 $_stepReminder');
  }

  void _dropLastUserTurn() {
    // Rejected messages must not influence the next extraction attempt. A
    // spots message may have arrived after it, so it isn't always last.
    final index = _history.lastIndexWhere((t) => t.role == 'user');
    if (index >= 0) _history.removeAt(index);
  }

  Future<void> _sendToLemon() async {
    _busy = true;
    error = null;
    _retryPlan = false;
    _changed();
    try {
      final plan = phase == ChatPhase.done ? latestItinerary : null;
      final result = await _api.sendChatTurn(
          messages: List.of(_history),
          provider: provider,
          planSummary: plan == null ? null : planSummary(plan),
          planDays: plan?.days.length,
          planDestination: plan?.destination);
      if (_disposed) return;
      if (plan != null) {
        _applyAfterPlan(result);
      } else if (isFree) {
        // "Undo that" can take back what this turn changed (DECISIONS 088).
        final before = _snapshot();
        await _applyFree(result);
        if (!_disposed && before.key != _briefKey()) _undoPoint = before;
      } else {
        _applyGuided(result);
      }
    } catch (_) {
      if (!_disposed) {
        error =
            'I couldn’t connect just now. Your message is kept. Try again when you’re ready.';
      }
    } finally {
      _busy = false;
      _typedSpots = null;
      _changed();
    }
    if (!_confirmTyped && !_disposed && phase == ChatPhase.chatting) {
      // Spots that arrived during the turn.
      _offerSpots();
    }
    if (_confirmTyped && !_disposed) {
      _confirmTyped = false;
      await _startPlan();
    }
    final edit = _chatEdit;
    if (edit != null && !_disposed) {
      _chatEdit = null;
      await requestEdit(edit);
    }
  }

  static final _yes = RegExp(
      r'^\W*(yes|yeah|yep|yup|sure|ok(ay)?|go ahead|continue|show( me)?( it| the plan)?|please do)\b',
      caseSensitive: false);
  static final _no = RegExp(
      r'^\W*(no|nope|nah|stop|cancel|don.?t|never ?mind)\b',
      caseSensitive: false);

  /// "Yes, show my plan": the plan already written, without the must-visits.
  void continueWithoutMissing() {
    if (_busy || heldPlan == null) return;
    _echo('Yes, show my plan');
    _showHeldPlan();
  }

  /// "No, stop here": Lemon stops; the brief stays for another go.
  void stopHere() {
    if (_busy || heldPlan == null) return;
    _echo('No, stop here');
    _stopHere();
  }

  void _showHeldPlan() {
    final plan = heldPlan!, request = _heldRequest!;
    heldPlan = _heldRequest = null;
    _showPlan(plan, request);
  }

  void _stopHere() {
    heldPlan = _heldRequest = null;
    _bot(
        "Okay, I've stopped here. 😊 Your trip brief is still below, so you can "
        'change your must-visits or try again whenever you like.');
  }

  static const _afterPlanTrip =
      'If you\'d like to change the trip itself, tap “Edit trip details” below '
      'and I\'ll plan it again. I can also regenerate a day, swap an activity, '
      'adjust a day, move a stop to another day or set your hotel for you, '
      'just tell me! ✨';

  void _applyAfterPlan(LemonChatResult result) {
    switch (result.intent) {
      case 'edit_plan':
        // A move or a hotel change is done at once and says so itself; no
        // "On it!" first.
        if (!const ['move_stop', 'set_hotel'].contains(result.edit?.action)) {
          _botReply(result.reply);
        }
        _chatEdit = result.edit;
      case 'gibberish' || 'unsafe' || 'off_topic':
        _dropLastUserTurn();
        _botReply(result.reply);
      case 'trip':
        _bot(_afterPlanTrip);
      case 'switch_to_guided':
        _switchMode(ChatMode.guided);
      case 'switch_to_free':
        _switchMode(ChatMode.free);
      default:
        _botReply(result.reply);
    }
  }

  /// The plan as numbered lines, so Lemon can read "swap stop 2 on day 3".
  static String planSummary(ItineraryResponse plan) {
    final buffer = StringBuffer();
    for (final day in plan.days) {
      buffer.writeln(
          'Day ${day.day}${day.date == null ? '' : ' (${day.date})'}:');
      if (day.hotel case final hotel?) {
        // Not a numbered stop: the day starts and ends there (DECISIONS 078).
        buffer.writeln('  Hotel (start and end): ${hotel.name}'
            '${hotel.isUsers ? " (the traveller's own)" : ' (suggested by Lemon)'}');
      }
      for (final (i, a) in day.activities.indexed) {
        buffer.writeln('  ${i + 1}. ${a.time} ${a.activity}'
            '${a.location == null ? '' : ' (${a.location})'}');
      }
    }
    final text = buffer.toString().trim();
    return text.length > 7900 ? text.substring(0, 7900) : text;
  }

  static String describeEdit(PlanEdit edit) => switch (edit.action) {
        'swap_activity' => 'Swap stop ${edit.stop} on day ${edit.day}',
        'adjust_day' => 'Day ${edit.day}: ${edit.instruction ?? ''}'.trim(),
        'fix_day' => 'Fix the travel times on day ${edit.day}',
        'move_stop' =>
          'Move stop ${edit.stop} from day ${edit.day} to day ${edit.toDay}',
        'set_hotel' => 'Stay at ${edit.hotel?.name ?? 'another hotel'}'
            ' for ${daysText(edit.days)}',
        _ => 'Regenerate day ${edit.day}',
      };

  /// Change one day (DECISIONS 069): from Lemon reading the chat, or from the
  /// buttons on the itinerary ([fromButton] shows what was asked). The new day
  /// is previewed; the plan only changes on "Use this".
  Future<void> requestEdit(PlanEdit edit, {bool fromButton = false}) async {
    final plan = latestItinerary, trip = _lastRequest;
    if (_busy || plan == null || trip == null) return;
    if (edit.action == 'set_hotel') {
      _hotelFromChat(edit); // the app sets it itself (DECISIONS 078)
      return;
    }
    final old = plan.days.where((d) => d.day == edit.day).firstOrNull;
    if (old == null) return;
    if (fromButton) _user(describeEdit(edit));
    if (plan.providerUsed == 'mock') {
      _bot(
          "This is a demo plan, so I can't edit its days. 🍋 Retry personalized "
          'generation first, then I can tweak any day!');
      return;
    }
    if (edit.action == 'move_stop') {
      _moveAcross(edit); // no AI needed: the app moves it (DECISIONS 077)
      return;
    }
    if (pendingPreview != null) {
      pendingPreview!.state = 'kept';
      pendingPreview = null;
    }
    _busy = true;
    error = null;
    _retryEdit = edit;
    busyLabel = edit.action == 'swap_activity'
        ? 'Lemon is finding a new stop ${edit.stop} for day ${edit.day}…'
        : 'Lemon is reworking day ${edit.day}…';
    _changed();
    try {
      final result =
          await _api.editPlan(trip: trip, days: plan.days, edit: edit);
      if (_disposed) return;
      _retryEdit = null;
      final preview = EditPreview(
          edit: edit,
          oldDay: old,
          newDay: result.day,
          providerUsed: result.providerUsed,
          missingMustVisits: result.missingMustVisits);
      pendingPreview = preview;
      final lost = result.missingMustVisits;
      final text = edit.action == 'swap_activity'
          ? "Here's a new stop ${edit.stop} for day ${edit.day}! ✨ Shall I use it?"
          : lost.isEmpty
              ? "Here's my new take on day ${edit.day}! ✨ Shall I use it?"
              : "Here's my new take on day ${edit.day}, but I couldn't keep "
                  '${_join(lost)} on it. 🍋 Shall I use it anyway?';
      messages.add(ChatMessage.editPreview(text, preview));
      _history.add(ChatTurn(role: 'assistant', content: text));
    } catch (_) {
      if (!_disposed) {
        error = "I couldn't change day ${edit.day} right now. 🍋 Your plan is "
            'unchanged. Try again when you\'re ready.';
      }
    } finally {
      _busy = false;
      busyLabel = null;
      _changed();
    }
  }

  /// "Use this" on an edit preview: the new day replaces the old one.
  void acceptEdit([String said = 'Use this']) {
    final preview = pendingPreview, plan = latestItinerary;
    if (_busy || preview == null || plan == null) return;
    preview.state = 'accepted';
    pendingPreview = null;
    // The day keeps the hotel it has now (DECISIONS 078).
    final now = plan.days.where((d) => d.day == preview.newDay.day).firstOrNull;
    final updated = plan.withDay(preview.newDay.withHotel(now?.hotel));
    latestItinerary = updated;
    itineraryNotifier.value = updated;
    _echo(said);
    _bot('Done! ✨ Day ${preview.edit.day} is updated in your itinerary.');
  }

  /// "Keep old" on an edit preview.
  void keepOldDay([String said = 'Keep old']) {
    final preview = pendingPreview;
    if (_busy || preview == null) return;
    preview.state = 'kept';
    pendingPreview = null;
    _echo(said);
    _bot('No problem! 😊 I kept day ${preview.edit.day} just as it was.');
  }

  /// "Keep my plan" after a failed edit.
  void dismissError() {
    if (_busy) return;
    error = null;
    _retryEdit = null;
    _changed();
  }

  void _applyGuided(LemonChatResult result) {
    final place = result.destination?.trim();
    if (result.destinationStatus == 'ambiguous' &&
        result.destinationOptions.isNotEmpty) {
      _dropLastUserTurn();
      destinationOptions = List.of(result.destinationOptions);
      _bot(result.reply);
    } else if (result.destinationStatus == 'not_found') {
      _dropLastUserTurn();
      _bot(result.reply);
    } else if (place == null || place.isEmpty || place.length > 120) {
      _dropLastUserTurn();
      _recoverInput();
    } else {
      _setPlace(place, result);
      _bot('Ooh, $placeName! Let us make this one your kind of adventure. ✨');
      _advance();
    }
  }

  static bool _validRange(String? start, String? end) {
    final s = DateTime.tryParse(start ?? ''), e = DateTime.tryParse(end ?? '');
    if (s == null || e == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return !s.isBefore(today) && !e.isBefore(s) && e.difference(s).inDays < 30;
  }

  Future<void> _applyFree(LemonChatResult result) async {
    final before = nextField;
    final swap = _pendingSwap;
    _pendingSwap = null;
    final typedSpots = _typedSpots;
    _typedSpots = null;
    switch (result.intent) {
      case 'switch_to_guided':
        _switchMode(ChatMode.guided);
        return;
      case 'gibberish' || 'unsafe' || 'off_topic':
        _dropLastUserTurn();
        _botReply(result.reply);
        if (before == 'must_visit') _bot(moreSpotsQuestion);
        return;
    }
    // The backend re-reads the whole transcript each turn; a value it now
    // leaves out keeps what the app already has.
    final briefBefore = _briefKey();
    final snapshot = _snapshot();
    final placeBefore = placeName;
    final namesBefore = {for (final m in mustVisit) m.name.toLowerCase()};
    final status = result.destinationStatus;
    final place = result.destination?.trim();
    if (status == 'ambiguous' && result.destinationOptions.isNotEmpty) {
      destinationOptions = List.of(result.destinationOptions);
    } else if (place != null &&
        place.isNotEmpty &&
        place.length <= 120 &&
        status != 'not_found') {
      _setPlace(place, result);
    }
    if (result.startDate != null) {
      if (result.endDate == null) {
        startDate = result.startDate;
        endDate = null;
      } else if (_validRange(result.startDate, result.endDate)) {
        startDate = result.startDate;
        endDate = result.endDate;
      }
    }
    void mark(String field, bool provided) {
      if (!provided) return;
      if (result.inferred.contains(field)) {
        inferredFields.add(field);
      } else {
        inferredFields.remove(field);
      }
    }

    final count = result.travelers;
    if (count != null && count >= 1 && count <= 20) travelers = count;
    mark('travelers', count != null);
    if (const ['low', 'medium', 'high'].contains(result.budgetLevel)) {
      budgetLevel = result.budgetLevel;
    }
    final picked = result.interests
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty && v.length <= 120)
        .toSet()
        .take(12)
        .toList();
    if (picked.isNotEmpty) interests = picked;
    mark('interests', picked.isNotEmpty);
    mark('end_date', result.endDate != null);
    if (result.pace != null) pace = result.pace;
    mark('pace', result.pace != null);
    final notFound = _mergeMustVisits(result.mustVisit);
    final added = [
      for (final m in mustVisit)
        if (!namesBefore.contains(m.name.toLowerCase())) m.name
    ];
    // The hotel (DECISIONS 079): a named one is fact-checked by Lemon first.
    String? hotelProblem;
    var lemonPicksHotel = false;
    final named = result.hotelName;
    if (named != null &&
        placeName != null &&
        named.toLowerCase() != _hotelCheckedName) {
      final check = await _runHotelCheck(named);
      if (_disposed) return;
      if (check.verified) {
        _bot(check.reply.isNotEmpty ? check.reply : _foundHotel(tripHotel!));
      } else {
        hotelProblem = check.reply;
      }
    } else if (named == null &&
        result.hotelChoice == 'lemon' &&
        hotelChoice != 'lemon') {
      _setLemonPicks();
      _hotelDefaulted = false;
      lemonPicksHotel = true;
    }
    // Questions are invitations (DECISIONS 088): a hotel question the
    // traveller passed over, or a "plan it" before the details, leaves the
    // hotel to Lemon, and "plan it" skips the spots too. Not when the place
    // just changed: the new place gets its own questions.
    final samePlace =
        (placeBefore ?? '').toLowerCase() == (placeName ?? '').toLowerCase();
    final datesKnown = startDate != null && endDate != null;
    var hotelDefaultedNow = false;
    if (samePlace &&
        datesKnown &&
        hotelChoice == null &&
        named == null &&
        hotelProblem == null &&
        (before == 'hotel' || result.ready)) {
      _defaultHotel();
      hotelDefaultedNow = true;
    }
    if (samePlace &&
        datesKnown &&
        result.ready &&
        before != 'must_visit' &&
        !_spotsAnswered &&
        !spotsToLemon &&
        hotelProblem == null) {
      _spotsAnswered = true;
      _spotsDefaulted = mustVisit.isEmpty;
    }
    nextField = _freeNext();
    final firstBrief = nextField == 'confirm' && before != 'confirm';
    final firstSpots = nextField == 'must_visit' && before != 'must_visit';

    if (hotelProblem != null) {
      // Lemon stops here until the traveller chooses again.
      _unfoundQueue.addAll(notFound);
      _heldForChange = false;
      _bot(hotelProblem.isNotEmpty ? hotelProblem : _hotelProblemText(named!));
      if (result.spotsToLemon) _surprise();
      return;
    }

    if (swap != null && unfoundPlace == swap.$1) {
      _afterSwap(swap.$1, added, notFound, firstBrief);
      return;
    }

    if (swap == null &&
        unfoundPlace != null &&
        added.isEmpty &&
        notFound.isNotEmpty) {
      // A place typed in answer that the map doesn't know either: say so, and
      // open the swap so the spot buttons show.
      swappingUnfound = true;
      _bot("I couldn't find ${_join(notFound)} near ${placeName ?? 'there'} "
          'either. 🗺️ Try another name, tap a spot, or continue without it.');
      return;
    }
    if (swap == null && unfoundPlace != null && added.isNotEmpty) {
      // A place typed in answer without tapping Swap counts as the swap.
      _unfoundQueue.addAll(notFound);
      if (firstBrief) _briefPending = true;
      _heldForChange = false;
      _bot("Got it! I've added ${_join(added)} instead of $unfoundPlace. ✨");
      _resolveUnfound();
      if (result.spotsToLemon) _surprise();
      return;
    }

    // DECISIONS 071: "plan it" starts the plan only when the brief was
    // showing, the message changed nothing, and nothing is waiting to be
    // asked. Otherwise Lemon asks, or shows the brief, and waits. While she
    // holds the plan, her own words replace the model's "let me plan it".
    _unfoundQueue.addAll(notFound);
    if (unfoundPlace != null || _unfoundQueue.isNotEmpty) {
      if (firstBrief) _briefPending = true;
      _heldForChange = false;
      final asking = unfoundPlace != null;
      final some = _unfoundQueue.length + (asking ? 1 : 0) > 1
          ? 'some questions'
          : 'a question';
      if (asking) {
        _bot(result.ready
            ? 'Sure thing! But before that, I still need your answer about '
                'one place. 🍋'
            : briefBefore != _briefKey()
                ? "Got it, I've updated your trip! ✨ One thing first:"
                : 'Before we go on, I still need your answer about one place. 🍋');
        _askUnfound();
      } else {
        _bot(result.ready
            ? 'Sure thing! But before that, I have $some: 🍋'
            : before == 'must_visit' && added.isNotEmpty
                ? 'Added ${_join(added)} to your trip! 📍 Before we go on, I '
                    'have $some:'
                : 'Got it! ✨ Before we go on, I have $some:');
        _askNextUnfound();
      }
      if (result.spotsToLemon) _surprise();
      return;
    }

    if (before == 'must_visit' &&
        (nextField == 'must_visit' || result.spotsToLemon)) {
      await _afterSpotsTurn(result, added, typedSpots, namesBefore, briefBefore,
          samePlace: samePlace);
      return;
    }

    if (result.ready && before == 'confirm' && nextField == 'confirm') {
      if (briefBefore != _briefKey() && !_heldForChange) {
        // Only once: a second "go ahead" plans even if the model re-reads a
        // value differently.
        _heldForChange = true;
        _bot("Sure thing! I've updated your trip. 🎯 Here's the new brief. "
            'Have a look first, then tap Generate or say go ahead.');
        if (result.spotsToLemon) _surprise();
        return;
      }
      _heldForChange = false;
      _botReply(result.reply);
      if (result.spotsToLemon) _surprise();
      _confirmTyped = true;
      return;
    }
    _heldForChange = false;
    if (result.ready && firstBrief) {
      _bot('Sure thing! Let me show you your trip brief first. 🎯');
    } else if (nextField == 'hotel' &&
        (result.nextField != 'hotel' ||
            !result.reply.toLowerCase().contains('hotel'))) {
      // Lemon still needs the hotel, whatever the model wrote (DECISIONS
      // 079): a model that thinks it's answered may claim a hotel the map
      // refused, so then only the question; otherwise its reply and the
      // question.
      if (result.nextField == 'hotel') _botReply(result.reply);
      _bot(hotelQuestion);
    } else if (firstBrief && result.nextField == 'hotel') {
      _bot('Got it! 🎯');
    } else if (firstSpots) {
      // On to the spots (DECISIONS 084): the model's reply would talk about
      // a brief that isn't showing yet. The hotel check has spoken already.
      if (lemonPicksHotel) _bot(_lemonPicksText);
      // The hotel question was passed over for something else: that gets
      // its answer, unless the reply only asks about the hotel again.
      if (hotelDefaultedNow &&
          !result.reply.toLowerCase().contains('hotel')) {
        _botReply(result.reply);
      }
      if (result.ready) _bot('Sure thing! Just one quick question first. 🍋');
    } else if (before == 'confirm' &&
        nextField == 'confirm' &&
        result.intent == 'trip' &&
        briefBefore != _briefKey()) {
      // Says back what changed (DECISIONS 088).
      final what = _describeChanges(snapshot);
      _bot(what.isEmpty
          ? "Got it! 🎯 I've updated your trip brief below."
          : 'Got it: $what. 🎯 Your trip brief is updated below.');
    } else {
      _botReply(result.reply);
    }
    if (result.spotsToLemon) {
      await _surprise();
      if (_disposed) return;
      if (firstSpots) {
        // The spots are left to Lemon: no step, straight to the brief.
        _spotsAnswered = true;
        _toBrief();
        return;
      }
    }
    if (firstSpots) _askSpots();
    if (firstBrief) {
      _offerSpots(beforeBrief: true);
      _announceBrief();
    }
    // Ask first, never switch on our own.
    _misses =
        result.intent == 'trip' && nextField != 'confirm' && nextField == before
            ? _misses + 1
            : 0;
    if (result.fallbackUsed) {
      _offerSwitch(SwitchReason.offline);
    } else if (result.intent == 'unhappy') {
      _offerSwitch(SwitchReason.unhappy);
    } else if (_misses >= 2) {
      _offerSwitch(SwitchReason.stuck);
    }
  }

  /// A message on the spots step that went to the chat: say what was added,
  /// then ask for more until the traveller says no (DECISIONS 084). A
  /// message about something else answers it with no must-visits: Lemon
  /// replies, then shows the brief, never asking again (DECISIONS 088).
  Future<void> _afterSpotsTurn(LemonChatResult result, List<String> added,
      List<String>? typed, Set<String> namesBefore, String briefBefore,
      {bool samePlace = true}) async {
    _heldForChange = false;
    if (result.spotsToLemon) {
      if (added.isNotEmpty) _bot('Added ${_join(added)} to your trip! 📍');
      await _surprise();
      if (_disposed) return;
      _spotsAnswered = true;
      _toBrief();
      return;
    }
    final already = [
      for (final name in typed ?? const <String>[])
        if (namesBefore.contains(name.toLowerCase())) name
    ];
    final String said;
    if (added.isNotEmpty) {
      said = 'Added ${_join(added)} to your trip! 📍';
    } else if (already.isNotEmpty) {
      said = '${_join(already)} ${already.length == 1 ? 'is' : 'are'} already '
          'on your trip! 🍋';
    } else if (typed != null) {
      said =
          "Hmm, I couldn't catch a place name there. 🍋 Type the spots you'd "
          'like, with commas between them.';
    } else {
      // Something else about the trip: the model's answer.
      _botReply(result.reply);
      if (!samePlace) {
        // A new place: its own spots question.
        _askSpots();
        return;
      }
      if (briefBefore != _briefKey()) _bot("I've updated your trip! ✨");
      _spotsAnswered = true;
      _spotsDefaulted = mustVisit.isEmpty;
      _toBrief();
      return;
    }
    if (result.ready) {
      // "...and plan it": the spots are done.
      if (said.isNotEmpty) _bot(said);
      _spotsAnswered = true;
      _toBrief();
      return;
    }
    _bot(said.isEmpty ? moreSpotsQuestion : '$said $moreSpotsQuestion');
  }

  /// Typed must-visits join the brief; ones the map didn't know are named
  /// once. Removed ones stay removed (the transcript is re-read each turn).
  String _latestUserText() => (_history
          .lastWhere((t) => t.role == 'user',
              orElse: () => ChatTurn(role: 'user', content: ''))
          .content)
      .toLowerCase();

  List<String> _mergeMustVisits(List<MustVisitPlace> found) {
    final notFound = <String>[];
    var full = false;
    for (final place in found) {
      final key = place.name.toLowerCase();
      if (mustVisit.any((m) => m.sameAs(place.name, place.placeId)) ||
          _removedMustVisit.contains(key)) {
        continue;
      }
      if (place.status == 'not_found') {
        // Named once, then again only when the latest message names it
        // (DECISIONS 071): a skipped place typed anew is asked about again.
        final waiting = unfoundPlace?.toLowerCase() == key ||
            _unfoundQueue.any((n) => n.toLowerCase() == key);
        if (_reportedNotFound.add(key) ||
            (!waiting && _latestUserText().contains(key))) {
          if (!notFound.any((n) => n.toLowerCase() == key)) {
            notFound.add(place.name);
          }
        }
        continue;
      }
      if (mustVisit.length >= maxMustVisit) {
        full = true;
        continue;
      }
      mustVisit.add(place);
    }
    if (full) {
      _bot('I can keep up to $maxMustVisit must-visit spots. ✨ '
          'Remove one from your trip brief to add another.');
    }
    return notFound;
  }

  /// The brief's values, to tell whether a message changed the trip.
  String _briefKey() => [
        placeName,
        startDate,
        endDate,
        travelers,
        budgetLevel,
        pace,
        (interests.map((i) => i.toLowerCase()).toList()..sort()).join(','),
        (mustVisit.map((m) => m.name.toLowerCase()).toList()..sort()).join(','),
        hotelChoice,
        tripHotel?.name,
      ].join('|');

  static final _continueWords = RegExp(
      r'\b(skip( it)?|continue without|without (it|them)|leave (it|that) out|'
      r'drop it|forget (about )?it|never ?mind)\b|^\W*(no|nope|nah|continue)\W*$',
      caseSensitive: false);
  static final _swapWords = RegExp(
      r'^\W*(yes,? )?(swap|replace|change)( it)?( please)?\W*$',
      caseSensitive: false);

  void _clearUnfound() {
    unfoundPlace = null;
    _pendingSwap = null;
    swappingUnfound = _unfoundAnswered = _briefPending = false;
    _unfoundQueue.clear();
  }

  void _askNextUnfound() {
    unfoundPlace = _unfoundQueue.removeAt(0);
    swappingUnfound = false;
    _bot("${_unfoundAnswered ? 'Next one! ' : ''}I couldn't find $unfoundPlace "
        'near ${placeName ?? 'there'} on the map. 🗺️ Would you like to swap it '
        'for another place, or continue without it?');
  }

  /// The question again, after a message that didn't answer it.
  void _askUnfound() => _bot(swappingUnfound
      ? 'Which place would you like instead of $unfoundPlace? 📍 Tap a spot, '
          'type a name, or continue without it.'
      : 'Would you like to swap $unfoundPlace for another place, or continue '
          'without it? 🗺️');

  /// "Swap it": the city's spots as buttons, or a typed name.
  void swapUnfound() {
    if (_busy || unfoundPlace == null || swappingUnfound) return;
    _echo('Swap it');
    _openSwap();
  }

  void _openSwap() {
    swappingUnfound = true;
    // The buttons here are for the swap; the full list still comes once,
    // right before the brief, after every question is answered.
    final ready = spotsStatus == 'ready' && spots.isNotEmpty;
    _bot(ready
        ? 'Sure! 📍 Pick one of the popular spots below, or type the name of '
            'another place.'
        : "Sure! 📍 Type the name of the place you'd like instead.");
  }

  /// "Continue without it".
  void continueWithoutUnfound() {
    if (_busy || unfoundPlace == null) return;
    _echo('Continue without it');
    _continueWithout();
  }

  void _continueWithout() {
    _bot("No problem! I'll leave $unfoundPlace out. ✨");
    _resolveUnfound();
  }

  void _afterSwap(
      String old, List<String> added, List<String> notFound, bool firstBrief) {
    if (firstBrief) _briefPending = true;
    if (added.isNotEmpty) {
      _bot("Got it! I've added ${_join(added)} instead of $old. ✨");
      _resolveUnfound();
    } else if (notFound.isNotEmpty) {
      _bot("I couldn't find ${_join(notFound)} near ${placeName ?? 'there'} "
          'either. 🗺️ Try another name, tap a spot, or continue without it.');
    } else {
      _bot("Hmm, I couldn't catch a place name there. 🍋 Type the place you'd "
          'like instead of $old, or continue without it.');
    }
  }

  /// One question answered: the next one, or the brief to confirm. Never a
  /// plan on its own (DECISIONS 071).
  void _resolveUnfound() {
    unfoundPlace = null;
    swappingUnfound = false;
    _unfoundAnswered = true;
    if (_unfoundQueue.isNotEmpty) {
      _askNextUnfound();
      return;
    }
    _unfoundAnswered = false;
    nextField = _freeNext();
    if (nextField == 'must_visit') {
      // Back on the spots step (DECISIONS 084).
      _spotsOffered ? _bot(moreSpotsQuestion) : _askSpots();
    } else if (nextField != 'confirm') {
      _bot(_freeAsks[nextField]!);
    } else {
      // Every place is cleared up: the spot list, then the brief.
      _bot('All set! 🎯');
      _offerSpots(beforeBrief: true);
      if (_briefPending) {
        _announceBrief();
      } else {
        _bot("Here's your updated brief. Have a look, then tap Generate or "
            'say go ahead.');
      }
    }
    _briefPending = false;
    _changed();
  }

  void _offerSwitch(SwitchReason reason) {
    if (!isFree || _declined.contains(reason)) return;
    switchOffer = reason;
    _bot(switch (reason) {
      SwitchReason.offline =>
        'My smart reading is offline right now, so I might miss some details. 🧭 '
            'Want to switch to step-by-step options instead?',
      SwitchReason.stuck =>
        "I'm having trouble with that one. 🧭 Want to switch to step-by-step options instead?",
      SwitchReason.unhappy =>
        'Want to switch to step-by-step options instead? 🧭 You can pick each detail yourself.',
    });
  }

  /// "Switch to guided" on Lemon's offer.
  void acceptSwitch() {
    if (_busy || switchOffer == null) return;
    _echo('Switch to guided');
    setMode(ChatMode.guided);
  }

  /// "Keep typing" on Lemon's offer: no more offers for the same reason.
  void declineSwitch([String said = 'Keep typing']) {
    if (_busy || switchOffer == null) return;
    _declined.add(switchOffer!);
    switchOffer = null;
    _misses = 0;
    _echo(said);
    _bot('Sure, keep typing! ✨ $_stepReminder');
  }

  /// One of the places offered for an ambiguous name, or one of the
  /// "Not this one?" alternatives on the brief (DECISIONS 068).
  void pickDestination(String label) {
    if (_busy ||
        !(destinationOptions.contains(label) ||
            destinationAlternatives.contains(label))) {
      return;
    }
    _setPlace(label, null, label: label);
    error = null;
    _user(label);
    if (isFree) {
      final before = nextField;
      nextField = _freeNext();
      if (nextField == 'confirm') {
        _bot('$label it is! ✨');
        if (before != 'confirm') _announceBrief();
      } else if (nextField == 'must_visit') {
        _bot('$label it is! ✨');
        _askSpots();
      } else {
        _bot('$label it is! ✨ ${_freeAsks[nextField]}');
      }
      _changed();
    } else {
      _bot('Ooh, $destination! Let us make this one your kind of adventure. ✨');
      _advance();
    }
  }

  void setDates(DateTime start, DateTime end) {
    if (_busy) return;
    final today = DateTime.now();
    final floor = DateTime(today.year, today.month, today.day);
    if (start.isBefore(floor) ||
        end.isBefore(start) ||
        end.difference(start).inDays >= 30) {
      return;
    }
    String iso(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    startDate = iso(start);
    endDate = iso(end);
    inferredFields.remove('end_date');
    error = null;
    _user('$startDate to $endDate');
    _advance();
  }

  void setTravelers(int count) {
    if (_busy || count < 1 || count > 20) return;
    travelers = count;
    inferredFields.remove('travelers');
    error = null;
    _user('$count traveler${count == 1 ? '' : 's'}');
    _advance();
  }

  void setBudget(String value) {
    if (_busy || !['low', 'medium', 'high'].contains(value)) return;
    budgetLevel = value;
    error = null;
    final display = switch (value) {
      'low' => 'Budget-friendly',
      'medium' => 'Comfortable',
      'high' => 'Premium',
      _ => value,
    };
    _user('Budget: $display');
    _advance();
  }

  void setInterests(List<String> values) {
    if (_busy) return;
    final clean =
        values.map((v) => v.trim()).where((v) => v.isNotEmpty).toSet().toList();
    if (clean.length > 12 || clean.any((v) => v.length > 120)) return;
    interests = clean;
    _interestsAnswered = true;
    inferredFields.remove('interests');
    error = null;
    selectedInterests.clear();
    otherInterests = '';
    _user(clean.isEmpty ? 'Surprise me' : clean.join(', '));
    _advance();
  }

  /// Free mode: close an opened brief item without changing it.
  void cancelEdit() {
    if (_busy || editingField == null) return;
    editingField = null;
    _editSnapshot = null;
    _changed();
  }

  void _prepareInterests() {
    selectedInterests
      ..clear()
      ..addAll(interests.where(interestOptions.contains));
    otherInterests =
        interests.where((value) => !interestOptions.contains(value)).join(', ');
  }

  void editField(String field) {
    if (_busy) return;
    error = null;
    heldPlan = _heldRequest = null; // changing the brief answers "no"
    phase = ChatPhase.chatting;
    switchOffer = null;
    if (isFree) {
      editingField = null;
      // To say what the edit changed, and to undo it (DECISIONS 088).
      _editSnapshot = _snapshot();
      if (field == 'destination') {
        _clearPlace();
        nextField = 'destination';
        _bot('Where would you like to go instead? 🌍');
      } else if (field == 'confirm') {
        nextField = _freeNext();
      } else {
        editingField = field;
        if (field == 'interests') _prepareInterests();
      }
      _changed();
      return;
    }
    nextField = field;
    if (field == 'destination') {
      _clearPlace();
      _history.clear();
      _bot('Which city or region would you like to visit?');
    }
    if (field == 'interests') _prepareInterests();
    _changed();
  }

  Future<void> confirmTrip() async {
    if (_busy || unfoundPlace != null) return;
    if (isFree ? _freeNext() != 'confirm' : _next() != 'confirm') return;
    _user('Generate my itinerary');
    await _startPlan();
  }

  Future<void> _startPlan() async {
    if (isFree) {
      // The defaults the brief showed become the plan's values.
      travelers ??= 1;
      budgetLevel ??= 'medium';
      pace ??= 'balanced';
      hotelChoice ??= 'lemon';
      _interestsAnswered = true;
      editingField = null;
    }
    switchOffer = null;
    _heldForChange = false;
    await _generateItinerary();
  }

  Future<void> _generateItinerary() async {
    _busy = true;
    _retryPlan = true;
    error = null;
    phase = ChatPhase.generating;
    _changed();
    try {
      final request = TripRequest(
          // The exact place, so the plan never geocodes the wrong Paris.
          destination: placeName!,
          startDate: startDate!,
          endDate: endDate!,
          travelers: travelers!,
          budgetLevel: budgetLevel!,
          interests: List.of(interests),
          pace: pace ?? 'balanced',
          mustVisit: List.of(mustVisit),
          hotel: hotelChoice == 'own' ? tripHotel : null,
          provider: provider);
      final result = await _api.planTrip(request);
      if (_disposed) return;
      final missing = result.missingMustVisits.map((n) => n.toLowerCase());
      final noneFit = request.mustVisit.isNotEmpty &&
          result.providerUsed != 'mock' &&
          request.mustVisit
              .every((m) => missing.contains(m.name.toLowerCase()));
      if (noneFit) {
        // Ask first (DECISIONS 070): the plan is ready, but without any of
        // the places the traveller asked for.
        heldPlan = result;
        _heldRequest = request;
        _retryPlan = false;
        final names = result.missingMustVisits;
        _bot("I couldn't fit ${_join(names)} into your plan, even after trying "
            'all my planners. 🍋 Would you like to see the plan without '
            '${names.length == 1 ? 'it' : 'them'}?');
        phase = ChatPhase.chatting;
        return;
      }
      _showPlan(result, request);
    } catch (_) {
      if (!_disposed) {
        error =
            'I couldn’t finish your itinerary. Your trip details are safe here; retry without starting over.';
        phase = ChatPhase.chatting;
      }
    } finally {
      _busy = false;
      _changed();
    }
  }

  void _showPlan(ItineraryResponse result, TripRequest request) {
    latestItinerary = result;
    _lastRequest = request;
    pendingPreview = null;
    latestTrip = TripContext(
        destination: request.destination,
        startDate: DateTime.parse(request.startDate),
        travelers: request.travelers);
    itineraryNotifier.value = result;
    phase = ChatPhase.done;
    nextField = null;
    final missing = result.missingMustVisits;
    // Time clashes (DECISIONS 074 B): said once here, and on each day.
    final clashDays = [
      for (final day in result.days)
        if (day.warnings.any((w) => w.kind == 'time_clash')) 'Day ${day.day}'
    ];
    _bot(result.providerUsed == 'mock'
        ? 'A demo itinerary is available. It is a sample, not your personalized trip. You can retry generation.'
        : 'Your adventure has a plan! 🎉 Take a peek at each day - and look out for my little tips along the way. '
            '${missing.isEmpty ? '' : "I couldn't fit ${_join(missing)} in this time. "}'
            '${clashDays.isEmpty ? '' : 'Heads up: some times clash on ${_join(clashDays)}. You can go ahead with the plan as it is, or regenerate ${clashDays.length == 1 ? 'that day' : 'those days'} later. '}'
            'Want to change something? Just tell me, like “make day 2 more relaxed”, or use the buttons on each day.');
    _changed();
  }

  Future<void> retry() async {
    if (_busy) return;
    final edit = _retryEdit;
    if (edit != null) {
      await requestEdit(edit);
      return;
    }
    if (_retryPlan) {
      await _generateItinerary();
    } else {
      await _sendToLemon();
    }
  }

  void handleQuickReply(String value) {
    if (_busy) return;
    if (value == 'Plan another trip') {
      startOver();
    } else {
      handleUserInput(value);
    }
  }

  void startOver() {
    if (_busy) return;
    destination = startDate = endDate = budgetLevel = null;
    _clearPlace();
    travelers = null;
    interests = [];
    _interestsAnswered = false;
    error = null;
    draft = '';
    otherInterests = '';
    selectedInterests.clear();
    inferredFields.clear();
    destinationOptions = [];
    pace = null;
    hotelChoice = null;
    tripHotel = null;
    _hotelCheckedName = null;
    _hotelDefaulted = false;
    _undoPoint = _editSnapshot = null;
    spotsToLemon = false;
    heldPlan = _heldRequest = null;
    _clearUnfound();
    _heldForChange = false;
    _retryEdit = _chatEdit = null;
    pendingPreview = null;
    switchOffer = null;
    editingField = null;
    _misses = 0;
    messages.clear();
    _history.clear();
    phase = ChatPhase.chatting;
    nextField = 'destination';
    _bot(isFree
        ? 'A fresh adventure - my favorite kind of blank page! 🍋 Tell me about the next trip in your own words.'
        : 'A fresh adventure - my favorite kind of blank page! 🍋 Where shall we go this time?');
  }

  // --- Moving stops (DECISIONS 077) ------------------------------------------

  /// The latest move, for the Undo bar; the home screen listens.
  final moveNotifier = ValueNotifier<StopMove?>(null);

  /// Moves change the plan Lemon reads, so none while she is working on it
  /// (her answer would refer to the old numbering), and never on a demo.
  bool get canMoveStops =>
      !_busy &&
      latestItinerary != null &&
      latestItinerary!.providerUsed != 'mock';

  /// Moves stop [from] to [to] (0-based) on [day]. Returns null when done,
  /// or why it couldn't.
  String? moveStop(int day, int from, int to) {
    final plan = latestItinerary;
    if (plan == null || plan.providerUsed == 'mock') {
      return "A demo plan's stops can't be moved.";
    }
    if (_busy) return 'Lemon is working on your plan. Try again in a moment.';
    final old = plan.days.where((d) => d.day == day).firstOrNull;
    if (old == null ||
        from == to ||
        from < 0 ||
        to < 0 ||
        from >= old.activities.length ||
        to >= old.activities.length) {
      return null;
    }
    final moved = moveWithinDay(old, from, to);
    final stop = moved.activities[to];
    _applyMove(plan, plan.withDay(moved),
        'Moved ${_stopName(stop)} to ${stop.time}', {day});
    return null;
  }

  /// "Move stop 2 from day 1 to day 3" in the chat.
  void _moveAcross(PlanEdit edit) {
    final plan = latestItinerary;
    final from = plan?.days.where((d) => d.day == edit.day).firstOrNull;
    final to = plan?.days.where((d) => d.day == edit.toDay).firstOrNull;
    final index = (edit.stop ?? 0) - 1;
    if (plan == null || from == null || to == null) {
      _bot(
          "I couldn't find that day in your plan. 🗓️ Which day should it go to?");
      return;
    }
    if (index < 0 || index >= from.activities.length) {
      _bot('Day ${edit.day} has ${from.activities.length} '
          'stop${from.activities.length == 1 ? '' : 's'}. 🔁 Which one should I move?');
      return;
    }
    final stop = from.activities[index];
    if (from.activities.length == 1) {
      _bot(
          '${_stopName(stop)} is the only stop on day ${edit.day}, so I kept it '
          'there. 🍋 I can swap it for something else instead, if you like!');
      return;
    }
    final (left, added, _) = moveAcrossDays(from, index, to);
    _applyMove(
        plan,
        plan.withDays([left, added]),
        'Moved ${_stopName(stop)} to day ${edit.toDay}',
        {edit.day, edit.toDay!});
    _bot(
        'Done! ✨ ${_stopName(stop)} is now on day ${edit.toDay} at ${stop.time}. '
        'Tap Undo on the itinerary if you change your mind.');
  }

  void _applyMove(ItineraryResponse before, ItineraryResponse after,
      String text, Set<int> days) {
    // A waiting preview of a day that just changed would undo the move if
    // accepted, so it is set aside (Lemon never edits an old version).
    final preview = pendingPreview;
    if (preview != null && days.contains(preview.edit.day)) {
      preview.state = 'kept';
      pendingPreview = null;
      _bot('I set aside my new take on day ${preview.edit.day}, since you '
          'just changed that day. 🍋 Ask me again anytime!');
    }
    latestItinerary = after;
    itineraryNotifier.value = after;
    moveNotifier.value = StopMove(text, before, after);
    _changed();
  }

  /// Undo on the bar: only the latest move, and only while the plan is still
  /// as that move left it. Returns false when it can't.
  bool undoMove() {
    final move = moveNotifier.value;
    if (_busy || move == null || !identical(latestItinerary, move.after)) {
      return false;
    }
    latestItinerary = move.before;
    itineraryNotifier.value = move.before;
    moveNotifier.value = null;
    _changed();
    return true;
  }

  // --- The hotel (DECISIONS 078) -----------------------------------------------

  /// "day 3", "days 3 and 4", "days 2 to 5", or "the whole trip" when empty.
  static String daysText(List<int> days) {
    final sorted = days.toSet().toList()..sort();
    if (sorted.isEmpty) return 'the whole trip';
    if (sorted.length == 1) return 'day ${sorted.single}';
    final run = sorted.last - sorted.first == sorted.length - 1;
    if (run && sorted.length > 2) {
      return 'days ${sorted.first} to ${sorted.last}';
    }
    return 'days ${sorted.sublist(0, sorted.length - 1).join(', ')} and ${sorted.last}';
  }

  /// "Change hotel…" on the itinerary: [hotel] on every day (or [days]).
  /// Returns null when done, or why it couldn't. Undo as for moves.
  String? setHotel(TripHotel hotel, {List<int> days = const []}) {
    final plan = latestItinerary;
    if (plan == null || plan.providerUsed == 'mock') {
      return "A demo plan's hotel can't be changed.";
    }
    if (_busy) return 'Lemon is working on your plan. Try again in a moment.';
    final targets = days.isEmpty ? [for (final d in plan.days) d.day] : days;
    if (plan.days
        .where((d) => targets.contains(d.day))
        .every((d) => hotel.sameAs(d.hotel))) {
      return null; // nothing changes
    }
    _applyMove(plan, plan.withHotel(hotel, onDays: days),
        'Now staying at ${hotel.name} for ${daysText(days)}', targets.toSet());
    return null;
  }

  /// "We're staying at X on days 3 and 4" in the chat; the server already
  /// found X on the map.
  void _hotelFromChat(PlanEdit edit) {
    final plan = latestItinerary!, hotel = edit.hotel;
    if (plan.providerUsed == 'mock') {
      _bot(
          "This is a demo plan, so I can't set its hotel. 🍋 Retry personalized "
          "generation first, then tell me where you're staying!");
      return;
    }
    if (hotel == null) return;
    final known = {for (final d in plan.days) d.day};
    final wrong = edit.days.where((d) => !known.contains(d)).toList();
    if (wrong.isNotEmpty) {
      _bot('Your plan has ${plan.days.length} '
          'day${plan.days.length == 1 ? '' : 's'}. 🗓️ Which days are you staying there?');
      return;
    }
    setHotel(hotel, days: edit.days);
    _bot('Done! 🏨 ${hotel.name} is now your hotel for ${daysText(edit.days)}. '
        'Tap Undo on the itinerary if you change your mind.');
  }

  // --- Asking about the hotel before planning (DECISIONS 079) -----------------

  static const _lemonPicksText =
      "Leave it to me! 🏨 Once your plan is ready, I'll pick a hotel near the "
      "places you want to see and tell you why I chose it.";

  void _setLemonPicks() {
    hotelChoice = 'lemon';
    tripHotel = null;
  }

  static String _foundHotel(TripHotel hotel) =>
      'Found it! 🏨 ${hotel.name} is a real place to stay, so I\'ve added it '
      'to your trip.';

  String _hotelProblemText(String name) =>
      "I couldn't check \"$name\" just now. 🏨 Would you like to choose "
      'another hotel, or shall I pick one for you?';

  /// Lemon looks the hotel up herself: it must exist, be a place to stay and
  /// be in the destination. Anything else, including a check that couldn't
  /// run, leaves the hotel unanswered so she asks again.
  Future<HotelCheck> _runHotelCheck(String name) async {
    final label = busyLabel;
    busyLabel = 'Lemon is checking $name on the map…';
    _changed();
    final check = await _api.checkHotel(name, placeName!);
    busyLabel = label;
    if (_disposed) return check;
    _hotelCheckedName = name.toLowerCase();
    if (check.verified) {
      final h = check.hotel!;
      tripHotel = TripHotel(
          name: h.name,
          address: h.address,
          lat: h.lat,
          lon: h.lon,
          placeId: h.placeId,
          source: 'user');
      hotelChoice = 'own';
      _hotelDefaulted = false;
    } else {
      tripHotel = null;
      hotelChoice = null;
    }
    return check;
  }

  /// The guided hotel step, or the brief's hotel row: the hotel the
  /// traveller typed, checked before Lemon goes on.
  Future<void> submitHotel(String raw) async {
    final name = raw.trim();
    if (_busy || name.isEmpty || placeName == null) return;
    if (name.length > 200) {
      _bot(
          'That name is a bit long! 🏨 Just the hotel name, and the area if you know it.');
      return;
    }
    _user('Our hotel: $name');
    draft = '';
    _busy = true;
    error = null;
    HotelCheck check;
    try {
      check = await _runHotelCheck(name);
    } finally {
      _busy = false;
    }
    if (_disposed) return;
    if (!check.verified) {
      // Lemon stops here and asks the traveller to choose again.
      _bot(check.reply.isNotEmpty ? check.reply : _hotelProblemText(name));
      if (isFree) editingField = 'hotel';
      _changed();
      return;
    }
    _bot(check.reply.isNotEmpty ? check.reply : _foundHotel(tripHotel!));
    _afterHotel();
  }

  /// "Let Lemon pick" on the guided step or the brief's hotel row, or the
  /// same in words ([said]: "you pick", "not sure").
  void leaveHotelToLemon({String? said}) {
    if (isBusy || phase != ChatPhase.chatting) return;
    _user(said ?? 'Hotel: Lemon picks');
    draft = '';
    _setLemonPicks();
    _hotelDefaulted = false;
    error = null;
    _bot(_lemonPicksText);
    _afterHotel();
  }

  void _afterHotel() {
    if (isFree) editingField = null;
    _advance();
  }

  /// Where the traveller stays, for the Hotels tab.
  List<HotelStay> get stays {
    final plan = latestItinerary;
    final own = hotelChoice == 'own' ? tripHotel : null;
    if (own != null && (plan == null || phase != ChatPhase.done)) {
      return [HotelStay(own, const [])];
    }
    if (plan == null) return const [];
    final groups = <(TripHotel, List<int>)>[];
    for (final day in plan.days) {
      final hotel = day.hotel;
      if (hotel == null) continue;
      final group = groups.where((g) => hotel.sameAs(g.$1)).firstOrNull;
      if (group == null) {
        groups.add((hotel, [day.day]));
      } else {
        group.$2.add(day.day);
      }
    }
    final everyDay =
        groups.length == 1 && groups.single.$2.length == plan.days.length;
    return [
      for (final g in groups) HotelStay(g.$1, everyDay ? const [] : g.$2)
    ];
  }

  void _publishStay() {
    final now = stays;
    String key(List<HotelStay> list) => [
          for (final s in list)
            '${s.hotel.name}|${s.hotel.lat}|${s.hotel.lon}|${s.hotel.source}|'
                '${s.hotel.reason}|${s.days.join(',')}'
        ].join(';');
    if (key(now) != key(stayNotifier.value)) stayNotifier.value = now;
  }

  static String _stopName(ItineraryActivity stop) =>
      stop.location?.isNotEmpty == true ? stop.location! : stop.activity;

  @override
  void dispose() {
    _disposed = true;
    itineraryNotifier.dispose();
    moveNotifier.dispose();
    stayNotifier.dispose();
    super.dispose();
  }
}

/// A move of a stop (DECISIONS 077) or a hotel change (078), for Undo.
class StopMove {
  final String text;
  final ItineraryResponse before, after;
  const StopMove(this.text, this.before, this.after);
}

/// The trip's details at one moment: for "undo that" and for saying what a
/// change did (DECISIONS 088).
class _TripSnapshot {
  final String? destination, destinationLabel, startDate, endDate;
  final String? budgetLevel, pace, hotelChoice;
  final List<String> alternatives, interests;
  final int? travelers;
  final List<MustVisitPlace> mustVisit;
  final TripHotel? tripHotel;
  final bool interestsAnswered, hotelDefaulted, spotsAnswered, spotsToLemon;
  final Set<String> inferred;

  /// The brief's values, as LemonChatController compares them.
  final String key;
  const _TripSnapshot(
      {required this.destination,
      required this.destinationLabel,
      required this.alternatives,
      required this.startDate,
      required this.endDate,
      required this.travelers,
      required this.budgetLevel,
      required this.interests,
      required this.interestsAnswered,
      required this.pace,
      required this.mustVisit,
      required this.hotelChoice,
      required this.tripHotel,
      required this.hotelDefaulted,
      required this.spotsAnswered,
      required this.spotsToLemon,
      required this.inferred,
      required this.key});
}
