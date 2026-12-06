-- ============================================================================
--  RestoAdmin — multi-tenant para las tablas del bot (Fase 1)
--
--  Problema: draft_order y conversation_state tenían la clave primaria solo por
--  teléfono. Dos restaurantes que hablaran con el mismo cliente compartían
--  borrador y estado de conversación: el bot de A veía lo que había escrito el
--  cliente en B.
--
--  Ahora la clave es (tenant_id, phone).
--
--  Cuándo se ejecuta:
--   - Automáticamente en una instalación nueva: docker-entrypoint-initdb.d
--     ejecuta los archivos de db/init en orden (01 y luego 02).
--   - A mano en una base existente:
--       docker exec -i restoadmin-db psql -U postgres -d restoadmin \
--         < db/init/02-bot-multi-tenant.sql
--
--  ⚠️ IMPORTANTE: `upsert_draft` cambia de firma. El workflow de n8n debe
--  actualizarse y PUBLICARSE en el mismo paso que este script. Si se aplica el
--  SQL y el workflow viejo sigue activo, el bot deja de guardar borradores.
--
--  El script es idempotente: se puede correr dos veces sin romper nada.
-- ============================================================================

-- Tenant histórico (ReiSushi). Literal porque este script corre fuera del
-- backend y debe coincidir con RestoAdmin.Infrastructure.Persistence.DefaultTenant.Id.
-- En una instalación nueva el "tenant default" sigue siendo este.

-- ── draft_order ─────────────────────────────────────────────────────────────
ALTER TABLE public.draft_order ADD COLUMN IF NOT EXISTS tenant_id uuid;

UPDATE public.draft_order
   SET tenant_id = '11111111-1111-1111-1111-111111111111'
 WHERE tenant_id IS NULL;

ALTER TABLE public.draft_order ALTER COLUMN tenant_id SET NOT NULL;

ALTER TABLE public.draft_order DROP CONSTRAINT IF EXISTS draft_order_pkey;
ALTER TABLE public.draft_order
    ADD CONSTRAINT draft_order_pkey PRIMARY KEY (tenant_id, phone);

-- ── conversation_state ──────────────────────────────────────────────────────
ALTER TABLE public.conversation_state ADD COLUMN IF NOT EXISTS tenant_id uuid;

UPDATE public.conversation_state
   SET tenant_id = '11111111-1111-1111-1111-111111111111'
 WHERE tenant_id IS NULL;

ALTER TABLE public.conversation_state ALTER COLUMN tenant_id SET NOT NULL;

ALTER TABLE public.conversation_state DROP CONSTRAINT IF EXISTS conversation_state_pkey;
ALTER TABLE public.conversation_state
    ADD CONSTRAINT conversation_state_pkey PRIMARY KEY (tenant_id, phone);

-- ── upsert_draft con tenant ─────────────────────────────────────────────────
-- Se elimina la versión anterior (9 parámetros). Si se dejaran las dos, una
-- llamada antigua caería en la nueva por defecto y guardaría en el tenant
-- equivocado: mejor que falle a que adivine.
DROP FUNCTION IF EXISTS public.upsert_draft(
    text, text, text, text, text, text, text, jsonb, text
);

CREATE OR REPLACE FUNCTION public.upsert_draft(
    p_tenant_id            uuid,
    p_phone                text,
    p_customer_name        text  DEFAULT NULL::text,
    p_address_city         text  DEFAULT NULL::text,
    p_address_municipality text  DEFAULT NULL::text,
    p_address_street       text  DEFAULT NULL::text,
    p_address_additional   text  DEFAULT NULL::text,
    p_delivery_time        text  DEFAULT NULL::text,
    p_items_json           jsonb DEFAULT NULL::jsonb,
    p_order_id             text  DEFAULT NULL::text)
RETURNS void
LANGUAGE plpgsql
AS $function$
BEGIN
  INSERT INTO draft_order (
      tenant_id, phone, customer_name, address_city, address_municipality,
      address_street, address_additional, delivery_time, items_json, order_id)
  VALUES (
      p_tenant_id, p_phone, p_customer_name, p_address_city, p_address_municipality,
      p_address_street, p_address_additional, p_delivery_time, p_items_json, p_order_id)
  ON CONFLICT (tenant_id, phone) DO UPDATE SET
    customer_name        = COALESCE(p_customer_name, draft_order.customer_name),
    address_city         = COALESCE(p_address_city, draft_order.address_city),
    address_municipality = COALESCE(p_address_municipality, draft_order.address_municipality),
    address_street       = COALESCE(p_address_street, draft_order.address_street),
    address_additional   = COALESCE(p_address_additional, draft_order.address_additional),
    delivery_time        = COALESCE(p_delivery_time, draft_order.delivery_time),
    items_json           = COALESCE(p_items_json, draft_order.items_json),
    order_id             = COALESCE(p_order_id, draft_order.order_id),
    updated_at           = NOW();
END;
$function$;
