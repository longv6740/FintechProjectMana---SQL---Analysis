-- =====================================================================
-- 01_audit.sql
-- Part 2A: can we trust this data?
--
-- Runs on the RAW layer (everything is TEXT), so numbers use ::numeric
-- and dates use to_date(nullif(col,''), 'DD/MM/YYYY').
-- Most checks are written to return ONLY the problems:
--   an empty result = no problem found.
-- =====================================================================


-- =====================================================================
-- 1. DEPARTMENTS
-- =====================================================================

-- 1.1 Are department IDs unique?            -> 7 / 7, OK
select count(*) as total_rows,
       count(distinct department_id) as unique_ids
from raw.departments;

-- 1.2 Is every department used by projects and employees?
--     Start FROM departments + LEFT JOIN, so an unused one would show 0
--     -> all 7 used
select d.department_id,
       d.department_name,
       count(distinct p.project_id)  as total_projects,
       count(distinct e.employee_id) as total_employees
from raw.departments d
left join raw.employees e on e.department_id = d.department_id
left join raw.projects  p on p.department_id = d.department_id
group by d.department_id, d.department_name
order by d.department_id;

-- 1.3 Does every head of department exist in employees?   -> empty, OK
select d.head_of_department
from raw.departments d
where d.head_of_department not in (select e.full_name from raw.employees e);


-- =====================================================================
-- 2. EMPLOYEES
-- =====================================================================

-- 2.1 Unique IDs, and nobody listed twice under two IDs   -> empty, OK
select employee_id, count(*) from raw.employees
group by employee_id having count(*) > 1;

select full_name, count(*) from raw.employees
group by full_name having count(*) > 1;

-- 2.2 Does each city belong to only one country?          -> empty, OK
select city, count(distinct country) as countries
from raw.employees
group by city
having count(distinct country) > 1;

-- 2.3 Do employees in the same city share coordinates?
--     Max spread ~0.037 deg (~4 km): no typos, but each employee has
--     their own point inside the city -> columns renamed in clean
select city,
       count(*) as employees,
       max(employee_country_latitude::numeric)  - min(employee_country_latitude::numeric)  as lat_spread,
       max(employee_country_longitude::numeric) - min(employee_country_longitude::numeric) as lon_spread
from raw.employees
group by city
order by lat_spread desc;

-- 2.4 Is the hourly rate realistic?          -> 25 to 99 EUR, avg 57.43
select min(hourly_rate_eur::numeric) as min_rate,
       max(hourly_rate_eur::numeric) as max_rate,
       round(avg(hourly_rate_eur::numeric), 2) as avg_rate,
       count(*) filter (where hourly_rate_eur::numeric <= 0) as rate_zero_or_less
from raw.employees;


-- =====================================================================
-- 3. PROJECTS
-- =====================================================================

-- 3.0 Exact status spellings (needed for every check below)
select status, count(*) from raw.projects group by status;

-- 3.1 Unique IDs, and products with several projects
--     -> 72 unique; every one of 24 products has exactly 3 projects
--        (different cities, departments, dates: not duplicates)
select count(*) as total_rows, count(distinct project_id) as unique_ids
from raw.projects;

select product_name, count(*) as projects
from raw.projects
group by product_name
having count(*) > 1;

select project_id, department_id, city, planned_start_date, planned_budget_eur, status
from raw.projects
where product_name = 'EuroWallet';

-- 3.2 Does any project end before it starts?               -> empty, OK
select project_id, planned_start_date, planned_end_date, actual_start_date, actual_end_date
from raw.projects
where to_date(nullif(planned_end_date,''),'DD/MM/YYYY') < to_date(nullif(planned_start_date,''),'DD/MM/YYYY')
   or to_date(nullif(actual_end_date,''), 'DD/MM/YYYY') < to_date(nullif(actual_start_date,''), 'DD/MM/YYYY');

-- 3.3 Is the actual end date filled only for Completed projects? -> yes
select status,
       count(*) as projects,
       count(nullif(actual_end_date,'')) as has_actual_end,
       count(*) filter (where nullif(actual_end_date,'') is null) as no_actual_end
from raw.projects
group by status;

