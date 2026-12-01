import test from "node:test";
import assert from "node:assert/strict";
import { rubrosDe, subtotalDe, ajusteDe, leerPorcentaje, resumenPagos, vueltoDe, itemsParaVender, nombreLindo, estadoStock, masVendidos, claveTicket, deClave, tallesDe, buscarPorCodigo } from "./mostrador.js";

test("rubros: primero los sugeridos en su orden, después los propios", () => {
  const ps = [{ rubro: "Paletas" }, { rubro: "Grips" }, { rubro: "Bebidas" }, { rubro: "" }, { rubro: "Paletas" }, {}];
  assert.deepEqual(rubrosDe(ps), ["Bebidas", "Paletas", "Grips"]);
});

test("subtotal del ticket", () => {
  assert.equal(subtotalDe([{ precio: 1500, cantidad: 2 }, { precio: 8000, cantidad: 1 }]), 11000);
  assert.equal(subtotalDe([]), 0);
});

test("descuento y recargo", () => {
  assert.equal(ajusteDe(250000, { tipo: "descuento", modo: "%", valor: 10 }), -25000);
  assert.equal(ajusteDe(250000, { tipo: "recargo", modo: "%", valor: 10 }), 25000);
  assert.equal(ajusteDe(10000, { tipo: "descuento", modo: "$", valor: 1500 }), -1500);
  assert.equal(ajusteDe(10000, { tipo: "descuento", modo: "$", valor: 99999 }), -10000); // nunca más que el total
  assert.equal(ajusteDe(10000, { valor: 0 }), 0);
  assert.equal(ajusteDe(3333, { tipo: "descuento", modo: "%", valor: 10 }), -333);
});

test("pago dividido: lo que falta y lo que sobra", () => {
  assert.deepEqual(resumenPagos(225000, [{ medio: "efectivo", monto: 100000 }, { medio: "transferencia", monto: 125000 }]), { pagado: 225000, falta: 0, sobra: 0 });
  assert.deepEqual(resumenPagos(250000, [{ medio: "efectivo", monto: 50000 }]), { pagado: 50000, falta: 200000, sobra: 0 });
  assert.deepEqual(resumenPagos(1000, [{ medio: "efectivo", monto: 1500 }]), { pagado: 1500, falta: 0, sobra: 500 });
  assert.deepEqual(resumenPagos(1000, [{ medio: "efectivo", monto: "" }]), { pagado: 0, falta: 1000, sobra: 0 });
});

test("vuelto", () => {
  assert.equal(vueltoDe(20000, 11000), 9000);
  assert.equal(vueltoDe(10000, 11000), null);
  assert.equal(vueltoDe("", 11000), null);
});

test("items para vender", () => {
  assert.deepEqual(itemsParaVender({ a: 2, b: 0 }, [{ descripcion: " Encordado ", precio: "8000" }]), [
    { producto_id: "a", cantidad: 2 },
    { descripcion: "Encordado", precio: 8000, cantidad: 1 },
  ]);
});

test("nombres en formato normal", () => {
  assert.equal(nombreLindo("AGUA X 500"), "Agua x 500");
  assert.equal(nombreLindo("PAPAS FRITAS"), "Papas fritas");
  assert.equal(nombreLindo("Remera Black"), "Remera Black");
  assert.equal(nombreLindo("7UP 500"), "7up 500");
  assert.equal(nombreLindo("500"), "500");
});

test("stock de la tarjeta: cocina, sin, poco y normal (mínimo 3 por defecto)", () => {
  assert.deepEqual(estadoStock({ stock: null }), { estado: "cocina", quedan: null });
  assert.deepEqual(estadoStock({ stock: 17 }), { estado: "normal", quedan: 17 });
  assert.deepEqual(estadoStock({ stock: 3 }), { estado: "poco", quedan: 3 });
  assert.deepEqual(estadoStock({ stock: 5, aviso_stock: 5 }, 1), { estado: "poco", quedan: 4 });
  assert.deepEqual(estadoStock({ stock: 2 }, 2), { estado: "sin", quedan: 0 });
  assert.deepEqual(estadoStock({ stock: 0 }), { estado: "sin", quedan: 0 });
});

