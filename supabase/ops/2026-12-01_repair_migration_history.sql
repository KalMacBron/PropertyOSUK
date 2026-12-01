-- One-off repair of the hosted migration history (supabase_migrations.schema_migrations).
-- NOT a migration: lives outside supabase/migrations so nothing runs it automatically.
--
-- Why: the hosted database's schema matches the repository (verified 01/12/2026 by
-- comparing every migration's SQL), but its history table does not:
--   * 15 migrations were recorded under the time they were applied, not their repo
--     filename version, so `supabase db push` would try to re-run them.
--   * 20261123100000_certificate_renewal_defaults was applied without a history row.
-- This script changes bookkeeping rows only. It runs no schema DDL against app tables.
--
-- Safety: it keeps a backup copy of the table, checks the starting state, and aborts
-- (rolling everything back) unless the final history equals the repository's 27 versions.
-- Run it as one transaction. To dry-run, replace the final COMMIT with ROLLBACK.

begin;

create table supabase_migrations.schema_migrations_backup_20261201 as
  select * from supabase_migrations.schema_migrations;

-- 1. Starting state must be exactly what was verified on 01/12/2026.
do $check$
begin
  if (select array_agg(version order by version) from supabase_migrations.schema_migrations)
     is distinct from array[
    '20260727213303',
    '20260727213338',
    '20260727213424',
    '20260727215333',
    '20260727215405',
    '20260728144500',
    '20260728145725',
    '20260728181250',
    '20260728183121',
    '20260728184933',
    '20260728212328',
    '20260728212714',
    '20260729092515',
    '20260809161932',
    '20260810120613',
    '20260810133157',
    '20260810143308',
    '20260810155032',
    '20260810175525',
    '20260810213057',
    '20260810220114',
    '20260811092216',
    '20260811125028',
    '20260811151159',
    '20260812105012',
    '20261126114708'
  ]::text[] then
    raise exception 'Hosted migration history is not in the verified starting state; aborting.';
  end if;
end
$check$;

-- 2. Renumber the 15 rows to their repository filename versions and names.
update supabase_migrations.schema_migrations as history
set version = fix.new_version,
    name = fix.new_name
from (values
    ('20260728145725', '20260728150000', 'property_compliance_register_security'),
    ('20260729092515', '20260729090500', 'property_expenses'),
    ('20260809161932', '20260807145912', 'tc000_today_completion'),
    ('20260810120613', '20260810111133', 'task_workflow_actions'),
    ('20260810133157', '20260810121201', 'task_editing'),
    ('20260810143308', '20260810140246', 'saas_foundation_organisation_context'),
    ('20260810155032', '20260810144253', 'user_administration'),
    ('20260810175525', '20260810174822', 'invitation_onboarding_completion'),
    ('20260810213057', '20260810204722', 'tenancy_workflow'),
    ('20260810220114', '20260810213637', 'tenancy_historical_editing'),
    ('20260811092216', '20260811072701', 'maintenance_alpha_workflow'),
    ('20260811125028', '20260811094629', 'contractor_directory_workflow'),
    ('20260811151159', '20260811131024', 'organisation_export_alpha'),
    ('20260812105012', '20260812100058', 'customer_signup_organisation_onboarding'),
    ('20261126114708', '20261126120000', 'advisor_security_performance_fixes')
) as fix(old_version, new_version, new_name)
where history.version = fix.old_version;

