import { json, config, callRpc, readJson } from "../../../_shared/superbase.js";
import { requireAdminRoles } from "../../../_shared/security.js";
export async function onRequestGet({request,env}){
 const access=await requireAdminRoles(request,env,["finance_admin","risk_admin"]);
 if(access.error)return access.error;
 try{return json({ok:true,...await callRpc(env,"admin_savings_overview",{})});}
 catch(error){console.error("ADMIN_SAVINGS_OVERVIEW_FAILED",String(error?.message||"").slice(0,80));return json({error:"SAVINGS_ADMIN_UNAVAILABLE"},503);}
}
export async function onRequestPatch({request,env}){
 const access=await requireAdminRoles(request,env,["finance_admin","risk_admin"],{requireFreshMfa:true});
 if(access.error)return access.error;
 try{
  const body=await readJson(request,2000);
  if(typeof body.savings_enabled!=="boolean"||typeof body.allow_self_reported_entries!=="boolean")return json({error:"INVALID_SAVINGS_SETTINGS"},400);
  const result=await callRpc(env,"admin_update_savings_settings",{
   p_savings_enabled:body.savings_enabled,
   p_allow_self_reported_entries:body.allow_self_reported_entries,
   p_actor_user_id:access.user.id
  });
  return json({ok:true,...result});
 }catch(error){console.error("ADMIN_SAVINGS_UPDATE_FAILED",String(error?.message||"").slice(0,80));return json({error:"SAVINGS_ADMIN_UPDATE_FAILED"},503);}
}
