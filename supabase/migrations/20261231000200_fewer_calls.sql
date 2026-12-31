-- For the free plan: the kiosk checks the class every 2 minutes instead of every 10 seconds, and a PC without
-- a class says every 5 minutes that it is on. The times after which a PC counts as offline follow that.
-- Older kiosks keep working. Apply after 20261231000100.
begin;

do $$
declare
    change record;
    source text;
begin
    for change in select * from (values
        ('public.kiosk_heartbeat(uuid,bigint,text)'::regprocedure, 'interval ''2 minutes''', 'interval ''5 minutes'''),
        ('public.kiosk_class_presence(uuid)'::regprocedure, 'interval ''45 seconds''', 'interval ''5 minutes'''),
        ('public.kiosk_class_computers(text)'::regprocedure, 'interval ''90 seconds''', 'interval ''7 minutes''')
    ) as list(fn, before, after) loop
        source := pg_get_functiondef(change.fn);
        if position(change.after in source) > 0 then continue; end if;
        if position(change.before in source) = 0 then raise exception 'Unexpected version of %', change.fn; end if;
        execute replace(source, change.before, change.after);
    end loop;
end;
$$;

notify pgrst, 'reload schema';
commit;
