import { test } from "node:test";
import assert from "node:assert/strict";
import { armarExtracto, desdeFiltro, extractoDesde, topeDe, chequearTope } from "./cuentas.js";

test("armarExtracto: ordena del más viejo al más nuevo y acumula el saldo", () => {
  const filas = armarExtracto([
    { id: "c", fecha: "2026-11-20T10:00:00Z", debe: "12900", haber: 0 },
    { id: "a", fecha: "2026-11-01T10:00:00Z", debe: 12000, haber: 0 },
    { id: "p", fecha: "2026-11-08T10:00:00Z", debe: 0, haber: "15000" },
    { id: "b", fecha: "2026-11-05T10:00:00Z", debe: 8500, haber: 0 },
  ]);
  assert.deepEqual(filas.map((f) => f.id), ["a", "b", "p", "c"]);
  assert.deepEqual(filas.map((f) => f.saldo), [12000, 20500, 5500, 18400]);
});

test("armarExtracto: con la misma fecha va primero lo que suma deuda", () => {
  const filas = armarExtracto([
    { id: "p", fecha: "2026-11-08T10:00:00Z", debe: 0, haber: 100 },
    { id: "c", fecha: "2026-11-08T10:00:00Z", debe: 100, haber: 0 },
  ]);
  assert.deepEqual(filas.map((f) => f.saldo), [100, 0]);
});

test("desdeFiltro: este mes, 3 meses y todo", () => {
  assert.equal(desdeFiltro("mes", "2026-11-23"), "2026-11-01");
  assert.equal(desdeFiltro("3meses", "2026-11-23"), "2026-09-01");
  assert.equal(desdeFiltro("3meses", "2026-01-10"), "2025-11-01");
  assert.equal(desdeFiltro("todo", "2026-11-23"), null);
});

test("extractoDesde: saldo anterior y filas del período", () => {
  const filas = armarExtracto([
    { id: "a", fecha: "2026-10-01T10:00:00Z", debe: 1000, haber: 0 },
    { id: "b", fecha: "2026-11-05T10:00:00Z", debe: 500, haber: 0 },
  ]);
  const r = extractoDesde(filas, "2026-11-01");
  assert.equal(r.anterior, 1000);
  assert.deepEqual(r.filas.map((f) => f.id), ["b"]);
  assert.equal(extractoDesde(filas, null).anterior, 0);
});

test("topeDe: el de la cuenta gana al general; sin ninguno no hay tope", () => {
  assert.equal(topeDe(20000, 50000), 20000);
  assert.equal(topeDe(0, 50000), 0);
  assert.equal(topeDe(null, 50000), 50000);
  assert.equal(topeDe(null, null), null);
});

test("chequearTope: cuánto quedaría y cuánto se pasa", () => {
  assert.deepEqual(chequearTope({ debe: 28400, venta: 24000, tope: 50000 }), { quedaria: 52400, tope: 50000, pasa: 2400 });
  assert.deepEqual(chequearTope({ debe: 1000, venta: 500, tope: 50000 }), { quedaria: 1500, tope: 50000, pasa: 0 });
  assert.equal(chequearTope({ debe: -300, venta: 500, tope: null }).quedaria, 500); // saldo a favor no resta
  assert.equal(chequearTope({ debe: 0, venta: 500, tope: null }).pasa, 0);
});
