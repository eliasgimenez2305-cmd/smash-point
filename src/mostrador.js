/* Cuentas del mostrador (venta al contado de la cantina): total del ticket, descuento o recargo,
   pago con varios medios y vuelto. La base vuelve a calcular todo al vender (ver
   supabase/migrations/20261024_mostrador.sql); esto es lo que se muestra mientras se arma la venta. */

/* Rubros sugeridos, en este orden; después, los que haya cargado el complejo */
export const RUBROS_SUGERIDOS = ["Bebidas", "Comida", "Paletas", "Pelotas", "Accesorios", "Indumentaria"];

export function rubrosDe(productos) {
  const propios = [...new Set(productos.map((p) => (p.rubro || "").trim()).filter(Boolean))];
  const orden = (r) => {
    const i = RUBROS_SUGERIDOS.indexOf(r);
    return i === -1 ? RUBROS_SUGERIDOS.length : i;
  };
  return propios.sort((a, b) => orden(a) - orden(b) || a.localeCompare(b, "es"));
}

/* items: [{ precio, cantidad }] */
export function subtotalDe(items) {
  return items.reduce((s, i) => s + Number(i.precio) * Number(i.cantidad), 0);
}

/* Porcentaje escrito a mano, con coma o punto decimal ("12,5", "12.5%") → 12.5; vacío → 0 */
export function leerPorcentaje(texto) {
  const n = Number.parseFloat(String(texto ?? "").replace(",", ".").replace(/[^\d.]/g, ""));
  return Number.isFinite(n) ? n : 0;
}

/* Descuento (negativo) o recargo (positivo) en pesos enteros. valor en % o en $. Nunca más que el subtotal. */
export function ajusteDe(subtotal, { tipo = "descuento", modo = "%", valor = 0 } = {}) {
  const v = Math.max(0, Number(valor) || 0);
  const monto = Math.min(subtotal, Math.round(modo === "%" ? (subtotal * Math.min(v, 100)) / 100 : v));
  return monto === 0 ? 0 : tipo === "recargo" ? monto : -monto;
}

/* pagos: [{ medio, monto }] */
export function resumenPagos(total, pagos) {
  const pagado = pagos.reduce((s, p) => s + (Number(p.monto) || 0), 0);
  return { pagado, falta: Math.max(0, total - pagado), sobra: Math.max(0, pagado - total) };
}

/* Vuelto si paga en efectivo con un billete más grande (null si no alcanza o no se escribió) */
export function vueltoDe(pagaCon, monto) {
  const p = Number(pagaCon);
  if (!p || p < monto) return null;
  return p - monto;
}

/* Cobro rápido (F10): cuánto paga con el primer medio (montoPrimero, número o null = todo).
   - efectivo: si da más, es "paga con" y hay vuelto; lo que se registra es el total.
   - otro medio: no puede pasar el total.
   - si da menos, falta el resto en otro medio.
   Devuelve { estado: "listo" | "falta" | "sobra" | "invalido", pagos, falta, vuelto } */
export function cobroRapido(total, medio, montoPrimero) {
  const t = Number(total) || 0;
  const monto = montoPrimero == null ? t : Number(montoPrimero);
  if (!(monto > 0)) return { estado: "invalido", pagos: [], falta: t, vuelto: null };
  if (monto >= t) {
    if (monto > t && medio !== "efectivo") return { estado: "sobra", pagos: [], falta: 0, vuelto: null };
    return { estado: "listo", pagos: [{ medio, monto: t }], falta: 0, vuelto: monto > t ? monto - t : null };
  }
  return { estado: "falta", pagos: [{ medio, monto }], falta: t - monto, vuelto: null };
}

/* ---------- Búsqueda por palabras (F2 del Mostrador) ---------- */

