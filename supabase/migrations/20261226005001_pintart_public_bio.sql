begin;
create table public.pintart_public_bio (
 id smallint primary key default 1 check (id=1),
 revision integer not null default 1 check (revision>0),
 published boolean not null default true,
 title text not null default 'Pintart Esmalteria' check (char_length(btrim(title)) between 1 and 100),
 subtitle text not null default 'Agende seu atendimento pelo nosso portal.' check (char_length(subtitle)<=240),
 about text not null default '' check (char_length(about)<=1000),
 photo text not null default '' check (char_length(photo)<=2000 and (photo='' or (photo ~ '^https://[A-Za-z0-9.-]+/' and photo !~ '[[:space:]]'))),
 whatsapp text not null default '' check (whatsapp='' or whatsapp ~ '^55[0-9]{10,11}$'),
 instagram text not null default '' check (instagram='' or instagram ~ '^[A-Za-z0-9_.]{1,30}$'),
 address text not null default '' check (char_length(address)<=400),
 theme text not null default 'nude' check (theme in ('nude','navy','rose'))
);
alter table public.pintart_public_bio enable row level security;
revoke all on public.pintart_public_bio from public,anon,authenticated;
grant select on public.pintart_public_bio to anon,authenticated;
grant update (revision,published,title,subtitle,about,photo,whatsapp,instagram,address,theme) on public.pintart_public_bio to authenticated;
create policy bio_public_read on public.pintart_public_bio for select to anon,authenticated using (published);
create policy bio_admin_read on public.pintart_public_bio for select to authenticated using ((select pintart_private.is_admin()));
create policy bio_admin_write on public.pintart_public_bio for update to authenticated using ((select pintart_private.is_admin())) with check ((select pintart_private.is_admin()));
insert into public.pintart_public_bio(id) values(1);
commit;
