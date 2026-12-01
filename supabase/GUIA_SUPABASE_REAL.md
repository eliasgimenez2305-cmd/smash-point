# Guía: reservas de canchas en el Supabase REAL

Pasos para llevar al proyecto **real** ("Smash Point", `cfaapvyttzedackbmkpt`) todo lo que se probó en
`smash-point-prueba`: reservas, cuentas con mail y contraseña (jugadores, empleados y organizadores), colaboradores con permisos, buscador y
política de privacidad.

**Cuándo:** entre el **16 y el 22/10/2026**, cuando vuelvan los créditos de Netlify y antes de los
torneos del 23–25/10. Ideal: un día sin torneo en juego.

**Tiempo estimado:** unos 30–40 minutos (más lo que tarde verificar el dominio, si se usa uno).

---

## Antes de empezar

- [ ] Estar en el proyecto **real**: arriba a la izquierda tiene que decir **Smash Point**, no
      `smash-point-prueba`. Revisarlo **antes de cada Run**.
- [ ] Tener decidido el envío de mails (ver Paso 5): **dominio propio con Resend** o **Brevo con el Gmail**.
- [ ] No hace falta frenar el sitio: las migraciones son compatibles con la versión publicada hoy.
      Los organizadores pueden seguir usándolo mientras se hacen los pasos 1 a 4.
- [ ] **No correr en el real los scripts de `supabase/pruebas/`.** Usan las cuentas de prueba
      (`organizador-prueba`), que en el real no existen.

---

## Paso 1 — Reservas: canchas y agenda

SQL Editor → pegar todo [`migrations/20261014_reservas_canchas.sql`](migrations/20261014_reservas_canchas.sql) → **Run**.

- [ ] Tiene que decir **Success. No rows returned**.

## Paso 2 — Jugadores y cierre de permisos

Pegar todo [`migrations/20261015_reservas_jugadores.sql`](migrations/20261015_reservas_jugadores.sql) → **Run**.

- [ ] **Success**. Puede aparecer el aviso de "destructive operations" (borra y vuelve a crear la
      política de imágenes): confirmarlo.
- [ ] En la pestaña de mensajes puede aparecer `Se borra la política de storage: …` con el nombre de
      la política vieja de imágenes. Es lo esperado.

> **Importante:** este paso es el que hace que una cuenta de jugador **no** pueda crear torneos,
> eventos ni subir imágenes. Tiene que estar hecho **antes** del Paso 6 (abrir las altas de usuarios).

## Paso 3 — Colaboradores

Pegar todo [`migrations/20261016_reservas_colaboradores.sql`](migrations/20261016_reservas_colaboradores.sql) → **Run**.

- [ ] **Success**.

## Paso 4 — Permisos por colaborador

Pegar todo [`migrations/20261017_colaboradores_permisos.sql`](migrations/20261017_colaboradores_permisos.sql) → **Run**.

- [ ] **Success** (confirmar el aviso de "destructive operations" si aparece).

## Paso 4b — Cobros de inscripciones y cajas

