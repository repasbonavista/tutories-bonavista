begin;
create schema if not exists tutories;
create extension if not exists pgcrypto with schema extensions;
revoke all on schema tutories from public, anon, authenticated;
create table tutories.config (
  singleton boolean primary key default true check(singleton),
  teacher uuid references auth.users(id),
  invitation_hash text, invitation_cipher text, version bigint not null default 0,
  calendar_hash text, retention_days integer check(retention_days > 0),
  enabled boolean not null default false
);
insert into tutories.config(singleton) values(true);
create table tutories.slots (
  day date not null, time time not null, open boolean not null default false,
  primary key(day,time), check(extract(isodow from day)=4), check(time in ('14:00','14:30'))
);
create table tutories.counter (singleton boolean primary key check(singleton), number bigint not null);
insert into tutories.counter values(true,0);
create table tutories.appointments (
  id uuid primary key default gen_random_uuid(), number bigint unique not null,
  day date not null, time time not null, student text, reason text,
  code_hash text unique not null, created_at timestamptz not null default now(),
  cancelled_at timestamptz, actor text check(actor in ('family','teacher')),
  foreign key(day,time) references tutories.slots(day,time),
  check(student is null or char_length(student) between 1 and 3),
  check(reason is null or char_length(reason) between 1 and 160)
);
create unique index active_appointment on tutories.appointments(day,time) where cancelled_at is null;
create table tutories.sessions (
  hash text primary key, version bigint not null, expires timestamptz not null
);
create table tutories.requests (
  key uuid primary key, version bigint not null, fingerprint text not null,
  cipher text, number bigint not null, expires timestamptz not null
);
create table tutories.notices (
  id uuid primary key default gen_random_uuid(), appointment uuid not null references tutories.appointments(id),
  kind text not null check(kind in ('confirmed','cancelled')), attempts integer not null default 0,
  next_attempt timestamptz not null default now(), sent_at timestamptz,
  unique(appointment,kind)
);
create table tutories.limits (
  origin text not null, operation text not null, bucket timestamptz not null, attempts integer not null,
  primary key(origin,operation,bucket)
);
do $$ declare t text; begin
  foreach t in array array['config','slots','counter','appointments','sessions','requests','notices','limits'] loop
    execute format('alter table tutories.%I enable row level security',t);
  end loop;
end $$;
revoke all on all tables in schema tutories from public,anon,authenticated;
create function tutories.starts(d date,t time) returns timestamptz language sql immutable set search_path='' as $$
  select (d+t) at time zone 'Europe/Madrid'
$$;
create function tutories.slot_json() returns jsonb language sql stable set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object('day',s.day,'time',to_char(s.time,'HH24:MI'),'open',s.open,
    'status',case when a.id is not null then 'Reservada' when s.open and tutories.starts(s.day,s.time)>now() then 'Disponible' else 'No disponible' end)
    order by s.day,s.time),'[]'::jsonb)
  from tutories.slots s left join tutories.appointments a on (a.day,a.time)=(s.day,s.time) and a.cancelled_at is null
$$;
create function public.tutories_limit(p_origin text,p_operation text,p_max integer) returns boolean language plpgsql security definer set search_path='' as $$
declare n integer;
begin
  insert into tutories.limits values(p_origin,p_operation,date_trunc('minute',now()),1)
  on conflict(origin,operation,bucket) do update set attempts=tutories.limits.attempts+1 returning attempts into n;
  return n<=p_max;
