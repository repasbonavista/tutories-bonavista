export type Slot = { day:string; time:string; open?:boolean; status:'Disponible'|'Reservada'|'No disponible' };
export type PrivacyNotice = { days:number; notice:string };
export type Fields = { student:string; reason:string };
export type Receipt = { day:string; time:string; code:string };
export type Appointment = Slot & Fields & { id:string; number:number };
export const times = ['14:00','14:30'];
export const range = (time:string) => time + ' – ' + (time==='14:00'?'14:30':'15:00');
export const dateLabel = (day:string) => new Intl.DateTimeFormat('ca-ES',{weekday:'long',day:'numeric',month:'long',year:'numeric',timeZone:'UTC'}).format(new Date(day+'T12:00Z'));
export const localDay = () => new Intl.DateTimeFormat('sv-SE',{timeZone:'Europe/Madrid'}).format(new Date());
export function thursdays(month:string) {
  const result:string[]=[]; const date=new Date(month+'-01T12:00Z');
  while(date.toISOString().slice(0,7)===month){if(date.getUTCDay()===4)result.push(date.toISOString().slice(0,10));date.setUTCDate(date.getUTCDate()+1)}
  return result;
}
export function normalize(fields:Fields):Fields {
  const clean=(value:string)=>value.normalize('NFC').trim().replace(/\s+/gu,' ');
  const result={student:clean(fields.student).toLocaleUpperCase('ca-ES'),reason:clean(fields.reason)};
  if(!/^\p{L}{1,3}$/u.test(result.student)) throw Error('Revisa el codi de l’alumne o alumna.');
  if(!result.reason||[...result.reason].length>160)throw Error('Indica un motiu breu, de fins a 160 caràcters.');
  return result;
}
export const invalidCode='No hem pogut validar el codi. Revisa’l o contacta amb el mestre';
