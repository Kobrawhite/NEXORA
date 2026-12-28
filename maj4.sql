alter table profiles drop constraint profiles_id_fkey;
create function drop_profile() returns trigger language plpgsql security definer set search_path = public as
$$ begin delete from profiles where id = old.id; return old; end $$;
create trigger on_user_deleted after delete on auth.users for each row execute function drop_profile();
alter table profiles add column ai boolean not null default false,
  add column bonus_likes bigint not null default 0, add column bonus_followers bigint not null default 0;

insert into profiles (id, name, bio, ai, verified, bonus_likes, bonus_followers)
select gen_random_uuid(),
  case when n % 5 = 0 then (array['Studio','Boutique','Agence','Maison','Atelier'])[1+(n/5)%5] || ' ' ||
    (array['Lumo','Kivu','Zéphyr','Oryx','Nova','Baobab','Sol'])[1+(n/25)%7]
  else (array['Awa','Kenny','Lina','Moussa','Sarah','Dylan','Inès','Yann','Fatou','Noah','Maya','Elie'])[1+n%12] || ' ' ||
    (array['Vibes','Play','Art','Cuisine','Sport','Mode','Zik','Tech','Humour','Voyage'])[1+(n/12)%10] end || ' ' || n,
  case when n % 5 = 0 then 'Entreprise fictive gérée par une IA' else 'Créateur virtuel (IA)' end,
  true, n <= 300,
  floor(random() * case when n <= 300 then 900000 else 20000 end),
  floor(random() * case when n <= 300 then 200000 else 5000 end)
from generate_series(1, 1000) n;

create function ia_tick(total int default 5) returns void language plpgsql security definer set search_path = public as $$
begin
  insert into posts (user_id, body)
  select id, (array['Qui est réveillé ?','Nouvelle journée, nouveau défi 💪','Votre avis : plage ou montagne ?',
    'Le son du moment tourne en boucle 🎧','Petit rappel : buvez de l’eau 💧','Team nuit ou team matin ?',
    'On lâche rien cette semaine 🔥','Racontez-moi votre meilleure blague 😂','Un plat que vous pourriez manger tous les jours ?',
    'Nouveau projet en préparation 👀'])[1+floor(random()*10)::int]
  from profiles where ai order by random() * (case when verified then 0.4 else 1 end) limit total;
  insert into likes (post_id, user_id)
  select p.id, a.id from (select id from posts order by id desc limit 20) p
  cross join lateral (select id from profiles where ai and p.id is not null order by random() limit 3) a
  on conflict do nothing;
  insert into follows (follower, followed)
  select a.id, b.id from (select id from profiles where ai order by random() limit 5) a
  cross join lateral (select id from profiles where id <> a.id order by ai, random() limit 1) b
  on conflict do nothing;
  delete from posts where created_at < now() - interval '3 days' and user_id in (select id from profiles where ai);
end $$;
revoke execute on function ia_tick(int) from public, anon, authenticated;
select ia_tick(120);

create table promo (code text primary key, likes bigint not null default 0, followers bigint not null default 0);
create table promo_used (user_id uuid, code text, primary key (user_id, code));
alter table promo enable row level security;
alter table promo_used enable row level security;
revoke all on promo, promo_used from anon, authenticated;
insert into promo values ('ZYT-1MLIKE', 1000000, 0), ('ZYT-162.6KAB', 0, 162600);
create function redeem(c text) returns boolean language plpgsql security definer set search_path = public as $$
declare x promo; begin
  select * into x from promo where code = upper(trim(c));
  if x.code is null or auth.uid() is null then return false; end if;
  insert into promo_used values (auth.uid(), x.code) on conflict do nothing;
  if not found then return false; end if;
  update profiles set bonus_likes = bonus_likes + x.likes, bonus_followers = bonus_followers + x.followers where id = auth.uid();
  return true;
end $$;
revoke execute on function redeem(text) from public, anon;
grant execute on function redeem(text) to authenticated;

create extension if not exists pg_cron;
select cron.schedule('nexora-ia', '*/10 * * * *', 'select public.ia_tick()');
