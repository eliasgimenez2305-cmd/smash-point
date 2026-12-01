/* Extracto y tope de fiado de las cuentas de la cantina (ver 20261056_extracto_y_tope.sql). */

/* Ordena los movimientos del más viejo al más nuevo y les suma el saldo acumulado (debe − haber).
   Con la misma fecha va primero lo que suma deuda, así un pago no deja el saldo en negativo. */
export function armarExtracto(movimientos = []) {
  const filas = movimientos
    .map((m) => ({ ...m, debe: Number(m.debe) || 0, haber: Number(m.haber) || 0 }))
    .sort((a, b) => (a.fecha < b.fecha ? -1 : a.fecha > b.fecha ? 1 : b.debe - a.debe));
  let saldo = 0;
  return filas.map((m) => {
    saldo = Math.round((saldo + m.debe - m.haber) * 100) / 100;
    return { ...m, saldo };
  });
}

/* Desde qué fecha (YYYY-MM-DD) mostrar según el filtro: "mes" (este mes), "3meses" o "todo" (null) */
export function desdeFiltro(filtro, hoy) {
  if (filtro === "mes") return `${hoy.slice(0, 7)}-01`;
  if (filtro === "3meses") {
    const [a, m] = hoy.split("-").map(Number);
    const d = new Date(Date.UTC(a, m - 1 - 2, 1));
    return d.toISOString().slice(0, 10);
  }
  return null;
}

/* Filas visibles con un filtro de fecha y el saldo con que arranca ("Saldo anterior") */
export function extractoDesde(filas, desde, fechaDe = (f) => f.fecha.slice(0, 10)) {
  if (!desde) return { anterior: 0, filas };
  const previas = filas.filter((f) => fechaDe(f) < desde);
  return { anterior: previas.length ? previas[previas.length - 1].saldo : 0, filas: filas.filter((f) => fechaDe(f) >= desde) };
}

/* Tope que vale para una cuenta: el propio (aunque sea 0) o el general; null = sin tope */
export function topeDe(topeCuenta, topeGeneral) {
  if (topeCuenta != null && topeCuenta !== "") return Number(topeCuenta);
  if (topeGeneral != null && topeGeneral !== "") return Number(topeGeneral);
  return null;
}

/* Cómo queda la cuenta si se le carga una venta: { quedaria, tope, pasa (cuánto se pasa, 0 si no) } */
export function chequearTope({ debe = 0, venta = 0, tope = null }) {
  const quedaria = Math.round((Math.max(0, Number(debe) || 0) + (Number(venta) || 0)) * 100) / 100;
  const pasa = tope == null ? 0 : Math.max(0, Math.round((quedaria - tope) * 100) / 100);
  return { quedaria, tope, pasa };
}

/* Movimientos de la cuenta con un proveedor (ver 20261026_compras_gastos_fijos.sql): cada compra va al
   Debe el día de la compra (lo que se le debe) y, si está pagada, el pago va al Haber el día que se
   pagó. Las anuladas no cuentan. Se pasan a armarExtracto para tener el saldo. */
export function movimientosProveedor(compras = []) {
  return compras.filter((c) => !c.anulada).flatMap((c) => {
    const total = Number(c.total) || 0;
    const compra = { id: `c-${c.id}`, tipo: "compra", compra: c, fecha: c.fecha, debe: total, haber: 0 };
    return c.pagada_at ? [compra, { id: `p-${c.id}`, tipo: "pago", compra: c, fecha: c.pagada_at, medio: c.medio, debe: 0, haber: total }] : [compra];
  });
}
