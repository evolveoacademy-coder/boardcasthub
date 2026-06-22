# Master Plan — Multi-Platform Social Publishing & Ads Hub

**Scope assumption:** This is built as a module inside BharatAgent (your AI marketing tool), not a standalone product. If you want it standalone, the architecture below still applies — just drop the BharatAgent-specific references.

**Two distinct sub-systems, don't blur them:**
1. **Cross-Post Engine** — user writes one post on your site → it publishes (organic, free) to FB Page, IG Business account, X, LinkedIn, etc. in one click.
2. **Ads Manager** — user creates one ad → it spins up *paid* campaigns on Meta Ads, X Ads, Google Ads via each platform's Marketing API (budget, targeting, billing involved).

These use **different APIs, different auth scopes, and different review processes**. Most tools (Buffer, Hootsuite, Later) only do #1. Doing both is ambitious but very sellable to Indian SMB founders — build #1 first, #2 in Phase 3.

---

## 1. User Flow

```
Sign up → Connect Accounts (OAuth) → Compose Post → Select Platforms → Click "Publish"
                                                              │
                                          ┌───────────────────┴───────────────────┐
                                          ▼                                       ▼
                                  Cross-Post Engine                        Ads Manager (Phase 3)
                              (organic, instant, free)                (paid, needs budget + review)
                                          │                                       │
                          ┌───────┬───────┼───────┬────────┐              ┌──────┴──────┐
                          ▼       ▼       ▼       ▼        ▼              ▼             ▼
                       FB Page  IG Biz   X      LinkedIn  YouTube     Meta Ads      X Ads
```

---

## 2. Platform Integration Matrix

| Platform | API | Auth | Key Scopes | Content Types | Notable Catch |
|---|---|---|---|---|---|
| Facebook Page | Meta Graph API | OAuth 2.0 | `pages_manage_posts`, `pages_read_engagement` | Text, image, video, link | Needs **Meta App Review** for any account beyond your own test users |
| Instagram Business | Meta Graph API (via linked FB Page) | OAuth 2.0 | `instagram_content_publish`, `instagram_basic` | Image, carousel, Reels | IG account **must** be Business/Creator + linked to a FB Page. No direct IG-only auth |
| X (Twitter) | X API v2 | OAuth 2.0 (PKCE) | `tweet.write`, `users.read` | Text, image, video | Free tier = 1,500 posts/month **app-wide**, not per-user. You'll likely need the **Basic ($200/mo)** or **Pro** tier once you have real users |
| LinkedIn | LinkedIn Marketing API | OAuth 2.0 | `w_member_social` (personal) / `w_organization_social` (company page) | Text, image, doc | Requires LinkedIn to approve your app for the "Share on LinkedIn" product — can take days |
| YouTube | YouTube Data API v3 | OAuth 2.0 | `youtube.upload` | Video only | Daily quota units; video upload is quota-expensive |
| Pinterest | Pinterest API v5 | OAuth 2.0 | `pins:write` | Image/video pins | Needs business account |
| WhatsApp Business | Cloud API | System User Token | `whatsapp_business_messaging` | Template messages only (not "posts") | Different paradigm — broadcast vs. social post |

**Practical sequencing advice:** Build FB + IG + X first (covers 90% of Indian SMB use case). Add LinkedIn next. YouTube/Pinterest are nice-to-haves — only build if customers ask.

---

## 3. System Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                         Next.js 14 Frontend                      │
│   Compose UI · Platform toggle · Connect Accounts · Calendar     │
└───────────────────────────┬───────────────────────────────────────┘
                            │
┌───────────────────────────▼───────────────────────────────────────┐
│                    API Layer (Next.js Route Handlers)             │
│  /api/oauth/[platform]/connect   /api/oauth/[platform]/callback   │
│  /api/posts/create               /api/posts/publish               │
└───────────────────────────┬───────────────────────────────────────┘
                            │
        ┌───────────────────┼────────────────────┐
        ▼                   ▼                    ▼
