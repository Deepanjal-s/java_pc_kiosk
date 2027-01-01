-- A student signs in on the kiosk like in LevelUp: class PIN or own password. The sign-in itself is done by
-- verify_student_class_pin, verify_student_password and set_student_password (backend migrations 008 and 009).
-- Here the kiosk exchanges the student's session token for a place in the open class.
-- For schools with the Ledger's public.students. Apply after 20261231000000. The old kiosk_join_class stays.
begin;

do $$
begin
    if to_regprocedure('student_sso_private.rpc_live_session(text)') is null
        or to_regprocedure('public.verify_student_password(text,text)') is null then
        raise exception 'Install the student sign-in first (backend migrations 001 to 004, 008 and 009).';
    end if;
end;
$$;

alter table kiosk_private.student_sessions
    add column if not exists ledger_student_id uuid references public.students(id);

-- p_class is only needed when several classes are open: without it the answer lists them.
create function public.kiosk_join_student(p_token text, p_class text default null)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
    device kiosk_private.kiosks%rowtype;
    student record;
    open_class record;
    classes jsonb;
    result uuid;
begin
    select * into device from kiosk_private.kiosks where user_id = kiosk_private.current_device() for update;
    if not found then raise exception 'Registered PC required' using errcode = '42501'; end if;

    -- Name and admission number come from the Ledger, never from the kiosk.
    select s.id, s.name, s.admission_number into student
    from student_sso_private.rpc_live_session(p_token) live
    join public.students s on s.school_id = live.school_id and s.id = live.student_id;
    if not found then return jsonb_build_object('error', 'Your sign-in ended. Please sign in again.'); end if;

    select jsonb_agg(jsonb_build_object('class_code', c.class_code, 'class_name', c.class_name, 'subject', c.subject)
        order by c.class_name) into classes
    from kiosk_private.class_sessions s join public.kiosk_classes c using (class_code)
    where s.ended_at is null and s.expires_at > statement_timestamp() and (p_class is null or c.class_code = p_class);
    if classes is null then
        return jsonb_build_object('error', 'No class is open now. Ask your teacher to start the class.');
    end if;
    if jsonb_array_length(classes) > 1 then return jsonb_build_object('classes', classes); end if;

    select s.id, s.class_code into open_class from kiosk_private.class_sessions s
    where s.class_code = classes->0->>'class_code' and s.ended_at is null and s.expires_at > statement_timestamp()
    for share;
    if not found then
        return jsonb_build_object('error', 'No class is open now. Ask your teacher to start the class.');
    end if;

    -- A registered PC can be used in every class. The other functions check this list.
    update kiosk_private.kiosks set class_codes = array_append(class_codes, open_class.class_code)
    where user_id = device.user_id and not open_class.class_code = any(class_codes);
    update kiosk_private.student_sessions set left_at = statement_timestamp()
    where device_id = device.user_id and left_at is null;
    insert into kiosk_private.student_sessions (session_id, device_id, student_name, roll_number, ledger_student_id)
    values (open_class.id, device.user_id, left(btrim(student.name), 120), left(btrim(student.admission_number), 80), student.id)
    returning id into result;
    return jsonb_build_object('student_session', result, 'class_code', open_class.class_code,
        'class_name', classes->0->>'class_name', 'name', left(btrim(student.name), 120),
        'admission_number', left(btrim(student.admission_number), 80));
end;
$$;

revoke all on function public.kiosk_join_student(text,text) from public, anon, authenticated;
grant execute on function public.kiosk_join_student(text,text) to anon, authenticated;

notify pgrst, 'reload schema';
commit;