// Minúsculas, sin tildes ni signos: "Cerveza Quilmes 1L" → "cerveza quilmes 1l"
const normalizarBusqueda = (s) => String(s || "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[^a-z0-9ñ]+/g, " ").trim();

// Distancia de edición entre dos palabras cortas (cuántas letras hay que cambiar, sacar o poner)
function distancia(a, b) {
  const fila = Array.from({ length: b.length + 1 }, (_, j) => j);
  for (let i = 1; i <= a.length; i += 1) {
    let anterior = fila[0];
    fila[0] = i;
    for (let j = 1; j <= b.length; j += 1) {
      const guardado = fila[j];
      fila[j] = Math.min(fila[j] + 1, fila[j - 1] + 1, anterior + (a[i - 1] === b[j - 1] ? 0 : 1));
      anterior = guardado;
    }
  }
  return fila[b.length];
}

// Qué tan bien una palabra buscada coincide con alguna palabra del nombre:
// 0 = la palabra empieza así, 1 = parecida (una letra mal: "quilmez" → "quilmes"), null = no
function coincidePalabra(buscada, palabras) {
  if (palabras.some((w) => w.startsWith(buscada))) return 0;
  if (buscada.length < 4) return null;
  const tolera = buscada.length >= 8 ? 2 : 1;
  const parecida = palabras.some((w) => {
    if (w.length < 3) return false;
    // contra el comienzo de la palabra, del mismo largo (más o menos una letra)
    for (let largo = buscada.length - 1; largo <= buscada.length + 1; largo += 1) {
      if (largo > 0 && largo <= w.length && distancia(buscada, w.slice(0, largo)) <= tolera) return true;
    }
    return false;
  });
  return parecida ? 1 : null;
}

/* Productos que coinciden con lo escrito, de más a menos parecido. Cada palabra escrita tiene que
   estar en el nombre (al comienzo de alguna palabra, o con una letra mal). Primero los que empiezan
   igual que lo escrito ("cerveza" → "Cerveza Quilmes…", "Cerveza Brahma…"), después los que tienen
   todas las palabras, después los parecidos; a igual puntaje, por nombre. */
export function buscarPorPalabras(productos, texto, max = 50) {
  const q = normalizarBusqueda(texto);
  if (!q) return [];
  const buscadas = q.split(" ");
  const res = [];
  for (const p of productos) {
    const nombre = normalizarBusqueda(p.nombre);
    const palabras = nombre.split(" ");
    let puntos = nombre.startsWith(q) ? 0 : 1;
    let todas = true;
    for (const b of buscadas) {
      const c = coincidePalabra(b, palabras);
      if (c == null) { todas = false; break; }
      if (c === 1) puntos = 2;
    }
    if (todas) res.push({ p, puntos, nombre });
  }
  return res.sort((a, b) => a.puntos - b.puntos || a.nombre.localeCompare(b.nombre, "es")).slice(0, max).map((x) => x.p);
}

/* Clave del ticket: el producto, o el producto y su talle ("id|M") */
export const claveTicket = (productoId, talle = null) => (talle ? `${productoId}|${talle}` : productoId);
export function deClave(clave) {
  const i = clave.indexOf("|");
  return i === -1 ? { productoId: clave, talle: null } : { productoId: clave.slice(0, i), talle: clave.slice(i + 1) };
}

/* Lo que se manda a vender(): productos del catálogo (con su talle si tiene) y algo suelto */
export function itemsParaVender(carrito, sueltos) {
  return [
    ...Object.entries(carrito).filter(([, n]) => n > 0).map(([clave, cantidad]) => {
      const { productoId, talle } = deClave(clave);
      return talle ? { producto_id: productoId, talle, cantidad } : { producto_id: productoId, cantidad };
    }),
    ...sueltos.map((s) => ({ descripcion: s.descripcion.trim(), precio: Number(s.precio), cantidad: s.cantidad || 1 })),
  ];
}

/* Nombre para mostrar: si lo cargaron todo en mayúsculas ("AGUA X 500"), en formato normal
   ("Agua x 500"); si no, tal cual lo escribieron */
export function nombreLindo(nombre) {
  const s = String(nombre || "").trim();
  if (!/\p{L}/u.test(s) || s !== s.toLocaleUpperCase("es")) return s;
  const l = s.toLocaleLowerCase("es");
  return l.charAt(0).toLocaleUpperCase("es") + l.slice(1);
}

/* Stock mínimo de un producto: el que tenga cargado o 3 */
export const minimoStock = (p) => (p.aviso_stock == null ? 3 : Number(p.aviso_stock));

/* Estado del stock en la tarjeta, descontando lo que ya está en el ticket:
   cocina (no controla stock) | sin | poco | normal, con lo que queda */
export function estadoStock(p, enTicket = 0) {
  if (p.stock == null) return { estado: "cocina", quedan: null };
  const quedan = Number(p.stock) - enTicket;
  if (quedan <= 0) return { estado: "sin", quedan: 0 };
  return { estado: quedan <= minimoStock(p) ? "poco" : "normal", quedan };
}

/* Más vendidos: los productos ordenados por unidades vendidas (items: [{ producto_id, cantidad }]);
   los que no se vendieron quedan después, en su orden de siempre */
export function masVendidos(productos, items) {
  const vendidos = new Map();
  for (const i of items) if (i.producto_id) vendidos.set(i.producto_id, (vendidos.get(i.producto_id) || 0) + Number(i.cantidad));
  return productos.map((p, orden) => ({ p, n: vendidos.get(p.id) || 0, orden })).sort((a, b) => b.n - a.n || a.orden - b.orden).map((x) => x.p);
}

/* Talles de un producto (vienen adentro de cada producto), en su orden */
export const tallesDe = (p) => [...(p?.producto_talles || [])].sort((a, b) => a.orden - b.orden || a.talle.localeCompare(b.talle));

/* Número interno escrito como "12" o "#12" (ver 20261059_productos_numero.sql), o null */
export function leerNumeroInterno(texto) {
  const m = String(texto || "").trim().match(/^#?\s*(\d{1,6})$/);
  return m ? Number(m[1]) : null;
}
export const esNumeroInterno = (p, texto) => { const n = leerNumeroInterno(texto); return n != null && Number(p.numero) === n; };

/* Producto (y talle) con ese código de barras exacto o, si no hay, con ese número interno; o null */
export function buscarPorCodigo(productos, codigo) {
  const c = String(codigo || "").trim();
  if (!c) return null;
  for (const p of productos) {
    if (p.codigo && p.codigo === c) return { p, talle: null };
    const t = (p.producto_talles || []).find((x) => x.codigo && x.codigo === c);
    if (t) return { p, talle: t.talle };
  }
  const p = productos.find((x) => esNumeroInterno(x, c));
  return p ? { p, talle: null } : null;
}

/* Talles sugeridos para indumentaria */
export const TALLES_SUGERIDOS = ["S", "M", "L", "XL"];

/* ---------- Planilla de productos (vista tabla de Productos y stock) ---------- */

/* Cómo está el stock de un producto para pintar su fila: "cocina" (no controla), "negativo",
   "sin" (0), "poco" (en el mínimo o menos) o "normal" */
export function estadoFilaStock(p) {
  if (p.stock == null) return "cocina";
  const s = Number(p.stock);
  if (s < 0) return "negativo";
  if (s === 0) return "sin";
  return s <= minimoStock(p) ? "poco" : "normal";
}

/* Filtra por texto (nombre, número interno exacto o código de barras, también el de los talles) y
   ordena por una columna. col: numero | codigo | nombre | rubro | precio | costo | ganancia | stock. costos: productoId -> costo.
   Los vacíos (sin código, sin costo, Cocina) van siempre al final. */
export function planillaProductos(productos, { buscar = "", col = "nombre", asc = true, costos = {} } = {}) {
  const texto = String(buscar).trim().toLowerCase();
  const filas = productos.filter((p) => !texto
    || esNumeroInterno(p, texto)
    || String(p.nombre || "").toLowerCase().includes(texto)
    || String(p.codigo || "").toLowerCase().includes(texto)
    || tallesDe(p).some((t) => String(t.codigo || "").toLowerCase().includes(texto)));
  const valor = (p) => {
    if (col === "numero") return p.numero == null ? null : Number(p.numero);
    if (col === "precio") return Number(p.precio);
    if (col === "stock") return p.stock == null ? null : Number(p.stock);
    if (col === "costo") return costos[p.id] == null ? null : Number(costos[p.id]);
    if (col === "ganancia") return costos[p.id] == null || !(Number(p.precio) > 0) ? null : (Number(p.precio) - costos[p.id]) / Number(p.precio);
    const v = col === "codigo" ? p.codigo : col === "rubro" ? p.rubro : p.nombre;
    return v ? String(v).toLowerCase() : null;
  };
  return filas.map((p) => ({ p, v: valor(p) })).sort((a, b) => {
    if (a.v == null || b.v == null) return a.v == null && b.v == null ? String(a.p.nombre).localeCompare(String(b.p.nombre), "es") : a.v == null ? 1 : -1;
    const c = typeof a.v === "string" ? a.v.localeCompare(b.v, "es", { numeric: true }) : a.v - b.v;
    return (asc ? c : -c) || String(a.p.nombre).localeCompare(String(b.p.nombre), "es");
  }).map((x) => x.p);
}
