/* Empleados con usuario y contraseña (ver supabase/migrations/20261062_empleados_usuario.sql y la
   Edge Function supabase/functions/empleados). La cuenta del empleado usa un mail interno que nunca
   recibe correos: <usuario>@empleado.klubik.invalid. El empleado escribe solo su usuario. */

export const DOMINIO_EMPLEADOS = "empleado.klubik.invalid";
const USUARIO_RE = /^[a-z0-9][a-z0-9._-]{2,29}$/;

/* Lo que escribió la persona, como usuario de empleado (o null si no puede serlo): sin @, con al
   menos una letra (así no se confunde con un teléfono) */
export function usuarioEmpleado(texto) {
  const u = String(texto || "").trim().toLowerCase();
  if (u.includes("@") || !USUARIO_RE.test(u) || !/[a-z]/.test(u)) return null;
  return u;
}

export const mailDeEmpleado = (usuario) => `${usuario}@${DOMINIO_EMPLEADOS}`;

export const esMailDeEmpleado = (mail) => String(mail || "").toLowerCase().endsWith(`@${DOMINIO_EMPLEADOS}`);

/* Para mostrar quién cobró o cargó algo: el empleado con usuario aparece con su usuario, no con el
   mail interno */
export function quienEs(texto) {
  const t = String(texto || "");
  return esMailDeEmpleado(t) ? t.slice(0, t.lastIndexOf("@")) : t;
}

/* Problema con el usuario que quiere poner el dueño (o "" si está bien) */
export function problemaUsuario(texto) {
  const u = String(texto || "").trim().toLowerCase();
  if (u.length < 3) return "El usuario tiene que tener al menos 3 letras o números.";
  if (u.length > 30) return "El usuario puede tener hasta 30 letras o números.";
  if (/\s/.test(u)) return "El usuario va sin espacios (podés usar . _ o -).";
  if (!USUARIO_RE.test(u)) return "El usuario lleva solo letras sin acentos, números y . _ - (empieza con letra o número).";
  if (!/[a-z]/.test(u)) return "El usuario tiene que tener al menos una letra.";
  return "";
}

/* Contraseña fácil de dictar o escribir (sin letras que se confunden: l, 1, o, 0) */
export function claveSugerida(azar = Math.random) {
  const letras = "abcdefghjkmnpqrstuvwxyz";
  const numeros = "23456789";
  const de = (s) => s[Math.floor(azar() * s.length)];
  let c = "";
  for (let i = 0; i < 5; i++) c += de(letras);
  for (let i = 0; i < 4; i++) c += de(numeros);
  return c;
}
