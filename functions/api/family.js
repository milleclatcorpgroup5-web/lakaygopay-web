import { json, requireUser, readJson, validUuid, validAmount, callUserRpc, fail } from "../_shared/superbase.js";

async function digest(value) {
  const bytes = new TextEncoder().encode(value);
  const hash = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2,"0")).join("");
}
function token() {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return Array.from(bytes, b => b.toString(16).padStart(2,"0")).join("");
}
async function rpc(env, accessToken, name, body) {
  return callUserRpc(env, accessToken, name, body);
}
export async function onRequestGet({request,env}) {
 try {
  const auth=await requireUser(request,env); if(auth.error)return auth.error;
  const data=await rpc(env,auth.accessToken,"lg_family_get_overview",{});
  return json({ok:true,...(data||{})});
 } catch(e){return fail(e);}
}
export async function onRequestPost({request,env}) {
 try {
  const auth=await requireUser(request,env); if(auth.error)return auth.error;
  const body=await readJson(request,6000);
  const action=String(body.action||"");
  if(action==="create"){
   const name=String(body.name||"").trim(), currency=String(body.currency||"");
   const limit=validAmount(body.monthly_limit);
   if(!name||!["HTG","USD","EUR"].includes(currency)||!limit)return json({error:"INVALID_FAMILY_DATA"},400);
   const id=await rpc(env,auth.accessToken,"lg_family_create",{p_name:name,p_currency:currency,p_monthly_limit:limit});
   return json({ok:true,family_space_id:id},201);
  }
  if(action==="invite"){
   if(!validUuid(body.family_space_id))return json({error:"INVALID_FAMILY_ID"},400);
   const email=String(body.email||"").trim().toLowerCase();
   const role=String(body.role||"member");
   const daily=String(body.daily_limit??"0"), monthly=String(body.monthly_limit??"0");
   const nonNegative=/^(?:0|[1-9]\\d{0,17})(?:\\.\\d{1,2})?$/;
   if(!email||!["member","guardian","teen"].includes(role)||!nonNegative.test(daily)||!nonNegative.test(monthly))return json({error:"INVALID_INVITATION"},400);
   const raw=token(), tokenHash=await digest(raw);
   const id=await rpc(env,auth.accessToken,"lg_family_invite",{p_family_space_id:body.family_space_id,p_email:email,p_role:role,p_daily_limit:daily,p_monthly_limit:monthly,p_token_hash:tokenHash});
   const base=new URL(request.url).origin;
   return json({ok:true,invitation_id:id,invitation_link:base+"/?family_invite="+raw,expires_in_days:7},201);
  }
  if(action==="accept"){
   const raw=String(body.token||"");
   if(!/^[a-f0-9]{64}$/.test(raw))return json({error:"INVALID_INVITATION_TOKEN"},400);
   const family=await rpc(env,auth.accessToken,"lg_family_accept_invite",{p_token_hash:await digest(raw)});
   return json({ok:true,family_space_id:family});
  }
  if(action==="family_limit"){
   if(!validUuid(body.family_space_id))return json({error:"INVALID_FAMILY_ID"},400);
   const monthly=validAmount(body.monthly_limit);
   if(!monthly)return json({error:"INVALID_LIMIT"},400);
   const result=await rpc(env,auth.accessToken,"lg_family_set_limit",{p_family_space_id:body.family_space_id,p_monthly_limit:monthly});
   return json({ok:result===true});
  }
  if(action==="permissions"){
   if(!validUuid(body.family_space_id)||!validUuid(body.member_user_id))return json({error:"INVALID_MEMBER"},400);
   const daily=String(body.daily_limit??"0"), monthly=String(body.monthly_limit??"0");\n   const nonNegative=/^(?:0|[1-9]\\d{0,17})(?:\\.\\d{1,2})?$/;\n   if(!nonNegative.test(daily)||!nonNegative.test(monthly))return json({error:"INVALID_LIMIT"},400);
   const result=await rpc(env,auth.accessToken,"lg_family_set_member_permissions",{
    p_family_space_id:body.family_space_id,p_member_user_id:body.member_user_id,
    p_can_view:body.can_view_activity===true,p_can_request:body.can_request_payment===true,
    p_can_spend:body.can_spend===true,p_daily_limit:Number(body.daily_limit),
    p_monthly_limit:Number(body.monthly_limit),p_status:String(body.status||"active")
   });
   return json({ok:result===true});
  }
  return json({error:"UNKNOWN_FAMILY_ACTION"},400);
 } catch(e){return fail(e);}
}