Pegar todo [`migrations/20261018_cobros_inscripciones.sql`](migrations/20261018_cobros_inscripciones.sql) → **Run** → **Success**.
Después, todo [`migrations/20261019_caja.sql`](migrations/20261019_caja.sql) → **Run** → **Success**.
Y por último [`migrations/20261020_caja_plataforma.sql`](migrations/20261020_caja_plataforma.sql) (la caja de Smash Point, solo para el creador) → **Run** → **Success**.
Y [`migrations/20261021_consumos.sql`](migrations/20261021_consumos.sql) (consumos, cuentas y stock) → **Run** → **Success**.
Y [`migrations/20261022_cobrar_todo.sql`](migrations/20261022_cobrar_todo.sql) (cobrar inscripción y consumos juntos) → **Run** → **Success**.
Y [`migrations/20261023_modulos_complejo.sql`](migrations/20261023_modulos_complejo.sql) (qué módulos usa cada complejo: Torneos, Reservas, Cantina) → **Run** → **Success**.
Y [`migrations/20261024_mostrador.sql`](migrations/20261024_mostrador.sql) (ventas del mostrador, rubros y costos) → **Run** → **Success**.
Y [`migrations/20261025_cierre_caja.sql`](migrations/20261025_cierre_caja.sql) (caja del día: abrir y cerrar con arqueo) → **Run** → **Success**.
Y [`migrations/20261026_compras_gastos_fijos.sql`](migrations/20261026_compras_gastos_fijos.sql) (compras a proveedores y gastos fijos) → **Run** → **Success**.
Y [`migrations/20261027_turnos_fijos.sql`](migrations/20261027_turnos_fijos.sql) (turnos fijos agrupados) → **Run** → **Success**.
Y [`migrations/20261028_clases.sql`](migrations/20261028_clases.sql) (clases con profes, alumnos y cuotas) → **Run** → **Success**.
Y [`migrations/20261029_cargar_a_turno.sql`](migrations/20261029_cargar_a_turno.sql) (mostrador: cargar consumos al turno de una cancha; débito y transferencia en turnos y cuentas) → **Run** → **Success**.
Y [`migrations/20261030_talles_codigo_rubros.sql`](migrations/20261030_talles_codigo_rubros.sql) (talles con stock propio, código de barras y categorías del mostrador) → **Run** → **Success**.
Y [`migrations/20261031_fichas_complejos.sql`](migrations/20261031_fichas_complejos.sql) (ficha pública de cada complejo: portada, fotos, canchas y servicios) → **Run** → **Success**.
Y [`migrations/20261032_auditoria.sql`](migrations/20261032_auditoria.sql) (arreglos de la auditoría: débito en "cobrar todo", turnos cobrados protegidos, tope de pedidos, stock y compras) → **Run** → **Success**.
Y [`migrations/20261033_planes.sql`](migrations/20261033_planes.sql) (planes de la cuenta creador: precios editables, modo prueba/bonificado/pago y vencimientos; los organizadores y complejos que ya eran clientes quedan bonificados) → **Run** → **Success**.
Y [`migrations/20261034_planes_en_la_app.sql`](migrations/20261034_planes_en_la_app.sql) (la app respeta el plan: vencido o suspendido queda en solo lectura, tope de empleados, suspendidos fuera de la página pública) → **Run** → **Success**.
Y [`migrations/20261035_publicidades.sql`](migrations/20261035_publicidades.sql) (publicidades que se ocultan solas si su cliente vence y contador de clics) → **Run** → **Success**.
Y [`migrations/20261036_creditos.sql`](migrations/20261036_creditos.sql) (pago por torneo: organizadores "Por torneo" que usan un crédito al publicar cada torneo) → **Run** → **Success**.
Y [`migrations/20261037_funciones.sql`](migrations/20261037_funciones.sql) (funciones en prueba: Reservas, Cuentas y empleados, y Cantina/caja quedan **apagadas**; se prenden desde el panel del creador › Funciones) → **Run** → **Success**. **No** descomentar la última línea (`update public.funciones set activa = true`): esa es solo para PRUEBA.
Y [`migrations/20261038_perfiles_jugador.sql`](migrations/20261038_perfiles_jugador.sql) (perfiles de jugador con ID fijo y teléfono privado: el organizador anota con teléfono, el nombre se completa solo y el ranking del circuito suma por jugador) → **Run** → **Success**.
Y [`migrations/20261039_inscripcion_perfiles.sql`](migrations/20261039_inscripcion_perfiles.sql) (inscripción pública con los dos jugadores por separado, sus teléfonos y a quién contactar; al aceptarla cada jugador queda con su perfil. La inscripción vieja sigue andando, así que se puede correr antes de publicar la app) → **Run** → **Success**.
Y [`migrations/20261040_cuenta_por_telefono.sql`](migrations/20261040_cuenta_por_telefono.sql) (cuentas de jugador con teléfono: al crear la cuenta reclama su perfil). Para que se puedan crear cuentas hace falta además activar **Phone** en Authentication con el proveedor (Twilio, canal WhatsApp) → **Run** → **Success**.
Y [`migrations/20261041_telefonos_empleados.sql`](migrations/20261041_telefonos_empleados.sql) (empleados por teléfono, cambio de teléfono del jugador y corrección de teléfonos por el organizador) → **Run** → **Success**.
Y [`migrations/20261042_avisos.sql`](migrations/20261042_avisos.sql) (la campanita: avisos de pedidos de turno, confirmaciones, cancelaciones e inscripciones, y el recordatorio 2 h antes con una tarea programada de pg_cron cada 10 minutos) → **Run** → **Success**.
Y [`migrations/20261043_push.sql`](migrations/20261043_push.sql) (avisos al celular: los aparatos que activan "Recibir avisos en este celular" y el disparador que llama a la función `enviar-push`) → **Run** → **Success**. Sin los pasos de abajo no manda nada, pero tampoco molesta.

