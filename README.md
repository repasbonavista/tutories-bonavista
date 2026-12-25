# Tutories Bonavista

Aplicació independent en valencià. Les famílies reserven amb el codi de l’alumne i un motiu breu. El dia i l’hora es trien abans d’omplir el formulari.

## Desenvolupament

Amb Node 24 o posterior, executa `npm ci`, `npm test` i `npm run build`. Executa `npm run demo` per a provar l’agenda i el panell amb dades fictícies. La demostració només està disponible en el servidor local de desenvolupament.

## Configuració de Supabase

1. Crea un projecte independent en una regió europea. Executa la migració de `supabase/migrations` amb el SQL Editor o el CLI.
2. En Authentication, crea el compte docent; desactiva l’alta pública i configura el missatge OTP amb el marcador `{{ .Token }}`.
3. En el SQL Editor assigna l’UUID del docent: `update tutories.config set teacher='UUID' where singleton;`.
4. Configura els secrets de l’Edge Function: `TUTORIES_SECRET` (32 bytes aleatoris codificats en base64url), `WORKER_SECRET` (secret aleatori), `SITE_URL` (adreça final amb barra), `RESEND_API_KEY`, `MAIL_FROM`, `MAIL_TO`. Supabase proporciona les seues claus de servidor. Desplega `tutories` amb verificació JWT de passarel·la desactivada; la funció verifica els permisos per operació.
5. Programa una crida POST a `/functions/v1/tutories/maintenance` cada minut amb el secret de worker com a Bearer, guardat en Vault. Processa avisos, reintents i neteja.
6. Acorda amb el centre els terminis de conservació i el text informatiu. Assigna `retention_days` i només després de validar els permisos i l’accés posa `enabled=true` en la fila de configuració.
7. Configura les variables públiques de GitHub Actions `VITE_SUPABASE_URL` i `VITE_SUPABASE_PUBLISHABLE_KEY` i tria GitHub Actions en Settings → Pages. Executa manualment el flux de desplegament.

No guardes secrets ni codis en el repositori o en variables públiques.

## Guia docent

Entra amb el correu autoritzat i el codi OTP. Obri els dijous i torns desitjats. En Configuració genera l’enllaç familiar i copia’l pel canal habitual. Consulta les cites i anul·la-les si cal, avisant la família. Activa i copia la subscripció d’Apple Calendar; afegix-la com a calendari subscrit d’iCloud. L’actualització pot tardar. En cas de pèrdua del comprovant, comprova la petició de la família i anul·la la cita des del panell.

## Verificació

Les proves locals comproven la normalització del codi, els motius i els dijous. Les proves de concurrència, permisos, correu, subscripció Apple i dispositius mòbils reals estan pendents de l’entorn configurat. No habilites l’accés de famílies fins a completar-les.
