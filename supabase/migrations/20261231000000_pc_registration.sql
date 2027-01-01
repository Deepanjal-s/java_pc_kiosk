-- A PC registers itself with its number, using only the project's publishable key.
-- It sends a PC id that survives a reinstall, and a random key it made itself. Only hashes are stored.
-- PCs with their own login keep working. Apply after 20261230000200.
begin;

-- A registered PC has no login account. The PCs that have one keep the same id as before.
alter table kiosk_private.kiosks
    drop constraint if exists kiosks_user_id_fkey,
    alter column user_id set default gen_random_uuid(),
    add column pc_id_hash text unique,
    add column key_hash text unique,
    add column kiosk_version text check (length(kiosk_version) <= 40),
    add column registered_at timestamptz,
    add column last_seen timestamptz,
    add column number_is_free boolean not null default false;

create function kiosk_private.sha256_hex(p_value text)
returns text language sql immutable set search_path = ''
as $$ select encode(sha256(convert_to(p_value, 'UTF8')), 'hex') $$;

-- The PC that is calling: by its login, or by the key in the header x-kiosk-key.
create function kiosk_private.current_device()
returns uuid language sql stable security definer set search_path = ''
as $$
    select coalesce(auth.uid(), (
        select user_id from kiosk_private.kiosks
        where key_hash = kiosk_private.sha256_hex(
            nullif(current_setting('request.headers', true), '')::json->>'x-kiosk-key')))
$$;

