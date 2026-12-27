import {createClient} from '@supabase/supabase-js';
import {demo} from './demo';
const url=import.meta.env.VITE_SUPABASE_URL;
const key=import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;
export const isDemo=import.meta.env.DEV && import.meta.env.MODE==='demo';
export const auth=url&&key?createClient(url,key,{auth:{persistSession:false,autoRefreshToken:true}}):null;
let familyToken='', invitation='';
export class ApiError extends Error {constructor(message:string,public status:number){super(message)}}
async function request(path:string,body?:unknown,teacher=false, retry=true):Promise<any>{
  if(isDemo)return demo(path,body);
  if(!url||!key)throw new ApiError('El servei encara no està configurat.',503);
  const token=teacher?(await auth?.auth.getSession())?.data.session?.access_token:familyToken;
  let response:Response;
  try {response=await fetch(url+'/functions/v1/tutories/'+path,{method:body===undefined?'GET':'POST',headers:{apikey:key,'Content-Type':'application/json',...(token?{Authorization:'Bearer '+token}:{})},body:body===undefined?undefined:JSON.stringify(body),cache:'no-store',referrerPolicy:'no-referrer'});}
  catch{throw new ApiError('No hi ha connexió. Torna-ho a intentar.',0)}
  if(response.status===401&&retry&&invitation&&!teacher&&['disponibilitat','cites'].includes(path)){await access(invitation);return request(path,body,teacher,false)}
  const data=await response.json().catch(()=>({error:'No hem pogut completar la petició. Torna-ho a intentar.'}));
  if(!response.ok)throw new ApiError(data.error,response.status);
  return data;
}
export async function access(value:string){invitation=value;familyToken='';const data=await request('acces',{invitation:value});familyToken=data.token;return data;}
export const api=request;
