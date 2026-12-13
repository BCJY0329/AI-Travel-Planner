# Supabase and Google sign-in: setup guide

Written 2026-12-13, when we chose Supabase for the database and for sign-in. **You do these steps yourself**, in the Supabase and Google dashboards. Claude never reads `.env` or keys, so the values go straight from the dashboards into your files. When you're done, tell Claude which steps you finished. No code has been written for this yet; the build plan comes after this setup.

Dashboard menus move around from time to time. If a label doesn't match, use the search box in that dashboard. The official guides are linked at the end.

## How the pieces will fit

```
Flutter app ── "Sign in with Google" ──> Supabase Auth ──> Google
     │  (gets a sign-in token)
     │
     └── HTTP + token ──> FastAPI backend ── checks the token (Supabase's public keys)
                                │
                                └── reads/writes ──> Supabase Postgres (your data)
```

- The **app** uses Supabase only to sign in. It holds the **publishable key**, which is safe to ship in an app.
- The **backend** is the only thing that touches the database. It holds the **database connection string** in `travel_backend/.env`.
- **Claude** gets read-only access to the database through the Supabase MCP server (step 5).

Keep a private note (a password manager is best) for the values marked **📋 save**.

---

## Step 1: Create the Supabase project

1. Go to <https://supabase.com>, sign up (signing up with GitHub or Google is fine), and create an **organization**. The Free plan is enough.
2. Click **New project**:
   - **Name:** `lemontrip`
   - **Database password:** click *Generate a password*. **📋 Save it.** You can't see it again later, only reset it.
   - **Region:** the closest to you, e.g. *Southeast Asia (Singapore)*.
   - Leave the other options at their defaults.
3. Wait a minute or two for the project to start.
4. **📋 Save the Project ID** (also called the *project ref*: about 20 lowercase letters). It's in **Project Settings → General**, and it's also part of your project URL: `https://<project-ref>.supabase.co`.

> Free projects **pause after about a week without use**. If the app suddenly can't sign in or save, open the Supabase dashboard and click *Restore project*.

## Step 2: Collect the keys and the connection string

1. **Project Settings → API Keys**:
   - **📋 Save the Project URL** (`https://<project-ref>.supabase.co`).
   - **📋 Save the publishable key** (starts with `sb_publishable_…`). The app will use it. If you only see *anon* and *service_role* under "Legacy API keys", create the new keys on that page.
   - The **secret key** (`sb_secret_…`) is not needed for now. Never put it in the Flutter app.
2. **Project Settings → JWT Keys** (may be called *JWT Signing Keys*): check that the current key is an **asymmetric** one (ECC / ES256), which new projects use by default. The backend will check sign-ins with Supabase's public keys, so it never needs a shared JWT secret. If it still shows only a "Legacy JWT secret", click to migrate to the new signing keys.
3. Click **Connect** at the top of the dashboard and pick **Session pooler**, which works on any home internet. The *Direct connection* needs IPv6, which many home connections don't have.
   - Copy the **URI**. It looks like `postgresql://postgres.<project-ref>:[YOUR-PASSWORD]@aws-0-<region>.pooler.supabase.com:5432/postgres`.
   - Replace `[YOUR-PASSWORD]` with the database password from step 1. **📋 Save it**: this is the database connection string.

### Where the values go (you edit these files; Claude won't open them)

