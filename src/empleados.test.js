import { test } from "node:test";
import assert from "node:assert/strict";
import { usuarioEmpleado, mailDeEmpleado, esMailDeEmpleado, quienEs, problemaUsuario, claveSugerida } from "./empleados.js";

test("usuario de empleado: minúsculas y sin espacios alrededor", () => {
  assert.equal(usuarioEmpleado("  Caja1 "), "caja1");
  assert.equal(usuarioEmpleado("mono.caja"), "mono.caja");
});

test("un mail o un teléfono no son usuario de empleado", () => {
  assert.equal(usuarioEmpleado("dueno@gmail.com"), null);
  assert.equal(usuarioEmpleado("3446 123456"), null);
  assert.equal(usuarioEmpleado("3446123456"), null);
  assert.equal(usuarioEmpleado("ab"), null);
});

test("mail interno y vuelta al usuario", () => {
  const m = mailDeEmpleado("caja1");
  assert.equal(m, "caja1@empleado.klubik.invalid");
  assert.ok(esMailDeEmpleado(m));
  assert.ok(!esMailDeEmpleado("caja1@gmail.com"));
  assert.equal(quienEs(m), "caja1");
  assert.equal(quienEs("dueno@gmail.com"), "dueno@gmail.com");
  assert.equal(quienEs(null), "");
});

test("problemas del usuario que elige el dueño", () => {
  assert.equal(problemaUsuario("caja1"), "");
  assert.match(problemaUsuario("ab"), /al menos 3/);
  assert.match(problemaUsuario("caja 1"), /sin espacios/);
  assert.match(problemaUsuario("cajá"), /sin acentos/);
  assert.match(problemaUsuario("12345"), /una letra/);
  assert.match(problemaUsuario("a".repeat(31)), /hasta 30/);
});

test("contraseña sugerida: 9 caracteres, 5 letras y 4 números sin los que se confunden", () => {
  const c = claveSugerida();
  assert.match(c, /^[a-hj-km-np-z]{5}[2-9]{4}$/);
  assert.equal(claveSugerida(() => 0), "aaaaa2222");
});
