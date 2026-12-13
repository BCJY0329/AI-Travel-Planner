# Supabase + Google sign-in: build plan

**Status: plan agreed, 2026-12-13; build ON HOLD until the user is free (DECISIONS 093). Nothing here is built, and the plan and packages still need the user's go-ahead.** It follows DECISIONS 092 and `docs/SUPABASE_SETUP.md`. New packages need the user's explicit approval (section 9), and Flutter work waits until the 088 chat-flow tests are done.

## 0. Decisions in this plan

From DECISIONS 092: Supabase Postgres + Supabase Auth with Google. The app uses Supabase only to sign in (publishable key). The backend checks the token against Supabase's public keys and is the only thing that touches the database. Web first (port 5187), Android later. Signing in is optional: only saving and reopening need it.

Settled with the user on 2026-12-13, for this plan:

| # | Question | Answer |
|---|---|---|
| 1 | Saving | **Manual.** A "Save trip" button. No autosave. |
| 2 | Reopening a trip | **Carry on where you left off.** The chat with Lemon is restored and stays live, so asking for edits keeps working. |
| 3 | Database packages | Left to the supervisor: **psycopg 3 + PyJWT** (section 9). |
| 4 | Delete account | **Later.** It needs the `sb_secret` key on the backend. |
| 5 | Sign-in methods | **Google only.** Email sign-in is switched off in the dashboard. The backend also refuses tokens from any other provider. |
| 6 | Row Level Security | **Locked, backend only.** RLS is on with no policies, and the app and anonymous roles get no grants. |
| 7 | Opening a saved trip over an unsaved one | **Ask first:** "Save this trip first?" Save / Don't save / Cancel. |
| 8 | Sign-out | **Clears the trip on screen.** If it has unsaved changes, "Save first?" comes before it's cleared. |
| 9 | Trip limit | **50 per account.** At the limit, saving asks the traveller to delete an old trip. |

What the Supabase MCP found (read-only, 2026-12-13): no tables in `public` and no migrations. `pgcrypto`, `uuid-ossp`, `pg_stat_statements` and `supabase_vault` are installed.

## 1. How the pieces fit

```
Flutter app ─ supabase_flutter (auth only) ─> Supabase Auth ─> Google
   │  access token (JWT, ES256)
   └─ HTTPS + "Authorization: Bearer <token>" ─> FastAPI /trips, /account
                                                  │ checks the token with the JWKS (cached)
                                                  └─ psycopg pool ─> Supabase Postgres (Session pooler)
```

- The existing routes (`/lemon/*`, `/weather`, `/places`, …) **stay open and don't change**. Only the new `/trips` and `/account` routes need a token. Planning, chatting and every search tab work the same signed in or out.
- If `SUPABASE_URL` or `SUPABASE_DB_URL` is blank, the backend still starts, and the new routes answer **503 `accounts_unavailable`**. If the app is launched without the Supabase `--dart-define`s, it hides sign-in and "Save trip" and behaves exactly as it does today.

## 2. Database: migration file

The file is `supabase/migrations/20261213000000_accounts_and_trips.sql`, a new folder at the project root, named the way the Supabase CLI names migrations so it can be adopted later. **The user reads it and runs it in the dashboard's SQL Editor.** Claude only checks the result afterwards with the read-only MCP (`list_tables`, `get_advisors`).

```sql
-- LemonTrip accounts and saved trips (DECISIONS 092 / 093).
-- Only the FastAPI backend reads or writes these tables. It connects as the
-- database owner, which RLS doesn't restrict. RLS is on with no policies,
-- and the Data API roles get no grants, so the publishable key can't reach them.

create table public.profiles (
  id          uuid primary key references auth.users (id) on delete cascade,
  chat_mode   text not null default 'free' check (chat_mode in ('free', 'guided')),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table public.trips (
  id             uuid primary key default gen_random_uuid(),
  user_id        uuid not null references auth.users (id) on delete cascade,
  title          text not null check (char_length(title) between 1 and 120),
  destination    text not null check (char_length(destination) between 1 and 120),
  start_date     date not null,
  end_date       date not null,
  day_count      int  not null check (day_count between 1 and 30),
  brief          jsonb not null,           -- TripRequest (incl. pace, must_visit, hotel)
  plan           jsonb not null,           -- ItineraryResponse (days, per-day hotels, warnings, hotel_options)
  chat           jsonb not null,           -- ChatSnapshot: transcript + chat state to carry on
  schema_version int  not null default 1,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  check (end_date >= start_date)
);

create index trips_user_recent on public.trips (user_id, updated_at desc);

alter table public.profiles enable row level security;
alter table public.trips    enable row level security;

revoke all on table public.profiles from anon, authenticated;
revoke all on table public.trips    from anon, authenticated;
```