> **Avisos al celular (push), una sola vez en el real:**
> 1. Generar un par de claves VAPID **nuevo para el real** (no usar las de PRUEBA): `npx web-push generate-vapid-keys`.
> 2. **Edge Functions** › crear `enviar-push` con el código de `supabase/functions/enviar-push/index.ts` y, en Settings, apagar **Verify JWT**.
> 3. **Edge Functions › Secrets**: `VAPID_PUBLICA`, `VAPID_PRIVADA` y `PUSH_SECRETO` (una clave larga al azar).
> 4. **SQL Editor**: `select vault.create_secret('https://cfaapvyttzedackbmkpt.supabase.co/functions/v1/enviar-push', 'push_url');` y `select vault.create_secret('<el mismo PUSH_SECRETO>', 'push_secreto');`
> 5. **Netlify › Environment variables**: `VITE_VAPID_PUBLICA` con la clave pública, y volver a publicar. Sin esa variable la app no muestra el botón.

Y [`migrations/20261044_mail_avisos.sql`](migrations/20261044_mail_avisos.sql) (avisos por mail: el "mail para recibir avisos" aparte del de entrar, confirmado con un link, y el mail si un pedido o cancelación de turno queda 15 minutos sin leer; tarea programada 'smashpoint-mails' cada 5 minutos) → **Run** → **Success**. Sin los pasos de abajo la campanita dice que los mails "todavía no están disponibles".

> **Avisos por mail, una sola vez en el real (necesita dominio propio):**
> 1. En **Resend**: verificar el dominio (registros DNS que indica Resend) y crear una API key.
> 2. **Edge Functions** › crear `enviar-mail` con el código de `supabase/functions/enviar-mail/index.ts` y apagar **Verify JWT**.
> 3. **Edge Functions › Secrets**: `RESEND_API_KEY`, `MAIL_REMITENTE` (por ejemplo `Smash Point <avisos@smashpoint.com.ar>`) y `APP_URL` (la dirección pública de la app). Usa el mismo `PUSH_SECRETO` de los avisos al celular.
> 4. **SQL Editor**: `select vault.create_secret('https://cfaapvyttzedackbmkpt.supabase.co/functions/v1/enviar-mail', 'mail_url');`
> 5. Volver a publicar `admin-organizers` (muestra el mail de avisos de cada organizador en el panel del creador).
> 6. **Netlify › Environment variables**: `VITE_AVISOS_MAIL` = `1` y volver a publicar. Hasta entonces la app no muestra "Avisos por mail" en la campanita.

