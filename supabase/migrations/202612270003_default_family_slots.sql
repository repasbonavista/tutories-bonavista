begin;
insert into tutories.slots(day,time,open)
select d::date, t.time, true
from generate_series(date '2027-01-14', date '2027-06-17', interval '1 day') as dates(d)
cross join (values(time '14:00'),(time '14:30')) as t(time)
where extract(isodow from d)=4
  and d <> date '2027-03-11'
  and d not between date '2027-03-16' and date '2027-03-19'
  and d not between date '2027-03-25' and date '2027-04-05'
on conflict(day,time) do nothing;
commit;
