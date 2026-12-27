import { createClient } from "npm:@supabase/supabase-js@2.49.4";
const env = (name:string) => Deno.env.get(name) || "";
const url = env("SUPABASE_URL");
const database = createClient(url, env("SUPABASE_SERVICE_ROLE_KEY"), {auth:{persistSession:false}});
const encoder = new TextEncoder();
const decoder = new TextDecoder();
const bytes = (n:number) => crypto.getRandomValues(new Uint8Array(n));
const base64 = (value:Uint8Array) => btoa(String.fromCharCode(...value)).replaceAll("+","-").replaceAll("/","_").replace(/=+$/,"");
const decode = (value:string) => Uint8Array.from(atob(value.replaceAll("-","+").replaceAll("_","/")),x=>x.charCodeAt(0));
const secret = env("TUTORIES_SECRET");
const keyBytes = secret ? decode(secret) : new Uint8Array();
const hmacKey = keyBytes.length===32 ? await crypto.subtle.importKey("raw",keyBytes,{name:"HMAC",hash:"SHA-256"},false,["sign"]) : null;
const aesBytes = hmacKey ? new Uint8Array(await crypto.subtle.sign("HMAC",hmacKey,encoder.encode("encryption-v1"))) : new Uint8Array();
const aesKey = hmacKey ? await crypto.subtle.importKey("raw",aesBytes,"AES-GCM",false,["encrypt","decrypt"]) : null;
async function hash(kind:string,value:string){
  if(!hmacKey)throw Error("configuration");
  return base64(new Uint8Array(await crypto.subtle.sign("HMAC",hmacKey,encoder.encode(kind+":"+value))));
}
async function encrypt(value:unknown){
  if(!aesKey)throw Error("configuration");
  const iv=bytes(12);
  return base64(iv)+"."+base64(new Uint8Array(await crypto.subtle.encrypt({name:"AES-GCM",iv},aesKey,encoder.encode(JSON.stringify(value)))));
}
async function decrypt(cipher:string){
  if(!aesKey)throw Error("configuration");
  const [iv,data]=cipher.split(".");
  return JSON.parse(decoder.decode(await crypto.subtle.decrypt({name:"AES-GCM",iv:decode(iv)},aesKey,decode(data))));
}
async function dispatch(op:string,p:Record<string,unknown>={}){
  const {data,error}=await database.rpc("tutories_dispatch",{p_op:op,p});
  if(error)throw Error("database:"+(/^[A-Z0-9]{5}$/.test(error.code||"")?error.code:"unknown"));
  return data;
}
function suffix(){
  let value:number;
  do{value=new DataView(bytes(2).buffer).getUint16(0)}while(value>=65000);
  return String(value%1000).padStart(3,"0");
}
const clean=(value:unknown)=>typeof value==="string"?value.normalize("NFC").trim().replace(/\s+/gu," "):"";
const invalid="No hem pogut validar el codi. Revisa’l o contacta amb el mestre";
const familyDateAllowed=(day:string)=>day>="2027-01-14"&&day!=="2027-03-11"&&!(day>="2027-03-16"&&day<="2027-03-19")&&!(day>="2027-03-25"&&day<="2027-04-05");
const validSlot=(day:unknown,time:unknown)=>typeof day==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(day)&&!Number.isNaN(Date.parse(day+"T12:00Z"))&&new Date(day+"T12:00Z").toISOString().slice(0,10)===day&&new Date(day+"T12:00Z").getUTCDay()===4&&["14:00","14:30"].includes(String(time));
const uuid=(value:unknown)=>typeof value==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
const iso=(value:string)=>new Date(value).toISOString().replace(/[-:]/g,"").replace(/\.\d{3}Z$/,"Z");
// Ask the mail workflow to run immediately; its periodic schedule also retries.
async function kickNotices(){
  const token=env("GITHUB_ACTIONS_TOKEN");
  const repository=env("GITHUB_REPOSITORY");
  if(!token||!repository||!/^[-\w.]+\/[-\w.]+$/.test(repository))return;
  try{
    const response=await fetch("https://api.github.com/repos/"+repository+"/actions/workflows/notices.yml/dispatches",{
      method:"POST",
      headers:{Authorization:"Bearer "+token,Accept:"application/vnd.github+json","Content-Type":"application/json","X-GitHub-Api-Version":"2026-03-10"},
      body:JSON.stringify({ref:"main",inputs:{test:"false"}}),
      signal:AbortSignal.timeout(5000),
    });
    if(!response.ok)console.error("tutories notice trigger",response.status);
  }catch{console.error("tutories notice trigger unavailable")}
}
Deno.serve(async req=>{
  const origin=req.headers.get("origin")||"";
  const allowed=env("SITE_URL").replace(/\/$/,"").split("/").slice(0,3).join("/");
  const headers:Record<string,string>={"Content-Type":"application/json; charset=utf-8","Cache-Control":"no-store","X-Robots-Tag":"noindex, nofollow","Referrer-Policy":"no-referrer","Vary":"Origin","Access-Control-Allow-Headers":"authorization, apikey, content-type, x-client-info","Access-Control-Allow-Methods":"GET, POST, OPTIONS"};
  if(origin&&origin===allowed)headers["Access-Control-Allow-Origin"]=origin;
  const json=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers});
  const fail=(error:string,status=400)=>json({error},status);
  if(req.method==="OPTIONS")return new Response(null,{status:204,headers});
  if(origin&&origin!==allowed)return fail("Origen no autoritzat.",403);
  if(!hmacKey)return fail("El servei encara no està configurat.",503);
  const op=new URL(req.url).pathname.split("/tutories/")[1]||"";
  let stage="initial";
  try{
    if(["maintenance","notice-claim","notice-sent"].includes(op)){
      if(req.method!=="POST"||!env("WORKER_SECRET")||req.headers.get("authorization")!=="Bearer "+env("WORKER_SECRET"))return fail("Accés no autoritzat.",403);
      if(op==="maintenance"){await dispatch("maintenance");return json({});}
      if(op==="notice-claim")return json(await dispatch("notice_claim"));
      const body=await req.json();
      if(!uuid(body.id))return fail("Avís no vàlid.");
      await dispatch("notice_sent",{id:body.id});
      return json({});
    }
    const calendar=op.match(/^calendari\/([A-Za-z0-9_-]{43})\.ics$/);
    const get=op==="disponibilitat"||op==="docent/agenda"||!!calendar;
    if(req.method!==(get?"GET":"POST"))return fail("Mètode no disponible.",405);
    const publicOps=["acces","disponibilitat","cites","consulta-anullacio","anulla","docent/agenda","docent/obertura","docent/anulla","docent/invitacio","docent/calendari","docent/acces"];
    if(!calendar&&!publicOps.includes(op))return fail("Operació no disponible.",404);
    const source=(req.headers.get("x-forwarded-for")||"unknown").split(",")[0].trim();
    const {data:allowedRate,error:rateError}=await database.rpc("tutories_limit",{p_origin:await hash("origin",source),p_operation:calendar?"calendari":op,p_max:op==="consulta-anullacio"||op==="anulla"?10:60});
    if(rateError||!allowedRate)return fail("Massa intents. Torna-ho a intentar més avant.",429);
    if(calendar){
      const events=await dispatch("calendari",{hash:await hash("calendar",calendar[1])});
      if(events.status)return fail(events.error,events.status);
      const lines=["BEGIN:VCALENDAR","VERSION:2.0","PRODID:-//Tutories//CA","CALSCALE:GREGORIAN","X-WR-CALNAME:Tutories"];
      for(const event of events)lines.push("BEGIN:VEVENT","UID:"+event.id+"@tutories-bonavista","DTSTAMP:"+iso(event.stamp),"DTSTART:"+iso(event.start),"DTEND:"+iso(event.end),"SUMMARY:Tutoria · núm. "+event.number,"END:VEVENT");
      lines.push("END:VCALENDAR","");
      return new Response(lines.join("\r\n"),{headers:{...headers,"Content-Type":"text/calendar; charset=utf-8"}});
    }
    const raw=get?"{}":await req.text();
    if(raw.length>20000)return fail("Petició massa llarga.",413);
    let body;
    try{body=JSON.parse(raw)}catch{return fail("Petició incorrecta.")}
    if(!body||typeof body!=="object"||Array.isArray(body))return fail("Petició incorrecta.");
    const bearer=(req.headers.get("authorization")||"").replace(/^Bearer /,"");
    const payload:Record<string,unknown>={};
    if(op.startsWith("docent/")){
      const {data,error}=await database.auth.getUser(bearer);
      if(error||!data.user)return fail("Accés docent no autoritzat.",403);
      payload.teacher=data.user.id;
    }
    if(["disponibilitat","cites"].includes(op))payload.session_hash=await hash("session",bearer);
    let generated="", receiptSuffix="", receiptStudent="";
    if(op==="acces"){
      if(typeof body.invitation!=="string"||!/^[A-Za-z0-9_-]{43}$/.test(body.invitation))return fail("Obri l’enllaç que t’ha enviat el mestre",401);
      generated=base64(bytes(32));payload.invitation_hash=await hash("invitation",body.invitation);payload.session_hash=await hash("session",generated);
    }else if(op==="cites"){
      if(!uuid(body.key)||!validSlot(body.day,body.time))return fail("El torn no és vàlid.");
      const student=clean(body.fields?.student).toLocaleUpperCase("ca-ES");
      if(!/^\p{L}{1,3}$/u.test(student))return fail("Revisa el codi de l’alumne o alumna.");
      receiptSuffix=suffix();receiptStudent=student;
      Object.assign(payload,{key:body.key,day:body.day,time:body.time,student,fingerprint:await hash("request",JSON.stringify([body.day,body.time,student])),code_hash:await hash("code",receiptSuffix),cipher:await encrypt({day:body.day,time:body.time,suffix:receiptSuffix,student})});
    }else if(op==="consulta-anullacio"||op==="anulla"){
      const student=clean(body.code).normalize("NFC").toLocaleUpperCase("ca-ES");
      if(!/^\p{L}{3}$/u.test(student))return fail("Escriu les tres primeres lletres del nom de l’alumne o alumna.");
      payload.student=student;
      if(op==="anulla"){
        if(!Number.isSafeInteger(body.number)||body.number<1)return fail("Tria la cita que vols anul·lar.");
        payload.number=body.number;
      }
    }else if(op==="docent/obertura"){
      if(!Array.isArray(body.slots)||body.slots.length>62||body.slots.some((s:any)=>!s||!validSlot(s.day,s.time)||typeof s.open!=="boolean"))return fail("Revisa els torns.");
      payload.slots=body.slots;
    }else if(op==="docent/anulla"){
      if(!uuid(body.id)||typeof body.close!=="boolean")return fail("Revisa la cita.");
      payload.id=body.id;payload.close=body.close;
    }else if(op==="docent/invitacio"){
      stage="invitation-encryption";generated=base64(bytes(32));payload.hash=await hash("invitation",generated);payload.cipher=await encrypt(generated);
    }else if(op==="docent/acces"){
      if(typeof body.active!=="boolean")return fail("Revisa la configuració.");
      payload.active=body.active;
    }else if(op==="docent/calendari"){
      if(typeof body.active!=="boolean")return fail("Revisa la configuració.");
      generated=body.active?base64(bytes(32)):"";payload.hash=generated?await hash("calendar",generated):null;
    }
    if(op==="cites"&&!familyDateAllowed(body.day))return fail("Esta data no està disponible per a reservar.",409);
    stage="dispatch";let result:any;
    for(let attempt=0;;attempt++){
      try{result=await dispatch(op,payload);break}
      catch(error){
        if(op!=="cites"||!(error instanceof Error&&error.message==="database:23505")||attempt>=19)throw error;
        receiptSuffix=suffix();payload.code_hash=await hash("code",receiptSuffix);payload.cipher=await encrypt({day:body.day,time:body.time,suffix:receiptSuffix,student:receiptStudent});
      }
    }
    if(result?.status)return fail(result.error,result.status);
    if(op==="disponibilitat")result=result.filter((slot:any)=>familyDateAllowed(slot.day));
    if(["cites","anulla","docent/anulla"].includes(op))await kickNotices();
    if(op==="acces")return json({token:generated});
    if(op==="cites"){
      stage="receipt-decrypt";const receipt=await decrypt(result.cipher);
      return json({day:receipt.day,time:receipt.time,code:receipt.student});
    }
    if(op==="docent/agenda"){
      stage="agenda-decrypt";const {invitationCipher,...rest}=result;
      return json({...rest,invitation:invitationCipher?await decrypt(invitationCipher):null});
    }
    if(op==="docent/invitacio")return json({invitation:generated});
    if(op==="docent/calendari")return json({url:generated?url+"/functions/v1/tutories/calendari/"+generated+".ics":""});
    return json(result);
  }catch(error){const kind=error instanceof Error?error.name:"unknown";const db=error instanceof Error&&/^database:[A-Z0-9]{5}$/.test(error.message)?error.message:"";console.error("tutories",stage,kind,db);return fail("No hem pogut completar la petició. Torna-ho a intentar.",503)}
});