end $$;
create function public.tutories_dispatch(p_op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare c tutories.config%rowtype; a tutories.appointments%rowtype; s tutories.slots%rowtype;
  r tutories.requests%rowtype; d date; t time; n bigint; v text; item jsonb; result jsonb; keyid uuid;
begin
  -- Serializes invitation rotation with family mutations; slot locks use the same order.
  select * into c from tutories.config where singleton for update;
  if p_op like 'docent/%' then
    if c.teacher is null or p->>'teacher' is distinct from c.teacher::text then return jsonb_build_object('error','Accés docent no autoritzat.','status',403); end if;
  elsif p_op in ('acces','disponibilitat','cites') then
    if not c.enabled then return jsonb_build_object('error','Obri l’enllaç que t’ha enviat el mestre','status',401); end if;
    if p_op='acces' then
      if c.invitation_hash is null or p->>'invitation_hash' is distinct from c.invitation_hash then return jsonb_build_object('error','Obri l’enllaç que t’ha enviat el mestre','status',401); end if;
      insert into tutories.sessions values(p->>'session_hash',c.version,now()+interval '30 minutes');
      return '{}'::jsonb;
    end if;
    if not exists(select 1 from tutories.sessions where hash=p->>'session_hash' and version=c.version and expires>now()) then return jsonb_build_object('error','La sessió ha caducat.','status',401); end if;
  end if;
  if p_op='disponibilitat' then
    return (select coalesce(jsonb_agg(value-'open' order by value->>'day',value->>'time'),'[]'::jsonb) from jsonb_array_elements(tutories.slot_json()) where value->>'day'>=(now() at time zone 'Europe/Madrid')::date::text and exists(select 1 from tutories.slots x where x.day::text=value->>'day' and (x.open or exists(select 1 from tutories.appointments y where y.day=x.day and y.cancelled_at is null))));
  elsif p_op='cites' then
    keyid=(p->>'key')::uuid;
    select * into r from tutories.requests where key=keyid;
    if found then
      if r.version=c.version and r.fingerprint=p->>'fingerprint' and r.cipher is not null and r.expires>now() then return jsonb_build_object('cipher',r.cipher,'number',r.number); end if;
      return jsonb_build_object('error','No hem pogut recuperar la petició. Contacta amb el mestre.','status',409);
    end if;
    d=(p->>'day')::date; t=(p->>'time')::time;
    select * into s from tutories.slots where day=d and time=t for update;
    if not found or not s.open or tutories.starts(d,t)<=clock_timestamp() or exists(select 1 from tutories.appointments where day=d and time=t and cancelled_at is null) then
      return jsonb_build_object('error','Este torn acaba de reservar-se. Tria’n un altre','status',409);
    end if;
    if p->>'student' is null or p->>'student' !~ '^[[:alpha:]]{1,3}$' or p->>'reason' is null or char_length(p->>'reason') not between 1 and 160 then
      return jsonb_build_object('error','Revisa les dades de la reserva.','status',400);
    end if;
    update tutories.counter set number=number+1 returning number into n;
    insert into tutories.appointments(number,day,time,student,reason,code_hash) values(n,d,t,p->>'student',p->>'reason',p->>'code_hash') returning * into a;
    insert into tutories.notices(appointment,kind) values(a.id,'confirmed');
    insert into tutories.requests values(keyid,c.version,p->>'fingerprint',p->>'cipher',n,now()+interval '15 minutes');
    return jsonb_build_object('number',n,'cipher',p->>'cipher');
  elsif p_op in ('consulta-anullacio','anulla','docent/anulla') then
    if p_op='docent/anulla' then select * into a from tutories.appointments where id=(p->>'id')::uuid;
    else select * into a from tutories.appointments where code_hash=p->>'code_hash' and number=(p->>'number')::bigint; end if;
    if a.id is not null then
      perform 1 from tutories.slots where day=a.day and time=a.time for update;
      select * into a from tutories.appointments where id=a.id for update;
    end if;
    if a.id is null or a.cancelled_at is not null or (p_op<>'docent/anulla' and tutories.starts(a.day,a.time)<=clock_timestamp()) then return jsonb_build_object('error','No hem pogut validar el codi. Revisa’l o contacta amb el mestre','status',404); end if;
    if p_op<>'consulta-anullacio' then
      update tutories.appointments set cancelled_at=clock_timestamp(),actor=case when p_op='docent/anulla' then 'teacher' else 'family' end where id=a.id;
      if p_op='docent/anulla' and (p->>'close')::boolean then update tutories.slots set open=false where day=a.day and time=a.time; end if;
      insert into tutories.notices(appointment,kind) values(a.id,'cancelled');
    end if;
    return jsonb_build_object('day',a.day,'time',to_char(a.time,'HH24:MI'));
  elsif p_op='docent/agenda' then
    return jsonb_build_object('slots',tutories.slot_json(),'invitationCipher',c.invitation_cipher,'calendarActive',c.calendar_hash is not null,
      'appointments',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'number',number,'day',day,'time',to_char(time,'HH24:MI'),'student',student,'reason',reason) order by day,time),'[]'::jsonb) from tutories.appointments where cancelled_at is null and tutories.starts(day,time)>now()),
      'failures',(select coalesce(jsonb_agg(jsonb_build_object('id',n.id,'number',a.number,'attempts',n.attempts)),'[]'::jsonb) from tutories.notices n join tutories.appointments a on a.id=n.appointment where n.sent_at is null and n.attempts>0));
  elsif p_op='docent/obertura' then
    for item in select value from jsonb_array_elements(p->'slots') order by value->>'day',value->>'time' loop
      insert into tutories.slots values((item->>'day')::date,(item->>'time')::time,(item->>'open')::boolean)
      on conflict(day,time) do update set open=excluded.open;
    end loop;
    return '{}'::jsonb;
  elsif p_op='docent/invitacio' then
    update tutories.config set invitation_hash=p->>'hash',invitation_cipher=p->>'cipher',version=version+1 where singleton;
    delete from tutories.sessions;
    return '{}'::jsonb;
  elsif p_op='docent/calendari' then
    update tutories.config set calendar_hash=p->>'hash' where singleton;
    return '{}'::jsonb;
  elsif p_op='calendari' then
    if c.calendar_hash is null or c.calendar_hash is distinct from p->>'hash' then return jsonb_build_object('error','Calendari no disponible.','status',404); end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('id',id,'number',number,'stamp',created_at,'start',tutories.starts(day,time),'end',tutories.starts(day,time)+interval '30 minutes')),'[]'::jsonb) from tutories.appointments where cancelled_at is null);
  elsif p_op='maintenance' then
    delete from tutories.sessions where expires<=now();
    update tutories.requests set cipher=null where expires<=now() and cipher is not null;
    delete from tutories.limits where bucket<now()-interval '1 day';
    if c.retention_days is not null then update tutories.appointments set student=null,reason=null where tutories.starts(day,time)<now()-make_interval(days=>c.retention_days); end if;
    return '{}'::jsonb;
  elsif p_op='notice_claim' then
    return (with pending as (
      select id from tutories.notices where sent_at is null and next_attempt<=now() order by next_attempt limit 20 for update skip locked
    ), claimed as (
      update tutories.notices n set attempts=attempts+1,next_attempt=now()+make_interval(secs=>least(86400,60*power(2,least(n.attempts,10)))::integer)
      from pending where n.id=pending.id returning n.*
    ) select coalesce(jsonb_agg(jsonb_build_object('id',n.id,'kind',n.kind,'number',a.number,'day',a.day,'time',to_char(a.time,'HH24:MI'))),'[]'::jsonb) from claimed n join tutories.appointments a on a.id=n.appointment);
  elsif p_op='notice_sent' then
    update tutories.notices set sent_at=now() where id=(p->>'id')::uuid;
    return '{}'::jsonb;
  end if;
  return jsonb_build_object('status',404,'error','Operació no disponible.');
end $$;
revoke execute on all functions in schema tutories from public,anon,authenticated;
revoke all on function public.tutories_dispatch(text,jsonb),public.tutories_limit(text,text,integer) from public,anon,authenticated;
grant execute on function public.tutories_dispatch(text,jsonb),public.tutories_limit(text,text,integer) to service_role;
commit;
