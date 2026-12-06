import { json, requireUser, readJson, validUuid, callRpc, callUserRest, fail } from "../_shared/superbase.js";

export async function onRequestGet({ request, env }) {
  const auth = await requireUser(request, env);
  if (auth.error) return auth.error;
  try {
    const tickets = await callUserRest(env, auth.accessToken,
      "lg_support_tickets?select=id,subject,category,priority,status,created_at,updated_at,last_message_at&user_id=eq." +
      encodeURIComponent(auth.user.id) + "&order=updated_at.desc&limit=100");
    const ids = (tickets || []).map((ticket) => ticket.id);
    let messages = [];
    if (ids.length) {
      const inList = ids.map((id) => '"' + id + '"').join(",");
      messages = await callUserRest(env, auth.accessToken,
        "lg_support_messages?select=id,ticket_id,sender_role,message,created_at&ticket_id=in.(" +
        encodeURIComponent(inList) + ")&is_internal=eq.false&order=created_at.asc&limit=1000");
    }
    return json({ ok: true, tickets: tickets || [], messages: messages || [] });
  } catch (error) {
    return fail(error);
  }
}

export async function onRequestPost({ request, env }) {
  const auth = await requireUser(request, env);
  if (auth.error) return auth.error;
  try {
    const body = await readJson(request, 5000);
    if (body?.ticket_id != null) {
      if (!validUuid(body.ticket_id) || typeof body.message !== "string" ||
          body.message.trim().length < 1 || body.message.length > 4000) {
        return json({ error: "INVALID_SUPPORT_MESSAGE" }, 400);
      }
      const result = await callRpc(env, "lg_support_add_message", {
        p_actor_user_id: auth.user.id,
        p_ticket_id: body.ticket_id,
        p_message: body.message.trim()
      });
      return json({ ok: true, ...result }, 201);
    }
    if (typeof body?.subject !== "string" ||
        !["account", "wallet", "transfer", "savings", "security", "identity", "other"].includes(body?.category) ||
        typeof body?.message !== "string" || body.subject.trim().length < 4 ||
        body.subject.length > 120 || body.message.trim().length < 1 || body.message.length > 4000) {
      return json({ error: "INVALID_SUPPORT_TICKET" }, 400);
    }
    const result = await callRpc(env, "lg_support_create_ticket", {
      p_actor_user_id: auth.user.id,
      p_subject: body.subject.trim(),
      p_category: body.category,
      p_message: body.message.trim()
    });
    return json({ ok: true, ...result }, 201);
  } catch (error) {
    return fail(error);
  }
}