Y [`migrations/20261045_caja_libro.sql`](migrations/20261045_caja_libro.sql) (Caja nueva, etapa 1: un solo libro de movimientos con cuentas, categorías y socios; cada cobro, venta, compra o pago escribe el libro solo; pasa todo lo que ya existe y controla mes a mes que dé igual que la Caja de hoy, si no aborta sin cambiar nada) → **Run** → **Success**. Va junto con la pantalla nueva de la Caja (etapa 2); sola no cambia nada de lo que se ve.
Y [`migrations/20261046_caja_arqueo.sql`](migrations/20261046_caja_arqueo.sql) (Caja nueva, etapa 3: abrir y cerrar la caja del día contando billetes, la diferencia queda como ajuste, el efectivo contado pasa a la cuenta de guardado y la caja queda en $0, cobros con MP/transferencia para tildar, reabrir solo el dueño; con Cantina/caja prendida un empleado no cobra en efectivo sin su caja abierta) → **Run** → **Success**.
Y [`migrations/20261047_editar_turnos.sql`](migrations/20261047_editar_turnos.sql) (editar un turno ya cargado: día, hora, cancha, duración y datos; en turnos fijos, solo ese o ese y los que siguen; al jugador que lo pidió por la app le llega "Te cambiaron el turno") → **Run** → **Success**.
Y [`migrations/20261048_horarios_profes.sql`](migrations/20261048_horarios_profes.sql) (horario fijo de cada profe: días + desde-hasta + cancha; mantiene reservadas las próximas 8 semanas con una tarea programada 'smashpoint-horarios' todas las mañanas, sin pisar turnos, y avisa al dueño si una cancha estaba ocupada) → **Run** → **Success**.
Y [`migrations/20261049_cobrar_en_mostrador.sql`](migrations/20261049_cobrar_en_mostrador.sql) (cobrar desde el Mostrador un turno —cancha + consumos— o la inscripción de un jugador —y su cuenta—, con pago dividido) → **Run** → **Success**.
Y [`migrations/20261050_horarios_complejo.sql`](migrations/20261050_horarios_complejo.sql) (horario del complejo y horario de reservas online por día de la semana; canchas con horario propio; el pedido online valida con el horario online del día. Sin cargar, todo sigue como antes) → **Run** → **Success**.

Y [`migrations/20261051_devolver_venta.sql`](migrations/20261051_devolver_venta.sql) (devolver una venta del mostrador que ya quedó en un cierre de caja: el ingreso de ese día no se toca y la devolución se anota hoy, de la caja abierta, la Caja fuerte o la cuenta que se elija; categoría de gasto Devoluciones) → **Run** → **Success**.

Y [`migrations/20261054_dos_medios_y_bonificado.sql`](migrations/20261054_dos_medios_y_bonificado.sql) (cobrar un turno en dos medios —también desde el Mostrador— y el medio "Bonificado" en turnos, inscripciones, cuentas y cuotas de clases: queda pagado pero no entra a la caja ni al libro; la caja del día lo muestra aparte). **Correrla antes de publicar la app:** la app nueva pide columnas que agrega esta migración → **Run** → **Success**.

Y [`migrations/20261055_planes_publicos.sql`](migrations/20261055_planes_publicos.sql) (planes en las páginas públicas "Para organizadores" y "Para complejos": casillas "Mostrar en la web" y "Destacado" en cada plan, y la función que deja ver a cualquiera nombre, precio y qué incluye de esos planes). **Correrla antes de publicar la app:** sin ella el creador no puede guardar planes y las páginas muestran solo "Consultar" → **Run** → **Success**. Debe terminar con `PLANES_PUBLICOS_OK`.

> **Función para crear organizadores:** `supabase/functions/admin-organizers` no está en las migraciones. En el proyecto real ya existe; en cualquier proyecto nuevo (como el de PRUEBA) hay que crearla a mano en **Edge Functions** con ese código, o "Crear organizador" da "Failed to fetch".
> **Actualizarla en el real (21/10):** ahora también muestra y cambia el mail de entrada y la contraseña de cada organizador (botón "Mail y contraseña" en el panel del creador). En el real hay que abrir **Edge Functions › admin-organizers › Code**, pegar el código nuevo y **Deploy**; si no, ese botón da error (crear y borrar siguen andando igual).

### Verificación (solo lectura, no cambia nada)

