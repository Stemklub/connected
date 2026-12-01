-- ConnectEd · zakrpa: 5 timova (STEM klub traži ljude sa idejama, Robotički tim, Debatni tim, Filmska sekcija,
--   Tim za preduzetništvo) i 7 interesovanja (bez Muzike i Ekologije, sa Debatom).
-- Za bazu koja je već na v2. Supabase → SQL Editor → cijeli fajl → Run. Može se pokrenuti više puta.
-- PAŽNJA: vraća demo na početak (briše učesnike, timove i zid; kodovi se oslobađaju), kao „Resetuj demo“.
--         Imena mentora treba ponovo upisati u adminu (novi timovi).

alter table public.projects add column if not exists tags text[] not null default '{}';
update public.projects set tags = array[tag] where tag is not null and tags = '{}';

create or replace function private.project_json(pr public.projects, viewer uuid)
returns json language sql stable security definer set search_path = '' as $$
  select json_build_object(
    'id', pr.id,
    'title', pr.title,
    'sentence', pr.sentence,
    'deadline', pr.deadline,
    'tag', pr.tag,
    'tags', pr.tags,
    'join_text', pr.join_text,
    'status', pr.status,
    'is_fallback', pr.is_fallback,
    'member_count', (select count(*) from public.memberships m where m.project_id = pr.id),
    'members', coalesce((
      select json_agg(x.nick) from (
        select p.nick from public.memberships m join public.profiles p on p.id = m.profile_id
        where m.project_id = pr.id order by m.joined_at desc limit 12
      ) x), '[]'::json),
    'is_member', exists (select 1 from public.memberships m where m.project_id = pr.id and m.profile_id = viewer),
    'mentor', (select t.mentor from public.team_mentors t where t.project_id = pr.id)
  )
$$;

create or replace function private.reason_tag(p_tags text[], p_profile uuid)
returns text language sql stable security definer set search_path = '' as $$
  select g.slug from public.tags g
  join public.profile_tags t on t.tag = g.slug and t.profile_id = p_profile
  where g.slug = any (p_tags)
  order by g.sort limit 1
$$;

create or replace function private.match_invite(p_profile uuid)
returns json language plpgsql security definer set search_path = '' as $$
declare pr public.projects; i public.invites;
begin
  select x.* into pr from public.projects x
  where x.status = 'open' and not x.is_fallback
    and x.tags && array(select t.tag from public.profile_tags t where t.profile_id = p_profile)
    and not exists (select 1 from public.memberships m where m.project_id = x.id and m.profile_id = p_profile)
    and not exists (select 1 from public.invites v where v.project_id = x.id and v.profile_id = p_profile)
  order by (select count(*) from public.memberships m where m.project_id = x.id), x.created_at, x.id
  limit 1;

  if found then
    insert into public.invites (project_id, profile_id, reason_tag)
      values (pr.id, p_profile, private.reason_tag(pr.tags, p_profile))
      on conflict (project_id, profile_id) do nothing;
  else
    select v.* into i from public.invites v join public.projects x on x.id = v.project_id
      where v.profile_id = p_profile and v.status = 'pending' and x.status = 'open'
      order by v.created_at desc limit 1;
    if found then return private.invite_json(i); end if;

    if exists (select 1 from public.memberships m where m.profile_id = p_profile) then return null; end if;
    select x.* into pr from public.projects x
      where x.status = 'open' and x.is_fallback
        and not exists (select 1 from public.invites v where v.project_id = x.id and v.profile_id = p_profile)
      order by x.created_at limit 1;
    if not found then return null; end if;
    insert into public.invites (project_id, profile_id, reason_tag) values (pr.id, p_profile, null)
      on conflict (project_id, profile_id) do nothing;
  end if;

  select v.* into i from public.invites v where v.project_id = pr.id and v.profile_id = p_profile;
  if i.status <> 'pending' then return null; end if;
  return private.invite_json(i);
end $$;

create or replace function private.fan_out(p_project uuid, p_limit int default 20)
returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  insert into public.invites (project_id, profile_id, reason_tag)
  select pr.id, p.id, private.reason_tag(pr.tags, p.id)
  from public.projects pr
  join public.profiles p on p.role = 'student' and p.nick is not null
  where pr.id = p_project and pr.status = 'open'
    and exists (select 1 from public.profile_tags t where t.profile_id = p.id and t.tag = any (pr.tags))
    and not exists (select 1 from public.memberships m where m.project_id = pr.id and m.profile_id = p.id)
    and not exists (select 1 from public.invites v where v.profile_id = p.id and (v.project_id = pr.id or v.status = 'pending'))
  order by exists (select 1 from public.memberships m where m.profile_id = p.id), p.created_at
  limit p_limit
  on conflict (project_id, profile_id) do nothing;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function private.load_seed()
returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into public.tags (slug, label, icon, sort) values
    ('robotika', 'Robotika', '🤖', 1),
    ('programiranje', 'Programiranje', '💻', 2),
    ('dizajn', 'Dizajn i crtanje', '🎨', 3),
    ('video', 'Foto i video', '📸', 4),
    ('nauka', 'Nauka i eksperimenti', '🔬', 5),
    ('ideje', 'Ideje i preduzetništvo', '💡', 6),
    ('debata', 'Debata', '🎤', 7)
  on conflict (slug) do update set label = excluded.label, icon = excluded.icon, sort = excluded.sort;

  insert into public.projects (id, title, sentence, deadline, tag, tags, join_text, status, is_fallback, is_seed, approved_at) values
    ('b0000000-0000-4000-8000-000000000001', 'STEM klub traži ljude sa idejama', 'Dođi na prvi sastanak i reci šta bi volio/voljela da napravimo.', current_date + 14,
     'nauka', array['nauka', 'programiranje', 'dizajn'], 'STEM klubu', 'open', false, true, now()),
    ('b0000000-0000-4000-8000-000000000002', 'Robotički tim', 'Pravimo malog robota koji prepoznaje plastiku i papir.', current_date + 30,
     'robotika', array['robotika', 'programiranje'], 'robotičkom timu', 'open', false, true, now()),
    ('b0000000-0000-4000-8000-000000000003', 'Debatni tim', 'Vježbamo argumente i spremamo se za školski debatni turnir.', current_date + 21,
     'debata', array['debata'], 'debatnom timu', 'open', false, true, now()),
    ('b0000000-0000-4000-8000-000000000004', 'Filmska sekcija', 'Snimamo kratki film o našoj školi, od scenarija do premijere.', current_date + 40,
     'video', array['video', 'dizajn'], 'filmskoj sekciji', 'open', false, true, now()),
    ('b0000000-0000-4000-8000-000000000005', 'Tim za preduzetništvo', 'Biramo jedan školski problem i smišljamo rješenje za njega.', current_date + 25,
     'ideje', array['ideje'], 'timu za preduzetništvo', 'open', false, true, now())
  on conflict (id) do nothing;

  -- oznake koje više nisu u ponudi (ako ih niko ne koristi)
  delete from public.tags g
  where g.slug not in ('robotika', 'programiranje', 'dizajn', 'video', 'nauka', 'ideje', 'debata')
    and not exists (select 1 from public.profile_tags t where t.tag = g.slug)
    and not exists (select 1 from public.projects x where x.tag = g.slug or g.slug = any (x.tags))
    and not exists (select 1 from public.invites v where v.reason_tag = g.slug);
end $$;

create or replace function public.get_for_you()
returns json language plpgsql stable security definer set search_path = '' as $$
declare p public.profiles := private.me_student(); inv public.invites;
begin
  select v.* into inv from public.invites v join public.projects x on x.id = v.project_id
    where v.profile_id = p.id and v.status = 'pending' and x.status = 'open'
    order by v.created_at desc limit 1;
  return json_build_object(
    'invite', case when inv.id is null then null else private.invite_json(inv) end,
    'matches', coalesce((
      select json_agg(private.project_json(x, p.id) order by g.sort nulls last, x.created_at)
      from public.projects x left join public.tags g on g.slug = x.tag
      where x.status = 'open' and x.tags && array(select t.tag from public.profile_tags t where t.profile_id = p.id)
    ), '[]'::json),
    'others', coalesce((
      select json_agg(private.project_json(x, p.id) order by x.is_fallback desc, x.created_at)
      from public.projects x
      where x.status = 'open' and not (x.tags && array(select t.tag from public.profile_tags t where t.profile_id = p.id))
    ), '[]'::json)
  );
end $$;

create or replace function public.propose_project(p_title text, p_sentence text, p_tag text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare p public.profiles := private.me_student(); new_id uuid; t text := btrim(coalesce(p_title, '')); s text := btrim(coalesce(p_sentence, ''));
begin
  if char_length(t) not between 3 and 60 then perform private.fail('Naslov treba da ima 3–60 znakova.', 'bad_title'); end if;
  if char_length(s) not between 3 and 140 then perform private.fail('Opiši ideju u jednoj rečenici (do 140 znakova).', 'bad_sentence'); end if;
  if p_tag is null or not exists (select 1 from public.tags where slug = p_tag) then perform private.fail('Izaberi oznaku.', 'bad_tags'); end if;
  if (select count(*) from public.projects x where x.proposed_by = p.id and x.status = 'pending') >= 2 then
    perform private.fail('Već imaš dva predloga koja čekaju mentora.', 'too_many');
  end if;
  insert into public.projects (title, sentence, tag, tags, join_text, status, proposed_by, deadline)
    values (t, s, p_tag, array[p_tag], 'timu „' || t || '“', 'pending', p.id, current_date + 30)
    returning projects.id into new_id;
  perform private.add_event(p.nick, 'predlaže novi projekat 💡');
  return new_id;
end $$;

do $$
begin
  delete from auth.users u
    where not exists (select 1 from public.profiles p where p.user_id = u.id and p.role = 'mentor');
  delete from public.profiles where role = 'student';
  delete from public.projects where true;
  delete from public.demo_events where true;
  delete from private.code_attempts where true;
  update public.demo_codes set used_at = null, used_by = null where used_at is not null or used_by is not null;
  perform private.load_seed();
  delete from public.team_mentors t where not exists (select 1 from public.projects x where x.id = t.project_id);
  update public.demo_settings set registrations_open = true, reset_at = now() where id = 1;
end $$;

revoke all on function private.reason_tag(text[], uuid) from public, anon, authenticated;