┌───────────────┐   ┌───────────────┐    ┌────────────────────┐
│  Token Vault   │   │ Publish Queue │    │  Status Webhooks   │
│ (Supabase, AES │   │ (Supabase     │    │ (per-platform      │
│  encrypted)    │   │  Edge Func +  │    │  callback handler) │
│                │   │  pg_cron)     │    │                     │
└───────────────┘   └───────┬───────┘    └────────────────────┘
                             │
              ┌──────────────┼──────────────┬──────────────┐
              ▼              ▼              ▼              ▼
        Meta Graph API   X API v2    LinkedIn API    YouTube API
```

**Why a queue, not direct synchronous calls:** if a user posts to 5 platforms at once, one platform's API can be slow or rate-limited. A queue (Supabase Edge Function triggered by `pg_cron` or a lightweight worker like BullMQ on a small Node service) lets each platform publish independently and retry on failure — without blocking the UI or failing the whole batch because one platform timed out.

---

## 4. Database Schema (Supabase / Postgres)

```sql
-- Connected social accounts per user
create table social_accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references profiles(id) on delete cascade not null,
  platform text not null check (platform in ('facebook','instagram','x','linkedin','youtube','pinterest')),
  platform_account_id text not null,      -- e.g. FB Page ID, IG Business Account ID
  display_name text,
  access_token_encrypted text not null,    -- encrypted at app layer before insert
  refresh_token_encrypted text,
  token_expires_at timestamptz,
  scopes text[],
  connected_at timestamptz default now(),
  status text default 'active' check (status in ('active','expired','revoked')),
  unique(user_id, platform, platform_account_id)
);

-- One post, fanned out to many targets
create table posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references profiles(id) on delete cascade not null,
  content text,
  media_urls text[],
  status text default 'draft' check (status in ('draft','scheduled','publishing','published','failed')),
  scheduled_for timestamptz,
  created_at timestamptz default now()
);

-- Per-platform delivery record (1 post -> N targets)
create table post_targets (
  id uuid primary key default gen_random_uuid(),
  post_id uuid references posts(id) on delete cascade not null,
  social_account_id uuid references social_accounts(id) on delete cascade not null,
  platform_post_id text,              -- ID returned by the platform once published
  status text default 'pending' check (status in ('pending','publishing','success','failed')),
  error_message text,
  published_at timestamptz
);

-- RLS
alter table social_accounts enable row level security;
alter table posts enable row level security;
alter table post_targets enable row level security;

create policy "own accounts" on social_accounts for all using (auth.uid() = user_id);
create policy "own posts" on posts for all using (auth.uid() = user_id);
create policy "own post targets" on post_targets for all
  using (auth.uid() = (select user_id from posts where posts.id = post_targets.post_id));
```

Phase 3 (Ads) adds: `ad_campaigns`, `ad_sets`, `ad_creatives`, `ad_spend_ledger` — hold off designing these until Phase 1–2 are live; the shape depends on which ad APIs you actually integrate.

---

## 5. OAuth Connect Flow (step-by-step)

1. User clicks **"Connect Facebook"** → redirect to `https://www.facebook.com/v19.0/dialog/oauth?client_id=...&redirect_uri=...&scope=pages_manage_posts,pages_read_engagement`
2. Meta redirects back to `/api/oauth/facebook/callback?code=...`
3. Your server exchanges `code` for a short-lived access token, then exchanges that for a **long-lived token** (60 days) via Meta's token exchange endpoint.
4. Fetch the user's FB Pages (`/me/accounts`) → let them pick which Page to connect.
5. If they also want Instagram, fetch the IG Business Account linked to that Page (`/{page-id}?fields=instagram_business_account`).
6. Encrypt and store the token in `social_accounts`. Never store tokens in plaintext.
7. Schedule a refresh job (cron) that renews tokens before `token_expires_at` — Meta long-lived tokens need re-issuing roughly every 60 days; X and LinkedIn use refresh tokens you should rotate on a schedule.

Repeat this same shape (steps 1–6) for X (OAuth 2.0 + PKCE) and LinkedIn (OAuth 2.0) — the dance is nearly identical, only the scopes and token endpoints differ.

---

## 6. Single-Click Publish Pipeline

