-- ============================================================================
-- Phase 0 Completion Migration:
-- 1. Enforce legal garment status transitions via BEFORE UPDATE trigger
--    (cancelled is terminal; delivered can only reopen to stitching for alteration).
-- 2. Helper RPC for the daily 30-day account deletion purge job.
-- ============================================================================

create or replace function stitchcraft_v2.validate_garment_status_transition()
returns trigger
language plpgsql
as $$
declare
  v_allowed boolean := false;
begin
  if new.status = old.status then
    return new;
  end if;

  case old.status
    when 'pending' then
      v_allowed := new.status in ('stitching', 'ready', 'cancelled');
    when 'stitching' then
      v_allowed := new.status in ('pending', 'ready', 'delivered', 'cancelled');
    when 'ready' then
      v_allowed := new.status in ('stitching', 'delivered', 'cancelled');
    when 'delivered' then
      -- Only allow reopening a delivered garment to stitching for alterations.
      v_allowed := new.status in ('stitching');
    when 'cancelled' then
      v_allowed := false;
    else
      v_allowed := false;
  end case;

  if not v_allowed then
    raise exception 'INVALID_STATUS_TRANSITION: Cannot move garment from % to %', old.status, new.status;
  end if;

  if new.status = 'delivered' and new.delivered_at is null then
    new.delivered_at := now();
  end if;

  return new;
end;
$$;

drop trigger if exists garments_validate_status_transition on stitchcraft_v2.garments;
create trigger garments_validate_status_transition
before update of status on stitchcraft_v2.garments
for each row
execute function stitchcraft_v2.validate_garment_status_transition();

-- Helper RPC listing shops whose 30-day deletion grace period has expired.
create or replace function stitchcraft_v2.get_shops_ready_for_purge()
returns table (
  shop_id uuid,
  owner_id uuid,
  name text,
  deletion_requested_at timestamptz,
  purge_after_at timestamptz
)
language sql
security definer
set search_path = ''
as $$
  select s.id, s.owner_id, s.name, s.deletion_requested_at, s.purge_after_at
  from stitchcraft_v2.shops s
  where s.purge_after_at is not null
    and s.purge_after_at <= now()
  order by s.purge_after_at asc;
$$;

revoke all on function stitchcraft_v2.get_shops_ready_for_purge() from public, authenticated;
grant execute on function stitchcraft_v2.get_shops_ready_for_purge() to service_role;
