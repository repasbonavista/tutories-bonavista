-- Proves amb dades fictícies. Tots els canvis es desfan.
begin;
do $$
declare
  teacher_id uuid;
  day_test date := date_trunc('week', current_date)::date + 143;
  old_day date := date_trunc('week', current_date)::date - 4;
  slot_key uuid := gen_random_uuid();
  first_number bigint;
  second_number bigint;
  request jsonb;
  response jsonb;
  agenda jsonb;
  code_one text := gen_random_uuid()::text;
  code_two text := gen_random_uuid()::text;
  invite_one text := gen_random_uuid()::text;
  invite_two text := gen_random_uuid()::text;
  session_one text := gen_random_uuid()::text;
  session_two text := gen_random_uuid()::text;
  calendar_token text := gen_random_uuid()::text;
  expired_day date := date_trunc('week', current_date)::date - 46;
  expired_id uuid;
  expired_number bigint;
  expired_key uuid := gen_random_uuid();
begin
  select teacher into teacher_id from tutories.config;
  assert teacher_id is not null, 'Cal configurar el docent';
  assert not has_schema_privilege('anon','tutories','USAGE'), 'Esquema accessible a anon';
  assert not has_table_privilege('authenticated','tutories.appointments','SELECT'), 'Taula accessible';
  assert not has_function_privilege('anon','public.tutories_dispatch(text,jsonb)','EXECUTE'), 'RPC pública';
  assert (public.tutories_dispatch('docent/agenda',jsonb_build_object('teacher',gen_random_uuid()))->>'status')::int=403;
  assert (public.tutories_dispatch('disponibilitat','{}')->>'status')::int=401;
  assert (public.tutories_dispatch('docent/acces',jsonb_build_object('teacher',teacher_id,'active',true))->>'status')::int=409;
  update tutories.config set enabled=true, invitation_hash=invite_one, version=version+1,
    retention_days=30,privacy_notice='Informació de prova.',policy_approved_at=now() where singleton;
  assert public.tutories_dispatch('acces',jsonb_build_object('invitation_hash',invite_one,'session_hash',session_one))->'privacy'=jsonb_build_object('days',30,'notice','Informació de prova.');
  assert public.tutories_dispatch('docent/obertura',jsonb_build_object('teacher',teacher_id,'slots',jsonb_build_array(
    jsonb_build_object('day',day_test,'time','14:00','open',true),
    jsonb_build_object('day',day_test,'time','14:30','open',false),
    jsonb_build_object('day',old_day,'time','14:00','open',true))))='{}'::jsonb;
  request=jsonb_build_object('key',slot_key,'session_hash',session_one,'day',day_test,'time','14:00',
    'student','MAR','reason','Prova fictícia','fingerprint','test-fingerprint','code_hash',code_one,'cipher','test-cipher');
  assert (public.tutories_dispatch('cites',request||jsonb_build_object('time','14:30'))->>'status')::int=409;
  assert (public.tutories_dispatch('cites',request||jsonb_build_object('day',old_day))->>'status')::int=409;
  response=public.tutories_dispatch('cites',request);
  first_number=(response->>'number')::bigint;
  assert response->>'cipher'='test-cipher';
  assert exists(select 1 from jsonb_array_elements(public.tutories_dispatch('docent/agenda',jsonb_build_object('teacher',teacher_id))->'appointments') v where (v->>'number')::bigint=first_number and v->>'student'='MAR');
  assert public.tutories_dispatch('cites',request)=response, 'El reintent no retorna el mateix comprovant';
  assert (public.tutories_dispatch('cites',request||jsonb_build_object('key',gen_random_uuid()))->>'status')::int=409;
  assert (select count(*)=1 from tutories.notices n join tutories.appointments a on a.id=n.appointment where a.number=first_number and n.kind='confirmed');
  agenda=public.tutories_dispatch('disponibilitat',jsonb_build_object('session_hash',session_one));
  assert exists(select 1 from jsonb_array_elements(agenda) v where v->>'day'=day_test::text and v->>'status'='Reservada');
  assert not exists(select 1 from jsonb_array_elements(agenda) v where v ?| array['student','reason','number','code','id','open']);
  assert public.tutories_dispatch('docent/invitacio',jsonb_build_object('teacher',teacher_id,'hash',invite_two,'cipher','test-new'))='{}'::jsonb;
  assert (public.tutories_dispatch('disponibilitat',jsonb_build_object('session_hash',session_one))->>'status')::int=401;
  assert (public.tutories_dispatch('acces',jsonb_build_object('invitation_hash',invite_one,'session_hash',session_two))->>'status')::int=401;
  assert public.tutories_dispatch('acces',jsonb_build_object('invitation_hash',invite_two,'session_hash',session_two))->'privacy'=jsonb_build_object('days',30,'notice','Informació de prova.');
  assert (public.tutories_dispatch('consulta-anullacio',jsonb_build_object('number',first_number,'code_hash','wrong'))->>'status')::int=404;
  assert public.tutories_dispatch('consulta-anullacio',jsonb_build_object('number',first_number,'code_hash',code_one))=jsonb_build_object('day',day_test,'time','14:00');
  assert public.tutories_dispatch('docent/calendari',jsonb_build_object('teacher',teacher_id,'hash',calendar_token))='{}'::jsonb;
  response=public.tutories_dispatch('calendari',jsonb_build_object('hash',calendar_token));
  assert exists(select 1 from jsonb_array_elements(response) v where (v->>'number')::bigint=first_number);
  assert not exists(select 1 from jsonb_array_elements(response) v where v ?| array['student','reason','code']);
  assert public.tutories_dispatch('anulla',jsonb_build_object('number',first_number,'code_hash',code_one))=jsonb_build_object('day',day_test,'time','14:00');
  assert not exists(select 1 from jsonb_array_elements(public.tutories_dispatch('calendari',jsonb_build_object('hash',calendar_token))) v where (v->>'number')::bigint=first_number);
  response=public.tutories_dispatch('cites',request||jsonb_build_object('key',gen_random_uuid(),'session_hash',session_two,'code_hash',code_two));
  second_number=(response->>'number')::bigint;
  assert second_number=first_number+1;
  assert (public.tutories_dispatch('anulla',jsonb_build_object('number',first_number,'code_hash',code_one))->>'status')::int=404;
  assert public.tutories_dispatch('docent/obertura',jsonb_build_object('teacher',teacher_id,'slots',jsonb_build_array(jsonb_build_object('day',day_test,'time','14:00','open',false))))='{}'::jsonb;
  assert exists(select 1 from tutories.appointments where number=second_number and cancelled_at is null);
  assert public.tutories_dispatch('anulla',jsonb_build_object('number',second_number,'code_hash',code_two))=jsonb_build_object('day',day_test,'time','14:00');
  assert not exists(select 1 from tutories.slots where day=day_test and time='14:00' and open);
  assert (select count(*)=4 from tutories.notices n join tutories.appointments a on a.id=n.appointment where a.number in (first_number,second_number));
  response=public.tutories_dispatch('notice_claim','{}');
  assert exists(select 1 from jsonb_array_elements(response) v where (v->>'number')::bigint=first_number);
  assert jsonb_array_length(public.tutories_dispatch('docent/agenda',jsonb_build_object('teacher',teacher_id))->'failures')>=4;
  -- Exacta limitació de la conservació i neteja de comprovants recuperables.
  insert into tutories.slots(day,time,open) values(expired_day,'14:00',false);
  update tutories.counter set number=number+1 where singleton returning number into expired_number;
  insert into tutories.appointments(number,day,time,student,reason,code_hash,cancelled_at,actor)
    values(expired_number,expired_day,'14:00','ZZZ','Dades fictícies antigues',gen_random_uuid()::text,
    now()-interval '31 days','teacher') returning id into expired_id;
  insert into tutories.notices(appointment,kind) values(expired_id,'cancelled');
  insert into tutories.requests(key,version,fingerprint,cipher,number,expires)
    values(expired_key,1,'test-old-fingerprint','old-cipher',expired_number,now()-interval '1 minute');
  assert public.tutories_dispatch('maintenance','{}')='{}'::jsonb;
  assert not exists(select 1 from tutories.appointments where id=expired_id);
  assert not exists(select 1 from tutories.notices where appointment=expired_id);
  assert exists(select 1 from tutories.appointments where number=second_number), 'S’ha suprimit abans del termini';
  assert exists(select 1 from tutories.requests where key=expired_key and cipher is null and fingerprint is null and number is null);
  assert public.tutories_dispatch('docent/acces',jsonb_build_object('teacher',teacher_id,'active',false))='{}'::jsonb;
  assert (public.tutories_dispatch('disponibilitat',jsonb_build_object('session_hash',session_two))->>'status')::int=401;
  assert tutories.starts('2027-01-14','14:00')='2027-01-14 13:00:00+00'::timestamptz;
  assert tutories.starts('2027-07-15','14:00')='2027-07-15 12:00:00+00'::timestamptz;
end $$;
rollback;
select 'Proves SQL superades; dades fictícies revertides' as resultat;
