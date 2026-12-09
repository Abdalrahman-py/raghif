-- Support works the needs-refund list (#106).
--
-- A paid hold that could not become a booking is flagged needs_refund
-- (20261209120000). Refunds are a manual wallet transfer, so support needs a
-- list of the ones still owed, with the buyer's wallet phone, and a way to
-- tick one off. Both functions are for the admin panel: an admin's own
-- session, checked by is_admin(). Clients still have no privilege on
-- payment_holds itself.

alter table public.payment_holds add column refunded_at timestamptz;

create function public.admin_list_needs_refund()
returns table (
  hold_id uuid, refund_reason text, amount numeric, store_id uuid, store_name text,
  payment_reference text, mobile text, hold_date date, paid_at timestamptz)
language plpgsql stable security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  return query
    select h.id, h.refund_reason, h.amount, h.store_id, s.name,
           h.payment_reference, h.mobile, h.hold_date, h.updated_at
      from public.payment_holds h
      join public.stores s on s.id = h.store_id
     where h.needs_refund and h.refunded_at is null
     order by h.updated_at;
end;
$$;

-- Marking twice keeps the first time.
create function public.admin_mark_refunded(p_hold uuid)
returns timestamptz
language plpgsql security definer
set search_path = ''
as $$
declare v_at timestamptz;
begin
  if not public.is_admin() then raise exception 'not authorized'; end if;
  update public.payment_holds
     set refunded_at = coalesce(refunded_at, now()), updated_at = now()
   where id = p_hold and needs_refund
  returning refunded_at into v_at;
  if v_at is null then raise exception 'not a needs-refund hold'; end if;
  return v_at;
end;
$$;

revoke execute on function public.admin_list_needs_refund() from public, anon, authenticated;
revoke execute on function public.admin_mark_refunded(uuid) from public, anon, authenticated;
grant execute on function public.admin_list_needs_refund() to authenticated, service_role;
grant execute on function public.admin_mark_refunded(uuid) to authenticated, service_role;
