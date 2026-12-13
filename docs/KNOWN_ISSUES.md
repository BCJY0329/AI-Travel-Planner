# Known issues

## Verification basis

Source-inspected on 2026-10-08 against the current working tree. The initial review made no application fixes; subsequent repairs are recorded below, and the dated sections are chronological (later entries supersede earlier ones).

**Open as of 2026-12-13, later:** KI-44's "tests behind the code" is resolved: the 088 chat-flow tests are updated and pass (TESTING 2026-12-13, later). Four 088 behaviours wait on the user (TASKS 2026-12-13, later): same-name places hidden behind the guided-mode offer, a quiet hotel default after a failed hotel check, a first-message "plan it" still asking the spots question, and the undo wording.

**Earlier, as of 2026-12-13:** unchanged by DECISIONS 090 (luggage icon removed, minimalist itinerary start page; tested and seen by the user, no new issues). 088 still has its chat-flow tests to update.

**Earlier, as of 2026-12-12 (DECISIONS 088 and 089 in progress):** as below, plus KI-44. The 088 code is written but its tests aren't updated yet, so the frontend suite is expected to have failures until the next session (TASKS 2026-12-12).

## Open-ended free text and navy buttons: known limits (KI-44) — 2026-12-12

**Open (DECISIONS 088, 089).**
- **Tests behind the code** (resolved 2026-12-13, later: tests updated, about 15 new ones; see TESTING). The 088 flow changes have no new tests. Existing free-text tests that expect the old spots step, the removed buttons or the old "Got it!" text haven't been updated. Treat 088 as untested until the next session.
- **Typed answers are pattern matches.** Each suggested reply's typed form is an on-device regex ("you pick", "not sure", "add to mine", "let's go"…). Wording outside the patterns goes to the chat model as before, which may read it differently. "No" on the hotel question means Lemon picks; "yes" asks for the name.
- **Passed-over questions default quietly.** If the traveller talks about something else, the hotel goes to Lemon and the spots to none, without asking again. The brief and Lemon's brief message say so, but someone who meant to answer later has to change it on the brief. A heuristic decides whether to show the model's reply in that turn: it's hidden if it mentions "hotel".
- **"Undo that" is one step and short-lived.** It only works right after a change, until the next message. It doesn't cover planned itineraries (they have their own Undo), media findings or the spots step's taps.
- **Motion not everywhere.** Dialog buttons and a few small buttons get the navy colours but not the hover lift and press shrink. The guided budget and pace option cards keep their pale selected state.
- **Not seen in the running app.** Neither the navy look nor the new flow has been seen in the real app; only a scratch comparison copy of the colours was.

**Earlier, as of 2026-12-06 (after DECISIONS 080):** as below, plus KI-43 (chat restyle). DECISIONS 080 is tested with widget tests only and hasn't been seen in the running app.

## Chat restyle: known limits (KI-43) — 2026-12-06

**Open, by design for now (DECISIONS 080).**
- **The dim covers the page while the chat is open on wide screens.** Browsing while a plan builds now means minimising the chat first (a tap on the dim does it; the plan keeps building).
- **Emoji on Lemon's yellow bubbles** are a little quieter than on the old white ones (055 chose white for that reason); the user chose the yellow.
- **Header buttons wrap under Lemon's name** on narrow screens or with large text; they then sit at the start of their line, not the end.
- **Controls scroll with the messages** (on a white card), not in a fixed tray; on a short screen the current step's buttons can be scrolled away like before.

**Earlier, as of 2026-12-06 (after DECISIONS 079):** as below; KI-42 (hotels) is updated for 079. DECISIONS 079 is offline-tested only: no live `/lemon/hotel` check or live AI hotel pick has been made, and it hasn't been seen in the running app.

**Earlier, as of 2026-12-04 (after DECISIONS 077):** as below, plus KI-40 (moving stops), KI-41 (travel rows over a meal with no set place, deferred) and KI-42 (hotels, DECISIONS 078). KI-39 is updated for part B. Parts A and B are offline-tested only. No live call to `approximated_transit` has been made, and neither part has been seen in the running app.

## Hotels: known limits (KI-42) — 2026-12-04, updated 2026-12-06 (DECISIONS 079)

**Open, by design for now (DECISIONS 078, 079).**
- **No prices or ratings.** Geoapify gives name, address, location and sometimes OSM tags (stars, brand, a Wikidata link). Lemon's "best" pick leans on the AI's general knowledge of how well known a hotel is, which can be wrong or out of date; she is told never to claim prices, ratings or amenities. The app says to check prices and reviews before booking.
- **Fact check limits.** "Exists" means the map (OpenStreetMap via Geoapify) knows it: a real, new or little-known hotel missing from the map is reported as not found; the traveller can let Lemon pick or try another spelling. A geocoder result with no category is confirmed only if a place to stay is listed within 150 m. Name matching is the must-visit matcher, so "Lotte Hotel" can match "Lotte Hotel Seoul" (wanted) and the map's name is said back.
- **One centre for the whole trip.** On a spread-out trip the pick may be far from some days; set another for those days in the chat.
- **Not re-picked** after moves or day edits; the hotel stays where it was.
- **Lemon's pick searches hotels only** (`accommodation.hotel`); a guest house or hostel is used only when the traveller names it.
- **The cache is in memory** (24 h per name and destination): a backend restart checks again.
- ~~The Hotels tab is separate~~ — fixed by 079: it shows the trip's hotel card.

## Travel rows over a meal with no set place (KI-41) — 2026-12-04

**Open, deferred by the user.** When a stop with no set place (a meal, free time) sits between two places, the travel row times only the direct trip between the two places (e.g. Busan Harbor Bridge → National Maritime Museum, 14 min by taxi) and sits under the meal. It reads as if the meal is included, but going somewhere further to eat makes the real trip longer. The user deferred giving meals specific restaurants or cafés (TASKS, 2026-12-04). Choosing a label or hiding the row is also still open.

## Moving stops: known limits (KI-40) — 2026-12-04

**Open, by design for now (DECISIONS 077).**
- **Undo covers only the latest move**, and only while the plan is as that move left it. An accepted edit, a new plan or another move ends it.
- **Dragging doesn't scroll the page.** The day's list sits inside the page's scroll, so dragging near the screen edge doesn't scroll. For a long day on a small screen, use Move to….
- **Warnings after a move across days** are cleared on both days until the travel rows reload them. On a day whose places weren't checked (no travel rows), a time clash created by the move isn't shown.
- **Moves are not saved anywhere.** The plan lives only in the app, like every plan so far.

## Travel between stops: known limits (KI-39) — 2026-12-04

