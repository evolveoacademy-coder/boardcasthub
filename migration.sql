-- 1. Create Profiles Table
create table public.profiles (
  id uuid references auth.users on delete cascade primary key,
  email text not null,
  created_at timestamptz default now() not null
);

-- 2. Create Trigger to Auto-Populate Profiles on Signup
create or replace function public.handle_new_user()
returns trigger as $$
begin
  insert into public.profiles (id, email)
  values (new.id, new.email);
  return new;
end;
$$ language plpgsql security definer;

create or replace trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- 3. Create Social Accounts Table
create table public.social_accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles(id) on delete cascade not null,
  platform text not null check (platform in ('facebook', 'x')),
  platform_account_id text not null,
  display_name text,
  access_token_encrypted text not null,
  refresh_token_encrypted text,
  token_expires_at timestamptz,
  status text not null default 'active' check (status in ('active', 'expired', 'revoked')),
  created_at timestamptz default now() not null,
  unique(user_id, platform, platform_account_id)
);

-- 4. Create Posts Table
create table public.posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles(id) on delete cascade not null,
  content text,
  media_url text,
  status text not null default 'pending' check (status in ('pending', 'publishing', 'success', 'failed')),
  created_at timestamptz default now() not null
);

-- 5. Create Post Targets Table
create table public.post_targets (
  id uuid primary key default gen_random_uuid(),
  post_id uuid references public.posts(id) on delete cascade not null,
  social_account_id uuid references public.social_accounts(id) on delete cascade not null,
  status text not null default 'pending' check (status in ('pending', 'publishing', 'success', 'failed')),
  platform_post_id text,
  error_message text,
  published_at timestamptz,
  created_at timestamptz default now() not null
);

-- 6. Enable Row Level Security (RLS)
alter table public.profiles enable row level security;
alter table public.social_accounts enable row level security;
alter table public.posts enable row level security;
alter table public.post_targets enable row level security;

-- 7. Define RLS Policies
-- Profiles Policies
create policy "Users can view own profile" on public.profiles
  for select using (auth.uid() = id);

create policy "Users can update own profile" on public.profiles
  for update using (auth.uid() = id);

-- Social Accounts Policies
create policy "Users can manage their own social accounts" on public.social_accounts
  for all using (auth.uid() = user_id);

-- Posts Policies
create policy "Users can manage their own posts" on public.posts
  for all using (auth.uid() = user_id);

-- Post Targets Policies
create policy "Users can manage their own post targets" on public.post_targets
  for all using (
    exists (
      select 1 from public.posts
      where public.posts.id = public.post_targets.post_id
      and public.posts.user_id = auth.uid()
    )
  );