-- 3. Record the renewal-defaults migration, which is already applied. The statement text
--    is the repository file, verbatim; created_by copies the existing rows' value.
insert into supabase_migrations.schema_migrations (version, name, statements, created_by)
select '20261123100000', 'certificate_renewal_defaults',
       array[$repair$-- Certificate renewal defaults and per-record reminders.
--
-- * Each requirement type can carry a default validity period. The interface
--   uses it to suggest an expiry date from the issue date; the user can always
--   override the suggested date before saving.
-- * Each compliance record can override its requirement type's reminder lead
--   time. A null value keeps the type default.
-- * Adds the England private rented sector landlord database registration as a
--   tracked, annually renewed requirement.
-- * Sets a one month reminder for the certificate types. One month is 31
--   days so that it covers every calendar month and keeps the Alpha
--   acceptance case (a Gas Safety record expiring in 31 days is due soon).

begin;

alter table public.compliance_requirement_types
  add column default_validity_months integer
    check (default_validity_months is null or default_validity_months > 0);

alter table public.property_compliance_records
  add column reminder_days integer
    check (reminder_days is null or reminder_days between 0 and 365);

update public.compliance_requirement_types
set default_validity_months = case code
      when 'gas_safety' then 12
      when 'eicr' then 60
      when 'epc' then 120
    end,
    default_warning_days = 31
where organisation_id is null
  and code in ('gas_safety', 'eicr', 'epc');

update public.compliance_requirement_types
set description = 'Energy Performance Certificate, valid for 10 years. Once it '
  || 'has expired, a new certificate is needed before a new tenancy starts.'
where organisation_id is null
  and code = 'epc';

insert into public.compliance_requirement_types
  (organisation_id, code, name, description, default_warning_days,
   default_validity_months, is_system)
values
  (null, 'landlord_registration', 'Landlord Registration',
   'Private rented sector landlord database registration (England), phased in '
   || 'from 15/12/2026. Renewed every year; the published fee is £65 per '
   || 'property per year.',
   31, 12, true)
on conflict (organisation_id, code) do update
set name = excluded.name,
    description = excluded.description,
    default_warning_days = excluded.default_warning_days,
    default_validity_months = excluded.default_validity_months,
    is_system = true;

-- Recreate the derived views so the record-level reminder takes precedence.
-- today_actions is reproduced unchanged from 20260807145912.
drop view public.today_actions;
drop view public.property_compliance_status;

create view public.property_compliance_status
with (security_invoker = true)
as
select
  r.*,
  t.code as requirement_code,
  t.name as requirement_name,
  t.default_warning_days,
  coalesce(r.reminder_days, t.default_warning_days) as effective_warning_days,
  public.compliance_state_for(
    r.expiry_date,
    r.review_date,
    r.confirmed_at,
    r.state_override,
    coalesce(r.reminder_days, t.default_warning_days)
  ) as calculated_state,
  coalesce(r.expiry_date, r.review_date) as action_date
from public.property_compliance_records r
join public.compliance_requirement_types t on t.id = r.requirement_type_id;

create view public.today_actions
with (security_invoker = true)
as
select
  c.organisation_id,
  c.property_id,
  'compliance'::text as source_type,
  c.id as source_id,
  c.requirement_type_id,
  evidence.id as evidence_document_id,
  case c.calculated_state
    when 'expired' then 'urgent'::public.task_priority
    when 'missing' then 'high'::public.task_priority
    when 'due_soon' then
      case when c.action_date <= current_date + 14
        then 'high'::public.task_priority
        else 'medium'::public.task_priority
      end
    else 'medium'::public.task_priority
  end as priority,
  c.action_date as due_date,
  case
    when c.calculated_state = 'expired' then c.requirement_name || ' has expired'
    when c.calculated_state = 'missing' then c.requirement_name || ' evidence is missing'
    else 'Review ' || c.requirement_name
  end as title,
  c.calculated_state::text as reason
from public.property_compliance_status c
left join lateral (
  select document.id
  from public.documents document
  where document.organisation_id = c.organisation_id
    and document.compliance_record_id = c.id
    and document.scope = 'compliance'
  order by document.created_at desc, document.id
  limit 1
) evidence on true
where c.calculated_state in ('expired', 'missing', 'due_soon')
  and not exists (
    select 1
    from public.tasks completed
    where completed.organisation_id = c.organisation_id
      and completed.compliance_record_id = c.id
      and completed.source_type = 'today_compliance'
      and completed.source_id = c.id
      and completed.due_date is not distinct from c.action_date
      and completed.state = 'completed'
  )

union all

select
  task.organisation_id,
  task.property_id,
  'task'::text,
  task.id,
  null::uuid,
  null::uuid,
  task.priority,
  task.due_date,
  task.title,
  case when task.due_date < current_date then 'overdue' else 'open' end
from public.tasks task
where task.state in ('open', 'in_progress')
  and (task.due_date is null or task.due_date <= current_date + 45)

union all

select
  maintenance.organisation_id,
  maintenance.property_id,
  'maintenance'::text,
  maintenance.id,
  null::uuid,
  null::uuid,
  case when maintenance.priority = 'urgent'
    then 'urgent'::public.task_priority
    else 'high'::public.task_priority
  end,
  maintenance.target_date,
  maintenance.title,
  'open_' || maintenance.state::text
from public.maintenance_issues maintenance
where maintenance.priority in ('high', 'urgent')
  and maintenance.state not in ('resolved', 'cancelled')

union all

select
  tenancy.organisation_id,
  tenancy.property_id,
  'tenancy'::text,
  tenancy.id,
  null::uuid,
  null::uuid,
  case when tenancy.fixed_term_end_date <= current_date + 30
    then 'high'::public.task_priority
    else 'medium'::public.task_priority
  end,
  tenancy.fixed_term_end_date,
  'Review tenancy ending soon',
  'fixed_term_ending'
from public.tenancies tenancy
where tenancy.status = 'active'
  and tenancy.fixed_term_end_date between current_date and current_date + 60;

revoke all privileges on public.property_compliance_status from anon;
revoke all privileges on public.today_actions from anon;
grant select on public.property_compliance_status to authenticated;
grant select on public.today_actions to authenticated;

commit;
$repair$],
       (select created_by from supabase_migrations.schema_migrations limit 1);

-- 4. Final state must equal the repository exactly, or everything rolls back.
do $check$
begin
  if (select array_agg(version order by version) from supabase_migrations.schema_migrations)
     is distinct from array[
    '20260727213303',
    '20260727213338',
    '20260727213424',
    '20260727215333',
    '20260727215405',
    '20260728144500',
    '20260728150000',
    '20260728181250',
    '20260728183121',
    '20260728184933',
    '20260728212328',
    '20260728212714',
    '20260729090500',
    '20260807145912',
    '20260810111133',
    '20260810121201',
    '20260810140246',
    '20260810144253',
    '20260810174822',
    '20260810204722',
    '20260810213637',
    '20260811072701',
    '20260811094629',
    '20260811131024',
    '20260812100058',
    '20261123100000',
    '20261126120000'
  ]::text[] then
    raise exception 'Repaired history does not match the repository; rolling back.';
  end if;
end
$check$;

commit;
