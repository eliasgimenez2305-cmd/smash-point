import { test } from "node:test";
import assert from "node:assert/strict";
import { anchoMaximo, pesoOk, hayQueAchicar, medidaFinal, nombreConTipo, CACHE_UN_ANIO } from "./imagenes.js";

test("ancho máximo por carpeta, o el que se pide", () => {
  assert.equal(anchoMaximo("tournaments"), 1600);
  assert.equal(anchoMaximo("ads"), 1200);
  assert.equal(anchoMaximo("logos"), 400);
  assert.equal(anchoMaximo("otra"), 1600);
  assert.equal(anchoMaximo("logos", 600), 600);
});

test("una portada de 4,6 MB del celular se achica; una chica y liviana, no", () => {
  assert.ok(hayQueAchicar({ ancho: 4000, bytes: 4.6 * 1024 * 1024 }, "tournaments"));
  assert.ok(hayQueAchicar({ ancho: 1200, bytes: 900 * 1024 }, "tournaments")); // ancho justo pero pesada
  assert.ok(!hayQueAchicar({ ancho: 1200, bytes: 180 * 1024 }, "tournaments"));
});

test("los logos tienen tope de peso más bajo", () => {
  assert.equal(pesoOk("logos"), 60 * 1024);
  assert.ok(hayQueAchicar({ ancho: 300, bytes: 200 * 1024 }, "logos"));
  assert.ok(!hayQueAchicar({ ancho: 300, bytes: 40 * 1024 }, "logos"));
});

test("medida final mantiene la proporción y no agranda", () => {
  assert.deepEqual(medidaFinal({ ancho: 4000, alto: 3000 }, "tournaments"), { ancho: 1600, alto: 1200 });
  assert.deepEqual(medidaFinal({ ancho: 800, alto: 600 }, "tournaments"), { ancho: 800, alto: 600 });
  assert.deepEqual(medidaFinal({ ancho: 1000, alto: 1000 }, "logos"), { ancho: 400, alto: 400 });
});

test("nombre con la extensión del tipo final", () => {
  assert.equal(nombreConTipo("IMG_2034.HEIC", "image/webp"), "IMG_2034.webp");
  assert.equal(nombreConTipo("logo.png", "image/png"), "logo.png");
  assert.equal(nombreConTipo("", "image/jpeg"), "foto.jpg");
});

test("caché de un año", () => {
  assert.equal(CACHE_UN_ANIO, "max-age=31536000");
});