test("más vendidos primero, el resto en su orden", () => {
  const ps = [{ id: "a" }, { id: "b" }, { id: "c" }];
  assert.deepEqual(masVendidos(ps, [{ producto_id: "c", cantidad: 2 }, { producto_id: "b", cantidad: 5 }, { producto_id: null, cantidad: 9 }]).map((p) => p.id), ["b", "c", "a"]);
  assert.deepEqual(masVendidos(ps, []).map((p) => p.id), ["a", "b", "c"]);
});

test("ticket con talles: la clave lleva el talle y se manda a vender", () => {
  assert.equal(claveTicket("p1", "M"), "p1|M");
  assert.equal(claveTicket("p1"), "p1");
  assert.deepEqual(deClave("p1|XL"), { productoId: "p1", talle: "XL" });
  assert.deepEqual(itemsParaVender({ "p1|M": 2, p2: 1, "p1|S": 0 }, []), [
    { producto_id: "p1", talle: "M", cantidad: 2 },
    { producto_id: "p2", cantidad: 1 },
  ]);
});

test("talles en orden y búsqueda por código", () => {
  const remera = { id: "r", producto_talles: [{ talle: "L", orden: 2, codigo: "c-l" }, { talle: "S", orden: 0 }, { talle: "M", orden: 1 }] };
  const agua = { id: "a", codigo: "779" };
  assert.deepEqual(tallesDe(remera).map((t) => t.talle), ["S", "M", "L"]);
  assert.deepEqual(tallesDe({}), []);
  assert.deepEqual(buscarPorCodigo([agua, remera], " 779 "), { p: agua, talle: null });
  assert.deepEqual(buscarPorCodigo([agua, remera], "c-l"), { p: remera, talle: "L" });
  assert.equal(buscarPorCodigo([agua, remera], "nada"), null);
  assert.equal(buscarPorCodigo([agua], ""), null);
});

test("porcentaje con coma decimal: 12,5% es 12,5, no 125", () => {
  assert.equal(leerPorcentaje("12,5"), 12.5);
  assert.equal(leerPorcentaje("10%"), 10);
  assert.equal(leerPorcentaje(""), 0);
  assert.equal(ajusteDe(10000, { modo: "%", valor: leerPorcentaje("12,5") }), -1250);
});

import { estadoFilaStock, planillaProductos, leerNumeroInterno, cobroRapido, buscarPorPalabras } from "./mostrador.js";

test("estadoFilaStock: cocina, negativo, sin, poco y normal", () => {
  assert.equal(estadoFilaStock({ stock: null }), "cocina");
  assert.equal(estadoFilaStock({ stock: -3 }), "negativo");
  assert.equal(estadoFilaStock({ stock: 0 }), "sin");
  assert.equal(estadoFilaStock({ stock: 3 }), "poco");
  assert.equal(estadoFilaStock({ stock: 5, aviso_stock: 5 }), "poco");
  assert.equal(estadoFilaStock({ stock: 10 }), "normal");
});

test("planillaProductos: busca por nombre o código y ordena con los vacíos al final", () => {
  const ps = [
    { id: "a", nombre: "Agua 500", codigo: "779001", precio: 1800, stock: 38 },
    { id: "b", nombre: "Papas fritas", precio: 10000, stock: null },
    { id: "c", nombre: "Grip", codigo: "12", precio: 5000, stock: -2 },
    { id: "d", nombre: "Remera", precio: 35000, stock: 4, producto_talles: [{ talle: "M", stock: 4, codigo: "REM-M", orden: 0 }] },
  ];
  assert.deepEqual(planillaProductos(ps).map((p) => p.id), ["a", "c", "b", "d"]);
  assert.deepEqual(planillaProductos(ps, { col: "stock" }).map((p) => p.id), ["c", "d", "a", "b"]);
  assert.deepEqual(planillaProductos(ps, { col: "stock", asc: false }).map((p) => p.id), ["a", "d", "c", "b"]);
  assert.deepEqual(planillaProductos(ps, { col: "codigo" }).map((p) => p.id), ["c", "a", "b", "d"]);
  assert.deepEqual(planillaProductos(ps, { buscar: "7790" }).map((p) => p.id), ["a"]);
  assert.deepEqual(planillaProductos(ps, { buscar: "rem-m" }).map((p) => p.id), ["d"]);
  assert.deepEqual(planillaProductos(ps, { col: "ganancia", costos: { a: 900, c: 4000 }, asc: false }).map((p) => p.id), ["a", "c", "b", "d"]);
});

