-- ============================================================================
--  RestoAdmin — database objects used by the n8n bot (NOT managed by EF Core)
--
--  Runs automatically the first time the PostgreSQL container starts with an
--  empty volume (docker-entrypoint-initdb.d). The backend tables (Users,
--  Customers, Products, Orders, ...) are created later by the EF Core
--  migrations that the backend applies on startup.
-- ============================================================================

-- Schema used by Evolution API (it manages its own tables inside it)
CREATE SCHEMA IF NOT EXISTS evolution;

-- ---------------------------------------------------------------------------
-- draft_order: one in-progress order draft per customer phone number.
-- The backend never sees drafts: only the confirmed, complete order is sent
-- to POST /api/orders by the "Confirm Order" workflow.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.draft_order
(
    phone                text NOT NULL,
    customer_name        text,
    address_city         text DEFAULT 'La Habana'::text,
    address_municipality text DEFAULT 'Desconocido'::text,
    address_street       text,
    address_additional   text,
    delivery_time        text,
    items_json           jsonb DEFAULT '[]'::jsonb,
    order_id             text,
    updated_at           timestamp with time zone DEFAULT now(),
    CONSTRAINT draft_order_pkey PRIMARY KEY (phone)
);

-- ---------------------------------------------------------------------------
-- conversation_state: per-phone state kept by the bot between messages.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.conversation_state
(
    phone      text NOT NULL,
    state_data jsonb NOT NULL DEFAULT '{}'::jsonb,
    updated_at timestamp with time zone DEFAULT now(),
    CONSTRAINT conversation_state_pkey PRIMARY KEY (phone)
);

-- ---------------------------------------------------------------------------
-- n8n_chat_histories: chat memory of the n8n "Postgres Chat Memory" node.
-- (The node creates it by itself if missing; defined here so a fresh
--  install is complete from the first start.)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.n8n_chat_histories
(
    id         serial PRIMARY KEY,
    session_id varchar(255) NOT NULL,
    message    jsonb NOT NULL
);

-- ---------------------------------------------------------------------------
-- upsert_draft: called by the n8n "upsert_draft" tool.
-- Creates the draft or updates only the fields that are not NULL.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.upsert_draft(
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
  INSERT INTO draft_order (phone, customer_name, address_city, address_municipality, address_street, address_additional, delivery_time, items_json, order_id)
  VALUES (p_phone, p_customer_name, p_address_city, p_address_municipality, p_address_street, p_address_additional, p_delivery_time, p_items_json, p_order_id)
  ON CONFLICT (phone) DO UPDATE SET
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
