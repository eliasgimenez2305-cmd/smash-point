/* Reglas para que las imágenes que se suben pesen poco (las sirve Supabase Storage y en el plan gratis
   el tráfico de imágenes tiene tope: ver memoria egreso-supabase). Se usan en achicarImagen y
   uploadImageToSupabase (SmashPointApp.jsx). */

// Ancho máximo según la carpeta donde se guarda: lo más ancho que se llega a ver en pantalla
export const ANCHO_POR_CARPETA = {
  tournaments: 1600, // portada del torneo
  events: 1600,
  covers: 1600, // portada del organizador
  complejos: 1600,
  venues: 1600,
  ads: 1200, // publicidades
  coaches: 600,
  logos: 400,
};

// Hasta este peso, una imagen que ya tiene el ancho justo se sube como está
export const PESO_OK_POR_CARPETA = { logos: 60 * 1024, coaches: 120 * 1024 };
const PESO_OK = 250 * 1024;

export const CACHE_UN_ANIO = "max-age=31536000"; // cada imagen tiene un nombre único: nunca cambia

export function anchoMaximo(carpeta, maxAncho = null) {
  return maxAncho || ANCHO_POR_CARPETA[carpeta] || 1600;
}

export function pesoOk(carpeta) {
  return PESO_OK_POR_CARPETA[carpeta] || PESO_OK;
}

/* ¿Hay que volver a codificar la imagen? Si es más ancha que el máximo o pesa más de lo razonable */
export function hayQueAchicar({ ancho, bytes }, carpeta, maxAncho = null) {
  return ancho > anchoMaximo(carpeta, maxAncho) || bytes > pesoOk(carpeta);
}

/* Tamaño final manteniendo la proporción */
export function medidaFinal({ ancho, alto }, carpeta, maxAncho = null) {
  const escala = Math.min(1, anchoMaximo(carpeta, maxAncho) / ancho);
  return { ancho: Math.max(1, Math.round(ancho * escala)), alto: Math.max(1, Math.round(alto * escala)) };
}

const EXTENSION = { "image/webp": "webp", "image/jpeg": "jpg", "image/png": "png" };
export function nombreConTipo(nombre, tipo) {
  return String(nombre || "foto").replace(/\.[^.]+$/, "") + "." + (EXTENSION[tipo] || "jpg");
}
