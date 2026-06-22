# BoardcastHub — Social Cross-Post Hub

BoardcastHub is a modern, premium B2B SaaS tool designed to let marketing teams connect their Facebook Pages and X (Twitter) accounts once, compose a single post, and publish it to all target platforms with one click.

Built using **Next.js 14 (App Router)**, **TypeScript**, **Tailwind CSS**, and **Supabase (Postgres + RLS)**.

---

## Features Built

1. **Authentication**: Email/password sign-up and login utilizing Supabase Auth, with auto-provisioned Postgres profiles.
2. **Account Integration**:
   - Start Meta/Facebook Page connection via OAuth.
   - Start X (Twitter) connection via OAuth 2.0 PKCE.
   - Secure app-layer AES-256 token vaulting (stored tokens are always encrypted).
   - Mock OAuth bypass endpoint for sandbox testing (`/api/oauth/mock?platform=facebook|x`).
3. **Cross-Post Engine**:
   - Write posts with optional media attachment.
   - Select destination platforms using checklists.
   - Independent publishing pipelines: a failure on one platform does not block the other.
4. **Status Dashboard**:
   - Chronological delivery history of posts.
   - Per-platform status badges (Pending, Publishing, Success, Failed).
   - Interactive error messaging.
   - One-click "Retry" capability for failed targets.

---

## Setup & Prerequisites

### 1. Database Migrations
Run the contents of [migration.sql](file:///a:/BoardcastHub/migration.sql) inside your Supabase SQL Editor. This script creates the required database tables, configures Row Level Security (RLS) policies, and creates the signup trigger.

### 2. Environment Variables (`.env.local`)
Create a `.env.local` file in the root directory and add the following variables:

```env
# Supabase Configuration
NEXT_PUBLIC_SUPABASE_URL=https://your-supabase-project.supabase.co
NEXT_PUBLIC_SUPABASE_ANON_KEY=your-supabase-anon-key

# App-Layer AES-256 Encryption Key (32-Byte Hexadecimal String)
# Example 32-byte key: 0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
ENCRYPTION_KEY=your-32-byte-hexadecimal-encryption-key

# Meta / Facebook App Credentials (Optional - Falls back to mock connection if empty)
META_APP_ID=your-facebook-app-id
META_APP_SECRET=your-facebook-app-secret
META_REDIRECT_URI=http://localhost:3000/api/oauth/facebook/callback

# X / Twitter App Credentials (Optional - Falls back to mock connection if empty)
X_CLIENT_ID=your-x-client-id
X_CLIENT_SECRET=your-x-client-secret
X_REDIRECT_URI=http://localhost:3000/api/oauth/x/callback
```

*Note: If `META_APP_ID` or `X_CLIENT_ID` are missing, BoardcastHub automatically switches to Sandbox Mock Connection Mode. This allows you to test the full account link and publish workflow locally without setting up developer accounts.*

---

## Running the App Locally

First, install dependencies:
```bash
npm install
```

Then, run the development server:
```bash
npm run dev
```

Open [http://localhost:3000](http://localhost:3000) with your browser to see the application.

---

## Testing & Verification Guides

To verify functionality:
1. Register a test account via `/auth`.
2. Connect mock Facebook Page and X accounts.
3. To verify error handling and retrying:
   - Compose a post containing the text `fail facebook` to simulate a Meta API failure.
   - Compose a post containing the text `fail x` to simulate an X API failure.
   - Observe the error badge on the dashboard, click **Retry**, and watch the delivery update to success.
4. Verify RLS: Log in as a separate user on another browser and ensure that you cannot see the posts, targets, or connections of the first user.
