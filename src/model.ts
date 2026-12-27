export type Slot = { day:string; time:string; open?:boolean; status:'Disponible'|'Reservada'|'No disponible' };
export type Fields = { student:string };
export type Receipt = { day:string; time:string; code:string };
export type Appointment = Slot & Fields & { id:string; number:number };
export const times = ['14:00','14:30'];
export const firstReservationDay = '2027-01-14';
export const lastReservationDay = '2027-06-17';
export const noTutoriaDays = new Set(['2027-03-11']);
export const range = (time:string) => time + ' – ' + (time==='14:00'?'14:30':'15:00');
export const dateLabel = (day:string) => new Intl.DateTimeFormat('ca-ES',{weekday:'long',day:'numeric',month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(day+'T12:00Z'));
export const monthLabel = (month:string) => new Intl.DateTimeFormat('ca-ES',{month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(month+'-01T12:00Z')).toLocaleLowerCase('ca-ES');
export const localDay = () => new Intl.DateTimeFormat('sv-SE',{timeZone:'Europe/Madrid'}).format(new Date());
export function calendarDays(month:string) {
  const first=new Date(month+'-01T12:00Z'), prefix=(first.getUTCDay()+6)%7, result:(string|null)[]=[];
  for(let i=0;i<prefix;i++)result.push(null);
  while(first.toISOString().slice(0,7)===month){result.push(first.toISOString().slice(0,10));first.setUTCDate(first.getUTCDate()+1)}
  while(result.length%7)result.push(null);
  return result;
}
export function holidayLabel(day:string):string|null {
  if(day>='2027-01-01'&&day<='2027-01-06')return 'Vacances de Nadal';
  if(day>='2027-03-16'&&day<='2027-03-19')return 'Dies no lectius';
  if(day>='2027-03-25'&&day<='2027-04-05')return 'Vacances de Pasqua';
  return null;
}
export const validFamilyDay=(day:string)=>day>=firstReservationDay&&!noTutoriaDays.has(day)&&!holidayLabel(day);
export function randomThreeDigitCode() {
  const buffer=new Uint16Array(1);let value:number;
  do{crypto.getRandomValues(buffer);value=buffer[0]}while(value>=65000);
  return String(value%1000).padStart(3,'0');
}
export function thursdays(month:string) {
  const result:string[]=[]; const date=new Date(month+'-01T12:00Z');
  while(date.toISOString().slice(0,7)===month){if(date.getUTCDay()===4)result.push(date.toISOString().slice(0,10));date.setUTCDate(date.getUTCDate()+1)}
  return result;
}
export function normalize(fields:Fields):Fields {
  const clean=(value:string)=>value.normalize('NFC').trim().replace(/\s+/gu,' ');
  const result={student:clean(fields.student).toLocaleUpperCase('ca-ES')};
  if(!/^\p{L}{1,3}$/u.test(result.student)) throw Error('Revisa el codi de l’alumne o alumna.');
  return result;
}
export const invalidCode='No hem pogut validar el codi. Revisa’l o contacta amb el mestre';
