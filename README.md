# Tutories Bonavista

Aplicació independent en valencià. Les famílies reserven amb el codi de l’alumne i un motiu breu. El dia i l’hora es trien abans d’omplir el formulari.

## Desenvolupament

Amb Node 24 o posterior, executa `npm ci`, `npm test` i `npm run build`. Executa `npm run demo` per a provar l’agenda i el panell amb dades fictícies. La demostració només està disponible en el servidor local de desenvolupament.

## Configuració de Supabase

1. Crea un projecte independent en una regió europea. Executa la migració de `supabase/migrations` amb el SQL Editor o el CLI.
2. En Authentication, crea el compte docent; desactiva l’alta pública i establix una contrasenya segura que el mestre puga guardar al seu gestor de contrasenyes.
3. En el SQL Editor assigna l’UUID del docent: `update tutories.config set teacher='UUID' where singleton;`.
4. Configura els secrets de l’Edge Function: `TUTORIES_SECRET` (32 bytes aleatoris codificats en base64url), `WORKER_SECRET` (secret aleatori), `SITE_URL` (adreça final amb barra),  Supabase proporciona les seues claus de servidor. Desplega `tutories` amb verificació JWT de passarel·la desactivada; la funció verifica els permisos per operació.
5. Configura SMTP d’iCloud en Supabase Auth (smtp.mail.me.com, port 587) i els secrets de GitHub Actions `SMTP_EMAIL`, `SMTP_PASSWORD` i `WORKER_SECRET`. El flux Avisos de tutories envia correu amb SMTP, gestiona els reintents i la neteja cada cinc minuts. Per a iniciar l’enviament de seguida després de cada canvi, configura també `GITHUB_REPOSITORY` i `GITHUB_ACTIONS_TOKEN` en els secrets d’Edge Functions; assigna al token únicament permís Actions de lectura i escriptura en este repositori. El token de la instal·lació actual caduca l’1 de juliol de 2027. Cada confirmació porta una targeta iCalendar (.ics) que permet afegir la cita manualment. Executa’l manualment amb l’opció de prova. SMTP pot repetir un missatge si la connexió es perd després de l’acceptació i abans de marcar l’avís; el Message-ID és estable.
6. Acorda amb el centre el text informatiu definitiu i els proveïdors externs. La migració de privacitat configura 30 dies des de la finalització o anul·lació de la cita, elimina les dades de la reserva i els avisos associats, i neteja les respostes idempotents caducades. El treball Cron s’executa cada cinc minuts. Després de la validació, guarda el text aprovat en `privacy_notice` i la data d’aprovació en `policy_approved_at`. El panell docent permet obrir l’accés familiar quan la política està aprovada i s’ha generat l’enllaç.
7. Configura les variables públiques de GitHub Actions `VITE_SUPABASE_URL` i `VITE_SUPABASE_PUBLISHABLE_KEY` i tria GitHub Actions en Settings → Pages. Executa manualment el flux de desplegament.

No guardes secrets ni codis en el repositori o en variables públiques.

## Guia docent

Entra amb el correu autoritzat i la contrasenya. Obri els dijous i torns desitjats. En Configuració genera l’enllaç familiar i copia’l pel canal habitual. Consulta les cites i anul·la-les si cal, avisant la família. Activa i copia la subscripció d’Apple Calendar; afegix-la com a calendari subscrit d’iCloud. L’actualització pot tardar. En cas de pèrdua del comprovant, comprova la petició de la família i anul·la la cita des del panell.

## Verificació

Les proves locals de normalització del codi, motiu i dijous han passat. La prova transaccional `tests/acceptance.sql` ha passat en Supabase: permisos, conflicte de torn, reintent, numeració, anul·lació, revocació, avisos i hora UTC d’hivern i estiu. Les dades fictícies s’han revertit. El correu SMTP de prova ha sigut rebut. Les proves de l’adjunt iCalendar comproven el tipus MIME i la conversió horària. En la web publicada, una reserva fictícia amb codi mixt es va confirmar; el sistema va enviar l’avís de reserva al primer intent i el calendari iCalendar va retornar l’esdeveniment a les 14:00 locals. La subscripció s’ha comprovat en Calendari d’Apple amb l’hora local correcta. Una segona família ha vist el torn ocupat sense cap dada privada; l’anul·lació des de la web també ha funcionat. Una segona reserva fictícia ha iniciat GitHub Actions automàticament i ha enviat la notificació amb la targeta de calendari. Les dues cites fictícies s’han anul·lat, els 40 torns han quedat lliures i els quatre avisos figuren enviats al primer intent. Queda pendent la prova simultània amb dos dispositius i l’acord sobre el termini i el text informatiu de protecció de dades. L’accés de famílies queda tancat fins a l’acord.
