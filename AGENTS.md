# Project guidance

## Start here

Read this file and `docs/TASKS.md` at the start of a project session. Inspect `git status --short` before editing; existing uncommitted work belongs to the user. The project root is `Work3 - AI Travel Planner`, containing `travel_backend/` and `travel_planner_frontend/`.

## Scope and permissions

Follow the user's current request. Reference documents and backlog items do not authorize unrelated implementation work. Keep changes within the approved scope; ask before expanding it. Preserve existing work and do not commit, push, install tools, or change dependencies unless authorized by the task.

Never read, print, or commit `.env` files or API keys. Do not include secrets in logs, examples, screenshots, or reports. The public `travel_backend/.env.example` template exists; private `.env` files must remain untouched.

## Code map

- `travel_backend/main.py`: FastAPI app, middleware, routers, health check.
- `travel_backend/routers/`: weather (also the shared geocoder), places, flights, hotels, photos (Pixabay), airports (Duffel), Lemon endpoints.
- `travel_backend/models/`: Pydantic chat and itinerary contracts.
- `travel_backend/services/itinerary_builder.py`: context gathering and itinerary validation.
- `travel_backend/services/chat_parser.py`: AI chat extraction and local mock parser.
- `travel_backend/services/llm_providers/factory.py`: actual accepted provider names.
- `travel_backend/services/llm_providers/auto_provider.py`: registered fallback implementation with caller-specific validation.
- `travel_backend/services/amadeus_client.py`: legacy client, not used by current flight/hotel routers.
- `travel_planner_frontend/lib/config/`: theme and API base address.
- `travel_planner_frontend/lib/chat/`: conversation state and itinerary notification.
- `travel_planner_frontend/lib/services/`, `travel_planner_frontend/lib/models/`, `travel_planner_frontend/lib/screens/`, `travel_planner_frontend/lib/widgets/`: HTTP, models, views, and components.
- `travel_planner_frontend/test/`: widget tests with fake services; `widget_test.dart` is the app smoke test.
- `travel_backend/tests/`: offline backend suites; `travel_backend/tools/`: opt-in live provider diagnostics.

## Commands and local prerequisites

Use PowerShell and quote paths containing spaces. From the project root, `git status --short` and `git diff --check` work. Use `rg` for source searches and restrict searches to source directories; exclude secrets and virtual environments.

Python is not found on PATH. Since 2026-11-05 `travel_backend/venv` works again (Python 3.11.9; the old one is kept untracked as `venv_old/`, KI-07): run the offline backend suite (`travel_backend/tests/`) with `.env\Scripts\python.exe -m unittest discover -s tests -v` from `travel_backend/`. `docs/TESTING.md` also records the older external-interpreter command.

Flutter and Dart launchers are available. In `travel_planner_frontend/`, run `flutter analyze --no-pub` and `flutter test --no-pub`; latest results are in `docs/TESTING.md`. In the agent sandbox Flutter may fail SDK ownership checks; do not change Git trust settings to work around it. Setup/build commands may download dependencies or write SDK caches; honor session permissions.

## Implementation conventions

Treat routers, models, and the provider factory as evidence of current behavior; comments and older READMEs may lag behind. Keep Dart JSON mappings aligned with Python response models. `auto` is registered and covered by offline tests; do not describe live provider behavior as verified without a live check. Distinguish demo data from verified external results.

Run focused checks for meaningful behavior changes and report passed, failed, and unrun checks separately. Do not import configuration merely to inspect documentation: it can load credentials. See `docs/TESTING.md` for isolated testing guidance.

## Subagents

The main session (Opus) supervises two project subagents in `.claude/agents/`: `lemon-builder` (Sonnet) for code and tests, and `lemon-helper` (Haiku) for lookups, test runs, mechanical edits and doc drafts. It briefs them in full and checks their work before reporting to the user. See `CLAUDE.md` "Supervisor workflow (subagents)" and DECISIONS 091. The rules in this file bind the subagents too.

## Finish a session

Update affected documentation within authorized scope: progress in `docs/TASKS.md`, new issues/lessons in `docs/KNOWN_ISSUES.md`, numbered architectural decisions in `docs/DECISIONS.md`, and endpoint changes in `docs/API.md`. Do not invent historical decisions or mark source-inspected behavior as runtime-tested. Report changed files, checks, limitations, and remaining work; preserve unrelated files.