-- Registering again from the same computer updates its row. Nothing is taken over from another computer.
create function public.kiosk_register_pc(p_number text, p_pc_id text, p_key text, p_version text default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
    wanted text := upper(regexp_replace(btrim(coalesce(p_number, '')), '\s+', ' ', 'g'));
    id_hash text;
    own kiosk_private.kiosks%rowtype;
    taken kiosk_private.kiosks%rowtype;
begin
    if coalesce(p_pc_id, '') !~ '^[0-9a-f]{64}$' or coalesce(p_key, '') !~ '^[0-9a-f]{64}$' then
        raise exception 'Invalid PC id or key' using errcode = '22023';
    end if;
    if wanted ~ '^[0-9]+$' then wanted := coalesce(nullif(ltrim(wanted, '0'), ''), '0'); end if;
    if wanted !~ '^[A-Z0-9]([A-Z0-9 _-]{0,28}[A-Z0-9])?$' or wanted = '0' then
        return jsonb_build_object('error', 'Type the PC number, for example 2. Letters, digits, spaces and - are allowed.');
    end if;
    id_hash := kiosk_private.sha256_hex(p_pc_id);
    perform pg_advisory_xact_lock(hashtextextended('kiosk_register_pc', 0));

    select * into own from kiosk_private.kiosks where pc_id_hash = id_hash;
    if own.user_id is not null and own.pc_name <> wanted then
        return jsonb_build_object('error', format(
            'This computer is already PC %s. To change it, the teacher frees the number %s in the dashboard first.',
            own.pc_name, own.pc_name));
    end if;
    if own.user_id is null then
        select * into taken from kiosk_private.kiosks where upper(pc_name) = wanted;
        if taken.user_id is not null and not taken.number_is_free then
            return jsonb_build_object('error', format(
                'PC %s is already registered from another computer. Use another number, or let the teacher free this one in the dashboard.',
                wanted));
        end if;
        -- The publishable key is public, so the number of PCs is limited.
        if (select count(*) >= 200 or count(*) filter (where registered_at > statement_timestamp() - interval '1 hour') >= 100
            from kiosk_private.kiosks where pc_id_hash is not null) then
            return jsonb_build_object('error', 'Too many PCs are registered. Ask the teacher to free old numbers.');
        end if;
    end if;

    if coalesce(own.user_id, taken.user_id) is null then
        insert into kiosk_private.kiosks (pc_name, pc_id_hash, key_hash, kiosk_version, registered_at, last_seen)
        values (wanted, id_hash, kiosk_private.sha256_hex(p_key), left(p_version, 40), statement_timestamp(), statement_timestamp());
    else
        update kiosk_private.kiosks
        set pc_id_hash = id_hash, key_hash = kiosk_private.sha256_hex(p_key), kiosk_version = left(p_version, 40),
            registered_at = coalesce(case when own.user_id is not null then registered_at end, statement_timestamp()),
            last_seen = statement_timestamp(), number_is_free = false
        where user_id = coalesce(own.user_id, taken.user_id);
    end if;
    return jsonb_build_object('pc_name', wanted, 'again', own.user_id is not null);
end;
$$;

-- Every PC calls this twice a minute, also without a class. It also tells the PC its own number.
create function public.kiosk_pc_seen()
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare name text;
begin
    update kiosk_private.kiosks set last_seen = statement_timestamp()
    where user_id = kiosk_private.current_device() returning pc_name into name;
    return jsonb_build_object('registered', name is not null, 'pc_name', name);
end;
$$;

-- For "Registered computers" in the dashboard: all registered PCs, and PCs with a login for this class.
create function public.kiosk_class_computers(p_class text)
returns table (pc_name text, device_id uuid, online boolean, last_seen timestamptz, edge_baseline boolean, can_free boolean)
language plpgsql stable security definer set search_path = ''
as $$
begin
    if not exists (select 1 from public.kiosk_classes c where c.class_code = p_class and c.owner_id = auth.uid()) then
        raise exception 'Class owner required' using errcode = '42501';
    end if;
    return query
    select k.pc_name, k.user_id, coalesce(seen.at > statement_timestamp() - interval '90 seconds', false), seen.at,
        null::boolean, k.pc_id_hash is not null
    from kiosk_private.kiosks k
    cross join lateral (select greatest(k.last_seen, (select max(d.last_seen) from kiosk_private.student_sessions d
                                                     where d.device_id = k.user_id)) as at) seen
    where not k.number_is_free and (k.pc_id_hash is not null or p_class = any(k.class_codes))
    order by lpad(k.pc_name, 40, '0');
end;
$$;

-- For a replaced computer. The row and its logs stay, and the next computer with this number takes it over.
create function public.kiosk_free_pc(p_device uuid)
returns void language plpgsql security definer set search_path = ''
as $$
begin
    if not exists (select 1 from public.kiosk_classes where owner_id = auth.uid()) then
        raise exception 'Class owner required' using errcode = '42501';
    end if;
    update kiosk_private.kiosks set pc_id_hash = null, key_hash = null, number_is_free = true, last_seen = null
    where user_id = p_device and pc_id_hash is not null;
    if not found then raise exception 'Registered PC required' using errcode = '22023'; end if;
    update kiosk_private.student_sessions set left_at = statement_timestamp()
    where device_id = p_device and left_at is null;
end;
$$;

-- These functions knew a PC only by its login. Now they accept both. Nothing else in them changes.
do $$
declare
    wanted regprocedure[] := array[
        'public.kiosk_heartbeat(uuid,bigint,text)', 'public.kiosk_leave_class(uuid)',
        'public.kiosk_device_website_rules(uuid)', 'public.record_usage_log(jsonb)',
        'public.record_pc_activity(jsonb)', 'kiosk_private.validate_class_event(text,jsonb)']::regprocedure[];
    fn regprocedure;
    source text;
begin
    foreach fn in array wanted loop
        source := pg_get_functiondef(fn);
        if source not like '%auth.uid()%' then raise exception 'Unexpected version of %', fn; end if;
        execute replace(source, 'auth.uid()', 'kiosk_private.current_device()');
    end loop;
end;
$$;

revoke all on function kiosk_private.sha256_hex(text), kiosk_private.current_device(),
    public.kiosk_register_pc(text,text,text,text), public.kiosk_pc_seen(), public.kiosk_class_computers(text),
    public.kiosk_free_pc(uuid) from public, anon, authenticated;
grant execute on function public.kiosk_register_pc(text,text,text,text) to anon;
grant execute on function public.kiosk_pc_seen(), public.kiosk_heartbeat(uuid,bigint,text), public.kiosk_leave_class(uuid),
    public.kiosk_device_website_rules(uuid), public.record_kiosk_events(jsonb), public.record_usage_log(jsonb),
    public.record_pc_activity(jsonb) to anon, authenticated;
grant execute on function public.kiosk_class_computers(text), public.kiosk_free_pc(uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