**Open, by design for now (DECISIONS 075: Geoapify only, nothing billed).**
- **Bus/subway is an estimate.** Geoapify's `approximated_transit` uses OpenStreetMap routes without timetables, so there are no stations, lines, directions or waiting times, and bus and subway can't be told apart. The app labels it "(est.)". Real timetables would need a billed service, which the user ruled out.
- **Not verified live.** The response parsing follows Geoapify's documentation (`results[0].distance` in metres, `time` in seconds, with `format=json`), and offline tests use fakes. How often `approximated_transit` has no route in real cities is unknown.
- **No traffic.** Taxi times are Geoapify's normal road speeds.
- **Long walks** (2 km or more) now sit under "Other ways" (074 B).
- **Reachability uses start times only.** The plan has no durations, so the gap between two stops includes the time spent at the first one. A hop can pass the check while leaving no time for the visit itself. This is by design: the rule is "can you get there by its start time".
- **The planning estimate only catches absurd hops** (60 km/h in a straight line, the user's choice). Ordinary too-tight hops are caught only when the travel times load. They're then shown with Fix this day, not fixed automatically.
- **Live `transit` mode (2026-12-04):** one call, Kyoto Station → Kinkaku-ji, returned 400 "Cannot reach destination - too far from a transit stop", so Geoapify's timetable mode has no Kyoto coverage. The user chose to leave it, and the app keeps `approximated_transit`, which has still not been called live.
- **Cost:** 3 credits per pair of stops (about 75 for a 5-day trip), against Geoapify's free 3,000 a day, shared with the other Geoapify lookups. Cached 24 h in the backend process only.

**Superseded — open as of 2026-11-08 (after DECISIONS 073):** as below, plus KI-38 (phase 3 limits). Phase 3 is offline-tested with a few live checks; not seen in the running app.

## Photos and links: known limits (KI-38) — 2026-11-08

**Open, by design for now.**
- **No usage limit** on `/lemon/media` (the user's choice). Only caching (24 h, by image fingerprint / URL) and Groq's own rate limits protect the free quota. Revisit before any deployment, with KI-12.
- **TikTok links can't be read:** its oEmbed returns only the iframe, and its page served to the backend is the generic "TikTok - Make Your Day" (live check 2026-11-08). Lemon asks for a screenshot. Instagram/Facebook are never read (Meta's terms).
- **DNS rebinding:** the link guard checks that a host resolves only to public addresses before connecting, but a host that changes its answer between the check and the connection isn't covered. Low risk on a local dev server; fix (pin the checked address) before deployment.
- **Groq's free-tier limits for `qwen/qwen3.8-27b`** aren't published on its model page; a 429 shows "busy, try again in a minute".
- **HEIC photos** (some iPhones) are accepted only when the picker converts them; otherwise the tray says some photos couldn't be used.
- Lesson: `flutter pub add` on Windows printed "Building with plugins requires symlink support" (Developer Mode). Tests, analysis and the web build still pass; Windows desktop builds would need Developer Mode.

**Superseded — open as of 2026-11-08:** as below. KI-37 is fixed in code (DECISIONS 072) and passes offline tests; it waits for the user's re-run in the app. ISO dates in Lemon's model replies are left as is (the user's choice).

**Superseded — open as of 2026-11-07 (end of session):** as below, plus KI-37 (stated details called "assumed"; logged, fix proposed in DECISIONS 072, not built). The spot list now comes right before the brief (DECISIONS 071, fifth run).

## Stated details called "assumed" (KI-37) — 2026-11-07

**Fixed in code 2026-11-08 (DECISIONS 072; offline-tested, not re-run in the app).** Earlier status: open, minor; logged only. Found by the user in the running app, free text: after "osaka, with 6 people with me" and "5 days, starting from december 18", the brief said "I assumed 6 travelers and a trip until 22 December from what you said", although both were stated. Likely cause (source-inspected): the AI model's `inferred` list is trusted as is; the server only removes empty fields from it, and the app turns it into "I assumed …". The same chat also had Lemon's model reply showing raw ISO dates ("2026-12-18 to 2026-12-22"). Not reproduced offline; not checked which provider answered.

**Superseded — open as of 2026-11-07 (after DECISIONS 071 was built):** as below. KI-35 and KI-36 are fixed in code and pass offline tests; both wait for the user's re-run of Script 5. Lesson: a long Python edit script passed inline to the Bash tool as a heredoc failed with "unexpected EOF"; writing it to a scratchpad file and running that works.

**Superseded — open as of 2026-11-07:** as below, plus KI-35 (fix agreed in DECISIONS 071, not built).

## A made-up place matched a real café (KI-36) — 2026-11-07

**Fixed in code 2026-11-07 (DECISIONS 071); offline-tested, not re-run live.** In Script 5, "Hanamiya Kissa" (a name invented for the test) showed a "Checked on the map" pin. A live lookup showed Geoapify returned **Kissa Gobo Gobo**, a real café in Kamigyō Ward, and `poi_lookup.same_place` accepted it because one shared word ("kissa", Japanese for café) was enough. Matching now needs every distinctive word of the asked name, and common shop, food and Japanese place-type words don't count. The itinerary also shows "Matched: <map name>" under a stop when the two differ, so a wrong match is visible. Remaining risk: a stricter rule leaves more real places "Unverified" when the map spells them very differently; and Geoapify can still return a same-named but different place within 40 km.

## "Plan it" skips Lemon's question and the changed brief (KI-35) — 2026-11-07

**Fixed in code 2026-11-07 (DECISIONS 071); offline-tested, waiting for the user's re-run.** A second run in a fresh chat reproduced it too (so leftover state was not the cause), and showed Lemon's "Shall I plan it?" next to a spelling question, spots arriving late, and a raw date; all four are fixed. Original note: **Open; fix agreed (DECISIONS 071), not built.** Found by the user in the running app (Script 5). With a brief already showing in the chat, one message switched the trip to Kyoto, named must-visits and said "Go ahead and plan it". Lemon said she couldn't find "Menya Yoshi Kitayama" and asked for the spelling, then planned straight away: the traveller had no chance to answer and never saw the new Kyoto brief. Cause (source-inspected): `_applyFree` in `travel_planner_frontend/lib/chat/lemon_chat_controller.dart` (around line 1053) plans whenever `result.ready` and the brief was showing before the message, without checking that the message changed nothing or raised a not-found must-visit. Also unconfirmed: "Hanamiya Kissa" from the same message was matched on the map to something; whether correctly is not known yet.

**Superseded — open as of 2026-11-06:** as below, plus KI-33; KI-34 resolved (DECISIONS 070). Lesson: in `testWidgets`, `pumpEventQueue()` hangs (its timers never fire without a pump); await `Future.value()` a few times instead.

**Superseded — open as of 2026-11-05 (phase 2 built):** as below, plus KI-33 and KI-34. Lesson: with the real geocoder loaded by other suites, new lookups reach the network in tests unless their network edges are patched. `test_auto_provider` now replaces `popular_spots._search_destination` / `_wikidata`, `poi_lookup._geocode` / `destination_centre`, the builder's context hooks and the chat's spot finder for every suite (the first full run tried real requests, which failed with request errors before the patch).

## Popular spots depend on Wikidata (KI-33) — 2026-11-05

**Open, by design.** Lemon's spots come from Wikidata's public query service (keyless). The query takes 1.5–33 s per new destination (Paris 27–33 s), so it runs in the background and is cached 24 h. Wikidata can time out (its limit is 60 s; a big region or state may hit it) or refuse a request; Lemon then says she couldn't load spots and the traveller can type places. The ranking is "number of language Wikipedias", which is good for landmarks but has noise: a famous office tower (Tokyo's Cocoon Tower, 83 sitelinks) passes the skyscraper rule, and some lists lean on one kind (capped at 5 of a kind before others). The destination's Wikidata item is the first search hit within 60 km of Geoapify's point, which could pick a wrong item for an unusual name. Wikimedia asks for contact details in the User-Agent (`WIKIDATA_CONTACT`, the repo URL).

## A must-visit can push a plan to demo (KI-34) — 2026-11-05

**Resolved 2026-11-06 (DECISIONS 070):** the plan is kept and Lemon asks the traveller when none of the must-visits fit; offline-tested only. Original note: Each window must include its assigned must-visits (DECISIONS 069). A model that leaves one out gets one corrective retry, then the next provider; if every provider keeps leaving it out, that window fails and the whole plan is demo (063's all-or-nothing rule). Not seen live (Groq included Belém Tower first time). Grounding has smaller limits: at most 100 place lookups and 20 s per plan, beyond which stops get no tag rather than a wrong one.

**Superseded — open as of 2026-11-05 (end of session):** as below, minus KI-30 (resolved, DECISIONS 068). Lessons: offline suites must patch `place_check._default_lookup` (other suites leave the real geocoder loaded, pointed at `geo.invalid`, so a chat test otherwise tries a DNS lookup; `test_auto_provider.AutoTests` now does); `lemon_redesign_test.dart` prints an old, harmless "tap() ... would not hit test" warning for "Day 5".

**Superseded — open as of 2026-11-05 (later):** as 2026-11-04 below. KI-32 is mitigated (DECISIONS 063–067): the user confirmed a real itinerary from the running app. Still open within it: Gemini 503 (Google-side load), no reliable free OpenRouter model, Groq free-tier per-minute waits (about 25–45 s per window after the first). The user plans to revisit providers later. KI-07 looks fixed: `travel_backend/venv` runs (Python 3.11.9) and passes the backend suite.

**Superseded — open as of 2026-11-05:** as 2026-11-04 below, plus **KI-32 (plans always demo: no provider reliable, top priority)**.

**Superseded — open as of 2026-11-04:** as 2026-11-02, plus KI-30 (free-text intake unverified live) and KI-31 (Windows Developer Mode for plugins), below. Fixed the same day: plans mixing demo days with real days from another provider (DECISIONS 060). The new restart path is offline-tested only; it joins KI-27's live check, and its worst-case waits are long (about 4 minutes for up to 9 days, about 15 minutes for 30 days, when providers fail slowly).

## Plans always demo: no provider reliable (KI-32) — 2026-11-05

**Open, top priority.** Three live `auto` plans in a row came back fully demo. The third log (with the new diagnostics) names each cause:

- **Groq:** `429 rate_limit_exceeded` / `tokens` twice (the 061 waits of 38 s and 2 s worked), then `APIError` `json_validate_failed` mid-stream at 7.5 s, logged as `hard` with a 5-minute bench because it has no HTTP status. A window prompt is 12,875 characters plus the 3,022-character system prompt (roughly 4–5k tokens). Groq's free tier for `gpt-oss-120b` is reportedly about 8k tokens per minute (third-party sources; check console.groq.com), so a multi-window plan exceeds it before any answer.
- **Gemini** `gemini-3.6-flash`: `503 unavailable` on all three plans. Possibly the model name or the key's limits; unverified.
- **OpenRouter** `openrouter/free`: used the full 75 s window budget unfinished on all three plans.

These failures predate DECISIONS 060. Before it, Groq's successful window survived beside a demo window (the user's first screenshot). 060 made the result all-or-nothing, so the failures now show as a whole demo plan. The fix order agreed with the user is in DECISIONS 062. **Step 1 done (2026-11-05, DECISIONS 063):** each window now falls back on its own, so one failed window no longer discards other windows' real days; demo is still whole-plan only. Offline-tested only. Steps 2–5 (the provider failures themselves) are still open, so plans can still go fully demo.

**Update, later on 2026-11-05: mitigated (DECISIONS 064–066), with live runs by the agent on the user's authorization.**
- **Groq: fixed.** `json_validate_failed` was the reasoning model using up its whole output allowance (`finish_reason: length`, empty answer). Low reasoning effort fixes it (3–4 s per window). The per-minute token limit remains, but one window at a time plus the 061 wait handles it: a live 9-day plan finished fully real from Groq in 92 s, after waits of 33 s and 45 s.
- **Gemini: works, one window at a time.** The minimal call and a single real window succeeded (25 s); of two windows sent at once, one got 503. One observation only.
- **OpenRouter: still unreliable.** Every free model with JSON mode either returned 429, gave an incomplete plan, ran out of time or finished in 73 s (DECISIONS 066). `openrouter/free` is kept.
- **Later the same day, the user's first plan in the app still went fully demo:** Groq `json_validate_failed` (a random miss: about one try in six or seven, in both JSON modes), Gemini `503` on a single window (so Google-side load, not concurrency), OpenRouter an incomplete plan. Fix: one retry on the same provider after bad output (DECISIONS 067). A live 6-day `auto` plan afterwards was fully Groq in 37 s; that run had no miss, so the retry is offline-tested only.
- **Still to check:** a plan from the running app, and a long trip (10+ days) through Groq, where the serial waits add up (an estimated 7 minutes for 30 days, inside the 900 s cap).

## Live plan after DECISIONS 060 (2026-11-05)

The user's backend log for one `auto` plan: Groq `429 rate_limit` at 0.7 s (Retry-After 33 s), Gemini `503 unavailable` at 4.7 s, OpenRouter `failure=budget` at 74.98 s → whole demo plan. Groq's 429 comes from three windows at once on the free tier's tokens-per-minute limit; it is now waited out (DECISIONS 061). Gemini's 503 is Google overload and now benches for 30 s only. **Still open:** `OPENROUTER_MODEL=openrouter/free` (the `.env.example` default) routes to whichever free model is available, often a slow reasoning model, which can't write a 3-day window in 75 s. A pinned, faster free model is the user's choice in `.env`; the agent hasn't read it. Whether Groq reliably finishes after waiting is unverified until the next live plan.

**Second live plan (same day, Busan, 4 days):** Groq 429 (waited 32 s as designed), then its retry failed after 7.8 s with a bare `APIError` (an error event inside the stream, so no HTTP status) → `hard`, 5 min; Gemini 503 again; OpenRouter out of budget again → demo. The log only kept the error type, so the cause is unknown. Third-party summaries list Groq's free tier for `gpt-oss-120b` at about 8,000 tokens per minute and 200,000 per day (check console.groq.com for the account's real limits). One window (system prompt about 3,000 characters, plus weather and up to 40 attractions, plus the answer and the model's reasoning tokens) may come close to that alone. Diagnostics added the same day: mid-stream errors now log the provider's `code`/`type` labels (identifier-like strings only, never the message), and a failed plan window logs its first day and the prompt's character counts. The next live plan's log should name the cause before anything else changes.

## Free-text intake not verified live (KI-30) — 2026-11-04

**Resolved 2026-11-05 (live check by the agent, on the user's authorization; DECISIONS 068).** 20 chat cases through `auto` plus Geoapify:
- **Right:** Paris and Portland offered choices; Kyoto verified; mash, links and injection caught by the pre-filter with no provider call; off-topic, small talk and unhappy labelled correctly; past dates, over-30-day trips and 25 travelers refused with the right replies; "actually make it Osaka" kept the dates; "next weekend" read as Nov 14–15; 2 travelers inferred from "my wife" and "honeymoon"; "luxury" read as high budget.
- **Wrong, fixed in 068:** Paris/Rome/Lisbon asked "which one?" when the famous one was obvious; Santorini not found (islands are `amenity` in Geoapify); Georgia only the US state; the offline parser missed "Bali" between commas and "me and my two kids".
- **Not a bug:** "Atlantis" offered real towns named Atlantis (Florida, South Africa, France).
- **Still a limit:** the offline parser reads any three short comma-separated parts as a "Paris, France" style answer, so "we want, something warm, in March" becomes a destination (an older rule, offline fallback only; the place check then refuses or questions it).
- **Provider note from the same run:** Groq hit a long per-minute wait (310 s) after the day's probes, Gemini answered several turns, and two turns fell back to the local parser when Gemini and OpenRouter both took over 9 s. Chat uses the same free tiers as plans.

Original notes (2026-11-04):

DECISIONS 059 is tested offline only. Unverified, because no live calls were made:

- **Real-model extraction and intent:** how well Groq/Gemini/OpenRouter follow the new prompt (one-shot fields, `inferred`, intent labels, vague dates left null, destination kept as written). The output checks catch bad dates, bounds and unknown places, but not, for example, a wrong traveler count.
- **Geoapify same-name results:** whether "Paris", "Georgia" or "Portland" actually return the other countries or states in the top 5, and whether well-known places (London, Kyoto) prompt a "which one?" more often than wanted. The check only compares exact names, but how often it asks for real cities is unknown.
- **Latency:** free text adds one Geoapify lookup per new destination (cached 24 h, 8 s limit) on top of the 30 s chat budget; the app waits 45 s.
- **Local parser limits:** the fallback reads common date and traveler shapes only. Anything else is asked again, and after two misses Lemon offers the guided controls.
- **Server date:** past dates are judged by the backend machine's date, the calendar by the browser's. These are the same machine in development.

## Windows Developer Mode for Flutter plugins (KI-31) — 2026-11-04

`shared_preferences` is a plugin. `flutter pub add` resolved it but printed "Building with plugins requires symlink support. Please enable Developer Mode in your system settings." `flutter test` and `flutter build web` passed without it. Windows desktop builds (and possibly some `pub get` runs) need Developer Mode: Settings → System → For developers → Developer Mode, or run `start ms-settings:developers`. On web the mode is stored in the browser's local storage; in a private window or with blocked site data it falls back to free text each visit.

**Superseded — open as of 2026-11-02:** as 2026-11-01. A lesson from the chat polish (DECISIONS 057): when one rebuild both adds a widget above an unkeyed `TextField` and removes one below it in the same `Column`, Flutter can't match the field and re-creates it, so focus and in-progress input are lost. The "Other interests" field in the chat panel hit this when the first interest was picked. It is now keyed (`ValueKey('other-interests')`). Key any text field whose neighbours appear and disappear.

**Superseded — open as of 2026-11-01:** as 2026-10-31. KI-28 (results banner overflow at large text) was found and fixed the same day. KI-29 (attraction chips): the 052 fix did not help, as the real cause was the mix Geoapify returns. Fixed again the same day with one search per chip (DECISIONS 053). The live spread across chips is still unseen (below).

**Superseded — open as of 2026-10-31:** as 2026-10-24 below, plus KI-26 (accessibility audit findings, see the 2026-10-31 section; visual items fixed, screen-reader items deferred by the user), plus the unverified live behaviour of the provider timing changes (KI-27, below). The 2026-10-24 browser check of the trip-following tabs and airport chips was done by the user, who reported no problems.

**Superseded — open as of 2026-10-24:** KI-07 (Python environment), KI-12 (CORS/auth), KI-14 (Gemini 404), KI-15 (provider quota/availability), Flutter Web emoji fallback, and pending local visual review. KI-09, KI-10, KI-11, KI-21 and KI-25 were resolved on 2026-10-24 (DECISIONS 037–039), as was the `test_chat_exhaustion_matches_explicit_mock` failure.

**Superseded — open as of 2026-10-17:** KI-07 (Python environment), KI-09 (partial: chat roles/payload sizes and travel-search validation), KI-10 (travel route transport errors), KI-11 (backend exception detail in plan errors), KI-12 (CORS/auth), KI-14 (Gemini 404), KI-15 (provider quota/availability), KI-21 (search tabs ignore trip context), Flutter Web emoji fallback, and pending local visual review. All other numbered issues are resolved; see the status notes below. Findings below are source-derived unless explicitly marked as a command observation; runtime reproduction remains pending.

## Attractions almost all "Sightseeing" (KI-29) — 2026-11-01

**Update (DECISIONS 053):** the user still saw no variety after 052. Both servers were running the new code. The Paris response already in the backend cache (read back locally; no new Geoapify call) was the cause: 14 named places, 9 of them memorial plaques or monuments, none from `entertainment` and no museums. The backend now makes one Geoapify search per chip, nearest to the centre first, keeps up to 10 places from each and lists plaques last. The app's chips match those searches. Still unverified, with no new live calls made: how the four searches fill the chips for real cities, whether the multi-category Culture search is valid on Geoapify (an invalid category would fail that search alone, logged as a warning), and how the up to 40 places in the plan prompt affect provider latency. Restart the backend (or let `--reload` do it) to clear the 24 h cache.

The original 052 entry follows.

Fixed in code (DECISIONS 052): `/places/attractions` sent only the first Geoapify category, and the app classified from it, so most places fell into "Sightseeing" and the other chips were nearly empty. The full list is now returned and classified, and `heritage` places are requested too.

Still unverified, because no live calls were made:

- **Real Geoapify data:** the order, and which categories it actually returns. The fix doesn't depend on the order, but how evenly the chips fill for real cities hasn't been seen.
- **How many places the `heritage` filter adds.** With `limit` still 20, heritage results may take slots that tourism or entertainment results had before.
- **The 24 h cache:** a running backend keeps old responses, without `categories`, until it restarts or they expire. The app then classifies them from `category` alone, as before.
- **Prompt length:** the extra lists make the plan prompt's attraction context longer. The effect on provider latency is unmeasured.

## Results banner at large text (KI-28) — 2026-11-01

**Resolved later on 2026-11-01 (DECISIONS 048):** the banner is now at least 150 px and grows with its text; `page_colours_test.dart` checks it at 2x text, and the large-text search page test no longer ignores it.

Originally open, found by a widget test: `ResultsBanner` in `page_parts.dart` has a fixed 150 px height. With text at 1.6x it overflows by about 26 px (seen on Attractions at 800 px). The banner predates DECISIONS 044–047 and was not changed. The likely fix is a minimum height instead of a fixed one; it is left for the user to approve. `page_colours_test.dart` "Search rows hold with large text and no motion" ignores this one overflow so it can check the search rows.

## Provider timing (KI-27) — 2026-10-31

Fixed (DECISIONS 042): slow but working providers were treated as failed on long itineraries. A flat 75 s budget starved later waves of windows, a fixed 25 s attempt limit cut off providers that were still producing text, and every timeout cost a five-minute cooldown, so later windows and requests were pushed to weaker providers or the mock plan. Verified with offline tests only (backend 79 of 79).

Still open or unverified:

- **No live check yet.** Not observed with real Groq, Gemini or OpenRouter: time to first chunk on long window prompts, whether gpt-oss (Groq) and OpenRouter free models send reasoning chunks while thinking, whether 429 responses carry `Retry-After`, and whether OpenRouter's free routing streams for every routed model. If first chunks routinely take longer than 25 s, plans will still fall back; the fix would be raising `STREAM_FIRST_CHUNK_SECONDS`, not cutting content.
- **Gemini stream threads can linger.** google-genai 0.3.0 sets no network timeout. When a Gemini stream is cut off, its daemon thread stops at the next chunk; on a connection that dies without closing it may stay blocked until the server restarts. It holds no lock and does not block the event loop.
- **Long waits.** A 30-day plan may take up to about 5½ minutes before the frontend gives up, with only the normal loading state shown.
- **Fallback time inside a window.** A provider that streams steadily for the whole 75 s window budget and then fails validation leaves no time for the next provider in that window; that window becomes mock.
- **Direct provider use** (`provider: groq`/`openrouter`, not `auto`) no longer gets the OpenAI SDK's automatic retries (`max_retries=0`).

Lesson: a total-time limit cannot tell "slow" from "stuck"; streaming plus a silence limit can. Before relying on an SDK's async API for timeouts, check that it really yields to the event loop (google-genai 0.3.0's does not).

## Accessibility audit (KI-26) — 2026-10-31

Source-inspected only: no screen reader, keyboard-only or text-scaling run was made. Contrast ratios were computed from the theme hex values (WCAG 2.x formula), on flat backgrounds; text over photos was not measured. Nothing was fixed yet.

Already in good shape: every animation (reveals, floats, pulse, slow zoom, hover lifts, hero slideshow) stops when `disableAnimations` is set; icon-only buttons have tooltips; the step progress, calendar days, tip toggle (with expanded state), launcher, resize grip and city chips carry semantics; core text pairs pass AA (textPrimary on cream 7.2:1, CTA lemonInk on lemon 10.9:1, nav text 5.3:1, primary links 5.1:1); layouts switch to compact under text scaling.

Findings, roughly by impact:

1. **Search fields have no accessible name.** `SearchField` (page_parts.dart) draws its label as a separate `Text` above a `TextField` with `InputDecoration.collapsed`, so a screen reader announces only the hint ("e.g. KUL"). Affects From/To, Departure, Travelers, Destination city, Search radius, City or region.
2. **Results, loading and errors are not announced.** No `liveRegion` or `SemanticsService.announce` anywhere: search results, "Searching…", error/Retry cards in Flights/Hotels/Attractions, and new Lemon chat messages, busy text and errors appear silently.
3. **No headings.** No `Semantics(header: true)` in the app, so screen-reader users cannot jump between page titles and sections.
4. **Chat panel is not modal and does not manage focus.** On compact widths it covers the screen, but the page behind stays in the focus and semantics order; opening does not move focus into the panel, closing does not return it to the launcher.
5. **Error red fails contrast.** `AppTheme.error` #EF4444 on white is 3.76:1 (needs 4.5:1); used for the date-range and 30-day errors in the chat and date dialog.
6. **Ambiguous repeated buttons.** Every hotel/attraction card says "View location" and every flight card "View details", with no per-item name.
7. **Weak non-text contrast.** Search field and input outlines (`border` #E9E4D8 on white) are 1.27:1 against the 3:1 guideline; focus is shown only by Material's faint overlay on cards, chips and text buttons (focused text fields do get a 5.1:1 primary border).
8. **Smaller contrast misses.** textSecondary on `sky` 4.41:1 (How-to step descriptions); teal subtitle on the chat header's skyMint corner about 4.1:1; the Pixabay credit on the Discover hero sits on the photo without a scrim.
9. **Dragging-only resize.** The chat's corner grip has no keyboard or button alternative (the panel works at its default size, so low impact).
10. **Page language missing.** `web/index.html` has `<html>` without `lang="en"`.
11. **Calendar detail.** Days inside the selected range are not announced as selected or in range (only start/end), and past or out-of-month days are told apart only by a slightly lighter ink.

Unreachable code, not counted: `chat_bubble.dart`'s itinerary card, loading bubble and date-picker message types are never created by the controller; they contain failing pairs (amber 900 note text 2.79:1, white on primaryLight 3.98:1) and could be deleted.

**Status later on 2026-10-31 (DECISIONS 040):** fixed items 5, 7, 8 and the visual half of 11 (unavailable days faded, past days struck through). **Deferred by the user to a future session: the screen-reader items 1, 2, 3, 4, 6 and the semantic half of 11 (in-range days not announced).** Items 9 (drag-only resize) and 10 (`lang="en"`) remain open. The fixes are source- and test-verified only; the new focus ring and colours have not been viewed in a browser.

Still to do at runtime: a screen reader pass (NVDA + Chrome after enabling Flutter Web semantics), keyboard-only navigation, 200% browser zoom, OS reduced-motion check on web, and measuring text over photos.

## API caching and photos — 2026-10-20

Source-derived limits of DECISIONS 035, not runtime-observed:

- Caches live in one process. Several uvicorn workers would each keep their own copy, and every restart (including `--reload` on save) starts empty.
- `/photos/image/{id}` only knows ids from searches made since the last restart; an old image URL returns 404 and the banner falls back to plain until the itinerary view reloads photos.
- Pixabay `travel` results for a country are unreviewed and may not always look "calm and lively"; no live check yet.
- Lesson: check an API's current signup status before recommending it (Pexels paused new keys around 2026-09-30).

## UI/UX review and lessons — 2026-10-09

Evidence: source inspection of the five frontend views, theme/navigation, assistant components, frontend models/services, relevant backend contracts, and the user-supplied desktop itinerary screenshot. No app launch, tests, or application changes were performed for this review. These findings are source-derived unless labeled as screenshot observations. Proposed work is tracked in [TASKS.md](TASKS.md); documentation authorization does not authorize implementing the proposals.

Frontend paths below are relative to `travel_planner_frontend/lib/`.

| ID | Finding and evidence | Impact / proposed resolution |
|---|---|---|
| KI-17 | `screens/home_screen.dart` hides the navigation tabs below 800px without replacement navigation. | Add access to all five views at compact widths. Related overflow work remains KI-16; this review did not reproduce those tests. |
| KI-18 | `widgets/lemon_chat_panel.dart` keeps Send/Enter active and clears the composer in `_send()`; `chat/lemon_chat_controller.dart` ignores submissions while busy. | A busy-time submission can discard the draft. Guard both button and keyboard submission and retain unsent text. |
| KI-19 | Attraction bookmarks in `screens/views/attractions_view.dart` only show a Saved notification. Flight View Deal in `screens/views/flights_view.dart` only shows a selected-flight notification. | Implement meaningful behavior within agreed scope or change the labels/affordances. Neither notification establishes persistence or booking capability. |
| KI-20 | `screens/views/itinerary_view.dart` copies summary/destination only but reports that the itinerary was copied. | Match the notification to the content, or explicitly implement full-itinerary copying. |
| KI-21 | `screens/home_screen.dart` passes the itinerary only to Discover and Itinerary. Hotels/Attractions independently default to Paris; Flights defaults to KUL–NRT. | Search tabs do not follow the planned trip. Consider shared destination/date/traveler context with explicit overrides and a deliberate airport-mapping solution. |
| KI-22 | Itinerary labels every result AI GENERATED and navigation marks any itinerary READY, including mock results. `travel_backend/services/llm_providers/mock_provider.py` returns one canned day with two activities regardless of requested dates; the screenshot matches this content. | Distinguish Demo itinerary from personalized completion. Sparse mock content is partly a data limitation. Correct the current 1 Days Trip label as well. |
| KI-23 | Discover promotes curated hotel amenities, live flight offers, and real weather in seconds. Hotel contracts supply name/location only, flight provenance is not exposed in the UI, and itinerary context is best-effort. | Align copy with supported capabilities; do not claim verified live results or guaranteed speed without evidence. |
| KI-24 | Flight cards prefix prices with `$` regardless of `FlightOffer.currency`. The wide card says per traveler, while the backend forwards the offer's `total_amount` without dividing by passenger count. | Display the returned currency and distinguish party total from per-person prices. Verify multi-passenger semantics; no live pricing check was performed. |

### Existing findings reconfirmed

- KI-11 remains open: `_handleSnagAndReloop()` clears extracted fields and backend conversation history after failures while rendered messages remain. Preserve recoverable context and offer retry. Provider timeout improvements did not fix this behavior.
- KI-16 already records runtime-observed smoke-test overflows from the earlier session. This review additionally identified rigid heading rows and card dimensions as responsive-layout risks, without new runtime verification.

### Design observations and reusable lessons

- Screenshot observation: the full-width banner and activity cards stretch sparse content across a wide monitor, leaving substantial unused space. Consider bounded content width, a compact trip header, readable typography, and a secondary trip-details column. A map needs suitable location data and additional implementation.
- The lavender palette is already consistent. Improve hierarchy, spacing, and behavior through shared design rules before adding more gradients, borders, and nested cards. The palette and Lemon character can be retained; no final visual direction has been chosen.
- Keep trip details visible and editable. Quick choices and a direct View itinerary action can improve the assistant journey; rendering the entire itinerary in the small chat panel duplicates the main view.
- Success messages must correspond to actual operations. Save, copy, select, and export labels should never imply state changes that did not occur.
- Review loading, empty, error, demo, and completed states separately. Preserve the existing travel-list empty/retry behavior and improve assistant recovery. Loading feedback should not invent progress percentages.
- Responsive verification must include navigation access, keyboard-open chat, long titles, text scaling, and intermediate widths. Small secondary text, pale colors, icon controls, and the image-based assistant launcher warrant contrast, focus, accessible-name, and touch-target checks; no accessibility conformance is claimed.
- Featured destinations currently render as static containers. Actionable destinations and authentic imagery could improve Discover. Do not invent amenities, ratings, descriptions, or route data to make result cards appear richer.
- Suggested implementation sequence: navigation/input reliability, shared trip context, layout/typography, itinerary/assistant usability, then richer discovery features. This is a proposal, not an adopted architectural decision.

## Current issues

| ID | Finding and evidence | Impact / proposed resolution |
|---|---|---|
| KI-01 | Resolved 2026-10-08: factory registers `auto`; chat/plan validate each candidate and use appropriate local fallbacks. | Eight isolated offline tests pass, including both HTTP routes. Live SDK calls unverified. |
| KI-02 | Resolved 2026-10-08: construction is inside the guarded attempt. | Constructor, call, JSON/schema failure and cooldown regressions pass offline. |
| KI-03 | Resolved 2026-10-08: flight departure defaults to 14 calendar days after local today. Searches and picker initial dates are clamped to today through 365 calendar days ahead. | Four offline widget tests pass for initial requests, picker bounds, year/leap-day rollover, stale selections, and backward clock changes. Live flight API not tested. |
| KI-04 | Resolved 2026-10-08: hotel models/cards use only name and location; fabricated prices, ratings, amenities and View Deal removed. | Three offline service/widget tests pass. Live hotel API not tested. |
| KI-05 | Resolved 2026-10-08: no fictional flight, hotel, or attraction lists are substituted. | Empty results stay empty; failures show Retry. This does not certify upstream flight data as live. |
| KI-06 | Resolved 2026-10-08: secret-free `travel_backend/.env.example` added with all declared settings. | Static key/default parity verified; fresh environment setup remains unverified (KI-07). |
| KI-07 | Python absent from PATH; existing backend venv version command reports its base interpreter missing. **2026-11-05: the venv has been rebuilt on Python 3.11.9 (old one kept as untracked `venv_old/`); `venv\Scripts\python.exe` runs the backend suite and the live tools.** | Looks fixed (command observation). Python is still not on PATH. |
| KI-08 | Resolved 2026-10-08: builder passes radius_km=5 explicitly. | Offline regression checks the numeric argument and context reaching the prompt. |
| KI-09 | Partially resolved 2026-10-16: `/lemon/plan` validates ISO dates, ordered 1–30-day ranges, budget enum, and bounded destination/interests. Chat roles and payload sizes remain unconstrained strings. | Add chat and travel-search validation with focused tests. |
| KI-10 | Weather, places, hotels, and flights do not uniformly catch transport failures after geocoding. | Timeouts or malformed provider payloads can produce raw server failures. Standardize error handling. |
| KI-11 | Frontend part resolved 2026-10-16: failures keep trip fields/history and retry only the failed stage. Plan/chat 502 responses still include backend exception detail. | Audit error detail exposure before deployment. |
| KI-12 | `travel_backend/main.py` permits all CORS origins with credentials; no route authentication. | Development configuration requires review before deployment. |
| KI-13 | Resolved 2026-10-08: model/router provider lists and factory error-status comment updated. | Source descriptions now include auto and match the registered providers. |

## Limitations

- No persistent trip/chat storage was found in the inspected app flow.
- Mock/demo itinerary output is one placeholder activity per requested date (since 2026-10-16); it is labelled demo, not personalized.
- Mock itinerary calls still attempt external context; mock chat uses local parsing.
- Auto now validates candidates and falls back to local chat parsing or demo itinerary JSON. Chat still has no provider provenance field; plans report provider_used. Cooldowns are process-local and shared across chat/plan.
- Mock confirmation uses substring matching across user messages; the guided UI now requires explicit confirmation itself, but the mock parser path remains loosely tested.
- Short-range forecasts do not provide weather for arbitrary trip dates.
- Long trips use more provider calls (one per three-day window) and independently generated windows can repeat suggestions.
- Latest recorded coverage: 28 offline backend tests and 36 frontend tests; see TESTING.md for which recent edits have not been rerun. The smoke-test overflows (KI-16) are resolved.

## Already present in source

- Chat has a next_field response signal and the frontend uses it for date prompts.
- Mock parser has budget and interest steps, plus no-preference handling.
- Explicit budget level names are checked before generic budget synonyms.
- Geocoding prefers an exact city-name match among up to five candidates and catches request errors.

These observations avoid reopening already implemented work; they are not claims of passing runtime tests. External provider pricing, model availability, and historical service retirement statements remain unverified.

## Live diagnostic findings — 2026-10-08

- KI-14: Gemini returned ClientError HTTP 404 in both synthetic runs, configured model gemini-2.5-flash. Sanitized classification is not_found; exact missing resource/model cause remains unresolved. Active credentials and historical quota charts do not explain this response.
- KI-15: Groq succeeded on synthetic Osaka/date intake, but a later auto request returned HTTP 429 after 16.58 seconds. Gemini then failed 404 in 0.55 seconds; OpenRouter succeeded in 17.59 seconds. Total 34.72 seconds, near the 45-second client timeout. Original ValidationError did not recur. No timeout changes made.
- KI-16: Existing Flutter widget smoke test fails with RenderFlex layout overflows, including discover_view.dart:216 (25 pixels right). Five exceptions reported. No frontend source edits made in this diagnostic task.
- Environment clarification: venv launcher still fails in the agent environment. The Python 3.11 executable used by the existing server works outside the sandbox with existing venv packages. Bundled Python cannot load the existing jiter binary; it remains suitable for stubbed offline tests.

Gemini follow-up: read-only metadata lookup for the configured model succeeded and advertised generateContent support. Model listing returned HTTP 501. A minimal hello generation request, without Lemon prompts or JSON configuration, still returned HTTP 404. This reproduces the failure independently of Lemon response validation, but does not establish the upstream cause or prove the model is retired. Added tools/diagnose_gemini_models.py; initial cleanup call was incompatible with installed SDK, then corrected to conditional cleanup and rerun successfully. No model/configuration changes made.

## Auto chat deadline update — 2026-10-08

KI-15 timing mitigation implemented: auto chat has 9-second per-attempt and 30-second overall real-provider budgets, cancellation and bounded client cleanup. Local chat fallback remains available when the budget expires. Seventeen offline regressions pass. No live API calls performed for this change. This does not fix provider quota/availability, frontend chat reset behavior, or provider availability. Itinerary timing was subsequently bounded; see API.md. Synchronous event-loop blocking and network delivery can still delay responses. Older Gemini SDKs without a public async close method skip explicit close; cancelled SDK tasks may take time to stop.

## LemonTrip implementation checkpoint — 2026-10-16

This status update supersedes the 2026-10-09 UI review where noted. User authorized implementation; original observations above are retained as history.

- KI-11: frontend context loss repaired. Request failures retain trip fields/history and offer retry or editing. Backend exception-detail exposure remains open.
- KI-16: original app smoke test now passes. New dashboard/assistant layout checks cover 360, 800, and 1440px; this is not exhaustive device, text-scale, or accessibility certification.
- KI-17: compact navigation menu now exposes all five views.
- KI-18: busy submissions are disabled/guarded; unsent drafts survive panel closure. Regression covered.
- KI-19: removed the false attraction Save notification; location actions open Google Maps on web (copyable link dialog on other platforms). View Deal replaced with a real flight details dialog. Persistent saves and bookings remain unimplemented.
- KI-20: copy now includes all days/activities and reports success after the clipboard call completes.
- KI-21: still open. Search tabs retain independent defaults; automatic trip-to-airport matching is not part of this batch.
- KI-22: mock output explicitly labeled Demo itinerary, with retry available in chat. One-day mock content is unchanged. Singular/plural duration copy corrected.
- KI-23: Discover copy no longer promises live flight offers, hotel amenities, or guaranteed generation speed.
- KI-24: flight cards use returned currency and label the amount as total for all travelers. Live upstream pricing semantics were not reverified.
- KI-09: partially addressed for /lemon/plan: ISO calendar dates, ordered 1–30-day range, bounded destination/interests, and budget enum. Chat roles/payload sizes and travel-search validation remain open. Server accepts historical date ranges; the UI picker requires today or later.

Lessons: guided values should remain structured rather than be round-tripped through AI. A model-ready flag must not substitute for explicit user confirmation. Failed request retries must not duplicate the user turn or restart intake. Responsive cards should size to content instead of fixed aspect ratios. Display demo provenance and avoid showing successful saves that do not exist.

Current limitations: destination interpretation still uses /lemon/chat and depends on provider/local parser behavior. The guided UI deliberately asks users to confirm dates and preferences even if included in their initial message. Typed conversation after destination is replaced by structured controls plus Other preferences; unrestricted travel Q&A is not implemented. Photo integration and shared search context remain future work. Existing backend issues outside structured intake are unchanged.

## Visual refinement lessons - 2026-10-16

User feedback supersedes the dark hero and narrow desktop direction of the first batch. Light pastel surfaces now carry the visual identity; dark colors remain for readable text. Desktop itinerary days share rows rather than stretching each activity across the page. Preserve portrait aspect ratio: specifying both square cacheWidth and cacheHeight distorted the rectangular Lemon artwork. The shared avatar now frames the face from the original source without forced decode dimensions. Photos, real route maps and activity categories still need verified data; icons and stop numbers are presentational only. Browser visual review remains outstanding.

## Desktop browser review - 2026-10-16

Observed in the running frontend at 1440x1000 and 1920x1080 using a generated three-day Bali sample through normal guided intake. Two-column days and tip expansion work. Remaining visual issues: activities without notes can shrink into centered narrow cards while other activities fill their column; stretch the day activity Column consistently. Cards with tips remain tall (roughly three stops per viewport). Lemon's portrait is proportionate but sits low in the circular frame, favoring hair over chin; adjust the vertical crop after visual comparison. These are observed findings, not fixes. The sample content was not fact-checked.

## User-reported refinement and long-trip issue - 2026-10-16

User reports that longer trips sometimes stop after day 3 or 4. Source inspection of itinerary_builder.py confirms validation currently checks the ItineraryResponse structure but does not compare returned days/dates with the requested inclusive date range. The prompt supplies dates but does not explicitly specify the required count. This explains why incomplete output can be accepted, but does not prove the original truncation cause; provider token limits, output and fallback paths still need investigation. No runtime reproduction or backend fix in this checkpoint.

Additional user feedback: tips need Lemon's portrait and warmer presentation; traveler count should be typed; another calendar click should adjust the end rather than reset the entire range; dashboard should use cool colors without yellow and have more visual character; mascot crop must include the full face, with a slightly larger animated launcher. These requests are authorized and tracked in TASKS.md. Preserve validation and reduced-motion support when implementing.
## Refinement implementation follow-up - 2026-10-16

Implemented the six authorized requests. Tipless cards now stretch like cards with tips; regression test covers mixed content. Tips use the shared original image portrait in a mint expandable section. Portrait viewport widened to include more of the face and launcher increased to 76px; visual acceptance is pending the user's local review, not claimed verified from tests.

Long itineraries now generate in three-day windows, up to three concurrent calls, sharing a 36-second generation budget after best-effort context. Every window must include exact dates, absolute day numbers and nonempty activities. Direct providers get one corrective retry for invalid output within the same budget; auto validates before accepting each provider. Any mock window marks the full response mock, so mixed demo results never masquerade as wholly personalized. Offline tests cover 30-day demo output, 11-day ordered assembly with out-of-order completion, partial rejection, missing dates and empty activities. This fixes incomplete-output acceptance; it does not guarantee live availability or establish the original provider-side cause. Long trips use more API calls and may hit quotas; independently generated windows can repeat suggestions across sections. Live long-trip quality remains to be assessed.

Calendar dates are staged locally until Use these dates. Repeated end selection preserves the start, earlier dates show feedback, Change start explicitly begins a new range, and Just this day supports same-day travel. Entrance animation is brief and bypassed when reduced motion is enabled.

## Timeout screenshot and interaction follow-up - 2026-10-17

User screenshot shows real Groq/OpenRouter attempts timing out at about 12 seconds, plus Gemini HTTP 503 (unavailable), not a mock-provider timeout. Plan attempts now allow 25 seconds inside a shared 75-second generation deadline; frontend waits 100 seconds to leave room for context and cleanup. This may help slow providers but does not repair availability, rate limits or exhausted quotas. Five-minute process cooldown remains. Offline budget/fallback tests pass; live success has not been verified.

Multiline destination composer now explicitly handles physical Enter and numpad Enter, preserving Shift+Enter and guarding active input composition. Enlarging chat preserves the mounted panel/draft. Hover effects wrap existing controls rather than replacing their semantics or click handlers; reduced-motion users get no scale effect.

## Greeting/recovery checkpoint - 2026-10-17

Three local greeting responses now rotate without provider calls. Clearly malformed messages and a limited set of unrelated request patterns get friendly recovery while preserving trip fields/current step; a parser response without a destination also triggers recovery. This is conservative filtering, not comprehensive semantic validation. The backend mock bare-place heuristic remains permissive for short alphabetic nonsense and needs follow-up. Prompt instructions were strengthened but not runtime-verified this batch.

Composer hint/counter hidden with Enter sending and 600-character limit retained. Original avatar dimensions confirmed 675x856; chat avatars enlarged and downsampling changed to medium with antialiasing. Pixelation improvement awaits local visual confirmation. Work paused at user's request after 32 frontend tests passed.

## Recovery follow-up - 2026-10-17

The mock replay now skips obvious invalid destination turns before broad field extraction. Offline coverage confirms garbage followed by a valid non-English place recovers correctly. This closes the obvious-noise fallback gap from the checkpoint; plausible alphabetic nonsense is still not geographically validated. AI prompt guidance and conservative frontend checks do not guarantee rejection of every irrelevant input. Portrait rendering changes still need the user's local visual check; source resolution was preserved, not artificially increased.
## Lemon tone follow-up - 2026-10-17

Local chat copy and backend generation prompts now ask for a cheerful, playful travel companion rather than brochure-style advice. This affects newly generated content; existing itinerary notes are not rewritten. Prompt guidance cannot guarantee every provider follows the desired tone, and live responses still need local review. Practical facts, uncertainty and safety/accessibility advice must remain clear.

## Expressive UI follow-up - 2026-10-17

Tip subtitles now vary deterministically by day/stop with restrained emoji, including existing itineraries; stored/generated advice is preserved rather than rewritten with invented information. Six variants repeat on longer itineraries. Launcher invitations rotate on hover/focus entry, not on a timer; touch users can open chat directly. Original artwork is shown proportionally when expanded, not rigged into a talking/animated character.

Regression testing caught a zero-duration AnimatedSize layout assertion under reduced motion; bypassing that widget fixes it. Header navigation now scrolls horizontally when its labels exceed available desktop space. Flutter animation entrances require the smoke test to settle before teardown. 36 frontend tests and analyzer pass; actual desktop/Android visual review remains pending with the user.

Launcher tooltip lesson: removing Tooltip.message alone violates Flutter's tooltip content requirement. Remove the Tooltip wrapper to suppress the popup, while retaining Semantics for accessibility.


## Calendar and chat usability follow-up - 2026-10-17

The custom calendar uses a seven-column grid and custom month paging; locale weekday order is respected. Check range continuity, screen-reader date labels and month navigation during local review, especially at narrow widths and large text scale. Chat resizing is available on desktop via its upper-left corner, bounded by viewport and 900x850 maximum; compact/mobile layout remains fullscreen. Enlarging the launcher into a circular face crop made the original 675x856 artwork look pixelated at close range. Keep the original full-proportion illustration in the expanded launcher, avoid forced decode dimensions, and judge visual quality at the actual rendered size. No runtime analysis or test suite was run in this pass.

## Flutter Web emoji fallback - 2026-10-17

Flutter Web warned that it could not find a Noto font for some emoji. An app-wide bundled emoji fallback changed the UI's text spacing and was reverted. Preserve platform-default typography; if the warning returns, use a narrowly scoped fallback or image-based emoji and verify the result before applying a global font setting.

## Stale frontend tests - 2026-10-17 (command observation)

`flutter test --no-pub` fails four tests. Two of them in `test/lemon_redesign_test.dart` also fail against the committed `lemon_chat_panel.dart`/`chat_bubble.dart`. "Desktop chat expands without losing its draft" taps an "Enlarge chat" tooltip that no longer exists since the drag-grip resize replaced expand/shrink. "Calendar end edits preserve start…" finds no matching calendar element at line 216. The two `test/lemon_personality_ui_test.dart` launcher hover/focus failures were not investigated. Update the tests to the current UI rather than restoring the removed controls.

## App-wide font change - 2026-10-18

The frontend now defaults to bundled Nunito/Fredoka (DECISIONS 021), which is the kind of global font change the emoji-fallback note warns about. The difference from the reverted attempt is that these are Latin text fonts, not an emoji font, so emoji should still come from platform fallback. This is unverified: check emoji rendering and text spacing in Flutter Web and Android during local review. If emoji break, scope the fallback rather than reverting typography.

Update 2026-10-18: the app-wide font change above was reverted (DECISIONS 023). The emoji-fallback check no longer applies to custom fonts.

## Discover photo licensing - 2026-10-18

Discover photos are from Wikimedia Commons under CC BY, CC BY-SA or CC0 (see `lib/config/discover_content.dart`). The attribution line at the foot of Discover must stay while these photos are used; replacing a photo means updating or clearing its credit. Lesson: endless idle animations make `pumpAndSettle` time out; `AmbientMotion.loopForever` keeps them endless in the app and `test/flutter_test_config.dart` limits them to two cycles in tests.

## Flight search timeout - 2026-10-18

User-reported traceback: `/flights/search` raised `httpcore.ReadTimeout` because Duffel's `return_offers=true` call exceeded the 15 s httpx timeout and only `HTTPStatusError` was caught. Fixed: 45 s read / 10 s connect timeout, 504 on timeout, 502 on transport or malformed responses, incomplete offers skipped; the frontend waits 50 s for flights. KI-10 is now resolved for flights only; weather, places and hotels are unchanged. Also observed: `test_chat_exhaustion_matches_explicit_mock` in `tests/test_auto_provider.py` fails (`budget_level` != `confirm`) with or without the flight changes; not investigated.

## Fixes and a new geocoding issue - 2026-10-24

- `test_chat_exhaustion_matches_explicit_mock` was a real bug, not a stale test: `_find_budget_level` in `services/chat_parser.py` lowercased the text but searched for "Low"/"Medium"/"High", so plain level words never matched and the mock chat parser re-asked for the budget. Keys are now lowercase; the chat response still returns "Low"/"Medium"/"High" as before.
- KI-09, KI-10, KI-11: resolved (DECISIONS 038). KI-21: resolved (DECISIONS 037).
- The four stale frontend tests were repaired (see TESTING.md).
- Pixabay photos: the user reported the banner photos showing as expected in the running frontend (user observation, not an agent check).
- **KI-25 (live observation, open):** "Bali" geocodes to Bali in Bhutan, not Indonesia. `GET /hotels/search?city=Bali` returned Punakha resorts in Bhutan and `GET /airports/search?place=Bali` returned PBH/BUT. The shared OpenWeatherMap geocoder prefers the first exact name match, and OpenWeatherMap seems to lack the island as a place. Every geocoded route (weather, places, hotels, photos, airports and itinerary context) is affected, and Bali is one of the suggested cities on Hotels and Flights. A likely fix is a geocoder that ranks by importance (e.g. Geoapify geocoding with the existing key), which needs a decision and a live check.

Update 2026-10-24: KI-25 resolved by Geoapify geocoding (DECISIONS 039). Live: Bali → Indonesia (20 hotels around the island, DPS/BWX airports, Bali weather), Osaka → the city (hotels in Namba/Chuo, not Sakai), and Kyoto, Tokyo, Paris, Rome, London, Barcelona, Sydney, New York, Phuket and Tuscany resolve to the expected country. Remaining limits: a place the user means in a smaller country ("Bali, Bhutan" works when typed that way) still needs the user to say so. A "which country?" choice (option 2) was deferred by the user on 2026-10-24; see HANDOVER.md and TASKS.md. Lesson: the first request after `uvicorn --reload` can fail while the server restarts; retry before treating it as a bug.