-- 3.4 Does completion % agree with status?
--     (::numeric first: on TEXT, min/max compare alphabetically)
--     -> Completed 100, Not Started 0, others 21-92
select status,
       min(completion_pct::numeric) as min_pct,
       max(completion_pct::numeric) as max_pct
from raw.projects
group by status;

-- 3.5 Has any Not Started project started or spent money?   -> empty, OK
select project_id, actual_start_date, actual_budget_eur
from raw.projects
where status = 'Not Started'
  and (nullif(actual_start_date,'') is not null
       or actual_budget_eur::numeric > 0);

-- 3.6 Is project_country usable?        -> '#VALUE!' in all 72 rows
select project_country, count(*) from raw.projects group by project_country;


-- =====================================================================
-- 4. TASKS
-- =====================================================================

-- 4.0 Distinct values     -> only Not Started / In Progress / Completed:
--     'On Hold' and 'Review Required' (from the brief) do NOT exist
select task_status, count(*) from raw.tasks group by task_status;
select priority,    count(*) from raw.tasks group by priority;

-- 4.1 Are task IDs unique?                                  -> 624 / 624
select count(*) as total_rows, count(distinct task_id) as unique_ids
from raw.tasks;

-- 4.2 / 4.3 Do hours agree with status? Any missing hours?
--     -> Not Started = 0 actual hours, every Completed task has hours,
--        no missing values; max actual 265 h vs max planned 200 h
select task_status,
       count(*) as tasks,
       min(nullif(planned_hours,'')::numeric) as min_planned,
       max(nullif(planned_hours,'')::numeric) as max_planned,
       min(nullif(actual_hours,'')::numeric)  as min_actual,
       max(nullif(actual_hours,'')::numeric)  as max_actual,
       count(*) - count(nullif(planned_hours,'')) as missing_planned,
       count(*) - count(nullif(actual_hours,''))  as missing_actual
from raw.tasks
group by task_status;

-- 4.4 Tasks identical in every column except task_id
--     -> 34 groups, 69 rows, 35 extra copies, 2,562 extra actual hours
with dup as (
    select project_id, employee_id, task_name, planned_hours, actual_hours,
           task_status, priority, count(*) as copies
    from raw.tasks
    group by project_id, employee_id, task_name, planned_hours, actual_hours,
             task_status, priority
    having count(*) > 1
)
select count(*)        as dup_groups,
       sum(copies)     as rows_involved,
       sum(copies - 1) as extra_rows,
       sum((copies - 1) * actual_hours::numeric) as extra_actual_hours
from dup;

-- 4.5 Same test WITHOUT task_name: ~3/4 of all tasks sit in "twin"
--     groups (up to 10 copies) -> the dataset looks generated by copying
--     tasks and changing the name suffix
select project_id, employee_id, planned_hours, actual_hours,
       task_status, priority, count(*) as copies
from raw.tasks
group by project_id, employee_id, planned_hours, actual_hours, task_status, priority
having count(*) > 1
order by copies desc;


-- =====================================================================
-- 5. MILESTONES
-- =====================================================================

-- 5.0 Distinct values -> On Track / Delayed / Completed;
--     4 names x 72 projects
select status, count(*) from raw.milestones group by status;

select milestone_name, count(*) as n
from raw.milestones
group by milestone_name;

-- 5.1 Are milestone IDs unique?                             -> 288 / 288
select count(*) as total_rows, count(distinct milestone_id) as unique_ids
from raw.milestones;

-- 5.2 Does every project have the same 4 milestones, once each? -> empty
select project_id,
       count(milestone_id) as milestones,
       count(distinct milestone_name) as distinct_names
from raw.milestones
group by project_id
having count(milestone_id) <> 4
    or count(distinct milestone_name) <> 4;

-- 5.3 Only Completed milestones have an actual date?        -> yes (128)
select status,
       count(*) as milestones,
       count(nullif(planned_completion_date,'')) as has_planned_date,
       count(nullif(actual_completion_date,''))  as has_actual_date
from raw.milestones
group by status;


-- =====================================================================
-- 6. CROSS-TABLE
-- =====================================================================

