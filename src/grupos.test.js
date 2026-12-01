import { test } from "node:test";
import assert from "node:assert/strict";
import { crucesGrupo4, esCruceActual, puedeCambiarCruces, aplicarCruces } from "./grupos.js";

const grupo = () => ({
  format: "bracket4",
  pairIds: ["a", "b", "c", "d"],
  matches: [
    { id: "m1", pairA: "a", pairB: "d", sets: [], stage: "r1", schedule: { date: "2026-12-05", time: "18:00", court: 1 } },
    { id: "m2", pairA: "b", pairB: "c", sets: [], stage: "r1", schedule: { date: "2026-12-05", time: "19:00", court: 1 } },
    { id: "m3", pairA: null, pairB: null, sets: [], stage: "ganadores" },
    { id: "m4", pairA: null, pairB: null, sets: [], stage: "perdedores" },
  ],
});
const sinResultado = (m) => (m.sets || []).length > 0;

test("las tres formas de cruzar 4 parejas", () => {
  assert.deepEqual(crucesGrupo4(["a", "b", "c", "d"]), [
    [["a", "b"], ["c", "d"]],
    [["a", "c"], ["b", "d"]],
    [["a", "d"], ["b", "c"]],
  ]);
  assert.deepEqual(crucesGrupo4(["a", "b", "c"]), []);
});

test("reconoce el cruce actual sin importar el orden", () => {
  const g = grupo();
  assert.ok(esCruceActual(g.matches, [["c", "b"], ["d", "a"]]));
  assert.ok(!esCruceActual(g.matches, [["a", "b"], ["c", "d"]]));
});

test("solo se cambian los cruces de un grupo de 4 sin nada cargado", () => {
  assert.ok(puedeCambiarCruces(grupo(), sinResultado));
  const conResultado = grupo();
  conResultado.matches[0].sets = [{ a: 6, b: 3 }];
  assert.ok(!puedeCambiarCruces(conResultado, sinResultado));
  const conWO = grupo();
  conWO.matches[1].walkover = "b";
  assert.ok(!puedeCambiarCruces(conWO, sinResultado));
  assert.ok(!puedeCambiarCruces({ format: "roundrobin", pairIds: ["a", "b", "c"], matches: [] }, sinResultado));
});

test("aplicar cruces: cada partido conserva id y horario; ganadores y perdedores a definir", () => {
  const out = aplicarCruces(grupo().matches, [["a", "b"], ["c", "d"]]);
  assert.deepEqual(out.map((m) => [m.id, m.pairA, m.pairB]), [["m1", "a", "b"], ["m2", "c", "d"], ["m3", null, null], ["m4", null, null]]);
  assert.equal(out[0].schedule.time, "18:00");
  assert.equal(out[1].schedule.time, "19:00");
});

test("si un cruce ya estaba, se queda en su partido (y con su horario)", () => {
  const g = grupo();
  // b-c ya era el partido 2: sigue en el 2 aunque la opción lo traiga primero
  const out = aplicarCruces(g.matches, [["b", "c"], ["a", "d"]]);
  assert.deepEqual(out.slice(0, 2).map((m) => [m.id, m.pairA, m.pairB]), [["m1", "a", "d"], ["m2", "b", "c"]]);
});
