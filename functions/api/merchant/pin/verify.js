import { json, requireUser, readJson } from "../../../_shared/superbase.js";
import { assertMerchantPin } from "../../../_shared/merchant-pin.js";

export async function onRequestPost({ request, env }) {
  try {
    const auth = await requireUser(request, env);
    if (auth.error) return auth.error;
    const body = await readJson(request, 2000);
    await assertMerchantPin(env, auth.user.id, body?.pin);
    return json({ ok: true, pin_verified: true });
  } catch (error) {
    const code = String(error?.message || "");
    const status = Number(error?.status) || 503;
    if (["MERCHANT_PIN_MUST_BE_6_DIGITS","MERCHANT_PIN_NOT_SET","MERCHANT_PIN_TEMPORARILY_LOCKED","MERCHANT_PIN_INVALID"].includes(code)) {
      return json({ error: code }, status);
    }
    return json({ error: "MERCHANT_PIN_VERIFICATION_UNAVAILABLE" }, 503);
  }
}
