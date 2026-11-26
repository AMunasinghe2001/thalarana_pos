-- Apply after offline_order_sync.sql, correct_issued_order.sql and the
-- development access policies. Run once in the Supabase SQL Editor.
begin;

alter table public.items
  add column if not exists party_surcharge numeric(10,2) not null default 0;
alter table public.items
  drop constraint if exists items_party_surcharge_nonnegative;
alter table public.items
  add constraint items_party_surcharge_nonnegative
  check (party_surcharge >= 0);

create or replace function public.set_item_party_surcharge(
  p_item_id uuid, p_amount numeric
) returns void language plpgsql security definer set search_path = public as $$
begin
  if p_item_id is null or p_amount is null or p_amount < 0
     or p_amount > 99999999.99 or p_amount <> round(p_amount, 2) then
    raise exception 'Invalid party surcharge';
  end if;
  update public.items set party_surcharge = p_amount where id = p_item_id;
  if not found then raise exception 'Menu item not found'; end if;
end $$;
revoke all on function public.set_item_party_surcharge(uuid,numeric) from public;
grant execute on function public.set_item_party_surcharge(uuid,numeric)
  to anon, authenticated;

-- Keep submitted unit_price as the normal menu price. The server adds the
-- configured surcharge only for party orders, including corrections.
do $$
declare
  v_signature text;
  v_definition text;
  v_old text;
  v_new text;
  v_pairs text[][];
  v_pair text[];
begin
  foreach v_signature in array array[
    'public.checkout_order(uuid,text,jsonb,text,numeric)',
    'public.correct_issued_order(uuid,jsonb,text,text,numeric)'
  ] loop
    if to_regprocedure(v_signature) is null then
      raise exception 'Required function % is missing', v_signature;
    end if;
    v_definition := pg_get_functiondef(to_regprocedure(v_signature));
    if v_signature like '%checkout_order%' then
      v_pairs := array[
        array['v_total := v_total + v_item.price * v_line.quantity + v_extra;',
          'v_total := v_total + (v_item.price + case when p_order_type = ''party'' then v_item.party_surcharge else 0 end) * v_line.quantity + v_extra;'],
        array['values (v_order_id, v_item.id, v_line.quantity, v_item.price,',
          'values (v_order_id, v_item.id, v_line.quantity, (v_item.price + case when p_order_type = ''party'' then v_item.party_surcharge else 0 end),'],
        array['v_line.quantity * v_item.price + v_extra, v_item.name, v_line.line_position, v_modifiers);',
          'v_line.quantity * (v_item.price + case when p_order_type = ''party'' then v_item.party_surcharge else 0 end) + v_extra, v_item.name, v_line.line_position, v_modifiers);'],
        array['if p_items is null or jsonb_typeof(p_items) <> ''array'' or jsonb_array_length(p_items) = 0 then raise exception ''Cart is empty''; end if;',
          'if p_items is null or jsonb_typeof(p_items) <> ''array'' or jsonb_array_length(p_items) = 0 then raise exception ''Cart is empty''; end if;
  if p_order_type = ''party'' and exists (
    select 1 from jsonb_to_recordset(p_items) as l(item_id uuid, party_surcharge numeric)
    join public.items i on i.id = l.item_id
    where l.party_surcharge is not null and l.party_surcharge <> i.party_surcharge
  ) then raise exception ''Party surcharge changed. Refresh the menu and bill''; end if;']
      ];
    else
      v_pairs := array[
        array['v_total := v_total + v_item.price * v_new;',
          'v_total := v_total + (v_item.price + case when p_order_type = ''party'' then v_item.party_surcharge else 0 end) * v_new;'],
        array['values (p_order_id,v_item.id,v_line.quantity,v_item.price,',
          'values (p_order_id,v_item.id,v_line.quantity,(v_item.price + case when p_order_type = ''party'' then v_item.party_surcharge else 0 end),'],
        array['v_line.quantity*v_item.price+v_extra,v_item.name,v_line.line_position,v_modifiers);',
          'v_line.quantity*(v_item.price + case when p_order_type = ''party'' then v_item.party_surcharge else 0 end)+v_extra,v_item.name,v_line.line_position,v_modifiers);'],
        array['if p_items is null or jsonb_typeof(p_items) <> ''array'' or jsonb_array_length(p_items) = 0 then raise exception ''Corrected bill cannot be empty''; end if;',
          'if p_items is null or jsonb_typeof(p_items) <> ''array'' or jsonb_array_length(p_items) = 0 then raise exception ''Corrected bill cannot be empty''; end if;
  if p_order_type = ''party'' and exists (
    select 1 from jsonb_to_recordset(p_items) as l(item_id uuid, party_surcharge numeric)
    join public.items i on i.id = l.item_id
    where l.party_surcharge is not null and l.party_surcharge <> i.party_surcharge
  ) then raise exception ''Party surcharge changed. Refresh the menu and bill''; end if;']
      ];
    end if;
    foreach v_pair slice 1 in array v_pairs loop
      v_old := v_pair[1];
      v_new := v_pair[2];
      if position(v_new in v_definition) > 0 then
        continue;
      elsif position(v_old in v_definition) > 0 then
        v_definition := replace(v_definition, v_old, v_new);
      else
        raise exception 'Unexpected function body for %. Expected pricing expression missing.', v_signature;
      end if;
    end loop;
    execute v_definition;
  end loop;

  v_signature := 'public.settle_unpaid_bill(uuid,text,bigint)';
  if to_regprocedure(v_signature) is null then
    raise exception 'Required function % is missing', v_signature;
  end if;
  v_definition := pg_get_functiondef(to_regprocedure(v_signature));
  v_old := 'delete from public.unpaid_bills where id = p_bill_id;';
  v_new := 'if (select total_amount from public.orders where client_order_id = p_bill_id) <> v_bill.total_amount then
    raise exception ''Saved bill total changed. Refresh and reissue the bill before payment'';
  end if;
  delete from public.unpaid_bills where id = p_bill_id;';
  if position(v_new in v_definition) > 0 then
    null;
  elsif position(v_old in v_definition) > 0 then
    execute replace(v_definition, v_old, v_new);
  else
    raise exception 'Unexpected function body for %', v_signature;
  end if;
end $$;

notify pgrst, 'reload schema';
commit;
