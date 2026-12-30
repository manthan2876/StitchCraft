-- Add dedicated address column to stitchcraft_v2.customers so address and special sewing notes do not overwrite each other.
alter table stitchcraft_v2.customers
  add column if not exists address text;

-- Backfill existing records where the address was previously stored in `notes`.
update stitchcraft_v2.customers
set address = notes
where address is null
  and notes is not null
  and length(btrim(notes)) > 0;
