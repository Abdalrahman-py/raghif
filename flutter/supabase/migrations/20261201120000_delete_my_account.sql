-- Self-serve account deletion. Apple (App Review 5.1.1(v)) and Google Play
-- both require that a user can start deleting their account inside the app.
--
-- What goes: the auth user, and through the existing cascades the profile,
-- bookings, inbox, device tokens and scan events.
-- What stays: payment records. The privacy policy keeps them for the period
-- electronic-payment rules require, so they are detached (user and booking
-- set to null) instead of cascading away. Amount, date, bakery, method and
-- provider remain.
--
-- Refused, so support handles them: bakery owners and admins (a store and
-- its queue hang off the account), and anyone with a booking still to
-- collect today or later (it holds a bag and maybe a wallet payment to
-- refund).

alter table public.payments alter column purchase_id drop not null;
alter table public.payments alter column user_id drop not null;
alter table public.payments
  drop constraint payments_purchase_id_fkey,
  add constraint payments_purchase_id_fkey foreign key (purchase_id)
    references public.purchases(id) on delete set null,
  drop constraint payments_user_id_fkey,
  add constraint payments_user_id_fkey foreign key (user_id)
    references public.profiles(id) on delete set null;

create or replace function public.delete_my_account()
returns void
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  v_today date := (now() at time zone 'Asia/Hebron')::date;
begin
  if v_uid is null then
    raise exception 'authentication required' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.profiles where id = v_uid and role = 'owner')
     or exists (select 1 from public.stores where owner_id = v_uid)
     or exists (select 1 from public.admins where user_id = v_uid) then
    raise exception 'account managed by support' using errcode = 'P0001';
  end if;
  if exists (
    select 1 from public.purchases
    where user_id = v_uid and purchase_date >= v_today
      and status in ('waiting', 'notified')
  ) then
    raise exception 'active booking' using errcode = 'P0001';
  end if;

  delete from auth.users where id = v_uid;
  if not found then
    raise exception 'profile not found' using errcode = 'P0001';
  end if;
end;
$$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
