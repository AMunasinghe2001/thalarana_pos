-- Run once in the Supabase SQL Editor for an existing installation.
-- The deployed checkout function accidentally rejected stock whenever the
-- remaining quantity was different from the ordered quantity. It must reject
-- only when the remaining quantity is less than the ordered quantity.
-- This replaces only that comparison in the existing function definitions;
-- it preserves their signatures, permissions and all other checkout logic.
begin;

do $$
declare
  v_signature text;
  v_function oid;
  v_definition text;
  v_broken text := 'v_item.stock_quantity <>';
  v_fixed text := 'v_item.stock_quantity <';
begin
  foreach v_signature in array array[
    'public.checkout_order(uuid,text,jsonb,text,numeric)',
    'public.checkout_order(text,jsonb,text,numeric)'
  ] loop
    v_function := to_regprocedure(v_signature);
    if v_function is null then
      if v_signature = 'public.checkout_order(uuid,text,jsonb,text,numeric)' then
        raise exception 'The current checkout_order RPC is missing. Apply offline_order_sync.sql first.';
      end if;
      continue;
    end if;

    v_definition := pg_get_functiondef(v_function);
    if position(v_broken in v_definition) > 0 then
      execute replace(v_definition, v_broken, v_fixed);
    elsif position('v_item.stock_quantity <' in v_definition) = 0 then
      raise exception 'Unexpected checkout_order body for %. Inspect the deployed function before changing it.', v_signature;
    end if;
  end loop;
end;
$$;

notify pgrst, 'reload schema';
commit;
