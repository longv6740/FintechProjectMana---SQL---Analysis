-- =====================================================================
-- 02_cleaning.sql
-- Part 2B: build the CLEAN layer from RAW
--
-- Re-runnable: the clean schema is dropped and rebuilt from raw every
-- time, so running this file twice gives exactly the same result.
-- Run the whole file at once (Option+X in DBeaver on a Mac).
--
-- Fixes applied (see 01_audit.sql for the evidence):
--   * real types: dates, numbers (dates parsed as DD/MM/YYYY, with
--     nullif so empty strings become NULL instead of year 1)
--   * coordinates renamed latitude / longitude (they are per location,
--     not per country)
--   * project country rebuilt from city ('#VALUE!' in all 72 rows)
--   * 35 exact duplicate tasks removed (lowest task_id kept)
--   * primary and foreign keys added
-- Known issues kept as they are (cannot be fixed from the data):
--   * 4 'In Progress' tasks inside 'Not Started' projects
--   * 26 past-due milestones still labelled 'On Track'
-- =====================================================================

drop schema if exists clean cascade;
create schema clean;


-- ---------------------------------------------------------------------
-- 1. Departments (no conversion needed)
-- ---------------------------------------------------------------------
create table clean.departments as
select
    d.department_id,
    d.department_name,
    d.head_of_department
from raw.departments d;


-- ---------------------------------------------------------------------
-- 2. Employees
-- ---------------------------------------------------------------------
create table clean.employees as
select
    employee_id,
    full_name,
    department_id,
    role,
    experience_level,
    country,
    city,
    employee_country_latitude::numeric  as latitude,
    employee_country_longitude::numeric as longitude,
    hourly_rate_eur::numeric            as hourly_rate_eur
from raw.employees;


-- ---------------------------------------------------------------------
-- 3. City -> country lookup
--    36 project cities are known from employees; 14 are added by hand.
--    Country names spelled exactly as in employees (e.g. 'Czechia').
-- ---------------------------------------------------------------------
create table clean.city_country as
select distinct city, country from clean.employees
union
select * from (values
    ('Paris',     'France'),
    ('Iași',      'Romania'),
    ('Prague',    'Czechia'),
    ('Berlin',    'Germany'),
    ('Salzburg',  'Austria'),
    ('Timișoara', 'Romania'),
    ('Aarhus',    'Denmark'),
    ('Miskolc',   'Hungary'),
    ('Bucharest', 'Romania'),
    ('Ghent',     'Belgium'),
    ('Esbjerg',   'Denmark'),
    ('Constanța', 'Romania'),
    ('Brussels',  'Belgium'),
    ('Malmö',     'Sweden')
) as manual(city, country);


-- ---------------------------------------------------------------------
-- 4. Projects (project_country dropped, rebuilt from city below)
-- ---------------------------------------------------------------------
create table clean.projects as
select
    project_id,
    product_name,
    department_id,
    project_manager_id,
    city,
    status,
    risk_level,
    project_country_latitude::numeric  as latitude,
    project_country_longitude::numeric as longitude,
    to_date(nullif(planned_start_date,''), 'DD/MM/YYYY') as planned_start_date,
    to_date(nullif(planned_end_date,''),   'DD/MM/YYYY') as planned_end_date,
    to_date(nullif(actual_start_date,''),  'DD/MM/YYYY') as actual_start_date,
    to_date(nullif(actual_end_date,''),    'DD/MM/YYYY') as actual_end_date,
    planned_budget_eur::numeric as planned_budget_eur,
    actual_budget_eur::numeric  as actual_budget_eur,
    completion_pct::numeric     as completion_pct
from raw.projects;

alter table clean.projects add column country text;

update clean.projects p
set country = cc.country
from clean.city_country cc
where cc.city = p.city;


-- ---------------------------------------------------------------------
-- 5. Tasks: remove exact duplicates
--    row_number() numbers identical rows 1, 2, 3...; ordering by task_id
--    means the copy with the LOWEST task_id is always the one kept.
--    624 -> 589 rows. Near-duplicates (different task_name) are kept.
-- ---------------------------------------------------------------------
create table clean.tasks as
with numbered as (
    select
        t.*,
        row_number() over (
            partition by t.project_id, t.employee_id, t.task_name,
                         t.planned_hours, t.actual_hours, t.task_status, t.priority
            order by t.task_id
        ) as copy_number
    from raw.tasks t
)
select
    task_id,
    project_id,
    employee_id,
    task_name,
    planned_hours::numeric as planned_hours,
    actual_hours::numeric  as actual_hours,
    task_status,
    priority
from numbered
where copy_number = 1;


-- ---------------------------------------------------------------------
-- 6. Milestones
-- ---------------------------------------------------------------------
create table clean.milestones as
select
    m.milestone_id,
    m.project_id,
    m.milestone_name,
    m.status,
    to_date(nullif(m.planned_completion_date,''), 'DD/MM/YYYY') as planned_completion_date,
    to_date(nullif(m.actual_completion_date,''),  'DD/MM/YYYY') as actual_completion_date
from raw.milestones m;


-- ---------------------------------------------------------------------
-- 7. Primary keys (first), then foreign keys
-- ---------------------------------------------------------------------
alter table clean.departments  add primary key (department_id);
alter table clean.employees    add primary key (employee_id);
alter table clean.city_country add primary key (city);
alter table clean.projects     add primary key (project_id);
alter table clean.tasks        add primary key (task_id);
alter table clean.milestones   add primary key (milestone_id);

alter table clean.employees  add foreign key (department_id)      references clean.departments  (department_id);
alter table clean.projects   add foreign key (department_id)      references clean.departments  (department_id);
alter table clean.projects   add foreign key (project_manager_id) references clean.employees    (employee_id);
alter table clean.projects   add foreign key (city)               references clean.city_country (city);
alter table clean.tasks      add foreign key (project_id)         references clean.projects     (project_id);
alter table clean.tasks      add foreign key (employee_id)        references clean.employees    (employee_id);
alter table clean.milestones add foreign key (project_id)         references clean.projects     (project_id);


-- ---------------------------------------------------------------------
-- 8. Checks
-- ---------------------------------------------------------------------

-- 8.1 Raw vs clean row counts -> all equal except tasks (624 -> 589)
select 'departments' as table_name,
       (select count(*) from raw.departments)   as raw_rows,
       (select count(*) from clean.departments) as clean_rows
union all
select 'employees',  (select count(*) from raw.employees),  (select count(*) from clean.employees)
union all
select 'projects',   (select count(*) from raw.projects),   (select count(*) from clean.projects)
union all
select 'tasks',      (select count(*) from raw.tasks),      (select count(*) from clean.tasks)
union all
select 'milestones', (select count(*) from raw.milestones), (select count(*) from clean.milestones);

-- 8.2 Every project has a country -> 0
select count(*) as projects_without_country
from clean.projects
where country is null;

-- 8.3 Dates converted properly (2024-2025, no year 1)
select min(planned_start_date) as first_start,
       max(actual_end_date)    as last_end
from clean.projects;

select status,
       count(*) as milestones,
       count(actual_completion_date) as has_actual_date,
       min(planned_completion_date)  as first_planned
from clean.milestones
group by status;
