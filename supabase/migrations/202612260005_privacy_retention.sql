begin;
alter table tutories.config
  add column privacy_notice text,
  add column policy_approved_at timestamptz;
alter table tutories.config add constraint family_access_approved
  check (not enabled or (
    retention_days is not null and privacy_notice is not null
    and char_length(btrim(privacy_notice)) > 0 and policy_approved_at is not null
  ));
alter table tutories.requests alter column fingerprint drop not null;
alter table tutories.requests alter column number drop not null;
update tutories.config set retention_days=30 where singleton;
create or replace function public.tutories_dispatch(p_op text,p jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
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
      return jsonb_build_object('privacy',jsonb_build_object('days',c.retention_days,'notice',c.privacy_notice));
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
    update tutories.counter set number=number+1 where singleton returning number into n;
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
      'familyEnabled',c.enabled,'retentionDays',c.retention_days,'policyApproved',c.policy_approved_at is not null and c.privacy_notice is not null and c.retention_days is not null,
      'appointments',(select coalesce(jsonb_agg(jsonb_build_object('id',id,'number',number,'day',day,'time',to_char(time,'HH24:MI'),'student',student,'reason',reason) order by day,time),'[]'::jsonb) from tutories.appointments where cancelled_at is null and tutories.starts(day,time)>now()),
      'failures',(select coalesce(jsonb_agg(jsonb_build_object('id',notice.id,'number',appointment_row.number,'attempts',notice.attempts)),'[]'::jsonb) from tutories.notices notice join tutories.appointments appointment_row on appointment_row.id=notice.appointment where notice.sent_at is null and notice.attempts>0));
  elsif p_op='docent/obertura' then
    for item in select value from jsonb_array_elements(p->'slots') order by value->>'day',value->>'time' loop
      insert into tutories.slots values((item->>'day')::date,(item->>'time')::time,(item->>'open')::boolean)
      on conflict(day,time) do update set open=excluded.open;
    end loop;
    return '{}'::jsonb;
  elsif p_op='docent/acces' then
    if (p->>'active')::boolean and (c.policy_approved_at is null or c.privacy_notice is null or c.retention_days is null or c.invitation_hash is null) then
      return jsonb_build_object('error','Cal validar la política de dades i generar l’enllaç familiar.','status',409);
    end if;
    update tutories.config set enabled=(p->>'active')::boolean where singleton;
    if not (p->>'active')::boolean then delete from tutories.sessions where version<=c.version; end if;
    return '{}'::jsonb;
  elsif p_op='docent/invitacio' then
    update tutories.config set invitation_hash=p->>'hash',invitation_cipher=p->>'cipher',version=version+1 where singleton;
    delete from tutories.sessions where version <= c.version;
    return '{}'::jsonb;
  elsif p_op='docent/calendari' then
    update tutories.config set calendar_hash=p->>'hash' where singleton;
    return '{}'::jsonb;
  elsif p_op='calendari' then
    if c.calendar_hash is null or c.calendar_hash is distinct from p->>'hash' then return jsonb_build_object('error','Calendari no disponible.','status',404); end if;
    return (select coalesce(jsonb_agg(jsonb_build_object('id',id,'number',number,'stamp',created_at,'start',tutories.starts(day,time),'end',tutories.starts(day,time)+interval '30 minutes')),'[]'::jsonb) from tutories.appointments where cancelled_at is null);
  elsif p_op='maintenance' then
    delete from tutories.sessions where expires<=now();
    update tutories.requests set cipher=null,fingerprint=null,number=null
      where expires<=now() and (cipher is not null or fingerprint is not null or number is not null);
    delete from tutories.limits where bucket<now()-interval '1 day';
    if c.retention_days is not null then
      delete from tutories.notices where appointment in (
        select id from tutories.appointments
        where coalesce(cancelled_at,tutories.starts(day,time)+interval '30 minutes')
          <= now()-make_interval(days=>c.retention_days)
      );
      delete from tutories.appointments
        where coalesce(cancelled_at,tutories.starts(day,time)+interval '30 minutes')
          <= now()-make_interval(days=>c.retention_days);
    end if;
    return '{}'::jsonb;
  elsif p_op='notice_claim' then
    with pending as (
      select id from tutories.notices where sent_at is null and next_attempt<=now() order by next_attempt limit 20 for update skip locked
    ), claimed as (
      update tutories.notices notice set attempts=notice.attempts+1,next_attempt=now()+make_interval(secs=>least(86400,60*power(2,least(notice.attempts,10)))::integer)
      from pending where notice.id=pending.id returning notice.*
    ) select coalesce(jsonb_agg(jsonb_build_object('id',notice.id,'kind',notice.kind,'number',appointment_row.number,'uid',appointment_row.id,'stamp',appointment_row.created_at,'day',appointment_row.day,'time',to_char(appointment_row.time,'HH24:MI'))),'[]'::jsonb) into result from claimed notice join tutories.appointments appointment_row on appointment_row.id=notice.appointment;
    return result;
  elsif p_op='notice_sent' then
    update tutories.notices set sent_at=now() where id=(p->>'id')::uuid;
    return '{}'::jsonb;
  end if;
  return jsonb_build_object('status',404,'error','Operació no disponible.');
end $$;
create extension if not exists pg_cron;
select cron.schedule('tutories-privacy-maintenance','*/5 * * * *',
  $job$select public.tutories_dispatch('maintenance','{}'::jsonb);$job$);
commit;
