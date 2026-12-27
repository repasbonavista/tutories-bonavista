import {type Slot,type Appointment,type Receipt,thursdays,localDay,times,invalidCode,normalize} from './model';
const slots:Slot[]=thursdays(localDay().slice(0,7)).concat(thursdays(new Date(Date.now()+32*86400000).toISOString().slice(0,7))).filter(d=>d>localDay()).flatMap(day=>times.map(time=>({day,time,open:true,status:'Disponible'})));
const appointments: (Appointment & {code:string})[]=[];
const results=new Map<string,Receipt>();let number=0, invitation='demo', calendar='', familyEnabled=true;
const privacy={days:30,notice:'Demostració amb dades fictícies. La informació de les reserves de prova no es guarda fora d’esta sessió.'};
export async function demo(path:string,raw:unknown):Promise<any>{
  const body=raw as any;
  const list=():Slot[]=>slots.map(s=>({...s,status:appointments.some(a=>a.day===s.day&&a.time===s.time)?'Reservada':s.open?'Disponible':'No disponible'}));
  switch(path){
    case 'acces':if(!familyEnabled||body.invitation!==invitation)throw Error('Obri l’enllaç que t’ha enviat el mestre');return {token:'demo',privacy};
    case 'disponibilitat':if(!familyEnabled)throw Error('Obri l’enllaç que t’ha enviat el mestre');return list().filter(s=>s.day>=localDay()&&(s.open||appointments.some(a=>a.day===s.day))).map(({day,time,status})=>({day,time,status}));
    case 'cites':{if(!familyEnabled)throw Error('Obri l’enllaç que t’ha enviat el mestre');if(results.has(body.key))return results.get(body.key);const slot=list().find(s=>s.day===body.day&&s.time===body.time);if(!slot||slot.status!=='Disponible')throw Object.assign(Error('Este torn acaba de reservar-se. Tria’n un altre'),{status:409});const fields=normalize(body.fields);const n=++number;const code=n+'-'+crypto.randomUUID().replaceAll('-','').slice(0,12).toUpperCase().match(/.{4}/g)!.join('-');const receipt={day:slot.day,time:slot.time,code};appointments.push({...slot,...fields,id:crypto.randomUUID(),number:n,code});results.set(body.key,receipt);return receipt;}
    case 'consulta-anullacio':case 'anulla':{const i=appointments.findIndex(a=>a.code.replaceAll('-','')===String(body.code).toUpperCase().replace(/[\s-]/g,''));if(i<0)throw Error(invalidCode);const {day,time}=appointments[i];if(path==='anulla')appointments.splice(i,1);return {day,time};}
    case 'docent/agenda':return {slots:list(),appointments:appointments.map(({code,...a})=>a),invitation,calendarActive:!!calendar,familyEnabled,retentionDays:30,policyApproved:true,failures:[]};
    case 'docent/obertura':for(const change of body.slots){const slot=slots.find(s=>s.day===change.day&&s.time===change.time);if(slot)slot.open=change.open;else slots.push({...change,status:'No disponible'});}return {};
    case 'docent/anulla':{const i=appointments.findIndex(a=>a.id===body.id);if(i>=0){const a=appointments[i];if(body.close)slots.find(s=>s.day===a.day&&s.time===a.time)!.open=false;appointments.splice(i,1)}return {};}
    case 'docent/acces':familyEnabled=body.active;return {};
    case 'docent/invitacio':invitation=crypto.randomUUID();return {invitation};
    case 'docent/calendari':calendar=body.active?'demo.ics':'';return {url:calendar};
    default:return {};
  }
}