Add to **`travel_backend/.env`**:
```
SUPABASE_URL=https://<project-ref>.supabase.co
SUPABASE_DB_URL=postgresql://postgres.<project-ref>:<password>@aws-0-<region>.pooler.supabase.com:5432/postgres
```
The publishable key goes into the Flutter app. The build plan will set out exactly how (most likely a `--dart-define` at launch, so it's never committed). Until then, just keep it in your note.

## Step 3: Google Cloud: create the sign-in client

1. Go to <https://console.cloud.google.com> and create a new project (top bar → project picker → **New project**), e.g. `LemonTrip`.
2. Open **APIs & Services → OAuth consent screen**. Newer consoles call it **Google Auth Platform**; click *Get started* if asked.
   - **Branding / App information:** app name `LemonTrip`, your support email, developer contact email.
   - **Audience:** **External**. Leave the status on **Testing** for now, and under **Test users** add the Google accounts you'll sign in with (yours, plus anyone testing). While in Testing, only these accounts can sign in. Publishing the app comes later, before real users.
   - **Data access / Scopes:** add `openid`, `.../auth/userinfo.email` and `.../auth/userinfo.profile`. These are the basic, non-sensitive ones and need no Google review.
3. In Supabase, open **Authentication → Sign In / Providers → Google**. Don't enable it yet; just **copy the Callback URL** shown there. It looks like `https://<project-ref>.supabase.co/auth/v1/callback`.
4. Back in Google: **APIs & Services → Credentials** (or **Google Auth Platform → Clients**) → **Create credentials → OAuth client ID**:
   - **Application type:** **Web application** (also used for the Android app with this sign-in method).
   - **Name:** `LemonTrip Supabase`
   - **Authorized JavaScript origins:** `http://localhost:5187`
   - **Authorized redirect URIs:** the Supabase **Callback URL** from step 3.
   - Click **Create**. **📋 Save the Client ID and the Client secret.**

## Step 4: Supabase: switch on Google and set the return addresses

1. **Authentication → Sign In / Providers → Google**:
   - Turn on **Enable Sign in with Google**.
   - **Client IDs:** paste the Google **Client ID**.
   - **Client Secret:** paste the Google **Client secret**.
   - **Save.**
2. **Authentication → URL Configuration**. These are where Supabase is allowed to send people back to after sign-in:
   - **Site URL:** `http://localhost:5187`
   - **Redirect URLs**, add each:
     - `http://localhost:5187/**`
     - `com.lemontrip.app://login-callback` (for the Android app later; the build plan sets up the matching deep link)
3. Optional: **Authentication → Sign In / Providers → Email**. Leave it on or turn it off. The plan assumes Google only, unless you say otherwise.

> **Port 5187 matters.** Google and Supabase only return people to the exact addresses listed. When we test sign-in, run the web app on that port: `flutter run -d chrome --web-port 5187` (or the existing `web-server` command on 5187). If you ever use another port, add it in both places.

## Step 5: Connect Claude to the database (MCP, read-only)

In a terminal at the project root, run:

```
claude mcp add --scope project --transport http supabase "https://mcp.supabase.com/mcp?project_ref=<project-ref>&read_only=true"
```

Then, inside Claude Code, type `/mcp`, pick **supabase** and choose **Authenticate**. A browser window opens for you to log in to Supabase and allow access. No token goes into any file.

- `project_ref=` limits Claude to the LemonTrip project only, not your other Supabase projects.
- `read_only=true` lets Claude look at tables and run `SELECT` queries but not change or delete data.
- `--scope project` writes a `.mcp.json` file at the project root. It holds only the URL above (the project ref isn't a secret), so it's safe to commit later if you want.
- **If you've also connected Supabase in claude.ai (Settings → Connectors), turn that connector off.** It is not read-only, and Claude Code can load it alongside this one.

Because Claude is read-only, the tables will be created by **migration files in the repo** (plain SQL that you can read first). You run them yourself in **SQL Editor** in the dashboard, or the backend applies them, depending on what the build plan settles.

## Step 6: Check it worked

- [ ] Supabase project is running; you have the project ref, URL, publishable key and database password saved.
- [ ] `travel_backend/.env` has `SUPABASE_URL` and `SUPABASE_DB_URL`.
- [ ] Google: consent screen set to External / Testing with your account as a test user; Web client created with the Supabase callback URL.
- [ ] Supabase: Google provider enabled with the client ID and secret; Site URL and Redirect URLs set.
- [ ] JWT keys are asymmetric (ECC).
- [ ] `/mcp` shows **supabase** as connected. Then tell Claude: *"Supabase MCP is connected, list the tables"*. A new project returns none, which is correct.

## What comes next (after setup, with your go-ahead)

Claude (supervisor) writes a full build plan for you to approve. Nothing is installed or built before that. It will cover:
- **New packages, which need your OK:** `supabase_flutter` in the app; in the backend something like `SQLAlchemy` plus a Postgres driver and `PyJWT` (for checking sign-in tokens).
- **Tables:** profiles and saved trips, with Row Level Security switched on for every table.
- **Sign-in screen and flow** on web (then Android), with sign-out and an account menu.
- **Protected backend routes** for saving and loading trips, and offline tests with a stand-in database.
- **Docs:** DECISIONS, API, ARCHITECTURE and TASKS.

## Official references

- Supabase MCP server: <https://supabase.com/docs/guides/ai-tools/mcp>
- Sign in with Google: <https://supabase.com/docs/guides/auth/social-login/auth-google>
- Redirect URLs: <https://supabase.com/docs/guides/auth/redirect-urls>
- JWT signing keys: <https://supabase.com/docs/guides/auth/signing-keys>
