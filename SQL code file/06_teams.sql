-- =====================================================================
-- 06_teams.sql
-- Part 6: COO - "Some teams and locations seem overloaded while others
--          are quiet. Where should I rebalance people and projects?
--          And don't tell me a city is the worst if it only has one
--          project."
--
-- "Team" is read two ways: department, and project manager.
-- Outcomes reused from earlier parts:
--   ended_late = Completed: actual end > planned end
--                running:   forecast finish > planned end   (Part 4)
--   CPI        = (completion % x planned budget) / actual spent (Part 3)
-- Every group shows its size: small groups cannot be ranked.
-- =====================================================================


-- ---------------------------------------------------------------------
-- Q1. People load by department (the EMPLOYEE's department)
--     Start from employees + LEFT JOIN tasks, so people with no tasks
--     stay in the headcount; count(t.task_id), not count(*).
--     -> hours per employee: Compliance & Risk 569 | Finance 539 |
--        Customer Support 509 | Marketing 421 | Data & Analytics 381 |
--        Product Management 266 | Engineering 154
--        33 of 120 employees have no tasks (11 of them in Engineering)
-- ---------------------------------------------------------------------
select
    d.department_id,
    d.department_name,
    count(distinct e.employee_id)                                         as employees,
    count(distinct e.employee_id) filter (where t.task_id is null)        as employees_without_tasks,
    count(t.task_id)                                                      as tasks,
    round(count(t.task_id)::numeric / count(distinct e.employee_id), 2)   as tasks_per_employee,
    round(coalesce(sum(t.actual_hours), 0) / count(distinct e.employee_id), 2)
                                                                          as actual_hours_per_employee
from clean.employees e
join clean.departments d on d.department_id = e.department_id
left join clean.tasks t   on t.employee_id   = e.employee_id
group by d.department_id, d.department_name
order by actual_hours_per_employee desc;


-- ---------------------------------------------------------------------
-- Q2. How uneven is the manager load?
--     Level 1: one row per manager. Level 2: summarise those rows.
--     -> 23 managers, 1 to 13 projects each, average 3.13;
--        5 managers run 5+ projects (36 of 72 projects, half the portfolio)
-- ---------------------------------------------------------------------
with manager_load as (
    select project_manager_id, count(*) as projects
    from clean.projects
    group by project_manager_id
)
select
    count(*)                                  as managers,
    min(projects)                             as min_projects,
    max(projects)                             as max_projects,
    round(avg(projects), 2)                   as avg_projects,
    count(*) filter (where projects >= 5)     as managers_with_5_plus,
    sum(projects) filter (where projects >= 5) as projects_run_by_them
from manager_load;


-- ---------------------------------------------------------------------
-- Q3. Does a heavy manager load go with worse results?
--     The window count is computed over ALL projects first (a window runs
--     after WHERE, so filtering first would undercount the load).
--     -> 1-2 projects: 16 started, 94% late, CPI 0.95
--        3-5 projects: 21 started, 71% late, CPI 0.97
--        6+  projects: 27 started, 63% late, CPI 0.97
--     The busiest managers are late LEAST often (correlation only:
--     strong managers may simply be given more projects).
-- ---------------------------------------------------------------------
with load as (
    select
        project_id,
        count(*) over (partition by project_manager_id) as manager_load
    from clean.projects
),
outcomes as (
    select
        p.project_id,
        case
            when l.manager_load <= 2 then '1-2'
            when l.manager_load <= 5 then '3-5'
            else '6+'
        end as load_band,
        (p.completion_pct / 100 * p.planned_budget_eur) / p.actual_budget_eur as cpi,
        case
            when p.status = 'Completed'
                then p.actual_end_date > p.planned_end_date
            else p.actual_start_date
                   + ((date '2025-10-24' - p.actual_start_date) / (p.completion_pct / 100))::int
                 > p.planned_end_date
        end as ended_late
    from clean.projects p
    join load l on l.project_id = p.project_id
    where p.status <> 'Not Started'
)
select
    load_band,
    count(*)                                                          as started_projects,
    round(count(*) filter (where ended_late) * 100.0 / count(*), 2)   as late_pct,
    round(avg(cpi), 2)                                                as avg_cpi
from outcomes
group by load_band
order by load_band;


-- ---------------------------------------------------------------------
-- Q4. Department performance (the PROJECT's department)
--     -> every department is late on 60-88% of projects, CPI 0.94-0.99;
--        only 6-12 started projects each, so one project moves the rate
--        by 8-17 points: no department stands out
--     (An extra join on department_id multiplied the rows here: each
--      project was matched with every project of its department.)
-- ---------------------------------------------------------------------
with outcomes as (
    select
        p.project_id,
        p.department_id,
        (p.completion_pct / 100 * p.planned_budget_eur) / p.actual_budget_eur as cpi,
        case
            when p.status = 'Completed'
                then p.actual_end_date > p.planned_end_date
            else p.actual_start_date
                   + ((date '2025-10-24' - p.actual_start_date) / (p.completion_pct / 100))::int
                 > p.planned_end_date
        end as ended_late
    from clean.projects p
    where p.status <> 'Not Started'
)
select
    d.department_name,
    count(*)                                                          as started_projects,
    count(*) filter (where o.ended_late)                              as late_projects,
    round(count(*) filter (where o.ended_late) * 100.0 / count(*), 2) as late_pct,
    round(avg(o.cpi), 2)                                              as avg_cpi
from outcomes o
join clean.departments d on d.department_id = o.department_id
group by d.department_name
order by late_pct desc;


-- ---------------------------------------------------------------------
-- Q5. Locations: are the groups big enough to rank?
-- ---------------------------------------------------------------------

-- Q5a. Group sizes per city -> 30 cities with 1 started project,
--      14 with 2, 2 with 3: no city can be ranked
with city_size as (
    select city, count(*) as started_projects
    from clean.projects
    where status <> 'Not Started'
    group by city
)
select started_projects, count(*) as cities
from city_size
group by started_projects
order by started_projects;

-- Q5b. Countries with at least 5 started projects (only 4 of 17)
--      -> Spain 6/6 late (CPI 1.01) | Romania 5/5 (0.94) |
--         Belgium 6/8 (0.99) | Denmark 4/7 (0.96)
--      Spain vs Belgium = a difference of 2 projects
with outcomes as (
    select
        p.project_id,
        p.country,
        (p.completion_pct / 100 * p.planned_budget_eur) / p.actual_budget_eur as cpi,
        case
            when p.status = 'Completed'
                then p.actual_end_date > p.planned_end_date
            else p.actual_start_date
                   + ((date '2025-10-24' - p.actual_start_date) / (p.completion_pct / 100))::int
                 > p.planned_end_date
        end as ended_late
    from clean.projects p
    where p.status <> 'Not Started'
)
select
    country,
    count(*)                                                          as started_projects,
    count(*) filter (where ended_late)                                as late_projects,
    round(count(*) filter (where ended_late) * 100.0 / count(*), 2)   as late_pct,
    round(avg(cpi), 2)                                                as avg_cpi
from outcomes
group by country
having count(*) >= 5
order by late_pct desc;
