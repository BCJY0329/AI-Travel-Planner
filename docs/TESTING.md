# Testing and verification

## Current status — 2026-12-13, later (088 chat-flow tests updated)

- **Baseline (before the updates):** `flutter analyze --no-pub` clean; full `flutter test --no-pub` **245 passed, 77 failed** (same at `--concurrency=1`). 76 failures came from nine chat-flow files that also fail alone; seven other files (page_colours, chat_restyle, lemon_media, lemon_personality_ui, lemon_redesign, flights_same_airport, flights_view) showed failures only in the full run and pass alone, so they were spillover. The 77th was `reach_warnings_test` "Lemon mentions time clashes…".
- **Passed, each file run alone after the updates:** lemon_phase2 50, spots_step 15, chat_short_messages 13, chat_pacing 6, lemon_free_mode 23, hotel_first 18, hotel_test 18, lemon_place_label 11, stop_moves 18, reach_warnings 14; 0 failed.
- **Full suite after the updates:** **336 passed, 1 failed** (`reach_warnings_test`, the same unanswered spots question). Fixed with one line (`noSpots`), then the file passed alone (14 of 14). The full suite **was not rerun** after that one-line fix; expected total 337 of 337.
- **Passed:** `flutter analyze --no-pub` clean after all changes.
- **Not run:** backend tests (no backend change), `flutter build web`. Not seen in the running app.
- Four open questions about the flow are in TASKS 2026-12-13 (later); the tests follow the current code.

## Earlier — 2026-12-13 (luggage icon, DECISIONS 090)

