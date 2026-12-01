// Edge Function: empleados
// El dueño de un complejo da de alta empleados con un usuario y una contraseña que elige él (sin
// mail ni teléfono del empleado), les cambia la contraseña o los da de baja.
// - La cuenta se crea con un mail interno (<usuario>@empleado.klubik.invalid: el dominio .invalid
//   no existe ni puede existir, así que nunca llega ni se puede pedir un correo a esa dirección) y
//   ya confirmada.
// - La contraseña no se guarda en ningún lado legible: el dueño la ve solo cuando la escribe.
// - Usa la service_role key, que solo existe acá adentro (nunca en el navegador), y primero valida
//   que quien llama sea el dueño del complejo.
// Ver supabase/migrations/20261062_empleados_usuario.sql. Se publica con "Verify JWT" prendido.

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const DOMINIO = "empleado.klubik.invalid";
const USUARIO_RE = /^[a-z0-9][a-z0-9._-]{2,29}$/;
const PERMISOS = ["p_agenda", "p_resultados", "p_torneos", "p_canchas", "p_consumos"];

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });
const admin = { apikey: SERVICE_ROLE_KEY, Authorization: `Bearer ${SERVICE_ROLE_KEY}` };
const UUID_RE = /^[0-9a-f-]{36}$/i;

async function leer(path: string) {
  const r = await fetch(`${SUPABASE_URL}/rest/v1/${path}`, { headers: admin });
  if (!r.ok) throw new Error("No se pudo leer la base.");
  return await r.json();
}

// ¿quien llama es el dueño de ese complejo?
async function esDueno(complejoId: string, userId: string) {
  const rows = await leer(`complejos?id=eq.${encodeURIComponent(complejoId)}&select=dueno_id`);
  return rows[0]?.dueno_id === userId;
}

const claveValida = (p: unknown) => typeof p === "string" && p.length >= 8 && p.length <= 72;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const token = (req.headers.get("Authorization") || "").replace(/^Bearer /i, "");
    if (!token) return json({ error: "Falta iniciar sesión." }, 401);
    const userRes = await fetch(`${SUPABASE_URL}/auth/v1/user`, { headers: { apikey: SERVICE_ROLE_KEY, Authorization: `Bearer ${token}` } });
    if (!userRes.ok) return json({ error: "La sesión venció: volvé a ingresar." }, 401);
    const caller = await userRes.json();

    const body = await req.json();

    if (body.action === "crear") {
      const complejoId = String(body.complejo_id || "");
      const usuario = String(body.usuario || "").trim().toLowerCase();
      const nombre = String(body.nombre || "").trim().slice(0, 60) || null;
      if (!complejoId || !(await esDueno(complejoId, caller.id))) return json({ error: "Solo el dueño del complejo puede agregar empleados." }, 403);
      if (!USUARIO_RE.test(usuario)) return json({ error: "El usuario va de 3 a 30 letras o números (sin espacios; se pueden usar . _ -)." }, 400);
      if (!/[a-z]/.test(usuario)) return json({ error: "El usuario tiene que tener al menos una letra." }, 400);
      if (!claveValida(body.password)) return json({ error: "La contraseña tiene que tener al menos 8 caracteres." }, 400);
      if ((await leer(`colaboradores?usuario=eq.${encodeURIComponent(usuario)}&select=id`))[0]) {
        return json({ error: "Ese usuario ya lo usa otra persona. Probá con otro (ej: el nombre del complejo adelante)." }, 400);
      }

      const crear = await fetch(`${SUPABASE_URL}/auth/v1/admin/users`, {
        method: "POST",
        headers: { ...admin, "Content-Type": "application/json" },
        body: JSON.stringify({ email: `${usuario}@${DOMINIO}`, password: body.password, email_confirm: true, user_metadata: { empleado: true, usuario } }),
      });
      const creado = await crear.json();
      if (!crear.ok) {
        const msg = creado.msg || creado.message || "";
        if (/already|registered|exists/i.test(msg)) return json({ error: "Ese usuario ya lo usa otra persona. Probá con otro." }, 400);
        if (/password/i.test(msg)) return json({ error: "Esa contraseña no sirve: probá con una más larga o distinta." }, 400);
        return json({ error: msg || "No se pudo crear la cuenta del empleado." }, 400);
      }

      const fila: Record<string, unknown> = { complejo_id: complejoId, nombre, usuario, auth_id: creado.id };
      for (const p of PERMISOS) fila[p] = !!body.permisos?.[p];
      const ins = await fetch(`${SUPABASE_URL}/rest/v1/colaboradores`, {
        method: "POST",
        headers: { ...admin, "Content-Type": "application/json", Prefer: "return=representation" },
        body: JSON.stringify(fila),
      });
      if (!ins.ok) {
        const det = await ins.text();
        await fetch(`${SUPABASE_URL}/auth/v1/admin/users/${creado.id}`, { method: "DELETE", headers: admin });
        if (det.includes("tope_empleados")) return json({ error: "Llegaste al tope de empleados de tu plan.", code: "tope_empleados" }, 400);
        if (det.includes("23505")) return json({ error: "Ese usuario ya lo usa otra persona. Probá con otro." }, 400);
        return json({ error: "No se pudo agregar el empleado." }, 400);
      }
      return json({ empleado: (await ins.json())[0] });
    }

    if (body.action === "clave" || body.action === "baja") {
      const id = String(body.id || "");
      if (!UUID_RE.test(id)) return json({ error: "Falta el empleado." }, 400);
      const fila = (await leer(`colaboradores?id=eq.${id}&select=complejo_id,auth_id`))[0];
      if (!fila || !(await esDueno(fila.complejo_id, caller.id))) return json({ error: "Solo el dueño del complejo puede cambiar sus empleados." }, 403);
      if (!fila.auth_id) return json({ error: "Este empleado entra con su propia cuenta: no tiene usuario." }, 400);

      if (body.action === "clave") {
        if (!claveValida(body.password)) return json({ error: "La contraseña tiene que tener al menos 8 caracteres." }, 400);
        const upd = await fetch(`${SUPABASE_URL}/auth/v1/admin/users/${fila.auth_id}`, {
          method: "PUT",
          headers: { ...admin, "Content-Type": "application/json" },
          body: JSON.stringify({ password: body.password }),
        });
        if (!upd.ok) {
          const r = await upd.json().catch(() => ({}));
          return json({ error: r.msg || r.message || "No se pudo cambiar la contraseña." }, 400);
        }
        // Las sesiones abiertas con la contraseña vieja se cierran
        await fetch(`${SUPABASE_URL}/rest/v1/rpc/cerrar_sesiones_empleado`, {
          method: "POST",
          headers: { ...admin, "Content-Type": "application/json" },
          body: JSON.stringify({ p_auth: fila.auth_id }),
        });
        return json({ ok: true });
      }

      // Baja: se borra la cuenta y, con ella, la fila del empleado (on delete cascade). Lo que cobró
      // o cargó queda en la caja con su usuario.
      const del = await fetch(`${SUPABASE_URL}/auth/v1/admin/users/${fila.auth_id}`, { method: "DELETE", headers: admin });
      if (!del.ok) return json({ error: "No se pudo dar de baja." }, 400);
      return json({ ok: true });
    }

    return json({ error: "Acción no reconocida." }, 400);
  } catch (e) {
    return json({ error: e instanceof Error ? e.message : "Error inesperado." }, 500);
  }
});
