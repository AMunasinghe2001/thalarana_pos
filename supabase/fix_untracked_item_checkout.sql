-- Run in Supabase SQL Editor for an existing installation. This changes only
-- installed function bodies; it does not modify stock, orders, grants or RLS.
-- With stock-only UPDATE policies, SELECT ... FOR UPDATE hides untracked items
-- (stock_quantity IS NULL), even though ordinary menu SELECT can read them.
begin;
do $$
declare
  v_signature text;
  v_function oid;
  v_definition text;
  v_old text;
  v_new text;
begin
  foreach v_signature in array array[
    'public.checkout_order(uuid,text,jsonb,text,numeric)',
    'public.checkout_order(text,jsonb,text,numeric)',
    'public.correct_issued_order(uuid,jsonb,text,text,numeric)'
  ] loop
    v_function := to_regprocedure(v_signature);
    if v_function is null then
      if v_signature = 'public.checkout_order(uuid,text,jsonb,text,numeric)' then
        raise exception 'Current checkout_order RPC is missing. Apply offline_order_sync.sql first.';
      end if;
      continue;
    end if;
    v_definition := pg_get_functiondef(v_function);
    v_old := 'select * into v_item from public.items where id = v_line.item_id for update;';
    if position(v_old in v_definition) = 0 then
      v_old := 'select * into v_item from public.items where id=v_line.item_id for update;';
    end if;
    if position(v_old in v_definition) > 0 then
      v_new := 'select * into v_item from public.items where id = v_line.item_id;'
        || E'\n    if found and v_item.stock_quantity is not null then'
        || E'\n      select * into v_item from public.items where id = v_line.item_id for update;'
        || E'\n      if not found then raise exception ''Tracked item stock access denied''; end if;'
        || E'\n    end if;';
      -- The existing missing-item check following the SELECT stays in place.
      v_definition := replace(v_definition, v_old, v_new);
      -- pg_get_functiondef preserves original whitespace. Reject unfamiliar
      -- bodies instead of silently leaving an unsafe or partially edited RPC.
      if position('Tracked item stock access denied' in v_definition) = 0 then
        raise exception 'Unexpected function body for %. Inspect SQL before retrying.', v_signature;
      end if;
    elsif position('Tracked item stock access denied' in v_definition) = 0 then
      raise exception 'Unexpected function body for %. Inspect SQL before retrying.', v_signature;
    end if;
    -- Also fix the earlier stock comparison if that migration was not applied.
    v_definition := replace(v_definition, 'v_item.stock_quantity <>', 'v_item.stock_quantity <');
    execute v_definition;
  end loop;
end;
$$;
notify pgrst, 'reload schema';
commit;
