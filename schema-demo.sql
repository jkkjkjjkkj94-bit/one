create table public.one_demo_settings (
  id text primary key check (id = 'one'),
  maximum_units integer not null check (maximum_units = 10000000),
  daily_units integer not null check (daily_units = 1000),
  decimals smallint not null check (decimals = 2),
  demo_only boolean not null default true check (demo_only)
);
create table public.one_demo_catalog (
  id text primary key check (id in ('short','medium','long','sponsored')),
  title text not null check (char_length(title) between 1 and 80),
  category text not null check (category in ('Pesquisas','Anúncios')),
  reward_units integer not null check ((id = 'short' and reward_units = 8) or (id = 'medium' and reward_units = 16) or (id = 'long' and reward_units = 24) or (id = 'sponsored' and reward_units = 32)),
  enabled boolean not null default true,
  demo_only boolean not null default true check (demo_only),
  check ((id = 'sponsored' and category = 'Anúncios') or (id <> 'sponsored' and category = 'Pesquisas'))
);
alter table public.one_demo_settings enable row level security;
alter table public.one_demo_catalog enable row level security;
revoke all on table public.one_demo_settings, public.one_demo_catalog from public, anon, authenticated;
grant select on table public.one_demo_settings, public.one_demo_catalog to anon, authenticated;
create policy one_demo_read_settings on public.one_demo_settings for select to anon, authenticated using (demo_only);
create policy one_demo_read_catalog on public.one_demo_catalog for select to anon, authenticated using (demo_only);
insert into public.one_demo_settings(id, maximum_units,daily_units,decimals) values ('one',10000000,1000,2);
insert into public.one_demo_catalog(id,title,category,reward_units) values
('short','Pesquisa curta','Pesquisas',8),
('medium','Pesquisa média','Pesquisas',16),
('long','Pesquisa longa','Pesquisas',24),
('sponsored','Visualização patrocinada (demonstração)','Anúncios',32);