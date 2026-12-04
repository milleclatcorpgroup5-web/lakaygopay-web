import { json, callRpc, readJson } from "../../_shared/superbase.js";

const CATEGORIES = new Set([
  "bank_financial", "card_network", "mobile_money", "merchant_platform",
  "api_technology", "risk_compliance", "agent_distribution", "cloud_infrastructure", "other"
]);

function clean(value, max) {
  return typeof value === "string" ? value.trim().replace(/\\s+/g, " ") : "";
}

export async function onRequestPost({ request, env }) {
  try {
    const origin = request.headers.get("origin");
    if (!origin || origin !== new URL(request.url).origin) {
      return json({ error: "ORIGIN_NOT_ALLOWED" }, 403);
    }
    if (!request.headers.get("content-type")?.toLowerCase().includes("application/json")) {
      return json({ error: "JSON_REQUIRED" }, 415);
    }
    const body = await readJson(request, 8000);
    // Quiet honeypot for basic automated form spam.
    if (clean(body?.company_fax, 120)) return json({ ok: true, accepted: true }, 202);

    const organization = clean(body?.organization, 120);
    const contactName = clean(body?.contact_name, 100);
    const email = clean(body?.email, 254).toLowerCase();
    const phone = clean(body?.phone, 30);
    const country = clean(body?.country, 80);
    const category = clean(body?.category, 40);
    const summary = typeof body?.summary === "string" ? body.summary.trim() : "";
    const website = clean(body?.website, 200);
    const submissionKey = clean(body?.submission_key, 36);

    if (organization.length < 2) return json({ error: "ORGANIZATION_REQUIRED" }, 400);
    if (contactName.length < 2) return json({ error: "CONTACT_NAME_REQUIRED" }, 400);
    if (!/^[^\\s@]+@[^\\s@]+\\.[^\\s@]{2,}$/.test(email)) return json({ error: "VALID_EMAIL_REQUIRED" }, 400);
    if (phone.length < 7 || !/^[+0-9 ()-]+$/.test(phone)) return json({ error: "VALID_PHONE_REQUIRED" }, 400);
    if (country.length < 2) return json({ error: "COUNTRY_REQUIRED" }, 400);
    if (!CATEGORIES.has(category)) return json({ error: "INVALID_PARTNER_CATEGORY" }, 400);
    if (summary.length < 30 || summary.length > 2000) return json({ error: "SUMMARY_LENGTH_INVALID" }, 400);
    if (website && (!/^https:\/\//i.test(website) || website.length > 200)) return json({ error: "HTTPS_WEBSITE_REQUIRED" }, 400);
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(submissionKey)) {
      return json({ error: "SUBMISSION_KEY_INVALID" }, 400);
    }

    const result = await callRpc(env, "submit_partner_application", {
      p_organization: organization,
      p_contact_name: contactName,
      p_email: email,
      p_phone: phone,
      p_country: country,
      p_category: category,
      p_summary: summary,
      p_website: website || null,
      p_submission_key: submissionKey
    });
    return json({ ok: true, application: result }, 201);
  } catch (error) {
    if (error?.message === "INVALID_JSON") return json({ error: "INVALID_JSON" }, 400);
    if (error?.message === "BACKEND_NOT_CONFIGURED") return json({ error: "PARTNER_INTAKE_NOT_CONFIGURED" }, 503);
    if (String(error?.message || "").includes("PARTNER_RATE_LIMITED")) return json({ error: "PARTNER_RATE_LIMITED" }, 429);
    if (String(error?.message || "").includes("PARTNER_SCHEMA_NOT_READY")) return json({ error: "PARTNER_INTAKE_NOT_READY" }, 503);
    console.error("PARTNER_APPLICATION_SUBMIT_FAILED", JSON.stringify({ name: String(error?.name || "Error").slice(0, 40) }));
    return json({ error: "PARTNER_APPLICATION_UNAVAILABLE" }, 503);
  }
}
