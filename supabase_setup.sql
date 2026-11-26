-- 欲走り：財宝ランキング用の設定（既存プロジェクトとぶつからないよう yb_ を付けた名前）
-- Supabase の「SQL Editor」に全文を貼り付けて「Run」を押してください。

-- 1. 記録の表（プレイヤーごとに1行）
create table if not exists public.yb_scores (
  player_id  uuid primary key,
  name       text not null check (char_length(name) between 1 and 12),
  total      bigint not null default 0 check (total >= 0),
  wins       int not null default 0,
  updated_at timestamptz not null default now()
);

-- 2. 表への直接の読み書きは禁止（書き込みは下の関数からだけ）
alter table public.yb_scores enable row level security;
revoke all on public.yb_scores from anon, authenticated;

-- 3. 公開用のランキング（名前・合計・勝利数だけを見せる）
create or replace view public.yb_leaderboard as
  select name, total, wins, updated_at
  from public.yb_scores
  order by total desc;
grant select on public.yb_leaderboard to anon, authenticated;

-- 4. 勝利の登録（1回の獲得は最大6000、同じ人は20秒に1回まで）
create or replace function public.yb_submit_win(p_player uuid, p_name text, p_gain int)
returns void
language plpgsql security definer set search_path = public as $$
declare last_at timestamptz;
begin
  if p_gain is null or p_gain < 1 or p_gain > 6000 then
    raise exception 'invalid gain';
  end if;
  p_name := trim(p_name);
  if p_name is null or char_length(p_name) < 1 or char_length(p_name) > 12 then
    raise exception 'invalid name';
  end if;
  select updated_at into last_at from yb_scores where player_id = p_player;
  if last_at is not null and last_at > now() - interval '20 seconds' then
    raise exception 'too fast';
  end if;
  insert into yb_scores (player_id, name, total, wins, updated_at)
  values (p_player, p_name, p_gain, 1, now())
  on conflict (player_id) do update
    set total = yb_scores.total + excluded.total,
        wins = yb_scores.wins + 1,
        name = excluded.name,
        updated_at = now();
end $$;

-- 5. 自分の順位
create or replace function public.yb_my_rank(p_player uuid)
returns table(rank bigint, total bigint, wins int)
language sql security definer set search_path = public as $$
  select r.rank, r.total, r.wins from (
    select player_id, total, wins, rank() over (order by total desc) as rank from yb_scores
  ) r where r.player_id = p_player;
$$;

grant execute on function public.yb_submit_win(uuid, text, int) to anon, authenticated;
grant execute on function public.yb_my_rank(uuid) to anon, authenticated;
