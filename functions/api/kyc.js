import { json, requireUser, readJson, callRpc, callUserRest, fail } from "../_shared/superbase.js";

export async function onRequestGet({ request, env }) {
  const auth = await requireUser(request, env);
  if (auth.error) return auth.error;
  try {
    const rows = await callUserRest(env, auth.accessToken,
      "lg_kyc_profiles?select=user_id,legal_name,date_of_birth,country_code,document_type,status,submitted_at,reviewed_at,review_note,updated_at&user_id=eq." +
      encodeURIComponent(auth.user.id) + "&limit=1");
    return json({ ok: true, profile: rows?.[0] || null });
  } catch (error) {
    return fail(error);
  }
}

export async function onRequestPost({ request, env }) {
  const auth = await requireUser(request, env);
  if (auth.error) return auth.error;
  try {
    const body = await readJson(request, 5000);
    if (typeof body?.legal_name !== "string" ||
        typeof body?.date_of_birth !== "string" ||
        !/^\d{4}-\d{2}-\d{2}$/.test(body.date_of_birth) ||
        typeof body?.country_code !== "string" ||
        !/^[A-Z]{2}$/.test(body.country_code) ||
        !["passport", "national_id", "drivers_license"].includes(body?.document_type) ||
        typeof body?.document_object_key !== "string" ||
        !body.document_object_key.startsWith(auth.user.id + "/") ||
        body.document_object_key.length > 300 ||
        body.document_object_key.includes("..") ||
        body.document_object_key.includes("://")) {
      return json({ error: "INVALID_KYC_SUBMISSION" }, 400);
    }
    const result = await callRpc(env, "lg_kyc_submit_profile", {
      p_actor_user_id: auth.user.id,
      p_legal_name: body.legal_name.trim(),
      p_date_of_birth: body.date_of_birth,
      p_country_code: body.country_code,
      p_document_type: body.document_type,
      p_document_object_key: body.document_object_key
    });
    return json({ ok: true, ...result }, 201);
  } catch (error) {
    return fail(error);
  }
}
