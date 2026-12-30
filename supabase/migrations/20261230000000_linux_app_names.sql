begin;

-- Linux programs have no .exe ending, for example gedit or soffice.bin. All names allowed before stay allowed.
alter table kiosk_private.app_rules drop constraint app_rules_process_name_check;
alter table kiosk_private.app_rules add constraint app_rules_process_name_check
    check (process_name ~ '^[a-z0-9]([a-z0-9_. -]{0,122}[a-z0-9])?$');

commit;
