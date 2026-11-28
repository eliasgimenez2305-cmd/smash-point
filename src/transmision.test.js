import { test } from "node:test";
import assert from "node:assert/strict";
import { canchasTransmision } from "./transmision.js";

const links = { 1: "https://beelup.com/a", 2: "https://beelup.com/b", 3: "https://beelup.com/c" };
const partido = { id: "m" };

test("hoy sin partidos en curso: no se muestra", () => {
  assert.equal(canchasTransmision({ links, enCurso: {}, fecha: "2026-11-27", hoy: "2026-11-27" }), null);
});

test("hoy con la 1 y la 3 en curso: solo esas dos (la 2 no se puede ver)", () => {
  assert.deepEqual(canchasTransmision({ links, enCurso: { 3: partido, 1: partido }, fecha: "2026-11-27", hoy: "2026-11-27" }), { modo: "vivo", canchas: [1, 3] });
});

test("una cancha en curso sin link no aparece", () => {
  assert.deepEqual(canchasTransmision({ links: { 1: links[1] }, enCurso: { 1: partido, 2: partido }, fecha: "2026-11-27", hoy: "2026-11-27" }), { modo: "vivo", canchas: [1] });
});

test("día que viene: no se muestra aunque tenga links", () => {
  assert.equal(canchasTransmision({ links, enCurso: { 1: partido }, fecha: "2026-11-28", hoy: "2026-11-27" }), null);
});

test("día que pasó: las canchas con link, como grabaciones", () => {
  assert.deepEqual(canchasTransmision({ links: { 2: links[2], 1: links[1] }, enCurso: {}, fecha: "2026-11-26", hoy: "2026-11-27" }), { modo: "grabaciones", canchas: [1, 2] });
});

test("sin links: no se muestra", () => {
  assert.equal(canchasTransmision({ links: {}, enCurso: { 1: partido }, fecha: "2026-11-27", hoy: "2026-11-27" }), null);
});
