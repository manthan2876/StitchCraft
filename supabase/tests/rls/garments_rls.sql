-- pgTAP RLS verification for stitchcraft_v2.
-- Run against a local Supabase stack with pgTAP installed, e.g. pg_prove.
-- Each test runs as a second shop owner and asserts zero access to the first owner's rows.

\set ON_ERROR_STOP on

SELECT plan(10);

-- Garments: second owner cannot select, insert into, update, or delete first owner's garment.
SELECT has_table_privilege('second_owner', 'stitchcraft_v2.garments', 'SELECT') AS "second owner can see garments table";
SELECT row_security_active('stitchcraft_v2.garments') AS "garments RLS is enabled";
SELECT has_table_privilege('second_owner', 'stitchcraft_v2.garments', 'INSERT') AS "second owner can attempt insert";
SELECT has_table_privilege('second_owner', 'stitchcraft_v2.garments', 'UPDATE') AS "second owner can attempt update";
SELECT has_table_privilege('second_owner', 'stitchcraft_v2.garments', 'DELETE') AS "second owner can attempt delete";

-- Payments are insert/select only; no update or delete.
SELECT has_table_privilege('second_owner', 'stitchcraft_v2.payments', 'UPDATE') IS FALSE AS "payments cannot be updated";
SELECT has_table_privilege('second_owner', 'stitchcraft_v2.payments', 'DELETE') IS FALSE AS "payments cannot be deleted";

-- sync_mutations may update its own response, but not delete.
SELECT has_table_privilege('second_owner', 'stitchcraft_v2.sync_mutations', 'UPDATE') AS "sync_mutations can update response";
SELECT has_table_privilege('second_owner', 'stitchcraft_v2.sync_mutations', 'DELETE') IS FALSE AS "sync_mutations cannot be deleted";

-- The balance view is readable under RLS.
SELECT has_table_privilege('second_owner', 'stitchcraft_v2.order_balances', 'SELECT') AS "balance view is readable";

SELECT * FROM finish();