test("número interno: se busca exacto (12 o #12), en la planilla y con Enter en el Mostrador", () => {
  const ps = [
    { id: "a", nombre: "Agua", numero: 1, codigo: "12" },
    { id: "b", nombre: "Gaseosa", numero: 12 },
    { id: "c", nombre: "Grip 120", numero: 3 },
  ];
  assert.equal(leerNumeroInterno("#12"), 12);
  assert.equal(leerNumeroInterno("agua"), null);
  assert.deepEqual(planillaProductos(ps, { buscar: "12" }).map((p) => p.id), ["a", "b", "c"]); // código 12, n.º 12 y "Grip 120"
  assert.deepEqual(planillaProductos(ps, { buscar: "3" }).map((p) => p.id), ["c"]); // n.º 3 exacto, no "contiene"
  assert.equal(buscarPorCodigo(ps, "12").p.id, "a"); // el código de barras gana
  assert.equal(buscarPorCodigo(ps, "#12").p.id, "b");
  assert.equal(buscarPorCodigo(ps, "3").p.id, "c");
  assert.deepEqual(planillaProductos(ps, { col: "numero", asc: false }).map((p) => p.id), ["b", "c", "a"]);
});

test("cobro rápido (F10): todo, vuelto, falta el resto, no pasar el total", () => {
  assert.deepEqual(cobroRapido(1500, "efectivo", null), { estado: "listo", pagos: [{ medio: "efectivo", monto: 1500 }], falta: 0, vuelto: null });
  assert.deepEqual(cobroRapido(1500, "efectivo", 2000), { estado: "listo", pagos: [{ medio: "efectivo", monto: 1500 }], falta: 0, vuelto: 500 });
  // Las ventas 69 y 70: pagaron $1.000 en efectivo de $1.500, faltan $500 en otro medio
  assert.deepEqual(cobroRapido(1500, "efectivo", 1000), { estado: "falta", pagos: [{ medio: "efectivo", monto: 1000 }], falta: 500, vuelto: null });
  assert.deepEqual(cobroRapido(1500, "transferencia", 750), { estado: "falta", pagos: [{ medio: "transferencia", monto: 750 }], falta: 750, vuelto: null });
  assert.equal(cobroRapido(1500, "mercado_pago", 2000).estado, "sobra");
  assert.equal(cobroRapido(1500, "debito", 0).estado, "invalido");
});

test("F2: búsqueda por palabras, con una letra mal y los que empiezan igual primero", () => {
  const ps = ["Cerveza Quilmes Litro", "Cerveza Quilmes Lata", "Cerveza Brahma Lata", "Agua sin gas", "Fernet Branca", "Quilmes 0% (sin alcohol)"].map((nombre, i) => ({ id: String(i), nombre }));
  const nombres = (t) => buscarPorPalabras(ps, t).map((p) => p.nombre);
  // "Quilmez" (con z) trae las Quilmes
  assert.deepEqual(nombres("Quilmez"), ["Cerveza Quilmes Lata", "Cerveza Quilmes Litro", "Quilmes 0% (sin alcohol)"]);
  // bien escrito, primero el que empieza con "quilmes"
  assert.deepEqual(nombres("quilmes"), ["Quilmes 0% (sin alcohol)", "Cerveza Quilmes Lata", "Cerveza Quilmes Litro"]);
  // "cerveza" trae las que empiezan así
  assert.deepEqual(nombres("cerveza"), ["Cerveza Brahma Lata", "Cerveza Quilmes Lata", "Cerveza Quilmes Litro"]);
  // varias palabras: tienen que estar todas
  assert.deepEqual(nombres("cerveza lata"), ["Cerveza Brahma Lata", "Cerveza Quilmes Lata"]);
  assert.deepEqual(nombres("lata quil"), ["Cerveza Quilmes Lata"]);
  // sin tildes ni mayúsculas, y "brama" (falta una letra) encuentra "Brahma"
  assert.deepEqual(nombres("BRAMA"), ["Cerveza Brahma Lata"]);
  // palabras cortas no se adivinan: "gs" no es "gas"
  assert.deepEqual(nombres("gs"), []);
  assert.deepEqual(nombres(""), []);
});
