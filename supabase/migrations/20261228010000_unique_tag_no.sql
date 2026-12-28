-- Ensure every garment/order in a shop gets a unique, sequential tag_no (1, 2, 3...)
-- instead of recycling tags from delivered or cancelled orders.
create or replace function stitchcraft_v2.next_free_tag_no(p_shop_id uuid, p_exclude int[] default '{}')
returns int
language sql
volatile
as $$
  with used as (
    select tag_no
    from stitchcraft_v2.garments
    where shop_id = p_shop_id
      and deleted_at is null
    union
    select unnest(coalesce(p_exclude, '{}'))
  )
  select coalesce(max(tag_no), 0) + 1
  from used;
$$;

-- Reassign any existing duplicate tag_no values within each shop, keeping the oldest garment's tag.
with ranked as (
  select
    id,
    shop_id,
    tag_no,
    row_number() over (partition by shop_id, tag_no order by created_at asc, id asc) as dup_rank,
    max(tag_no) over (partition by shop_id) as max_tag
  from stitchcraft_v2.garments
  where deleted_at is null
),
dupes as (
  select
    id,
    max_tag + row_number() over (partition by shop_id order by id asc) as new_tag_no
  from ranked
  where dup_rank > 1
)
update stitchcraft_v2.garments g
set tag_no = d.new_tag_no
from dupes d
where g.id = d.id;