```sql
select
  to_regclass('public.complejos') is not null as complejos,
  to_regclass('public.canchas') is not null as canchas,
  to_regclass('public.reservas') is not null as reservas,
  to_regclass('public.jugadores') is not null as jugadores,
  to_regclass('public.colaboradores') is not null as colaboradores,
  to_regclass('public.pagos_inscripcion') is not null as pagos,
  to_regclass('public.caja_movimientos') is not null as caja,
  to_regclass('public.plataforma_movimientos') is not null as caja_plataforma,
  to_regclass('public.cuenta_consumos') is not null as consumos,
  to_regclass('public.cuenta_jugadores') is not null as cobrar_todo,
  exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'complejos' and column_name = 'modulo_cantina') as modulos,
  to_regclass('public.ventas') is not null as mostrador,
  to_regclass('public.caja_turnos') is not null as caja_del_dia,
  to_regclass('public.compras') is not null as compras,
  to_regclass('public.profes_complejo') is not null as clases,
  (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in
    ('pedir_turno', 'disponibilidad_canchas', 'cancelar_mi_reserva', 'vencer_pedidos',
     'es_organizador', 'es_colaborador', 'colaborador_permiso', 'colaborador_de',
     'mis_complejos_colaborador', 'puede_subir_imagenes')) as funciones,
  (select string_agg(policyname, ', ') from pg_policies where schemaname = 'storage' and tablename = 'objects' and cmd = 'INSERT') as subir_imagenes;
```

- [ ] Las quince primeras columnas en `true`, **funciones = 10**.
- [ ] `subir_imagenes` dice **solo** `Solo organizadores suben imagenes`. Si aparece otra política,
      avisar antes de seguir.

### Control rápido del sitio publicado (todavía la versión vieja)

- [ ] Entrar al sitio publicado como organizador, abrir un torneo y cargar/borrar un resultado de
      prueba en un partido: tiene que guardarse como siempre.

---

## Paso 5 — Envío de mails (confirmar cuenta y contraseña nueva)

Sin esto, los que se crean una cuenta **no reciben el mail para confirmarla** (ni el de "Olvidé mi contraseña") (el servicio de Supabase solo manda
a los mails del equipo y unos pocos por hora).

**Opción A — Resend con dominio propio** (por ejemplo `smashpoint.com.ar`):
1. Resend → **Domains** → **Add domain** → cargar en el proveedor del dominio los registros que
   muestra Resend → esperar a que diga **Verified**.
2. Resend → **API Keys** → crear una clave con *Sending access* (copiarla con el botón).
3. Supabase real → **Authentication → Emails → SMTP Settings** → activar *Custom SMTP*:
   - Sender email: `reservas@` + el dominio (o el que elijas)
   - Sender name: `Smash Point`
   - Host: `smtp.resend.com` · Port: `465` · Username: `resend` · Password: la clave
   - **Save changes**

**Opción B — Brevo con el Gmail** (sin dominio):
1. Brevo → **Senders** → agregar y verificar `smashpoint.arg@gmail.com`.
2. Brevo → **SMTP & API → SMTP** → generar una *SMTP key*; anotar el *login*.
3. Supabase real → **SMTP Settings** → Custom SMTP:
   - Sender email: `smashpoint.arg@gmail.com` · Sender name: `Smash Point`
   - Host: `smtp-relay.brevo.com` · Port: `587` · Username: el *login* · Password: la SMTP key
   - **Save changes**
4. Si se usa Brevo, avisar para cambiar "Resend" por "Brevo" en la política de privacidad.

**Plantillas** (Authentication → Emails → Templates). Cada persona entra con su mail y contraseña;
el mail solo se usa para confirmar la cuenta la primera vez y para elegir una contraseña nueva.

**"Confirm sign up"** · asunto: `Confirmá tu cuenta de Smash Point`

```html
<h2>¡Bienvenido a Smash Point!</h2>
<p>Tocá el botón para confirmar tu cuenta. Después entrás siempre con tu mail y tu contraseña.</p>
<p><a href="{{ .ConfirmationURL }}" style="display:inline-block;padding:12px 20px;background:#9fe022;color:#14181f;font-weight:bold;text-decoration:none;border-radius:8px">Confirmar mi cuenta</a></p>
<p>Si no creaste una cuenta en Smash Point, ignorá este mail.</p>
```

**"Reset password"** · asunto: `Elegí tu contraseña de Smash Point`

```html
<h2>Elegí tu contraseña nueva</h2>
<p>Pediste cambiar la contraseña de tu cuenta de Smash Point (o crearte una, si antes entrabas con un código). Tocá el botón para elegirla:</p>
<p><a href="{{ .ConfirmationURL }}" style="display:inline-block;padding:12px 20px;background:#9fe022;color:#14181f;font-weight:bold;text-decoration:none;border-radius:8px">Elegir contraseña</a></p>
<p>Si no lo pediste, ignorá este mail: tu contraseña sigue igual.</p>
```

