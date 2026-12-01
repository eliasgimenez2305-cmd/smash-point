/* Qué canchas muestra el recuadro de transmisiones de un día en la página del torneo.
   - Hoy: solo las canchas con un partido en curso (el organizador lo marcó "En cancha" y todavía no
     terminó) que además tienen link. Si no hay ninguna, no se muestra.
   - Días que vienen: no se muestra (no hay nada para ver).
   - Días que pasaron: las canchas con link, como grabaciones.
   links: { cancha: url } del día (solo los válidos); enCurso: { cancha: partido }.
   Devuelve { modo: "vivo" | "grabaciones", canchas } o null si no se muestra. */
export function canchasTransmision({ links = {}, enCurso = {}, fecha, hoy }) {
  const conLink = Object.keys(links).filter((c) => links[c]).map(Number);
  if (conLink.length === 0 || !fecha || !hoy || fecha > hoy) return null;
  const vivo = fecha === hoy;
  const canchas = (vivo ? conLink.filter((c) => enCurso[c]) : conLink).sort((a, b) => a - b);
  if (canchas.length === 0) return null;
  return { modo: vivo ? "vivo" : "grabaciones", canchas };
}
