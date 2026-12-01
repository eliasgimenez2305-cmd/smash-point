/* Grupos de 4 parejas de los torneos clásicos (format "bracket4"): los dos primeros partidos
   (stage "r1") se sortean o los arma el armado automático, y después vienen el cruce de ganadores
   y el de perdedores. El organizador puede elegir a mano cuáles son esos dos primeros cruces. */

/* Las 3 formas de armar los dos primeros partidos con 4 parejas: [[a, b], [c, d]] */
export function crucesGrupo4(pairIds) {
  if (!Array.isArray(pairIds) || pairIds.length !== 4) return [];
  const [a, b, c, d] = pairIds;
  return [
    [[a, b], [c, d]],
    [[a, c], [b, d]],
    [[a, d], [b, c]],
  ];
}

const claveCruce = (x, y) => [x, y].sort().join("|");
const claveOpcion = (op) => op.map(([x, y]) => claveCruce(x, y)).sort().join("#");

/* ¿Los dos primeros partidos del grupo son esta opción? (sin importar el orden) */
export function esCruceActual(matches, opcion) {
  const r1 = (matches || []).filter((m) => m.stage === "r1");
  if (r1.length !== 2) return false;
  return claveOpcion(r1.map((m) => [m.pairA, m.pairB])) === claveOpcion(opcion);
}

/* ¿Se pueden cambiar los cruces? Solo mientras no haya nada cargado en el grupo */
export function puedeCambiarCruces(group, tieneResultado) {
  return group?.format === "bracket4" && (group.pairIds || []).length === 4 && (group.matches || []).length === 4
    && !group.matches.some((m) => tieneResultado(m) || m.walkover || m.retired);
}

/* Pone la opción elegida en los dos primeros partidos. Cada partido conserva su id, su número y su
   horario (si ya estaba programado); los cruces de ganadores y perdedores vuelven a "a definir". Si
   el primer partido ya tenía uno de los cruces elegidos, se queda con ese (para no cambiarle el
   horario a parejas que siguen jugando lo mismo). */
export function aplicarCruces(matches, opcion) {
  const r1 = matches.filter((m) => m.stage === "r1");
  if (r1.length !== 2 || opcion.length !== 2) return matches;
  let [p1, p2] = opcion;
  const actual1 = claveCruce(r1[0].pairA, r1[0].pairB);
  const actual2 = claveCruce(r1[1].pairA, r1[1].pairB);
  if (actual2 === claveCruce(...p1) || actual1 === claveCruce(...p2)) [p1, p2] = [p2, p1];
  const nuevos = new Map([[r1[0].id, p1], [r1[1].id, p2]]);
  return matches.map((m) => {
    if (nuevos.has(m.id)) {
      const [pairA, pairB] = nuevos.get(m.id);
      return { ...m, pairA, pairB, sets: [] };
    }
    if (m.stage === "ganadores" || m.stage === "perdedores") return { ...m, pairA: null, pairB: null, sets: [] };
    return m;
  });
}