- [ ] Las dos plantillas guardadas (la de "Magic link or OTP" ya no se usa).
- [ ] Authentication → **URL Configuration**: en **Site URL**, la dirección del sitio publicado; en
      **Redirect URLs**, agregar esa misma dirección con `/**` al final (por ejemplo
      `https://smashpoint.netlify.app/**`). Sin esto, los links de los mails no vuelven al sitio.

## Paso 6 — Altas de usuarios (recién después del Paso 2)

Authentication → **Sign In / Providers**:

- [ ] **Allow new users to sign up**: **apagado mientras "Cuentas y empleados" esté apagada** en el panel del creador › Funciones. Se activa el mismo día que se prende esa función (desde ahí cualquiera se crea su cuenta con mail y contraseña). Los organizadores los sigue creando el creador, con esto apagado.
- [ ] **Confirm email**: activado.
- [ ] Authentication → **Rate Limits**: con SMTP propio el límite de mails sube a 30 por hora. Si se
      espera más movimiento (por ejemplo, el día que se anuncie), subirlo.

---

## Paso 7 — Publicar la app (lo hace Claude)

- Unir las ramas `reservas-etapa1` … `reservas-etapa4` en una sola, abrir el PR y publicar en Netlify
  **una sola vez** (los créditos vuelven el 16/10).
- Después del deploy: completar los resúmenes de la portada que habían quedado pendientes
  (backfill de `resumen` en `torneos`).

## Paso 8 — Configuración inicial en el sitio publicado

1. Entrar como **creador** → **Complejos** → editar el complejo → **Dueño** = su organizador →
   tildar **Sección Reservas habilitada** → Guardar.
2. Entrar como ese **organizador** → **Reservas → Canchas y precios**: cargar canchas, horarios y
   precios por duración (destildar "Recibe reservas online" en las de clases).
3. **Perfil → Colaboradores**: agregar a los empleados y tildar sus permisos.

## Paso 9 — Prueba final en el sitio publicado

- [ ] **Jugador** (ventana de incógnito): Complejos → buscador → tocar un horario → Crear cuenta →
      confirmar con el link del mail → ingresar → datos → **Pedir turno**.
- [ ] **Dueño**: el pedido aparece arriba de la agenda y "Reservas (1)" en la pestaña → **Confirmar** →
      "Avisarle por WhatsApp".
- [ ] **Jugador**: en "Mis reservas" figura **Confirmado**.
- [ ] **Empleado**: con el mail que cargó el dueño: Ingresar (o Crear cuenta) → Mi cuenta → Panel del
      complejo → ve solo lo que tiene permitido. Con la misma cuenta puede reservar en otro complejo.
- [ ] Un torneo: cargar un resultado y verlo en la página pública.
- [ ] Cancelar o rechazar los turnos de prueba para que no queden en la agenda.

---

## Si algo sale mal

- **El sitio nuevo falla:** en Netlify → **Deploys** → elegir el deploy anterior → **Publish deploy**.
  Vuelve la versión de antes al instante. Las migraciones pueden quedar: la versión vieja funciona con
  ellas.
- **No llegan los mails:** Supabase → **Logs → Auth** → buscar `/signup` o `/recover` con ERROR y abrir el detalle
  (por ejemplo, `535` = clave SMTP mal cargada; `550 … verify a domain` = falta verificar el dominio).
- **Un organizador no puede guardar:** revisar que su cuenta esté en la tabla `organizers` (las
  cuentas de jugadores no pueden crear torneos a propósito).

## Empleados con usuario (20261062, rama empleados-usuario)

1. SQL Editor: correr `supabase/migrations/20261062_empleados_usuario.sql` (antes del deploy de la app).
2. **Edge Functions** › crear `empleados` con el código de `supabase/functions/empleados/index.ts` (Verify JWT puede quedar prendido: la app manda el token del dueño). No necesita secretos nuevos.
3. Recién después, PR a main y deploy.
