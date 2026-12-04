import { json, config } from "../../../_shared/superbase.js";
import { requireAdminRoles } from "../../../_shared/security.js";

export async function onRequestGet({ request, env }) {
  try {
    const auth = await requireAdminRoles(request, env, ["admin", "risk_admin"]);
    if (auth.error) return auth.error;
    const { url, secretKey } = config(env);
    const response = await fetch(
      url + "/rest/v1/partner_applications?status=in.(submitted,under_review,needs_info)&select=id,organization,contact_name,email,phone,country,category,summary,website,status,created_at,updated_at&order=created_at.asc&limit=100",
      { headers: { apikey: secretKey, authorization: "Bearer " + secretKey, accept: "application/json" } }
    );
    if (!response.ok) return json({ error: "PARTNER_APPLICATIONS_UNAVAILABLE" }, 503);
    return json({ ok: true, applications: await response.json() });
  } catch {
    return json({ error: "PARTNER_APPLICATIONS_UNAVAILABLE" }, 503);
  }
}