- **Passed:** `flutter analyze --no-pub` clean after each change.
- **Passed:** `page_colours_test`, `page_redesign_test`, `lemon_redesign_test`, `country_photo_test` and `chat_polish_test`: **63 passed, 0 failed**, run three times (after the luggage removal, after option B, after the centred layout and steps row). This includes the three navy colour tests from 2026-12-12 that hadn't been rerun.
- **Updated test:** `page_colours_test` "Pre-plan itinerary is the sand page" at 360, 800 and 1440 px now expects "What Lemon will ask" with the five steps (Where, When, Your hotel, Must-sees, The rest), no "Your days will appear here", one `PulseRing`, the sand button, and that tapping it opens Lemon.
- **Failed, expected (088, not today's changes):** an earlier run today over the 11 test files that mention the pages also ran the chat-flow suites: **142 passed, 46 failed**, all in suites that expect the old free-text flow (`hotel_first_test` and others). No test looks at the removed icon or the old start page's cards.
- **Not run:** the full `flutter test --no-pub` suite, backend tests (no backend change today), `flutter build web`.
- **Seen in the running app by the user:** the new itinerary start page (centred, five coloured steps), approved. The luggage-free Discover button wasn't specifically checked.

## Earlier — 2026-12-12 (DECISIONS 088 and 089, in progress)

- **Passed:** `flutter analyze --no-pub` clean after all 088 and 089 changes.
- **Failed, then fixed but not rerun:** a full `flutter test --no-pub` run after the 089 colour changes, before the 088 flow changes, gave **319 passed, 3 failed**. All three expected the old sky-blue colours:
  - `chat_polish_test` "Explore places is filled with its outline colour";
  - `chat_polish_test` "Picked interests fill sky blue…";
  - `page_colours_test` "Search pages are sky blue…".

  They now expect navy (`page_colours_test` reads the theme's fill through a new `effectiveFill` helper). They have **not been rerun**.
- **Failed, expected:** the full suite after the 088 flow changes, run once at the end of the session: **75 failed**. Only the last lines of the output were kept, so the pass count isn't known; the failures shown include `chat_short_messages_test` "Step examples are in the placeholder" and "A picked spot stays picked". These are tests written for the old flow (spots list shown at once, the removed free-text buttons, the old texts), and the old colour tests are among those run. Next session: rerun with the full output and update them (TASKS 2026-12-12). No new tests yet. Backend unchanged, not rerun. Not seen in the running app; web build not run.
- **Seen, outside the app:** a scratch copy of the frontend with a Now/A/B/C button switcher was built (`flutter build web`) and served locally for the user's comparison. It was analyze-clean, but I didn't look at its screens.

## Earlier — 2026-12-08 (DECISIONS 081 to 085)

- Frontend (085): `flutter analyze --no-pub` clean; **315 passed, 0 failed** (the full run had one failure in the new file, a wrong expected place label in the test, fixed and that file rerun: 11 of 11). New `test/chat_short_messages_test.dart` (11): the first list is the 6 most popular; "Show me more" sends only new ones (6, then the last 2) and then "That's all…"; typed "more" phrases (and "no more", "nope" not); a picked spot stays picked; at 360, 800 and 1440 px the button is under the newest list only and goes once all are shown; step placeholders; the one greeting (`greeting`, both modes), and Lemon's other messages are under 130 characters with no inline examples (greeting change rerun: 315 of 315, analyze clean; `lemon_free_mode_test` now expects the one greeting); the bubble gaps, 14 px for a new sender and 6 px within a run (2 more tests: **317 passed, 0 failed**, analyze clean); a long reply is on screen from its top; the header tagline and the brief's Dates row use Outfit. Updated for the new texts, colour and timing: `chat_pacing`, `chat_polish`, `chat_restyle`, `hotel_first`, `lemon_free_mode`, `lemon_phase2`, `page_colours`, `spots_step`. **Not tested:** the "scrolled up by hand, don't pull down" rule (source only). `dart format` also rewrapped some untouched lines in the changed files. Not seen in the running app; `flutter build web --no-pub` passes.
- Place names (087): backend **320 passed, 0 failed** (venv); new `test_grounded_plan` test: "seaife busan aquarium", "Sealife Busan Aquarium", "aquarim", "Yonggungsa", "Cultre" match; "Busan Citizens Park", "Tokyo Tower" vs "Kyoto Tower", "Seaside Busan Aquarium" do not; earlier 071 rejections still pass. Frontend **322 passed**, analyze clean; the swap-step order is not covered by a test (source-inspected). Geoapify's live answer for the misspelt name was not checked.
- Flights (086): frontend **322 passed, 0 failed**, analyze clean; new `test/flights_same_airport_test.dart` (5): at 360, 800 and 1440 px a Kuala Lumpur trip with From KUL makes no search, clears From, keeps To KUL, shows the "Where are you flying from?" note and the results notice (no error, no "No flight offers"), then PEN → KUL searches; a typed KUL → KUL needs no flight and makes no call; a 422 shows "Check the airport codes and date" without Retry, a 502 keeps Retry. Backend **319 passed, 0 failed** (venv); `test_flights` also rejects KUL → " kul" with 422 before Duffel. Not seen in the running app.
- Duffel check (live, Duffel test mode, user-requested): two `/flights/search` calls through the local backend, both 200 in ~2.5 s with offers; one `/airports/search` call, 200.

- Frontend (084): `flutter analyze --no-pub` clean; **304 passed, 0 failed**. New `test/spots_step_test.dart` (11): typed spots split at commas (capitals, a leading "and", duplicates; trip messages aren't lists); which words end the step; Lemon asks after each added spot and the brief only comes after "no" (no model call for it; the plan carries the spots); "already on your trip"; typed "surprise me"; Continue; still loading (dots, then the list); none found (then the brief); at 360, 800 and 1440 px the brief's must-visit Change scrolls to the lit spots list with Back to brief, a spot tap there stays, and Back to brief returns; with no list Change opens the picker. Updated for the new step: `lemon_phase2_test.dart` (the spots step before the brief in 9 tests) and `lemon_free_mode_test.dart` (an ambiguous place). `lib/chat/lemon_chat_controller.dart` and `lib/widgets/lemon_chat_panel.dart` were run through `dart format`, which also rewrapped some untouched lines. Not seen in the running app; web build not run.

- Frontend (083): `flutter analyze --no-pub` clean; **293 passed, 0 failed**. New `test/lemon_badge_test.dart` (5): no badge with nothing new; the count in `badgeColor` at the button's top-right with "Ask Lemon, 3 new messages"; singular wording and "9+"; the halo is `accentLemon` with a wider spread; the greeting's `RiseIn` pops from the bottom left. **Source-inspected only, not runtime-tested:** the home screen's unread count (minimise, count Lemon's later messages, hidden while busy, cleared on open), as the app-level chat has no fake API to make Lemon reply. Not seen in the running app; web build not run.

- Frontend (082): `flutter analyze --no-pub` clean; **288 passed, 0 failed**. New `test/chat_pacing_test.dart` (6): place names (lower case gets capitals, small words, hyphens; "USA", "McAllen" and "New York City" kept); the pause length; at 360, 800 and 1440 px Lemon's second message of a turn is in the chat but not on screen, with "Lemon is typing…", and shows once the pause ends; no finding-spots dots in free text, still on the guided must-visit step. Not seen in the running app; web build not run.

## Earlier — 2026-12-08 (DECISIONS 081: icon buttons back, quieter wallpaper)

- Frontend: `flutter analyze --no-pub` clean; **282 passed, 0 failed** (new: the header keeps Lemon left and the icons right at 360, 800 and 1440 px, and is flat `sorbet` with no gradient). Not run: `flutter build web`, and the change has not been seen in the running app.
  - `chat_restyle_test.dart`: on every step at 360, 800 and 1440 px no chat button has an icon other than the gear, close, add-photos and send icons; the four are found by tooltip (Chat settings, Close assistant, Add photos (up to 5), Send message); the wallpaper painter uses the new `chatWallpaper` / `chatDoodle`.
  - `chat_polish_test.dart` and `hotel_first_test.dart` expect "Type something for Lemon"; `page_colours_test.dart` expects the gear and close icons in the header; other tests tap the buttons by tooltip.
- Backend: unchanged, not rerun.

## Earlier — 2026-12-06 (DECISIONS 080 built: Lemon.ai chat restyle)

- Frontend: `flutter analyze --no-pub` clean; **279 passed, 0 failed**; `flutter build web --no-pub` passes. New `test/chat_restyle_test.dart` (13):
  - **Dim:** at 1440 px the page is dimmed at 35 % in `chatScrim`, a tap on it minimises the chat, and Minimise closes chat and dim; no dim at 360 and 800 px (full-screen chat).
  - **Words only:** no chat button carries an icon on any step (destination, dates, travelers, budget, hotel, interests, pace, must-visit, brief) at 360, 800 and 1440 px; Settings, Minimise, Add photos, Send and the brief's Change buttons (with "Change destination/dates/travelers/hotel/must-visit spots" for screen readers) are there, and Change travelers opens that control.
  - **Progress:** "Step 5 of 9 · Hotel" and "Step 8 of 9 · Spots" in guided mode, "Step 3 of 4 · Hotel" and "Step 4 of 4 · Brief" in free text.
  - **Messages:** Lemon's avatar shows once per run of her messages, beside the last; the travel wallpaper sits behind the messages at 360, 800 and 1440 px.

  Updated: `page_colours_test.dart` (bubbles now flat lemon-sand and sky blue, semi-bold; the header shows Lemon.ai, Travel planner, Settings, Minimise and "Step 4 of 9 · Budget", no icon buttons), `chat_polish_test.dart` (Send and Add photos as words; interest pills turn bold instead of showing a tick), and tests that found buttons by tooltip now find the words or their screen-reader labels (`lemon_free_mode`, `lemon_media`, `lemon_phase2`, `lemon_redesign`); `lemon_place_label_test.dart` lets the list settle before tapping "Not this one?".
- Backend: unchanged, **319 passed, 0 failed** (rerun).
- Not run: the running app (the look has only been seen in the mockup); real touch and screen readers; very large text on a real phone.

## Earlier status — 2026-12-06 (DECISIONS 079 built: hotel asked first, fact-checked, reasoned pick)

- Backend: **319 passed, 0 failed** (offline, `.\venv\Scripts\python.exe -m unittest discover -s tests` in `travel_backend/`). New `tests/test_hotel_check.py` (22):
  - **Fact check:** a real hotel in the destination is verified, searched only inside the destination's circle; a match with no category is confirmed by a places-to-stay search; a name not on the map is not found; an attraction or café is not a hotel (with what it is); areas never count; a failed lookup or no destination centre is unavailable and never cached; results are cached per name and destination; the endpoint never errors.
  - **Lemon's pick:** the AI picks from the list and says why (markdown stripped, the rest nearest first, the prompt has the budget and map details); an invented ref, an empty reason, bad JSON or a failure means the nearest with a plain reason; must-visits set the centre; a demo plan never asks the AI; `read_pick` validation.
  - **Plan:** the traveller's own hotel is on every day (`source: user`, reason dropped) and in the prompt, with alternatives near it; Lemon picks near the must-visits; a demo plan keeps the traveller's hotel.
  - **Chat:** the hotel is asked after the dates; answers ("Lotte Hotel Seoul", "we're staying at …", "our hotel is …", "you pick", "not yet", "no"); a hotel named up front skips the question; no hotel fields once a plan exists; `_finalize` owns the fields (a hotel isn't a must-visit, "own" without a name asks again, the destination isn't a hotel, the server asks when the model skipped it).

  Updated: `test_hotels.py` (`set_hotel` now goes through the fact check: not found, not a hotel, unavailable), `test_chat_intake.py`, `test_grounded_plan.py` and `test_auto_provider.py` (the hotel question comes before `confirm`; "you pick" at the hotel question is about the hotel). `test_auto_provider.py` also replaces `hotel_check._geocode`/`_lodging_near`, `hotel_pick._ask_model` and `chat_parser._default_hotel_check`.
- Frontend: `flutter analyze --no-pub` clean; **266 passed, 0 failed**; `flutter build web --no-pub` passes. New `test/hotel_first_test.dart` (17):
  - **Free text:** asked after the dates, before spots and the brief, and no plan before it's answered; a named hotel is checked once, then the brief and the plan use it; a hotel that doesn't exist, or isn't a place to stay, stops Lemon until the traveller chooses again (the same name isn't checked twice, and a model's claim about it isn't shown); an unchecked hotel is never accepted; "Let Lemon pick"; the brief's row checks a typed hotel directly, and a new destination clears it.
  - **Guided:** the hotel step comes right after the budget (moved there on 2026-12-06; still 266 passed after the move); a refused hotel keeps the step; the plan carries the checked hotel.
  - **Stays and UI:** Lemon's pick for the whole trip, then per day after Change hotel, and Undo; the Hotels tab card and the chat's hotel step at 360, 800 and 1440 px; the itinerary shows "Lemon's pick" and her reason; JSON for reasons, checks and chat fields.

  Updated fixtures: chat results with dates now say the hotel was answered (`hotelChoice: 'lemon'`); guided flows tap "Let Lemon pick"; every API fake overrides `checkHotel`.
- Not run:
  - the running app;
  - a live `/lemon/hotel` check against Geoapify, or a live AI hotel pick;
  - a live model reading `hotel_name` / `hotel_choice`.

## Earlier status — 2026-12-04 (DECISIONS 078 built: a hotel at the start and end of every day)

- Backend: **297 passed, 0 failed** (offline). New `tests/test_hotels.py` (18):
  - **Pick:** nearest to the middle of the confirmed places first, widening the search until hotels are found; duplicates dropped; at most 6; never raises (failure, none found, no confirmed places: no search).
  - **Plan:** every day gets the nearest hotel and `hotel_options` lists them; a model's `hotel` is never kept; an edited day keeps the hotel it was sent.
  - **Legs:** out to the first place (meals before it in `via`) and back from the last; never warnings; none without a hotel or a place; `unconfirmed` and `same_place`.
  - **Chat:** "we're staying at … on days 3 and 4", whole trip and ranges; not found asks for details; unchecked changes nothing; days past the plan are asked about; a model's hotel is never trusted; only `set_hotel` may leave out the day.

  `tests/test_auto_provider.py` now also replaces `hotel_pick._search`.
- **Live calls by mistake:** the first backend run after wiring the pick (before `_search` was replaced in the tests) reached the real Geoapify Places search from plan tests with confirmed places. The stack trace stopped at the HTTP request, so a few free-tier Places requests were probably sent; the key was not printed. Stubbed since; later runs make no live calls.
- Frontend: analyze clean; **249 passed, 0 failed**; web build passes. New `test/hotel_test.dart` (18):
  - **Data:** hotel read and written; a half hotel is none; moves and edits keep the day's hotel; `withHotel` on some days; `set_hotel` read only with a found hotel; hotel legs read; day wording.
  - **Controller:** `planSummary` lists the hotel; Change hotel updates every day with Undo; the chat sets a hotel on some days with no AI call and no "On it!", and sends `plan_destination`; days the plan doesn't have are asked about; an accepted day keeps the current hotel, and a hotel change sets aside a waiting preview; demo plans refuse.
  - **Itinerary:** start and end rows, tag, address and booking note, and Change hotel (off until a pick) at 360, 800 and 1440 px; a traveller's own hotel; travel rows out (named "From …" over breakfast) and back; no Change hotel with one option or on demo plans; the no-hotel note; "Tell Lemon in the chat".
- Not run:
  - the running app;
  - a live hotel search (except the accidental one above), a live model writing `set_hotel`, or a live hotel lookup by name;
  - the Undo bar for a hotel change (as for moves, `HomeScreen` has no widget test).

## Earlier status — 2026-12-04 (DECISIONS 077 built: moving stops)

- Backend: **279 passed, 0 failed** (offline). New in `tests/test_grounded_plan.py` (2): the offline parser reads "move stop 2 from day 1 to day 3" only when a plan exists; `move_stop` replies check the stop, the target day (missing, the same day, past the plan) and fix the reply.
- Frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` **231 passed, 0 failed** (230, plus 1 after the stale-legs fix); `flutter build web --no-pub` passes. New `test/stop_moves_test.dart` (17):
  - **Slots:** times stay with the slots within a day; travel warnings dropped and clashes kept. Across days, the stop keeps its time and goes in time order (an unreadable time goes last). Slot labels; reading a chat move.
  - **Controller:** a move updates the plan Lemon reads (`planSummary`) and Undo restores it. Undo covers only the latest move. A move sets aside a waiting preview of that day, so accepting can't overwrite it. A preview of another day stays, and accepting it ends Undo. Demo plans never move.
  - **Chat:** Lemon moves a stop across days with no AI call and no "On it!", and Undo works. A stop that doesn't exist is asked about again.
  - **Itinerary:** Move to… at 360, 800 and 1440 px (Move off until a slot is picked, the preview, the call). "Ask Lemon in the chat" opens the chat. Dragging the handle moves a stop. No handles or menu on demo plans or one-stop days.

  `test/lemon_phase2_test.dart`: Swap is now in the ⋮ menu.
- Not run:
  - the running app;
  - the home screen's Undo bar, which has no widget test because `HomeScreen` creates its own controller;
  - long-press drag on a real touch screen;
  - a live model writing a `move_stop` edit.

## Earlier status — 2026-12-04 (DECISIONS 074 part B built: reachability and time clashes)

- Backend: **277 passed, 0 failed** (offline, `.\venv\Scripts\python.exe -m unittest discover -s tests`). New `tests/test_reachability.py` (26):
  - **Reading times:** start times in 24 h, am/pm, ranges and noon are read; words and nonsense are rejected.
  - **Time clashes:** unreadable, same and backwards times are reported.
  - **The 60 km/h estimate:** catches Kyoto→Tokyo in an hour, passes realistic hops, bridges meals, and skips unclear times and unconfirmed places.
  - **Real routes:** the fastest mode is used, walking included; `no_route` is a problem; unrouted legs fall back to the estimate.
  - **Fix request:** names every problem and the Unverified places.
  - **Legs:** no route on every mode is `no_route`, a failure among them stays `unavailable`, and legs carry real-time warnings.
  - **In a plan:** an impossible hop gets one fix, kept when better and dropped when not. There's no fix without enough time left, a fix that drops a must-visit is dropped, time clashes are reported but never fixed, a model's own warnings are ignored, and demo plans get none.
  - **Edits:** `fix_day` uses real route times or the estimate, and edited days carry fresh warnings.
- Frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` **213 passed, 0 failed**; `flutter build web --no-pub` passes. New `test/reach_warnings_test.dart` (14):
  - warning JSON (broken ones dropped, never sent back) and every message;
  - the travel warning box with Fix this day, and the time-clash box, at 360, 800 and 1440 px; no Fix without editing;
  - real route warnings replace the plan's and mark the hop;
  - over 2 km, taxi and bus/subway first and walking under Other ways; no route;
  - the estimates note (not on demo plans), and Lemon's clash message when the plan is ready.

  `test/travel_legs_test.dart`: the row test now checks walking first, the Lemon tag and Other ways.
- Not run:
  - the running app;
  - any live provider writing a `fix_day` rewrite;
  - any live Geoapify routing. The one live `transit` call earlier on 2026-12-04 returned 400 "too far from a transit stop" for Kyoto. `approximated_transit`, which the app uses, has still not been called live.

## Earlier status — 2026-12-04 (DECISIONS 074 part A built: travel between stops)

- Backend: **251 passed, 0 failed** (offline, `.\venv\Scripts\python.exe -m unittest discover -s tests`). New `tests/test_travel_legs.py` (15): three modes between placed stops (latitude first); meals and free time bridged in `via`; no leg before the first or after the last place; unconfirmed stops not routed; same spot not routed; one failed mode keeps the others; no transit route is null; every mode failing is unavailable; failures not cached, routes cached; out-of-time legs unavailable; both Geoapify response formats; the endpoint never errors; request limits. `test_auto_provider.py` now also replaces `travel_legs._route` for every suite.
- Frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` **199 passed, 0 failed**; `flutter build web --no-pub` passes. New `test/travel_legs_test.dart` (12): JSON (broken legs dropped), time and distance formats, meal/free-time notes, the travel row at 360, 800 and 1440 px, a bridged meal ("From …"), unconfirmed / same spot / unavailable with Try again, loading then a failed request with Try again, no requests for demo plans or ungrounded days, two days at a time, an edited day reloads. The four API fakes now override `getLegs`.
- Not run: the running app; any live Geoapify routing call (no live call was made, so the response format, the `approximated_transit` results and its coverage in real cities are untested).

## Earlier status — 2026-11-08 (DECISIONS 073 built: photos and links)

- Backend: **236 passed, 0 failed** (offline). New `tests/test_media.py` (29): link kinds, links taken out of text, private / odd hosts blocked (including a host resolving to a private address), Open Graph and oEmbed parsing, the TikTok page fallback and its bot page, request limits, images checked against their type; photo candidates checked on the map (in the destination, day trip in another city, not found, check failed), the suggested city with no destination, 3 photos in one request and cached, nothing found, 429 busy and not cached, failures and bad output unavailable, bounded fields; Instagram never fetched, caption first, thumbnail fallback, screenshot request, cached links; link-only chat message makes no provider call, text around a link still read, shorteners still blocked; day-trip tagging and its own day. `test_auto_provider.py` now also replaces the media network edges for every suite.
- Frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` **187 passed, 0 failed**; `flutter build web --no-pub` passes. New `test/lemon_media_test.dart` (14): link detection, link-only message skips the chat, words around a link go first without it, found places never reach the transcript, screenshot / busy / unavailable replies, photo tray limit and remove, starting ticks, Add selected (with day trip and the 10 cap), "Yes, plan Kyoto" and "No thanks", the photo button, tray, photo bubble and checklist at 360, 800 and 1440 px, a photo sent with an empty box, JSON both ways.
- **Live, by the agent on the user's authorization (2026-11-08):** YouTube oEmbed ("Me at the zoo"): title, author and thumbnail returned. TikTok oEmbed (TikTok's own sample video): only the embed iframe; its page gave "TikTok - Make Your Day" and nothing else. Groq vision (`qwen/qwen3.8-27b`, reasoning off), 2 calls: a Wikipedia photo of Fushimi Inari gave "Fushimi Inari Taisha, Kyoto, Japan, high, vermilion torii tunnel" in 1.5 s; a generic sand photo gave no places (1.2 s). Two Wikipedia requests fetched the test photos. No Geoapify calls.
- Not run: the running app; a full `/lemon/media` request end to end (map check live); a live caption read through the auto text chain.

