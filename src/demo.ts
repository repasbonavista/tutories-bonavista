import {type Slot,type Appointment,type Receipt,thursdays,localDay,times,invalidCode,normalize,validFamilyDay} from './model';
const months=['2027-01','2027-02','2027-03','2027-04','2027-05','2027-06'];
const slots:Slot[]=months.flatMap(thursdays).filter(validFamilyDay).flatMap(day=>times.map(time=>({day,time,open:true,status:'Disponible'})));
const appointments: (Appointment & {code:string})[]=[];
const results=new Map<string,Receipt>();let number=0, invitation='demo', calendar='', familyEnabled=true;
export async function demo(path:string,raw:unknown):Promise<any>{
  const body=raw as any;
  const list=():Slot[]=>slots.map(s=>({...s,status:appointments.some(a=>a.day===s.day&&a.time===s.time)?'Reservada':s.open?'Disponible':'No disponible'}));
  switch(path){
    case 'acces':if(!familyEnabled||body.invitation!==invitation)throw Error('Obri l’enllaç que t’ha enviat el mestre');return {token:'demo'};
    case 'disponibilitat':if(!familyEnabled)throw Error('Obri l’enllaç que t’ha enviat el mestre');return list().filter(s=>s.day>=localDay()&&(s.open||appointments.some(a=>a.day===s.day))).map(({day,time,status})=>({day,time,status}));
    case 'cites':{if(!familyEnabled)throw Error('Obri l’enllaç que t’ha enviat el mestre');if(results.has(body.key))return results.get(body.key);const slot=list().find(s=>s.day===body.day&&s.time===body.time);if(!slot||slot.status!=='Disponible')throw Object.assign(Error('Este torn acaba de reservar-se. Tria’n un altre'),{status:409});const fields=normalize(body.fields);const n=++number;const code=fields.student;const receipt={day:slot.day,time:slot.time,code};appointments.push({...slot,...fields,id:crypto.randomUUID(),number:n,code});results.set(body.key,receipt);return receipt;}
    case 'consulta-anullacio':{const student=String(body.code).toUpperCase().trim();const matches=appointments.filter(a=>a.student===student&&a.day+'T'+a.time>localDay()+'T00:00').map(({number,day,time})=>({number,day,time}));if(!matches.length)throw Error(invalidCode);return {appointments:matches};}
    case 'anulla':{const i=appointments.findIndex(a=>a.student===String(body.code).toUpperCase().trim()&&a.number===body.number);if(i<0)throw Error(invalidCode);appointments.splice(i,1);return {};}
    case 'docent/agenda':return {slots:list(),appointments:appointments.map(({code,...a})=>a),invitation,calendarActive:!!calendar,familyEnabled,retentionDays:30,policyApproved:true,failures:[]};
    case 'docent/obertura':for(const change of body.slots){const slot=slots.find(s=>s.day===change.day&&s.time===change.time);if(slot)slot.open=change.open;else slots.push({...change,status:'No disponible'});}return {};
    case 'docent/anulla':{const i=appointments.findIndex(a=>a.id===body.id);if(i>=0){const a=appointments[i];if(body.close)slots.find(s=>s.day===a.day&&s.time===a.time)!.open=false;appointments.splice(i,1)}return {};}
    case 'docent/acces':familyEnabled=body.active;return {};
    case 'docent/invitacio':invitation=crypto.randomUUID();return {invitation};
    case 'docent/calendari':calendar=body.active?'demo.ics':'';return {url:calendar};
    default:return {};
  }
}