Notes:
- **One trip is one row.** The chat history lives in the `chat` column of its trip rather than in a separate table. It is always saved and loaded together with its trip, and `GET /trips` (the list) never selects it.
- **The 50-trip limit** is checked by the backend inside the insert transaction (`select count(*) … for update` on the user's profile row), so two saves at once can't get past it.
- **`schema_version`** lets later model changes migrate old JSON when it's read, instead of needing a new SQL migration.
- **`updated_at`** is set by the backend's `update` statement, so no trigger is needed.
- **Profile rows** are created by the backend on the first signed-in request (`insert … on conflict do nothing`), so nothing goes in the `auth` schema.
- **Deleting a user** in the dashboard removes their profile and trips (`on delete cascade`). That's the manual path until "delete account" is built.

## 3. Backend

### 3.1 Files

| File | What it does |
|---|---|
| `services/auth.py` | Token check (3.2), `require_user` dependency, `AuthUser(id, email)` |
| `services/db.py` | `AsyncConnectionPool` from `psycopg_pool`. It is created closed and opened in the app's lifespan only if `SUPABASE_DB_URL` is set (`min_size=1`, `max_size=4`, 10 s connect timeout). `get_pool()` raises `AccountsUnavailable` otherwise. |
| `services/trips_store.py` | `TripStore` protocol plus `PostgresTripStore`: list / create / get / replace / delete trips, get / put preferences. Plain parameterised SQL. Every query filters on `user_id`. |
| `models/trips.py` | The Pydantic models in 3.4 |
| `routers/account.py` | The routes in 3.3 |
| `main.py` | Adds a `lifespan` that opens and closes the pool, and includes `account.router`. Nothing else changes; CORS already allows the `Authorization` header. |
| `config.py` | Already has `SUPABASE_URL` and `SUPABASE_DB_URL` (in the working tree). No change. |
| `.env.example` | Adds blank `SUPABASE_URL=` and `SUPABASE_DB_URL=`, with a comment. The template is public. The private `.env` is never opened. |
| `requirements.txt` | Pins the new packages (section 9) |

### 3.2 Token check

1. Read `Authorization: Bearer <jwt>`. If it's missing, return **401 `not_signed_in`**.
2. Read the header's `kid` and `alg`. Only **ES256** and **RS256** are accepted. HS256 (the legacy shared secret) and `none` are refused.
3. **Look up the signing key** in the JWKS from `{SUPABASE_URL}/auth/v1/.well-known/jwks.json`.
   - The JWKS is fetched with **httpx (async)**, not PyJWT's `PyJWKClient`, which is synchronous and would block the event loop.
   - The key set is cached for 10 minutes. An unknown `kid` forces one refetch, at most once every 60 s.
   - If Supabase can't be reached and nothing is cached, return **503**.
4. Verify the token with `jwt.decode(token, PyJWK(jwk), algorithms=[alg], audience="authenticated", issuer=f"{SUPABASE_URL}/auth/v1", leeway=30, options={"require": ["exp", "sub", "iat"]})`.
5. **Check the claims:**
   - `role == "authenticated"`
   - `is_anonymous` is not true
   - `app_metadata.provider == "google"` (Google only, decision 5)
6. Any failure returns **401 `invalid_token`**. The reason goes to the log as a fixed category and never includes the token.
7. On success, return `AuthUser(id=UUID(sub), email=claims.get("email"))`.

The app already has the user's name and picture from its Supabase session, so the backend doesn't store them.

### 3.3 Routes (all need `require_user`)

| Method & path | Body → response | Errors |
|---|---|---|
| `GET /account/preferences` | → `Preferences` (`chat_mode`, `is_new`) | 401, 503 |
| `PUT /account/preferences` | `Preferences` → `Preferences` | 401, 422, 503 |
| `GET /trips` | → `TripList` (`trips: [TripSummary]`, newest first, `limit: 50`) | 401, 503 |
| `POST /trips` | `TripSave` → `TripSummary` (201) | 401, 409 `trip_limit`, 413, 422, 503 |
| `GET /trips/{id}` | → `TripDetail` | 401, 404, 503 |
| `PUT /trips/{id}` | `TripSave` → `TripSummary` (full replace) | 401, 404, 413, 422, 503 |
| `DELETE /trips/{id}` | → 204 | 401, 404, 503 |

- **Someone else's trip** gets 404, not 403, so trip ids can't be probed.
- **413 `too_large`:** the request body is capped at **1 MB**, checked from `Content-Length` and the body length before parsing.
- **503 `accounts_unavailable`:** the database isn't configured or can't be reached. The app shows Retry.
- **Two devices** saving the same trip: the last save wins (KI entry, section 10).

### 3.4 Pydantic models (`models/trips.py`)

```python
class Preferences(BaseModel):
    chat_mode: Literal['free', 'guided']
    is_new: bool = False             # response only: profile just created, app may push its device value

class SavedMessage(BaseModel):       # one chat bubble, as text the app can rebuild
    sender: Literal['bot', 'user']
    kind: Literal['text', 'itinerary', 'spots', 'edit', 'media']
    text: Optional[str] = Field(None, max_length=4000)
    spots: List[PopularSpotOut] = Field(default_factory=list, max_length=60)   # kind 'spots'

class ChatSnapshot(BaseModel):
    version: int = 1
    mode: Literal['free', 'guided']
    history: List[ChatTurn] = Field(default_factory=list, max_length=300)      # what /lemon/chat gets
    messages: List[SavedMessage] = Field(default_factory=list, max_length=400) # what the panel shows
    suggested_replies: List[str] = Field(default_factory=list, max_length=8)   # last open question's replies
    next_field: Optional[str] = Field(None, max_length=40)
    state: Dict[str, Any] = Field(default_factory=dict)   # controller extras (hotel_choice, spots flags…), size-checked

class TripSave(BaseModel):
    title: str = Field(..., min_length=1, max_length=120)  # default from the app: "Kyoto, 3–7 Apr"
    brief: TripRequest            # existing model, reused as is
    plan: ItineraryResponse       # existing model, reused as is
    chat: ChatSnapshot

class TripSummary(BaseModel):
    id: UUID
    title: str
    destination: str
    start_date: date
    end_date: date
    day_count: int
    created_at: datetime
    updated_at: datetime

class TripDetail(TripSummary):
    brief: TripRequest
    plan: ItineraryResponse
    chat: ChatSnapshot

class TripList(BaseModel):
    trips: List[TripSummary]
    limit: int = 50
```

- **Dates and day count:** `destination`, `start_date`, `end_date` and `day_count` are taken from `brief` and `plan` on the server and are never trusted from the client. `day_count` must equal `len(plan.days)`, which is at most 30.
- **Must-visits and the hotel** are already part of `TripRequest` and the plan's days, so they get no separate fields.
- **`ItineraryActivity.place_ref`** is `exclude=True`, so it isn't stored. That's fine, because the app never sends it.
- **Model drift:** the Dart models must mirror these. `TripSummary`, `TripDetail`, `ChatSnapshot` and `Preferences` go into a new `lib/models/trip_models.dart`.

### 3.5 Backend tests (offline, `unittest`, same patterns as now)

**Setup:**
- A fake `config` module in `sys.modules` (`SUPABASE_URL="https://test.supabase.co"`, `SUPABASE_DB_URL=""`).
- An **EC P-256 key pair generated in the test** with `cryptography`. Its public JWK is served by `httpx.MockTransport` as the JWKS.
- An **in-memory `MemoryTripStore`** swapped in through `app.dependency_overrides`. No Postgres and no network.
- The `test_auto_provider.py` stub list gains the JWKS fetch (`auth._fetch_jwks`), so no other suite can reach the network.

**`tests/test_auth.py`**
- A valid token passes.
- These are refused: expired, wrong `aud`, wrong `iss`, HS256 token, `alg: none`, a token signed with another key, missing `sub`, anonymous user, `provider: email`, and a missing header.
- An unknown `kid` refetches the JWKS once. A second unknown `kid` within 60 s doesn't refetch.
- JWKS unreachable with nothing cached gives 503.
- The token never appears in the logs.

**`tests/test_trips.py`**
- Create, list, get, replace and delete.
- The plan comes back byte-for-byte the same in meaning: it round-trips through `ItineraryResponse`.
- User B gets 404 on user A's trip for get, put and delete.
- The 51st trip gives 409 `trip_limit`.
- A body over 1 MB gives 413.
- `day_count` and `len(days)` mismatch gives 422.
- The list excludes `chat` and `plan`.
- No database configured gives 503.
- Preferences: the first GET has `is_new=true`, then PUT and GET return the new value.

**Postgres SQL:** checked only in the live step (section 8). The store is kept small so that the offline fake and the SQL share one documented contract.

## 4. Flutter

### 4.1 Configuration and start-up

- **`lib/config/supabase_config.dart`:** `const supabaseUrl = String.fromEnvironment('SUPABASE_URL')` and `const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY')`, plus `bool get accountsEnabled`. The keys are never in the repo.
- **`main.dart`:** if `accountsEnabled`, runs `await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey)`. The parameter is still called `anonKey`, and the publishable key goes there. PKCE flow is the default.
- **Launch command:**
  ```
  flutter run -d chrome --web-port 5187 --dart-define=SUPABASE_URL=… --dart-define=SUPABASE_PUBLISHABLE_KEY=…
  ```
  The user can keep these in an untracked `dart_defines.json` and use `--dart-define-from-file=dart_defines.json`, which would be added to `.gitignore`.

### 4.2 Services (new files in `lib/services/`)

- **`auth_service.dart`:**
  - `abstract class AuthService { AppUser? get user; Stream<AppUser?> get changes; Future<void> signInWithGoogle(); Future<void> signOut(); Future<String?> accessToken(); }`
  - `SupabaseAuthService` wraps `client.auth`:
    - `signInWithOAuth(OAuthProvider.google, redirectTo: Uri.base.origin)` (web)
    - `accessToken()` returns `currentSession?.accessToken`, after a refresh if it expires within 60 s
  - `DisabledAuthService` is used when not configured. `AppUser` carries `id`, `email`, `name` and `avatarUrl` from the Google metadata.
- **`trips_api_service.dart`:**
  - Covers the 7 routes in 3.3, sends the Bearer token, and has a 15 s timeout (backend calls are DB-only).
  - On 401 it refreshes the session once and retries.
  - Errors become typed results (`notSignedIn`, `limitReached`, `notFound`, `unavailable`, `failed`). The UI shows Retry, and nothing is ever faked.
- **`pending_save.dart`:** stores one session snapshot in `shared_preferences` (key `pending_save_v1`) across the sign-in redirect (4.4).
- **`LemonApiService` is unchanged:** Lemon routes don't need a token, so the existing fakes and tests aren't affected.

### 4.3 Saving and restoring the session (decision 2: carry on with Lemon)

**Snapshot.** New file `lib/chat/trip_snapshot.dart`, built when `lib/chat/` is free again. `LemonChatController` gains:
- `TripSnapshot toSnapshot()` builds:
  - `brief`: the `TripRequest` last planned
  - `plan`: `latestItinerary`, including accepted edits and moves, and the per-day hotels from `setHotel`
  - `chat`: a `ChatSnapshot` made of `_history` (so `/lemon/chat` keeps its context and `plan_summary`), the visible messages as `SavedMessage`s, the last open question's suggested replies and `next_field`, the mode, and the small state the flow needs (`pace`, `mustVisit`, `hotelChoice`, `tripHotel`, `selectedInterests`, `otherInterests`, `travelers`, `budgetLevel`, the spots and hotel "answered/defaulted" flags)
- `Future<void> restore(TripDetail trip)`:
  - Puts all of the above back, sets the phase to "plan ready" and rebuilds `stayNotifier`, so the Itinerary and Hotels tabs show the trip.
  - Message bubbles come back without the 3–6 s pacing.
  - It doesn't call the API. Legs are fetched again lazily when a day opens, as now.
- `String? savedTripId`, plus `bool hasUnsavedChanges`:
  - Set on any change to the plan, brief, hotel or chat after a save or load.
  - Cleared by a successful save.

**How messages are stored:**

| Message | Stored as | On restore |
|---|---|---|
| `text`, `quickReplies` | text | Shown as text. Only the **last** open question keeps its suggested replies. |
| `itinerary` | marker | The itinerary card, pointing to the saved plan |
| `spots` | the spot list | The list. Buttons are live only if that's still the open step. |
| `editPreview` | its final result ("Kept the old day 2" / "Day 2 updated") as text | Text. A pending preview isn't saved; Lemon says the change wasn't applied. |
| `media` | the places found and their final state, as text | Text. **Photos are never stored**, as now. |
| `datePicker`, `loading` | skipped | None |

New `toJson` methods are needed:
- `ItineraryResponse` has `fromJson` but no `toJson` today
- `ChatMessage` (to `SavedMessage`)
- `PopularSpot` and `MustVisitPlace`, where they're missing

### 4.4 Sign-in flow (web, port 5187)

1. The top bar gets an account button (4.5). The traveller taps **Sign in**, or taps **Save trip** while signed out.
2. Web sign-in **leaves the page** (redirect to Google and back), and Flutter web loses its memory. So before redirecting with an open trip, the app writes `pendingSave` (the snapshot plus "save after sign-in: yes/no") to `shared_preferences`.
3. Google returns to `http://localhost:5187/?code=…`. `supabase_flutter` swaps the code for a session (PKCE), and `AuthService.changes` emits the user.
4. On start-up, if a `pendingSave` exists:
   - The app restores it into the controller and deletes it.
   - If "save after sign-in", it saves the trip and shows "Trip saved".
   - If sign-in failed or was cancelled, the trip is still restored and Lemon says "Sign-in didn't finish. Your trip is still here."
5. **Preferences:**
   - After sign-in: `GET /account/preferences`. If `is_new`, the app sends the device's chat mode up. Otherwise it applies the account's mode on the device.
   - Later mode changes are saved on the device as now, plus a `PUT` when signed in. A failed PUT is ignored quietly; the device value still applies.
6. **Sign-out** (decision 8): if there are unsaved changes, "Save first?" (Save / Don't save / Cancel). Then `signOut()`, clear the controller (back to the greeting) and remove any `pendingSave`.

The **Android** deep link (`com.lemontrip.app://login-callback`, app id change from `com.example.travel_planner_frontend`, intent filter) is a follow-up, not in this build.

### 4.5 UI: mockup first

Before any UI code, the supervisor shows the user a mockup of the three pieces for approval. The memory rule "avoid an AI look" and the button styles in DECISIONS 089 apply.
- **Account button** in the top bar:
  - Signed out: a "Sign in" partner button (`ctaSoft`).
  - Signed in: the Google photo or initial, opening a menu: *My trips*, *Sign out*, and the email in small text.
- **Save trip** on the itinerary page header once a plan exists. It's a navy main button reading **Save trip**, then **Saved** (disabled), then **Save changes** after an edit.
  - Saving shows a progress state.
  - On a failure the button returns to "Save changes" and shows a "Couldn't save. Retry" line.
  - At the limit: "You have 50 saved trips. Delete one to save this one." with a link to My trips.
- **My trips:** a sheet on narrow screens and a dialog on wide ones.
  - One row per trip: title, destination, dates, "edited 2 days ago". Tapping a row opens the trip, and each row has a *Delete* action that asks to confirm.
  - Empty state: "No saved trips yet."
  - Opening a trip over unsaved work asks first (decision 7).
- Lemon's chat is **not** given a "save" command in this build. It could come later.

### 4.6 Using the app without signing in

- **Not configured:** no account button and no Save trip. The app is exactly as it is today.
- **Configured but signed out:** everything works. Save trip is visible and starts sign-in (4.4). My trips is only in the signed-in menu.
- **Auth or DB problems never block planning.** Only the save and load parts show errors.

### 4.7 Flutter tests (after the 088 work is done; fakes only, never Supabase)

- **Fakes:** `FakeAuthService` (signed in/out, a stream) and `FakeTripsApi` (in-memory, with switches for failure, limit and 404). Nothing calls `Supabase.initialize` in tests.
- **Snapshot round-trip:** a planned, edited trip with a hotel and must-visits turns into JSON and back, and `restore` shows the same itinerary, hotels, chat text, open question and suggested replies.
- **After restoring**, a free-text edit request still sends the restored `history` and `planSummary` (fake `sendChatTurn` records it).
- **Saving:**
  - Save while signed out writes `pendingSave` and calls `signInWithGoogle`.
  - After a simulated return, the trip is restored and saved once.
- **Buttons and prompts:**
  - Save → Saved → edit → Save changes.
  - A save failure shows Retry.
  - At the limit, the limit message appears.
  - Opening over unsaved work asks first; Cancel keeps it and Don't save replaces it.
  - Sign-out with unsaved changes asks first and then clears the trip.
- **Preferences:** a new profile gets the device mode pushed up, and an existing one applies the account's mode.
- **Not configured:** no account UI. The existing smoke test still passes unchanged.
- **Layout:** account button, Save trip and My trips at 360, 800 and 1440 px.
- **Existing tests:** the `LemonApiService` fakes don't change. New constructor parameters (`AuthService`, `TripsApi`) are optional and default to disabled, so the 088 tests don't need edits.

## 5. Security notes

- **Keys:**
  - The publishable key is public by design.
  - The DB connection string lives only in `travel_backend/.env`.
  - The `sb_secret` key isn't used in this build.
  - Claude never reads any of them.
- **Isolation:** every SQL statement includes `where user_id = %s` with the id from the verified token, never from the request body.
- **RLS:** locked with no policies, and the Data API roles are revoked. After running the migration, the supervisor runs `get_advisors` (security) through the read-only MCP and expects no "RLS disabled" or "exposed table" warnings.
- **CORS:** unchanged (`*`). Tokens go in a header, not cookies, so credentials-mode CORS isn't involved. Tightening origins before any deployment stays on KI-12.
- **Logs:** never the token, the email, or trip contents. Only the route, status, user-id prefix (8 chars) and timing are logged.

## 6. Known limits to record

- Last write wins when two devices save the same trip.
- Free Supabase projects pause after about a week idle. The app then shows "Accounts unavailable. Retry", and the user restores the project in the dashboard.
- The Google consent screen is in Testing, so only the listed test users can sign in.
- Android sign-in isn't built.
- Delete account isn't built (use the dashboard).

## 7. Build order

Each step is checked by the supervisor (diff, re-run tests) before the next one starts.

1. **Approval of this plan and the packages** (section 9).
2. **Migration file:** `lemon-helper` writes `supabase/migrations/20261213000000_accounts_and_trips.sql` from section 2. The user reads it and runs it in the SQL Editor. The supervisor checks it with the MCP (`list_tables` verbose, `get_advisors`).
3. **Backend packages:** the user approves, then installs into `travel_backend/venv` (`.\venv\Scripts\python.exe -m pip install …`) and pins them in `requirements.txt`.
4. **Backend:** `lemon-builder` writes the section 3 files and tests. Backend checks: the new suites plus the full `unittest discover`.
   - *This step touches no Flutter files, so it can run while the 088 tests are still going.* It waits only for the user's go-ahead.
5. **UI mockup** (4.5) goes to the user for approval.
6. **Flutter**, only after the user says the 088 tests are done:
   1. Add `supabase_flutter` to `pubspec.yaml` and run `flutter pub get`.
   2. `supabase_config.dart`, the `main.dart` start-up and the services (4.2).
   3. `toJson` methods, `trip_snapshot.dart`, and controller `toSnapshot` / `restore` / unsaved tracking (4.3).
   4. Sign-in flow and pending save (4.4).
   5. UI from the approved mockup (4.5).
   6. Tests (4.7), then `flutter analyze --no-pub` and the full `flutter test --no-pub`, run by `lemon-helper`.
7. **Live check, with the user's OK** (section 8).
8. **Docs:** hand the section 10 list to whoever writes the end-of-session updates.

## 8. Live check (only with the user's go-ahead)

1. Start the backend with the venv. Run the web app on port 5187 with the `--dart-define`s.
2. Sign in with a test Google account. Plan a short trip, save it, reload the page, open My trips and reopen it. Then ask Lemon for an edit and save the change.
3. Supervisor, read-only MCP:
   - `select id, title, day_count, jsonb_array_length(plan->'days'), updated_at from trips`, showing no trip contents to anyone else
   - `get_advisors` (security)
4. Sign out: the screen clears. Sign in again: the trip is in My trips.
5. Record the result in TESTING.md as "live, manual", separating what passed, what failed and what wasn't run.

## 9. New packages (each needs the user's explicit approval)

Versions as published on 2026-12-13 (PyPI / pub.dev). The installed Flutter is 3.47.7 with Dart 3.13.5, which meets `supabase_flutter`'s requirement (Dart ≥ 3.9, Flutter ≥ 3.35). The backend venv runs Python 3.11.9, which all the Python packages support (≥ 3.10).

**Backend (`requirements.txt`, pinned like the others):**

| Package | Version | Why |
|---|---|---|
| `psycopg[binary]` | `3.3.10` | Postgres driver (async). Prebuilt wheels, so no compiler is needed on Windows. |
| `psycopg-pool` | `3.3.4` | Connection pool for the Session pooler |
| `PyJWT[crypto]` | `2.15.1` | Verifies ES256/RS256 Supabase tokens |
| `cryptography` | `51.0.1` | Comes with `PyJWT[crypto]`. Pinned so the venv is reproducible; also generates test keys. |

Why not the alternatives:
- **SQLAlchemy + asyncpg:** a much bigger layer for 7 queries.
- **`supabase-py`:** goes through the Data API, which would need RLS policies and the secret key, against decision 6.
- **`python-jose`:** less maintained than PyJWT.

**Flutter (`pubspec.yaml`):**

| Package | Version | Why |
|---|---|---|
| `supabase_flutter` | `^2.18.5` | Google sign-in, PKCE, session storage and refresh |

It brings in `supabase`, `gotrue`, `postgrest`, `realtime_client`, `storage_client`, `functions_client`, `app_links`, `url_launcher` and others. Only `auth` is used, and `pubspec.lock` will grow.

No other new packages. `shared_preferences` (already approved) holds the pending save.

## 10. Doc changes to hand over (not made by this session)

- **DECISIONS 093 – "Accounts and saved trips: build":**
  - The settled answers in section 0 (manual save; live restore; psycopg + PyJWT; Google only; locked RLS; ask before replacing; sign-out clears; 50-trip limit; delete account later).
  - The pending-save-across-redirect design.
  - Last write wins.
  - Mark it "accepted, not built" until it's built.
- **DECISIONS 092:** add a line "Build plan: `docs/SUPABASE_PLAN.md` (093)".
- **API.md:** the 7 routes in 3.3 with their models and errors.
- **API.md opening line:** "Routes currently have no authentication" becomes "Only `/trips` and `/account` need a Supabase token".
- **ARCHITECTURE.md:**
  - Replace "No database integration exists" with the section 1 diagram.
  - Add Supabase to External services.
  - Add the `lifespan` pool.
- **TASKS.md:** the section 7 steps as a checklist, with step 4 able to start once approved.
- **KNOWN_ISSUES.md:**
  - KI-12, partial: the account routes now need a token, the rest stay open, and CORS is unchanged.
  - New entries: last write wins; the free project pauses after about a week; Testing-mode consent screen; Android sign-in not built; delete account not built.
- **TESTING.md:**
  - The new backend suites and Flutter tests once they've run.
  - The launch command with `--dart-define`s.
- **CLAUDE.md:**
  - Architecture gains a short "Accounts" paragraph (routes, `require_user`, the store, the fakes in tests).
  - The test-stub list gains `auth._fetch_jwks`.
  - The API-fake rule gains `FakeAuthService` and `FakeTripsApi`.
- **AGENTS.md** code map: `routers/account.py`, `services/auth.py`, `services/db.py`, `services/trips_store.py` and `supabase/migrations/`.
- **SUPABASE_SETUP.md:**
  - Step 4.3 becomes "Email: turn **off** (Google only)".
  - Add the `dart_defines.json` launch option.
- **`.gitignore`:** add `dart_defines.json`. This is a config change, so it needs approval.