## Earlier status — 2026-11-08 (DECISIONS 072 built)

- Backend: **207 passed, 0 failed** (offline, `.\venv\Scripts\python.exe -m unittest discover -s tests`). New in `tests/test_chat_intake.py` (3): the user's Osaka chat ("with 6 people with me", "5 days, starting from <date>") with a model that flags travelers and end date as inferred now returns `inferred` empty; a honeymoon + "long weekend" keeps both flagged; a model value that differs from the words (7 for "6 people with me") stays flagged.
- Frontend: not changed, not re-run (173 of 173 still the latest).
- Not run: the running app; a live provider with the new prompt wording.

## Earlier status — 2026-11-07 (DECISIONS 071 built)

- Backend: **204 passed, 0 failed** (offline, `.\venv\Scripts\python.exe -m unittest discover -s tests`). New: one shared word is no longer a match (Hanamiya Kissa / Kissa Gobo Gobo, Bob's Cafe / Cafe Nero, Menya Yoshi Kitayama / Menya Inoichi, Arashiyama Monkey Park / Arashiyama Station) while real matches still pass (Fushimi Inari, Kinkaku-ji, Belém Tower, Sagrada Família, Nishiki Market); a grounded stop carries the map's `place_name` and a model can't set it; a must-visit stop shows its `matched_name`; the chat's must-visit check returns `matched_name`.
- Frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` **167 passed, 0 failed**; `flutter build web --no-pub` passes. New in `test/lemon_phase2_test.dart` (14): changed trip + "plan it" shows the brief and waits, then "go ahead" plans; the hold happens only once; unchanged brief + "go ahead" plans at once; not-found + "plan it" asks first, Generate blocked, Continue shows the brief without planning; a message that doesn't answer gets the question again (and the first brief waits); Swap → spot tap replaces it (and spots wait while she asks); Swap → typed name not found → asked again → found name added; two not-found places asked in turn; a first "plan it" shows the brief first; dates in words; Swap it / Continue without it buttons at 360, 800 and 1440 px; "Matched: …" rule, JSON both ways, and on the itinerary at 360, 800 and 1440 px.
- Update after the user's fifth run: frontend **173 passed, 0 failed**, analyze clean (2 new tests: spots wait for every question then come right before the brief; a first brief shows the list before it). Offline only; web build not re-run.
- Update after the user's fourth run: frontend **171 passed, 0 failed**, analyze clean (2 new tests: an unknown place typed without Swap gets "either" each time and isn't queued; a skipped place named again is asked again). Offline only.
- Update after the user's third run: frontend **169 passed, 0 failed**, analyze clean (2 new tests: a place typed without Swap counts as the answer; spots wait while Lemon asks for the dates). The user's run, in the app: Swap → typed "Kyoto Tower" passed; the question for a typed unknown place passed; typing a place without Swap and spots under the dates question failed and are fixed (offline-tested only).
- **Live, by the agent on the user's authorization:** one Geoapify lookup each for "Hanamiya Kissa" (matched Kissa Gobo Gobo under the old rule) and "Menya Yoshi Kitayama" (no result) near Kyoto. Not re-run after the fix.
- Not run: the running app (the user's re-run of Script 5 is next); a live plan with the new matching.

## Earlier status — 2026-11-07 (the user's app test of phase 2, first finding)

- **The user's run, in the running app** (backend and app restarted): Script 5 (Kyoto with three must-visits, "go ahead and plan it" in one message, sent in a chat that already had a brief) **failed**: Lemon named a not-found must-visit and asked for the spelling, then planned without waiting and without showing the new brief. Recorded as KI-35; fix agreed in DECISIONS 071, not built. The agent diagnosed the cause by reading the source only; it did not run the app.
- Not reported yet: Scripts 1–4 and 6–9.
- No code changed, so the offline results below still stand (backend 202 of 202, frontend 153 of 153); nothing was re-run.

## Earlier status — 2026-11-06 (must-visits that don't fit, DECISIONS 070)

- Backend: **202 passed, 0 failed** (offline). Frontend: analyze clean; **153 passed, 0 failed**; `flutter build web --no-pub` passes.
- New backend tests (6): a must-visit left out on every try keeps the plan and names it (not demo); auto keeps the near miss after every provider; partly missing ones are listed; a complete plan lists none; an edit that drops a must-visit is previewed with it named (direct and auto).
- New frontend tests (6): none fit → Lemon asks, "Yes" shows the plan already made; "No" stops and keeps the brief; typed yes / no / unclear; some fit → shown at once with the missing ones named; the yes/no buttons at 360, 800 and 1440 px; the edit preview's note.
- Not run: live (needs a provider that keeps leaving a must-visit out); the running app.

## Earlier status — 2026-11-05 (phase 2, DECISIONS 069)

- Backend: **196 passed, 0 failed** (offline, venv). Frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` **147 passed, 0 failed**; `flutter build web --no-pub` passes.
- Passed, backend (offline), new `tests/test_grounded_plan.py` (36): known places order, refs and cap; weather by day and "rain likely"; must-visit assignment (outdoor off rainy days, nearby together, overflow spreads); name matching across languages; pace in the prompt; a missing must-visit gets one corrective retry; grounding verified / unverified / generic / check failure / demo skipped; `place_ref` never returned; edits (regenerate keeps must-visits and lists other days, swap keeps time and other stops, same activity rejected, adjust passes the request as data, auto failing everywhere raises, mock edit, request validation); chat (pace, must-visits, surprise and edit commands in the offline parser, coming-soon reply, edit replies by day and stop, a model can't set an edit outside edit intent, must-visit checks near the destination, no checks for an unchecked destination, prompt fields); spots (SPARQL rows parsed, unlabelled dropped, office towers out and variety cap, country too broad, whole flow keeps only confirmed spots, picks); lookups (areas and other names ignored, cache, exact-coordinate match); routes (`/lemon/spots` unavailable and picks, `/lemon/edit` 502 text). `test_auto_provider` now patches the new network edges for every suite.
- Passed, frontend: 147. New `test/lemon_phase2_test.dart` (20): spots offered once; tapping adds/removes and reaches the plan request; typed must-visits merge, not-found named once, removed stay removed; a new destination clears must-visits; "surprise me" picks; too-broad country; spot pills and brief chips at 360, 800 and 1440 px; pace from chat and editing it; guided pace and must-visit steps; guided surprise; chat after the plan sends the numbered plan; chat edit → preview → "Use this" replaces only that day; "Keep old"; failed edit retry; demo plan never edited; the preview card; itinerary pin and Unverified tag; day and stop buttons (including the Adjust dialog) at 360, 800 and 1440 px; no edit buttons on a demo plan; JSON contracts and edit timeouts. Updated for the new flow: guided tests pass through pace and must-visit; the free-mode brief has 4 "Default" tags and names the pace; the two API fakes cover spots and edits.
- **Live, by the agent on the user's authorization:** Geoapify place data for 4 cities (radius and whole-boundary searches); Wikidata ranking for Paris, Tokyo, Lisbon, Kuala Lumpur; `popular_spots` for Paris (20 spots, 27 s), Kuala Lumpur (before and after the skyscraper and variety fix), Japan (too broad); one end-to-end run through `auto` (chat, spots, a 3-day Lisbon plan by Groq in 4.9 s with all 9 stops verified and the must-visit included, chat edit and question intents, a swap edit). Results in DECISIONS 069.
- Not run: the running app (the user's look); a long trip with must-visits; Gemini/OpenRouter writing edits.

## Earlier status — 2026-11-05 (phase 1)

- Backend: 160 passed, 0 failed (offline, `travel_backend/venv/Scripts/python.exe`). Frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` 127 passed, 0 failed; `flutter build web --no-pub` passes.
- 2026-11-05 (same-name places, DECISIONS 068):
  - **Live, by the agent on the user's authorization (KI-30):** 20 chat cases through `auto` + Geoapify (results in KNOWN_ISSUES KI-30); raw Geoapify results and importance scores for Paris, Lisbon, Rome, Portland, London, Bali, Springfield, Valencia, Cambridge, Kyoto, Santorini, Georgia; after the fix, `check_destination` for 12 names and the geocoder for "Georgia (country)", "Georgia, United States", "Santorini", "Santorini, Greece", "London, United Kingdom" all as intended (DECISIONS 068).
  - Passed, backend (offline): 160. New in `test_chat_intake.py`: famous place goes ahead with alternatives; close choices ask; the 0.15 boundary; unscored places ask; single place labelled with its country; Greater London counts as London; Georgia country and state ask; comma names keep the traveller's words; the lookup adds only an exact country and survives a failed country search; `_finalize` sends label and alternatives, and none for unverified/ambiguous; models can't set the new fields; island kept only when nothing else is; the "(country)" label round trip; the offline parser's comma place and "me and my N". `test_auto_provider.AutoTests` now patches the place lookup offline (it was trying a DNS lookup for `geo.invalid` when run with the other suites).
  - Passed, frontend: 127. New `test/lemon_place_label_test.dart` (11): JSON fields; the plan and search tabs use the label; no label → the typed name; picking an alternative needs no call and ignores unoffered names; editing or starting over clears it; guided mode keeps it; no "Not this one?" without alternatives; the pop-up picks another place at 360, 800 and 1440 px; "Somewhere else…" asks for a new place.
  - Not run: the pop-up in the running app.
- 2026-11-05 (user check of phase 1): see below.

## Earlier status — 2026-11-04

- 2026-11-02 (user review): the user looked at the running app after DECISIONS 056 and 057 and approved it. This was the user's own visual check; the agent did not run the app.

Latest recorded results (details in the dated entries below; entries are chronological and later ones supersede earlier ones):

- 2026-11-05 (user check of phase 1): the user tested phase 1 in the running app and found no issues. The user's check; the agent did not run the app.
- 2026-11-05 (user check after 067): the user ran a plan in the app and confirmed a real itinerary. Log: one Groq per-minute 429 (32 s), `POST /lemon/plan` 200, no demo fallback. The user's run.
- 2026-11-05 (bad-output retry, DECISIONS 067):
  - The user's plan from the app went demo; they shared the log (Groq `json_validate_failed`, Gemini 503, OpenRouter invalid output). The user's run.
  - Live, by the agent (labels only): 7 more loose-mode Groq probes, one a minute: 6 valid, 1 per-minute 429. Strict `json_schema` probes with interests: 4 valid, 2 `json_validate_failed`. Loose with interests: 3 valid replies, 1 of them failed the day/date check. A 6-day `auto` plan afterwards: fully Groq, 36.7 s, one 25 s per-minute wait, no bad output.
  - Passed, backend (offline, venv): 142 passed, 0 failed. New: bad output retries the same provider once with the corrective note and no bench; no retry under 15 s left; 503 and other errors aren't retried. Four 063/065 tests now count the extra retry call; the cap test uses a 4 s budget to stay off the retry margin.
  - Not run: frontend tests (no frontend change), the running app.
- 2026-11-05 (Groq/Gemini fixes, DECISIONS 064–066):
  - Passed, backend (offline, now with `travel_backend/venv/Scripts/python.exe`, Python 3.11.9): 139 passed, 0 failed. New: `json_validate_failed` gets 30 s while other unlabelled errors keep 5 minutes; Groq takes one window at a time with each budget starting when it gets Groq; OpenRouter still takes three at once; Gemini is limited too; a window queued for Groq skips it once benched; Groq sends `reasoning_effort` (and OpenRouter doesn't); a blank setting sends nothing.
  - **Live, run by the agent on the user's authorization** (results printed as labels only, no content or keys):
    - `tools/diagnose_gemini_models.py`: model listing 501, metadata lookup OK, minimal generation OK.
    - A 3-day plan with `provider=gemini`: real, 25.0 s.
    - A 6-day `auto` plan (before the Groq fix and the Gemini limit): Groq `json_validate_failed` → Gemini wrote one window, but the window sent alongside got 503 → OpenRouter out of budget → whole demo, 96 s.
    - Groq probe of one window: JSON mode and plain mode both ended `finish_reason: length` with 0 answer characters; with `reasoning_effort: low`, valid JSON, `stop`, 3.6 s.
    - OpenRouter, one 3-day window per model: the two Gemma models 429 (twice each), xing4.0 429, nemotron-3.5-super-vl incomplete after 35.6 s, flint-v1.0 out of budget at 75 s, dots-3-note-preview real in 73.1 s.
    - A 9-day `auto` plan with all fixes: **fully real from Groq, 92 s**; windows 4 and 7 each got a token 429 and waited 33 s / 45 s.
  - Not run: frontend tests (no frontend change), the running app, trips over 9 days live.
- 2026-11-05 (per-window fallback, DECISIONS 063):
  - Passed, backend (offline, same interpreter): 133 passed, 0 failed. Replaced the 060 restart tests in `tests/test_auto_provider.py`: a failed window moves to the next provider while the first provider's other days are kept (`provider_used: "auto"`); windows still running on a benched provider finish; a window starting later skips a provider benched in the same plan, and siblings' successes don't lift that bench; a window failing on every provider cancels the rest for a whole demo plan; window 1 failing on both providers makes the plan demo even though window 4 succeeded; the `auto` cap allows one turn per provider. Two 061 tests renamed (rate-limit wait that doesn't fit, broken output after a wait: both now move the window to the next provider).
  - Not run: frontend tests (no frontend change), live providers, the running app.
- 2026-11-05 (diagnostics after the second live plan): backend 130 passed, 0 failed (offline). New: mid-stream `APIError` labels (`code`/`type`) are logged as `provider_code`/`provider_type`, while free text, capitals, spaces and over-long values are dropped. A failed plan window now logs its first day and prompt sizes; this was seen in the test output. Not run: live providers.
- 2026-11-05 (rate-limit wait and 503 bench, DECISIONS 061):
  - The user ran a live plan after DECISIONS 060 and shared the backend log (Groq 429, Gemini 503, OpenRouter out of window budget → whole demo plan). That was the user's run; the agent made no live calls.
  - Passed, backend (offline, same interpreter): 129 passed, 0 failed. New (4): a rate-limited window waits and asks the same provider again while the others carry on, and the plan stays with it with no cooldown recorded; a wait that doesn't fit the window budget ends the turn at once and records the Retry-After cooldown; broken output after a rate-limit retry still restarts with the next provider; a 503 (both `status_code` and genai-style `code`) cools down for 30 s. `test_hard_failures_keep_five_minute_cooldown` no longer lists 503.
  - Not run: frontend tests (no frontend change), live providers, the running app.

- 2026-11-04 (one provider writes the whole plan, DECISIONS 060):
  - Passed, backend (offline, same interpreter): 125 passed, 0 failed. New in `tests/test_auto_provider.py` (5): the reported case (first provider fails days 1–3 but manages 4–6, so the second provider writes all six days, its windows start on days 1 and 4, and the first is cooled down); a failed window cancels that provider's other windows at once; each provider gets a fresh budget (a shared one would starve the second); a cooling provider is skipped; when each provider fails a different window, the whole plan is demo with no real days. Three budget tests now spy on `attempt_provider` instead of mocking `AutoProvider.generate_json`, which plans no longer call.
  - Passed, frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` 116 passed, 0 failed. `test/lemon_plan_timeout_test.dart` now expects 25 s + 3 × 75 s × waves for `auto` (250/475/700/925 s) and one turn for a named provider (new test).
  - Not run: live providers (the real restart path and its timing), the running app, and `flutter build web` (no UI change).

- 2026-11-04 (Lemon.ai phase 1: free-text mode, guided on request, garbage gate, DECISIONS 059):
  - Passed, backend (offline, external interpreter as recorded below, venv site-packages appended): 120 passed, 0 failed. New `tests/test_chat_intake.py` (31) covers:
    - the pre-filter (noise, injection, links caught; digits, non-Latin names and real messages pass), and that a flagged message never reaches a provider;
    - one-message extraction, date shapes (ranges, year end, nights, weeks, this/next weekend), vague timing, traveler inference, kids/honeymoon interests, month names and greetings not taken as places, bare answers, corrections, picked options, confirmation only after the summary, intents;
    - `_finalize`: past, reversed and over-30-day dates, the 30-day edge, traveler bounds, budget normalisation, not-found and ambiguous places (with options), named regions, lookup failure staying unverified, the 24 h cache, `inferred` filtering;
    - AI output checked with server-owned fields ignored, auto exhaustion reporting `fallback_used`, explicit mock skipping the place check.
  - Updated: `test_chat_exhaustion_matches_explicit_mock` now uses dates relative to today (fixed November 2026 dates are in the past, and past dates are refused).
  - Passed, frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` 115 passed, 0 failed; `flutter build web --no-pub` succeeded. New `test/lemon_free_mode_test.dart` (17) covers the default mode and its greeting, restoring a saved mode, one-message briefs with defaults used in the plan, merging turns, a typed yes, rejected messages kept out of the history, plain-words and model-flagged switches, the offline/unhappy/stuck offers with "Keep typing", ambiguous places in both modes, the gear menu saving the mode, brief tags and editing one item, and the offer and choices at 360, 800 and 1440 px.
  - Updated: guided-flow tests in `lemon_redesign_test.dart`, `chat_polish_test.dart` and `page_colours_test.dart` now ask for `ChatMode.guided`, since free text is the default.
  - `flutter pub add shared_preferences` resolved and updated `pubspec.yaml`/`pubspec.lock`, then reported "Building with plugins requires symlink support" (Windows Developer Mode off). Tests and the web build passed regardless.
  - Not run: live provider calls, live Geoapify lookups, and a visual check in the running app.

- 2026-11-02 (chat polish, Lexend, hover card, centred search, DECISIONS 057):
  - Passed, frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` 98 passed, 0 failed; `flutter build web --no-pub` succeeded with the Lexend assets. New `test/chat_polish_test.dart` (9) covers:
    - the pill chat box with the send arrow inside, right of the field;
    - messages present at open don't replay, new ones rise in;
    - typing dots while `/lemon/chat` is pending, with no spinner;
    - the planning card during generation, with its first status line and browsing note, and no spinner;
    - three budget `OptionPill`s with hints and Outfit labels, where picking sets the budget;
    - interest pills filling `cta` with a tick and a count line, and toggling back;
    - no exceptions with animations off;
    - the Attractions search card centred at 1440;
    - "Explore places" filled with `ctaEdge` and a resting elevation.
  - Updated tests: the hover card tests in `page_colours_test.dart` and `lemon_personality_ui_test.dart` now expect the Fredoka title, the new invitations and no pill. The font test expects Lexend.
  - Found and fixed while testing, both real bugs, not test-only:
    1. Picking the first interest re-created the "Other interests" field, losing focus and anything typed into it, so it is now keyed (KNOWN_ISSUES).
    2. The send button only enabled on the frame after typing, so a tap in the same frame did nothing. It now enables whenever Lemon can take a message.
  - Not run: a visual check in the running app.

- 2026-11-02 (button font, height and shadow, DECISIONS 056):
  - Passed, frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` 89 passed, 0 failed. New `test/button_style_test.dart` (2) checks, under both the light and trip themes, that filled, outlined, text and "Plan with Lemon" buttons use Outfit (800 filled, 700 outlined), that enabled filled and outlined buttons have a resting elevation above 0 and disabled ones 0, and that filled buttons are at least 48 px tall. `page_colours_test.dart` now expects Outfit 800 on all three search buttons.
  - Not run: a visual check in the running app.

- 2026-11-01 (Flights search button beside the fields, DECISIONS 054):
  - Passed, frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` 87 passed, 0 failed. The `page_colours_test.dart` search-row test now checks that the Flights button sits to the right of the Travelers field, vertically centred on it, at 1440 and 800 px (it used to check for a full-width row below).
  - Not run: a visual check in the running app.

- 2026-11-01 (attractions per chip, Lemon bubbles, hover avatar, compact search, DECISIONS 053):
  - Diagnosis, read-only: the running uvicorn worker (reloaded 17:38) and `flutter run` (20:29) both post-dated the 052 edits. One GET to the local backend for Paris at 8 km returned the response the app had already cached, so it made no Geoapify call. That response showed the place mix, not the classification, was the problem (DECISIONS 053).
  - Passed, backend: 89 passed, 0 failed, offline, with the same bundled runtime command. `tests/test_places.py` now has 10 tests:
    - one request per group, with `limit=20`, the circle filter and `bias=proximity`;
    - the full category list and first entry;
    - nameless, geometry-less and non-numeric-coordinate places skipped, and malformed categories;
    - plaques last and ten kept per group;
    - a place in two groups listed once;
    - the plain-memorial rule;
    - one failed group returning the rest uncached, with a warning that omits the key;
    - every group failing (429 passed through, timeouts as 504).
  - Passed, frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` 87 passed, 0 failed.
    - `attraction_category_test.dart` (8) covers the new chip ranking: museums and theatres → Culture & Heritage; zoos, theme parks and cinemas → Entertainment; towers and memorials → Landmark & Sights; artworks → Sightseeing.
    - `page_colours_test.dart` adds: Lemon's bubble is white with a lemon edge and stripe, and the traveller's keeps its gradient; the hover card shows the full 88 × 116 avatar; Hotels and Flights search cards are capped at 940 and 1080, with Hotels' fields on one row at 1440.
    - A hit-test warning prints during `lemon_redesign_test.dart` "New shorter itinerary resets old day filter" (tap on "Day 5"). That test passes and its code wasn't touched this round.
  - Not run: live Geoapify calls (not authorized), so the real chip spread and acceptance of the Culture search's categories are unverified. Also not run: a browser check of the bubbles, avatar and search cards, and the effect of the longer plan prompt on latency.

- 2026-11-01 (attraction categories, KI-29, DECISIONS 052):
  - Passed, backend: 83 passed, 0 failed, offline. Run with the bundled runtime command from CLAUDE.md (`C:\Users\Acer\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe`, Python 3.12.14, with the venv's site-packages appended).
    - New `tests/test_places.py` has 4 tests. Like `test_photos.py`, it uses a fake `config` and fresh router imports, with Geoapify as an `httpx.MockTransport` and `_geocode_city` stubbed. It checks:
      - `categories` holds the full list and `category` the first entry;
      - nameless, empty-name and geometry-less places are skipped;
      - a missing or non-list `categories` gives `[]`, and non-string entries are dropped;
      - the request's `categories` includes `heritage` and the other three, with `limit=20` and the circle filter for 5 km.
  - Passed, frontend: `flutter analyze --no-pub` clean; `flutter test --no-pub` 87 passed, 0 failed.
    - New `test/attraction_category_test.dart` has 8 tests. It covers a museum → Entertainment, a castle with `heritage` and `tourism.sights` → Culture & Heritage, `culture` → Culture & Heritage, a viewpoint and `tourism.attraction` → Landmark & Sights, and unmatched or empty lists → Sightseeing. It also covers a legacy payload with only `category`, a bare payload, dropped non-string entries, and prefix-only matching.
  - Not run: any live Geoapify call (not authorized), so Geoapify's real category order and how the chips fill for real cities are unverified. Also not run: a running backend or browser check. The prompt-length effect on `/lemon/plan` was not measured.

- 2026-11-01 (result card colour roles, Lemon hover card, DECISIONS 051):
  - Passed: `flutter analyze --no-pub` clean; `flutter test --no-pub` 79 passed, 0 failed.
  - `page_colours_test.dart` checks:
    - Hotel and attraction icon tiles are all `lemonAccent`; the three fake attractions give three tiles.
    - Flight carrier circles are all `cta`. A test-only fake gives three different airline codes, which per-airline colours would have told apart. "Direct" pills are `lemonAccent` and stop pills `sand`.
    - Lemon's hover card is checked under a simulated mouse hover: the title is in `sandInk`, the invitation in Nunito `sorbetInk`, a gradient is behind it, the call-to-action pill is `cta`, and a tap opens the chat.
  - The attraction rotation test and the `softTones` test from 049 were replaced, as those colours are gone.
  - Not run: viewing the app in a browser; backend (no backend change).

- 2026-11-01 (Nunito in the chat, DECISIONS 050):
  - Passed: `flutter analyze --no-pub` clean; `flutter test --no-pub` 78 passed, 0 failed; `flutter build web --no-pub` built, with all four Nunito files in `build/web/assets/assets/fonts` and a `Nunito` family in `FontManifest.json`.
  - The four downloaded TTFs were checked for the TrueType header (`00 01 00 00`) before being copied into `assets/fonts`.
  - New test in `page_colours_test.dart`: the bot and traveller bubbles resolve to Nunito, and so does the typed text in the destination, travellers and interests boxes (weight 600 checked on the destination box).
  - Not tested: how Nunito actually looks. Widget tests do not load real font files, so they check only the font family name. Not run: viewing in a browser; backend (no backend change).

- 2026-11-01 (attraction tile colours, compact one-field search, nav tab size, DECISIONS 049):
  - Passed: `flutter analyze --no-pub` clean; `flutter test --no-pub` 77 passed, 0 failed.
  - New in `page_colours_test.dart`:
    - Three attraction results (two "Sightseeing") show one tile in each of the sky blue, lemon and sand accents.
    - The Attractions search card is at most 760 px wide at 1440 px, while the Hotels card is wider than 1000 px.
  - The nav tab size change is covered only by the existing 360, 800 and 1440 px layout tests, which raised no errors.
  - Not run: viewing the app in a browser; backend (no backend change).

- 2026-11-01 (search-page colours only, button revert, chat bubbles, KI-28, DECISIONS 048):
  - Passed: `flutter analyze --no-pub` clean; `flutter test --no-pub` 75 passed, 0 failed.
  - `page_colours_test.dart` checks:
    - At 360, 800 and 1440 px, Flights has `SearchButton` (filled `cta`, Outfit 800), and Hotels and Attractions have the theme pill (Outfit 700); all three are without `PageTone` and raise no layout errors.
    - At 1440 px, the Hotels and Attractions buttons are no taller than the fields, and the Flights button spans the row under them.
    - The three search pages at 800 and 1100 px with 1.6x text raise no errors at all; the earlier `ResultsBanner` exception filter was removed.
    - `ResultsBanner` is exactly 150 px at normal text and taller, without errors, at 2x.
    - The chat bubble gradients: Lemon lemon to sand, traveller sky blue to lilac.
  - `page_redesign_test.dart` again expects four different day colours.
  - Not run: viewing the app in a browser; backend (no backend change).

- 2026-11-01 (three colours, search button, Discover hero font, DECISIONS 047):
  - Passed: `flutter analyze --no-pub` clean; `flutter test --no-pub` 73 passed, 0 failed.
  - `page_colours_test.dart` checks:
    - Flights, Hotels and Attractions at 360, 800 and 1440 px: no layout errors and no `PageTone`; the search button is filled with `cta`, its label is Outfit 800, and it is at least 66 px tall.
    - At 1440 px, the Hotels and Attractions buttons share the field's top and height and sit to its right; the Flights button spans the field row underneath it.
    - `softTones` is exactly sky blue, lemon and sand.
    - The Discover hero's eyebrow, subtitle, buttons and pills resolve to Outfit, and the title stays Unbounded.
    - The three search pages at 800 and 1100 px with 1.6x text and animations off raise no layout errors apart from the older `ResultsBanner` overflow (KI-28).
  - `page_redesign_test.dart` now expects three day colours, with day 4 matching day 1.
  - A first version of the large-text test failed with an overflow on Attractions at 800 px. Part was the new row (fixed with `searchRowFits`), and the rest was `ResultsBanner`, unchanged since the last commit. A later version hung the runner because it called `expect` while `FlutterError.onError` was replaced; it was rewritten to restore the handler first.
  - Widths in tests use the test font, whose letters are wider than Outfit's, so real buttons are narrower than in tests.
  - Not run: viewing the app in a browser; backend (no backend change).

- 2026-11-01 (sky blue revert, Outfit controls, shuffled tips, DECISIONS 046):
  - Passed: `flutter analyze --no-pub` clean; `flutter test --no-pub` 69 passed, 0 failed.
  - `page_colours_test.dart`: the search-button test now checks that Flights, Hotels and Attractions keep the theme's sky blue fill, have no `PageTone`, and render the button label in Outfit 700. A new unit test checks that the tip labels for 30 days have no repeats within a day, differ between neighbouring days, vary in their first label and are stable.
  - `page_redesign_test.dart` and `lemon_redesign_test.dart` now find the first tip by `tipLabelFor(1, 1)` instead of a fixed label.
  - Not tested: the Outfit font on the dropdown values, "Copy itinerary" and nav tabs (set in source only); how the weights look in a browser.
  - Not run: viewing the app in a browser; backend (no backend change).

- 2026-11-01 (page colours and chat panel, DECISIONS 044 and 045):
  - Passed: `flutter analyze --no-pub` clean; `flutter test --no-pub` 68 passed, 0 failed.
  - New `test/page_colours_test.dart` has 7 tests:
    - the Hotels and Attractions search buttons use the page colour, and Flights keeps the theme;
    - "Plan with Lemon" is sand on Hotels and Attractions, opens Lemon, and is hidden without a callback;
    - the pre-plan itinerary renders and opens Lemon at 360, 800 and 1440 px;
    - the chat header shows the lemon badge, and the step semantics read done, current step and to do;
    - the pre-plan page at 360 px and the chat panel at 320 px raise no layout errors with text at 1.6x and animations off.
  - The off-screen tap warning in `lemon_redesign_test.dart` (Day 5) predates this change. Checked by rerunning that file with the changes stashed.
  - Contrast was computed from hex values, not measured on screen. Lowest pairs: field outlines about 3.0–3.6:1 on white; page-deep labels 5.6:1 and above.
  - Not run: viewing the app in a browser; backend (no backend change).

- 2026-10-31 (Fredoka 700 wordmark, search-field slots): `flutter analyze --no-pub` clean; `flutter test --no-pub` 61 passed, 0 failed. `flights_view_test.dart` "Stale selection stays within picker and search bounds" first failed (taps missed "Find Flights" and the date field, off-screen at 800×600 after the fields grew); fixed with `ensureVisible` before each tap. The wordmark and a row of search fields were rendered to PNG with the real fonts in throwaway golden tests (deleted afterwards) and inspected. Not run: browser viewing.

- 2026-10-31 (sparkle icons and search-field border): `flutter analyze --no-pub` clean; `flutter test --no-pub` 61 passed, 0 failed (same off-screen Day 5 tap warning). No new tests. Not run: browser viewing of the new icons or the single-outline search fields.

- 2026-10-31 (palette and wordmark, DECISIONS 043): `flutter analyze --no-pub` clean; `flutter test --no-pub` 61 passed, 0 failed, run twice (new `test/lemon_brand_test.dart` 2: semantics label "LemonTrip", wave plays once then stops scheduling frames; reduced motion schedules no frames). Two existing tests now find the wordmark by type instead of the text "LemonTrip" (its "i" is a dotless ı). Contrast of every new text pair computed from hex values (lowest: secondary text on the sky blue chip 4.6:1; wave letters 3.5:1, large bold text). Not run: viewing the app in a browser, so the lemon's exact position over the "i" and the wave timing are unverified on screen; backend (no backend change).

- 2026-10-31 (provider timing, DECISIONS 042): backend offline suite 79 run, 79 passed, three consecutive runs (from 56: +7 cooldown-kind tests, +4 scaled-budget tests, +12 streaming tests; four existing tests updated for the 30 s timeout cooldown and the removed 25 s plan attempt cap). New tests cover: 401/403/404/503/missing key → 300 s; invalid JSON and wrong shape → 30 s; SDK timeout → 30 s; 429 Retry-After in seconds, milliseconds and HTTP-date form, missing/junk → 300 s, cap 3600 s, floor 1 s; budget-only timeout → no cooldown; budget table 1–30 days; every window of a 30-day trip gets ~75 s; later waves not starved; overall cap; slow-but-steady stream succeeds and returns the exact joined JSON; stalled stream cut off and next provider runs; empty chunks count as activity; first-chunk allowance; total budget still bounds endless streams; mid-stream 429; real Groq/OpenRouter adapters (loaded against fake `openai`/`config` modules) stream with `max_retries=0`; real Gemini adapter keeps the event loop running while its SDK blocks and a stalled Gemini stream is cut off in under 1 s. Frontend: `flutter analyze --no-pub` clean, `flutter test --no-pub` 59 passed, 0 failed (new `test/lemon_plan_timeout_test.dart` 3: wave table, daylight-saving range, malformed dates); not rerun after the streaming step, which changed no frontend code. **Not run:** any live provider call (no `tools/diagnose_providers.py`), a real long plan in the browser. The starvation test's failure on the old code was reasoned, not executed.

- 2026-10-31 (chat step buttons, DECISIONS 041): analyzer clean; `flutter test --no-pub` 56 passed, 0 failed, same off-screen tap warning as below. One test updated for the renamed "Go with these interests" button. Not run: browser viewing.
- 2026-10-31 (KI-26 contrast and focus ring, DECISIONS 040): frontend analyzer clean; `flutter test --no-pub` 56 passed, 0 failed. The run prints one "tap() would not hit test" warning from `lemon_redesign_test.dart` "New shorter itinerary resets old day filter" (a Day 5 chip off-screen at 800×600); the test passes and the edits do not touch that layout, but it was not checked against the earlier code. Contrast ratios were computed from hex values, not measured on screen. No new tests for the focus ring. Not run: browser viewing, keyboard-only pass, screen reader, backend (no backend change).

- 2026-10-24 (Geoapify geocoding, KI-25): backend offline suite 56 run, 56 passed (new `GeocodeTests` in `test_photos.py`: region beats a same-named town abroad and is searched by boundary; prefecture prefers its own city via a second city-only lookup; streets skipped; Geoapify failure falls back to OpenWeatherMap; no results is 404 without fallback; fakes now serve Geoapify geocoding). Frontend unchanged, not rerun. Live against the user's backend: hotels/airports/weather/photos for Bali resolve to Indonesia (DPS, hotels around the island), Osaka hotels are central, 13 other places resolve to the expected country. A temporary sanitized debug route (`/weather/_debug_geocode`) was used to inspect Geoapify candidates and then removed (404 confirmed).
- 2026-10-24 (backend fixes, trip-following tabs): frontend analyzer clean; `flutter test --no-pub` 56 passed, 0 failed (new `test/trip_context_test.dart` 4 passed: hotels/attractions start on the trip, keep user edits, follow a new plan; defaults without a trip; flights use trip date/party/nearest airport and the chips; no airport → note and no search; plus a `latestTrip` assertion in the guided-plan test). Backend offline suite 51 run, 51 passed (budget-matching fix; new `tests/test_airports.py` 6; new upstream timeout/outage/malformed-item tests in `test_photos.py`; flight 422 validation; generic Lemon 502 details and chat request bounds in `test_auto_provider.py`). Live, against the user's running backend: `GET /airports/search` returned HND/NRT for Tokyo, ITM/UKB/KIX for Kyoto, CDG/LBG/ORY for Paris; Bali returned Bhutanese airports (KI-25), and `/hotels/search?city=Bali` returned Bhutan hotels. Not run: `main.py` import (it loads `.env`), browser view of the Flights/Hotels/Attractions trip behaviour.
- 2026-10-24 (stale frontend tests repaired): frontend analyzer clean; `flutter test --no-pub` 52 passed, 0 failed. The four failures were stale tests, not regressions: two launcher tests expected the old invitation copy (now "Turn your dream travel plan into an itinerary!"); the chat-size test tapped the removed "Enlarge/Shrink chat" buttons and now drags the "Drag to resize chat" corner grip; the calendar test drove `CalendarDatePicker`, which `TripDateDialog` no longer uses, and now taps the dialog's own day cells by full-date label. `TripDateDialog` now says "1 day" instead of "1 days". Backend not rerun (no backend change). Not run: browser view of the resize grip or calendar.
- 2026-10-20 (Pixabay photos on every page, hero slideshow): frontend analyzer clean; `flutter test --no-pub` 48 passed, 4 failed (same four known stale tests); `test/country_photo_test.dart` 7 passed (itinerary, hotels and flights credit a country photo; bundled photos win; failures stay plain and are retried; hero loads featured photos; service URL completion). Backend offline suite 42 run, 41 passed, 1 failed (known); new tests cover the flight cache, `arrival_city` and `/photos/featured`. Not run: live Pixabay, the slideshow in a browser.
- 2026-10-20 (API caching and Pixabay photos): frontend analyzer clean; `flutter test --no-pub` 44 passed, 4 failed (the same four known stale tests); new `test/country_photo_test.dart` 3 passed. Backend offline suite 40 run, 39 passed, 1 failed (known `test_chat_exhaustion_matches_explicit_mock`); new `tests/test_photos.py` 8 passed (cache hits, expiry, eviction, error retry, shared concurrent fetch surviving a timeout; per-country photo search, travel-category fallback, image proxy downloads once, 429 without key leak, 503 without key; forecast/hotel/geocode reuse). `tests/test_flights.py` now clears the flight cache in `setUp`. Not run: live Pixabay, OpenWeatherMap, Geoapify or Duffel calls; browser view of a Pixabay banner.
- Frontend: latest run 2026-10-18 (trip-page typography): analyzer clean, 41 passed, 4 failed (four known stale tests). Earlier: 36 passed (Expressive UI checks, 2026-10-17). The four failures predate this change; three expect a removed launcher invitation or "Enlarge chat" tooltip; the calendar failure (`Bad state: No element`) was not investigated.
- Backend: latest run 2026-10-18: 32 run, 31 passed, 1 failed (known `test_chat_exhaustion_matches_explicit_mock`). Live prompt tone not verified.
- Not verified: live provider generation and tone, live travel APIs, interactive browser/Android visual acceptance, production web build of current source.

How to run:

- Frontend, from `travel_planner_frontend/`: `flutter analyze --no-pub`, `flutter test --no-pub`, a single file with `flutter test --no-pub test/<file>.dart`, or a single test with `--plain-name "<name>"`. In the agent sandbox Flutter can fail SDK ownership checks; the same command has passed outside the sandbox without changing Git trust settings.
- Backend: the project venv is broken (KI-07). Use the bundled-runtime command under "Auto repair verification" below; with a working interpreter, run `python -m unittest discover -s tests -v` from `travel_backend/`.

## Flight date repair — 2026-10-08

Passed: `flutter test --no-pub test/flights_view_test.dart` (four widget tests). Injected clock and recording API service verify the first request and picker bounds across ordinary, year-end, and leap-year dates, stale-date searches after time advances, and selection after a backward clock change. No external requests or dependency installation.

The initial sandbox run failed Flutter SDK ownership checks; the same command passed outside the sandbox without changing Git trust settings. Full app smoke test and live flight API were not rerun; existing KI-16 layout issues remain outside this change.

Also passed: `flutter analyze --no-pub lib/screens/views/flights_view.dart test/flights_view_test.dart` (no issues) and `git diff --check` (line-ending warnings only).

## Documentation verification — 2026-10-08

- Inspected routers, models, provider factory/fallback, itinerary/chat services, frontend controller/services/models, and existing smoke test.
- Compared API field names/defaults/ranges and provider names against actual source.
- Checked documented source locations; explicitly recorded the missing environment template.
- Confirmed `.env` and `README.old.md.bak` are ignored using `git check-ignore`; did not read `.env` or credentials.
- Found Flutter/Dart launchers using Get-Command, without running SDK initialization.
- Existing `travel_backend/venv/Scripts/python.exe --version` failed: the base Python executable is missing. Python was not found on PATH.
- Local Markdown links in the root documentation and seven new docs resolved successfully; Git whitespace checks on the two updated READMEs passed (only line-ending conversion warnings).

No backend API calls, real provider calls, dependency installation, Flutter builds, or application test runs were performed. Documentation checks do not establish runtime health. Existing uncommitted source changes were preserved.

## Documentation checks

From the project root in PowerShell:

```powershell
git diff --check -- README.md travel_backend/README.md
git status --short
git check-ignore travel_backend/.env README.old.md.bak
```

Verify Markdown links and referenced files without opening secrets. New untracked documents need separate content/link review because ordinary git diff does not include them.

## Backend setup prerequisite

Repair/install an appropriate Python interpreter in a separately authorized environment task. After repair, the intended commands from the project root are:

```powershell
Set-Location .\travel_backend
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
.\.venv\Scripts\python.exe -m uvicorn main:app --reload
```

These are unexecuted setup instructions. A secret-free `travel_backend/.env.example` is now available; copy it only when no `.env` exists. Do not overwrite existing credential files or load them for an offline verification run.

## Proposed isolated backend checks

The initial inventory found no backend test suite; subsequent repairs added travel_backend/tests/test_auto_provider.py. Tests substitute settings and HTTP/provider clients so they neither load the user's `.env` nor make external requests.

1. Validate health and request/response shapes using a test client.
2. Exercise explicit mock chat: greeting, destination, dates, travelers, budget, interests/no preference, confirmation, and corrections.
3. Stub weather and attractions before testing mock itinerary generation; a mock provider alone does not prevent external context lookups.
4. Test frontend-selected `auto` through the factory and both Lemon routes (done offline on 2026-10-08; unknown provider names return 502).
5. Test constructor failures, provider-call failures, cooldown, all-real-provider failure, malformed JSON, and chat-compatible fallback separately.
6. Test direct attraction context collection with a numeric radius, request validation, and transport-error handling.

## Frontend checks

After dependencies/toolchain are ready, from the project root:

```powershell
Set-Location .\travel_planner_frontend
flutter analyze
flutter test
flutter run -d chrome
```

Original 2026-10-08 note: these commands were not run for that Markdown-only task. Since then the suite has grown to multiple widget-test files (see Current status). `test/widget_test.dart` is now a smoke test asserting that LemonTrip appears. Travel views initiate data loading; tests inject fake services rather than assume widget tests establish live backend correctness.

Proposed manual scenarios: navigation, chat date prompts, completed itinerary, retry after failures, dynamic flight date bounds, and visible distinction between demo and external data. Record devices and exact checks when performed.

## Unverified claims

Current live provider/model availability, account quota/funding, external API success, Flutter build compatibility, and historical service-retirement claims are unverified. Earlier backend README success reports are historical notes, not results from this session.

## Auto repair verification — 2026-10-08

Passed: eight unittest cases in `travel_backend/tests/test_auto_provider.py`, covering factory lookup, constructor/call/JSON/schema failures, priority, cooldown skip/expiry, actual plan provider attribution, exhausted chat/plan fallback, invalid mock output, and HTTP chat/plan success plus unknown-provider 502.

Used the existing bundled Python runtime with existing backend site-packages appended for FastAPI/httpx; no installation or project environment repair. Tests substitute SDK adapter modules and weather/attraction modules before service imports, so configuration, credentials, and external services are never loaded.

Reproduction from the project root on this machine:

```powershell
& 'C:\Users\Acer\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe' -c "import sys, unittest; sys.path.insert(0, 'travel_backend'); sys.path.append('travel_backend/venv/Lib/site-packages'); suite = unittest.defaultTestLoader.discover('travel_backend/tests'); result = unittest.TextTestRunner(verbosity=2).run(suite); sys.exit(not result.wasSuccessful())"
```

Not run: live SDK/provider requests, full configured application startup, Flutter checks. The project venv remains broken (KI-07). An initial bundled-runtime dependency probe lacked FastAPI; existing project packages supplied it for the passing tests. These isolated tests do not establish production SDK compatibility.

## Provider diagnostics execution — 2026-10-08

Passed: py_compile for diagnostics.py and auto_provider.py; 10 isolated unittest cases including input redaction, status classification, and validation-stage logging; git diff --check; flutter build web --no-pub.

Live runner: travel_backend/tools/diagnose_providers.py, launched from travel_backend with the installed Python 3.11 executable and existing venv packages. Normal application settings were used only for authorized execution; no credential files or keys were inspected or printed. Full app started under TestClient: /health 200 and mock /lemon/chat 200. Synthetic provider service calls used Osaka and 2026-10-15.

Run 1: Groq passed in 2.48s, Gemini 404 in 0.61s, auto/Groq passed in 1.50s. Run 2: Groq passed in 1.69s, Gemini 404 in 0.55s; auto chain Groq 429 → Gemini 404 → OpenRouter success in 34.72s. Live calls consume quota; the runner is opt-in and has a 50-second diagnostic-only deadline. No production timeout changes. No original Groq ValidationError reproduced.

Failed: flutter test --no-pub (existing smoke test, five exceptions including RenderFlex overflows). Initial sandbox Flutter build failed SDK ownership checks; escalated build passed without changing Git trust settings. Project venv launcher failed; bundled-runtime live SDK probe failed jiter import; installed Python 3.11 succeeded outside sandbox.

Not performed: interactive browser UI verification or live itinerary generation. No dependencies installed.

Gemini follow-up: read-only metadata lookup for the configured model succeeded and advertised generateContent support. Model listing returned HTTP 501. A minimal hello generation request, without Lemon prompts or JSON configuration, still returned HTTP 404. This reproduces the failure independently of Lemon response validation, but does not establish the upstream cause or prove the model is retired. Added tools/diagnose_gemini_models.py; initial cleanup call was incompatible with installed SDK, then corrected to conditional cleanup and rerun successfully. No model/configuration changes made.

## Auto chat deadline verification — 2026-10-08

Passed: 17 offline unittest cases (10 prior plus 7 deadline/cleanup cases), Python compilation, and git diff --check. New coverage: timed-out provider cancellation/close followed by success; remaining-budget truncation with later provider skipped; local chat response after timeout and exact 9/30 configuration; caller cancellation propagation without fallback/cooldown; cancellation-resistant task does not hold up response; cleanup failure preserves success; stalled cleanup is bounded. Timing tests use shortened budgets and scheduling tolerance, without network or credentials.

An intermediate total-budget test exposed an early timer wake at platform timer resolution; consuming the final allocated timeout now exhausts the budget explicitly. Final suite passes. Live SDK deadline behavior, interactive frontend checks, and frontend builds were not rerun for this backend-only change. Existing Flutter layout failures are unrelated.

## Hotel details repair — 2026-10-08

Passed: `flutter test --no-pub test/hotels_view_test.dart` (three offline tests): successful listing presentation, missing address, absence of invented deal/rating UI, empty results, HTTP/malformed/transport/timeout failures, and retry recovery. Initial card overflow was corrected by removing fixed card height; rerun passed. Flutter required execution outside the sandbox due to SDK ownership checks. No dependency installation.

Not run: live hotel API and full app smoke test (existing KI-16). Backend contract unchanged.

Also passed: focused Flutter analysis of the three changed source files and hotel test file (no issues); git diff --check (line-ending warnings only).

## Environment template — 2026-10-08

Passed: static comparison of all 14 `.env.example` assignments with `config.py` declarations/defaults, duplicate detection, and blank checks for all six API keys. Git confirms `.env` is ignored and `.env.example` is visible as an untracked file. README whitespace checks passed. Checks read source and the public template only; configuration was not imported and the private `.env` was not opened or modified.

Not run: fresh environment setup, application startup, or live provider requests. No runtime code/dependency changes.
## Remaining review fixes — 2026-10-08

Passed: 20 offline backend unittest cases with the bundled Python runtime and existing packages (`-B`, without credential/configuration imports); 11 focused Flutter tests across travel_results_test.dart, flights_view_test.dart, and hotels_view_test.dart; focused Flutter analysis of travel service/models, flight/attraction views, and the new test file (no issues).

New backend checks verify numeric attraction radius and context in the prompt, bounded slow-context/provider fallback, and plan budget configuration. Frontend checks verify empty responses, HTTP/JSON/transport failures, URL encoding, and error-to-retry recovery for flights and attractions. Existing hotel and flight-date regressions still pass.

Flutter's initial sandbox test failed SDK ownership checks; the same focused command passed with approved execution outside the sandbox. No Git trust settings, dependencies, credentials, or provider models were changed. No live requests, full-app smoke test, or production build were run in this repair; the previously recorded full-app layout issue remains outside scope.

## LemonTrip first UI/UX batch — 2026-10-16

Passed: all 22 Flutter tests, including the formerly failing app smoke test. New tests exercise explicit confirmation, structured preference preservation, chat and generation retries without duplicate turns, invalid field guards, busy submission/draft preservation across panel recreation, interests with Other, itinerary day-filter reset, and dashboard/assistant layouts at 360, 800, and 1440px. Test services are fake; no live APIs were called.

Passed: all 23 isolated backend tests using the existing bundled runtime and existing site-packages, with provider/context stubs. Three new validation tests cover selected preferences, invalid dates/ranges/budget/destination/interests, and same-day/30-day boundaries. No private configuration or credentials were loaded.

Passed: Flutter web production build (`flutter build web --no-pub`), including its Wasm dry run. `git diff --check` passed with line-ending warnings only. The new test fixture initially had an async conditional return type error; it was corrected and the final full suite passed. Analyzer style warnings were corrected with brace-only fixes.

Not performed: interactive browser visual review, live AI generation, photo-provider integration, Android/macOS release builds, exhaustive accessibility checks, or deployment. Source edits after the production build started were limited to assistant editing/recovery details and brace fixes; final source is covered by the full Flutter test rerun. Rebuild before deploying. No dependencies were installed; pre-existing pubspec.lock edits were preserved.

Final frontend analyzer: flutter analyze --no-pub passed with no issues after all source edits.

## Brighter UI refinement - 2026-10-16

Final flutter test --no-pub: all 24 tests pass. Added phone/desktop itinerary card placement and tip expansion checks. Final flutter analyze --no-pub: no issues found. An intermediate tip-background assertion was fixed by removing the opaque decoration over Material; rerun passed. Source formatting passed after correcting an intermediate text encoding issue. No new production web build or interactive browser visual review performed for this refinement. Backend unchanged in this batch.

## Desktop browser visual review - 2026-10-16

Started current source with flutter run -d web-server --web-hostname 127.0.0.1 --web-port 5187 --no-pub. Inspected actual browser rendering at 1440x1000 and 1920x1080. Completed destination, dates, traveler, budget, interests, explicit generation and View itinerary for a three-day Bali sample; expanded an activity tip. Confirmed proportionate mascot portrait and side-by-side day cards, but found inconsistent activity widths and remaining density/crop issues documented in KNOWN_ISSUES.md. No application source changes in this review. Preview left running for the user; no new test/build claims.
## Six-point refinement verification - 2026-10-16

Passed: flutter test --no-pub (28 tests), flutter analyze --no-pub (no issues), isolated backend unittest suite (27 tests) with bundled Python and pre-existing packages. No secrets/config imported by the offline test harness. New regressions cover numeric traveler entry, anchored calendar edits, mixed-note card widths, reduced motion, 30-day demo coverage, ordered 11-day assembly with concurrent/out-of-order completion, and rejection of partial/missing-date/empty-activity results. Intermediate syntax and outdated-fixture failures were corrected before final successful runs.

No production web build or live long-trip provider validation for this batch. A new frontend dev server compiled successfully, but was stopped when the user asked to test locally; no claim of final visual acceptance. The user should restart frontend and backend and inspect the portrait/calendar/dashboard locally.

## Interaction polish checks - 2026-10-17

Passed: full frontend suite (31 tests), backend offline suite (27 tests), focused physical Enter check after adding an input-composition guard. New tests cover physical Enter, Shift+Enter not sending, busy draft retention, enlarge/shrink with draft preservation, hover scale and reduced-motion bypass. Backend tests assert updated attempt/deadline values while retaining bounded fallback coverage. A formatting-only lint was corrected afterward. No browser or live-provider test was run for this batch, per user preference; no production web build.
Final flutter analyze --no-pub: no issues found. git diff --check passed.

## Greeting and portrait checkpoint - 2026-10-17

Full flutter test --no-pub passed all 32 tests; dart format passed. New coverage checks three distinct local greetings, no provider calls for greetings/obvious noise, and retained destination/date step after invalid input. Final analysis, backend tests for prompt changes, and visual avatar confirmation were not run before the user's requested pause. Previous batch's clean analysis/backend results must not be treated as verification of these latest edits.

## Resumed recovery verification - 2026-10-17

Backend offline suite: 28 passed, including invalid mock destination recovery to a Unicode place name. Frontend suite at the prior checkpoint: 32 passed; subsequent frontend change was brace-only lint correction. git diff --check passed before documentation update. No live-provider, image-quality or browser verification this session.
Final flutter analyze --no-pub: no issues found after brace correction.

## Expressive UI checks - 2026-10-17

`flutter analyze --no-pub`: no issues. `flutter test --no-pub`: 36 tests passed. New coverage exercises launcher invitation rotation, no accidental opening on hover, keyboard activation, reduced-motion bypass, direct touch activation and desktop layout. Existing layout tests cover 360/800/1440 widths. `git diff --check`: passed. No browser or live-provider session was run; user will review locally. Backend unchanged in this batch.

## Sky Mint redesign - 2026-10-18

Baseline before edits: `flutter test --no-pub` 32 passed, 4 failed (the four known stale tests). After edits: `flutter analyze --no-pub` no issues; `flutter test --no-pub` 32 passed, 4 failed (same four). One new 360px overflow in the hero checklist was found by the suite and fixed before the final run. `git diff --check`: line-ending warnings only. Bundled photos load in widget tests. Not run: browser/Android visual review, `flutter build web`, live providers. Contrast ratios are computed, not measured in-app.

## Flight timeout fix - 2026-10-18

Backend (bundled interpreter + venv site-packages, offline): new `tests/test_flights.py` 4 passed (timeout → 504, connect error → 502, Duffel 422 passed through, incomplete offer skipped and read timeout > 15 s). Existing suites: 28 run, 27 passed, 1 failed (`test_chat_exhaustion_matches_explicit_mock`), and it fails the same way without the new file. Frontend: `flutter analyze --no-pub` no issues; `flights_view_test.dart` + `travel_results_test.dart` 8 passed. Not run: a live Duffel search.

## Launcher, hero spacing and endless idle motion - 2026-10-18

Collapsed launcher now shares the expanded card's white surface and mint border; hero greeting bubble inset 32 px from the top with a 32 px gap from the headline; Lemon's float, pulse and hero zoom loop endlessly in the app (tests limit them via `test/flutter_test_config.dart`). `flutter analyze --no-pub` no issues; `flutter test --no-pub` 32 passed, 4 failed (same four known stale tests). Not reviewed visually.

## Roboto headings on search/itinerary views - 2026-10-18

`flutter analyze --no-pub` no issues; `flutter test --no-pub` 32 passed, 4 failed (same four known stale tests). Not reviewed visually.

## Redesigned search and itinerary pages - 2026-10-18

`flutter analyze --no-pub` no issues. `flutter test --no-pub` 41 passed, 4 failed (the same four known stale tests). New `test/page_redesign_test.dart` (9 tests): Flights banner, tip, route banner, single "Lowest price" tag and "Plan with Lemon" at 360/800/1440 px; Hotels and Attractions results and the category filter at those widths; four itinerary days get four different header colours and the tip label is at least 15 px; `LemonCircle` uses the given background; photos only match the right places. Existing tests changed only for the taller pages: `hotels_view_test.dart` scrolls to Retry, the 360 px itinerary test scrolls to the tip, and the tip-width test waits for entrance animations. A 360 px overflow in Lemon's tip bubble was found by the suite and fixed. Not run: visual review in a browser, live providers.

## Trip-page typography - 2026-10-18

`flutter analyze --no-pub` no issues; `flutter test --no-pub` 41 passed, 4 failed (the same four known stale tests: two launcher-invitation tests in `lemon_personality_ui_test.dart`, "Desktop chat expands without losing its draft" and the calendar end-edit test in `lemon_redesign_test.dart`). Two tests broke because larger Caveat tips made the pages taller, and were fixed to scroll to their tap target first: the flights retry test in `travel_results_test.dart` and the category chip tap in `page_redesign_test.dart` at 360 px. Widget tests render with the test font, so the real Unbounded/Outfit/Caveat glyph widths are not exercised. Not run: visual review in a browser.

## Nav bar, bubble tails and quick routes - 2026-10-18

`flutter analyze --no-pub` no issues; `flutter test --no-pub` 41 passed, 4 failed (same four known stale tests). The quick-route clipping was diagnosed from the user's screenshot and the label glyph, not reproduced in a browser; visual review not run.

## Fredoka tips and livelier itinerary voice - 2026-10-18

Frontend: `flutter analyze --no-pub` no issues; `flutter test --no-pub` 41 passed, 4 failed (same four known stale tests). Backend: isolated offline unittest suite (external interpreter, see "How to run") 32 run, 31 passed, 1 failed — `test_chat_exhaustion_matches_explicit_mock` (`budget_level` != `confirm`), already recorded in KNOWN_ISSUES as failing before these changes. The prompt change is not covered by offline tests; live generation tone not run.

## Bubble tails toward Lemon's head - 2026-10-18

`flutter analyze --no-pub` no issues; `flutter test --no-pub` 41 passed, 4 failed (same four known stale tests). Visual placement against the avatar artwork not checked in a browser.

## Discover typography trial and mint nav bar - 2026-10-19

`flutter analyze --no-pub` no issues; `flutter test --no-pub` 41 passed, 4 failed (same four known stale tests), run after the Discover font change; the nav colour change is a constant swap and was not rerun separately. Visual review not run.