1. User writes post + picks platforms → `POST /api/posts/create` inserts into `posts` + one `post_targets` row per selected platform, status `pending`.
2. A queue worker picks up `pending` rows, looks up the matching `social_accounts` token, and calls the platform-specific publish function.
3. Each platform adapter (small, isolated module) handles its own request shape:
   - **Facebook:** `POST /{page-id}/feed` with `message`, or `/{page-id}/photos` for images.
   - **Instagram:** two-step — `POST /{ig-id}/media` (create container) → `POST /{ig-id}/media_publish` (publish container). IG publishing is **not** instant like FB; you must poll the container status first.
   - **X:** `POST /2/tweets` with media uploaded separately first via the media upload endpoint.
   - **LinkedIn:** `POST /v2/ugcPosts`.
4. On success, update `post_targets.status = 'success'` and store the returned `platform_post_id`.
5. On failure (rate limit, expired token, content rejected), store `error_message`, retry with backoff up to N times, then mark `failed` and surface it in the UI so the user can fix and resend — don't fail silently.

---

## 7. Ads Manager Module (Phase 3 — paid campaigns)

This is a meaningfully bigger lift than cross-posting. Flag this clearly to yourself before committing to it in v1 messaging:

- **Meta Marketing API:** requires a verified **Business Manager**, an ad account, and your app to go through **Advanced Access review** specifically for ads permissions (separate from the posting review). Campaign → Ad Set → Ad hierarchy, budget at the Ad Set level, targeting (age, location, interest) at Ad Set level, creative at Ad level.
- **X Ads API:** entirely separate from the free X API — requires an Ads account and is invite/approval gated.
- **Billing:** the advertiser's own ad account is charged directly by Meta/X — your platform doesn't move the ad spend money, you just orchestrate campaign creation. (You'd charge your own SaaS fee separately via Razorpay, as you already do.)
- **Realistic sequencing:** ship cross-posting, get paying users, *then* build ads — it validates whether your users even want in-app ad management before you take on the review/compliance overhead.

---

## 8. Compliance & Security Notes (India-specific)

- **DPDP Act 2023:** you're storing third-party platform tokens and user content — treat tokens as sensitive personal data. Encrypt at rest (you're already doing this pattern with Supabase RLS on BharatAgent), log access, and have a clear data deletion path when a user disconnects an account.
- **Meta App Review:** budget **2–4 weeks minimum** for review once you submit for `pages_manage_posts` / `instagram_content_publish` at scale. You can develop and test with your own test accounts before approval — just can't onboard real customers' Pages until approved.
- **Token revocation handling:** users will revoke access from the platform side (not your app) sometimes. Build a webhook/periodic health-check that detects a dead token and flags `status = 'revoked'` rather than silently failing every publish attempt.
- **Rate limits:** Meta and X both rate-limit per app and per user. Build exponential backoff into the queue worker from day one — don't bolt it on later.

---

## 9. Build Roadmap

| Phase | Scope | Est. effort |
|---|---|---|
| **Phase 1** | FB Page + X cross-posting, OAuth connect flow, single-click publish, basic status dashboard | 3–4 weeks |
| **Phase 2** | Instagram (via linked FB Page) + LinkedIn, scheduling/calendar view, retry UI, analytics (post reach/engagement pulled back via Graph API) | 3–4 weeks |
| **Phase 3** | Paid Ads Manager (Meta Ads first, X Ads second) — campaign builder UI, budget controls, ad account linking | 6–8 weeks (includes review wait time) |

---

## 10. Tech Stack (matches your existing setup)

- **Frontend:** Next.js 14 (App Router), Lovable for rapid UI scaffolding
- **Backend/DB:** Supabase (Postgres + RLS + Edge Functions for the publish worker)
- **Queue:** Supabase Edge Function + `pg_cron`, or a small dedicated worker (BullMQ + Redis) if volume grows
- **Encryption:** `pgcrypto` in Supabase, or app-layer AES-256 before insert
- **Payments:** Razorpay (for your SaaS subscription, unrelated to ad spend)
- **AI layer:** your existing multi-model router (GPT-4o / Claude / Gemini) — useful here for AI-suggested captions, hashtags, or best-time-to-post recommendations as a value-add on top of the core publishing engine

---

**Next steps I can generate when you're ready:**
- Full SRS for this module (same format as your CHINMAIPILOT/BharatAgent SRS docs)
- Supabase SQL script (production-ready, expanding on the schema above)
- Lovable prompt for the Connect Accounts + Compose/Publish UI
