-- ONEchat — Migración v1.44: corrección del anti-spam (v1.43)
-- Hallado en la batería en vivo del 2026-12-05 (17/19): la nota
-- «mod:spam» y la notificación sí se creaban, pero el silencio de
-- 1 minuto NUNCA quedaba aplicado y el usuario seguía escribiendo.
--
-- Causa raíz: el disparador freeze_member_sanctions (v1.11)
-- revierte role/muted_until/banned_at cuando auth.uid() = el
-- dueño de la fila. Dentro de antispam_burst (security definer),
-- auth.uid() sigue siendo el del llamador original: el propio
-- autor de la ráfaga. Es el único caso del sistema en que el
-- "actor" y el sancionado son la misma cuenta (la moderación
-- humana sanciona siempre a OTRO, por eso nunca chocó).
--
-- Corrección: el congelamiento solo aplica cuando la actualización
-- viene de la app (rol de sesión 'authenticated'). Las funciones
-- del servidor (security definer) ejecutan con current_user =
-- 'postgres' y quedan fuera del congelamiento, como ya lo estaban
-- el panel de control y el rol de servicio. La protección v1.11
-- contra la auto-promoción desde la app queda intacta.

create or replace function public.freeze_member_sanctions()
returns trigger language plpgsql as $$
begin
  if current_user = 'authenticated'
     and auth.uid() is not null and auth.uid() = old.uid then
    new.role := old.role;
    new.muted_until := old.muted_until;
    new.banned_at := old.banned_at;
    new.featured_until := old.featured_until;
  end if;
  return new;
end $$;