-- 6.1 Orphan keys: every link points to a row that exists -> all 0
select 'tasks -> projects' as link, count(*) as orphans
from raw.tasks t left join raw.projects p on p.project_id = t.project_id
where p.project_id is null
union all
select 'tasks -> employees', count(*)
from raw.tasks t left join raw.employees e on e.employee_id = t.employee_id
where e.employee_id is null
union all
select 'milestones -> projects', count(*)
from raw.milestones m left join raw.projects p on p.project_id = m.project_id
where p.project_id is null
union all
select 'projects -> departments', count(*)
from raw.projects p left join raw.departments d on d.department_id = p.department_id
where d.department_id is null
union all
select 'employees -> departments', count(*)
from raw.employees e left join raw.departments d on d.department_id = e.department_id
where d.department_id is null
union all
select 'projects -> manager', count(*)
from raw.projects p left join raw.employees e on e.employee_id = p.project_manager_id
where e.employee_id is null;

-- 6.2 What roles do project managers have?
--     -> 20 Project Managers (66 projects), 3 Product Owners (6 projects)
select e.role,
       count(distinct p.project_manager_id) as managers,
       count(*) as projects
from raw.projects p
join raw.employees e on e.employee_id = p.project_manager_id
group by e.role;

--     Side finding for Part 6: projects per manager (E029 runs 13)
select p.project_manager_id, count(*) as projects
from raw.projects p
group by p.project_manager_id
order by projects desc;

-- 6.3 Do project status and task / milestone status agree?
--     -> 4 tasks 'In Progress' inside 'Not Started' projects
select p.status as project_status, t.task_status, count(*) as tasks
from raw.projects p
join raw.tasks t on t.project_id = p.project_id
group by p.status, t.task_status
order by p.status, t.task_status;

select p.status as project_status, m.status as milestone_status, count(*) as milestones
from raw.projects p
join raw.milestones m on m.project_id = p.project_id
group by p.status, m.status
order by p.status, m.status;

--     The 4 conflicting tasks: 27 hours logged on projects with EUR 0 spent
select t.task_id, t.project_id, t.planned_hours, t.actual_hours, p.actual_budget_eur
from raw.tasks t
join raw.projects p on p.project_id = t.project_id
where p.status = 'Not Started' and t.task_status = 'In Progress';

-- 6.4 Do task hours explain the money?
--     -> labor (hours x rate) = only 4-9% of actual spend:
--        money must be analysed at project level
with project_labor as (
    select p.project_id,
           p.status,
           p.actual_budget_eur::numeric as actual_budget,
           sum(t.actual_hours::numeric * e.hourly_rate_eur::numeric) as labor_cost
    from raw.projects p
    join raw.tasks t     on t.project_id  = p.project_id
    join raw.employees e on e.employee_id = t.employee_id
    group by p.project_id, p.status, p.actual_budget_eur
)
select status,
       count(*) as projects,
       round(avg(labor_cost / nullif(actual_budget, 0)), 2) as avg_labor_to_budget
from project_labor
group by status;


-- =====================================================================
-- 7. GENERAL
-- =====================================================================

-- 7.1 Category values -> clean: High 18 / Medium 34 / Low 20 projects,
--     Senior 38 / Mid 61 / Junior 21 employees
select risk_level, count(*) as projects from raw.projects group by risk_level;
select experience_level, count(*) as employees from raw.employees group by experience_level;

-- 7.3a "Today" = the latest actual date anywhere      -> 2025-10-24
--      (nullif matters: to_date('') silently returns year 1)
select max(d) as data_today
from (
    select to_date(nullif(actual_start_date,''),      'DD/MM/YYYY') as d from raw.projects
    union all
    select to_date(nullif(actual_end_date,''),        'DD/MM/YYYY')      from raw.projects
    union all
    select to_date(nullif(actual_completion_date,''), 'DD/MM/YYYY')      from raw.milestones
) all_dates;

-- 7.3b Milestones past due and not completed, by status
--      -> Delayed 40, but also 26 still labelled 'On Track':
--         lateness must be measured from dates, not the status label
select status, count(*) as past_due_not_completed
from raw.milestones
where to_date(planned_completion_date, 'DD/MM/YYYY') < date '2025-10-24'
  and nullif(actual_completion_date,'') is null
group by status;
