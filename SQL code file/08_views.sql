-- =====================================================================
-- 08_views.sql
-- Part 8: CEO - views for the Tableau dashboard
--
-- One row per project (v_projects) and one row per milestone
-- (v_milestones), with every measure already calculated, so Tableau only
-- filters and aggregates. Tableau Public cannot connect to PostgreSQL:
-- export both views to CSV (DBeaver: right-click view > Export Data > CSV)
-- into /tableau.
--
-- Re-runnable: CREATE OR REPLACE. Run after 02_cleaning.sql.
-- Measures (same definitions as Parts 3, 4 and 7):
--   cpi              = (completion % x planned budget) / actual spent
--   forecast_cost    = actual spent / completion %
--   forecast_overrun = forecast_cost - planned budget
--                      (for Completed projects this is the ACTUAL overrun:
--                       filter to In Progress + Delayed for the forecast KPI)
--   forecast_end     = Completed: actual end | running: pace-based forecast
--   past_deadline    = still running AND planned end < 2025-10-24
-- Not Started projects get NULL measures (no spend, completion 0%).
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. v_projects: 72 rows, one per project
-- ---------------------------------------------------------------------
create or replace view clean.v_projects as
with cpi_calc as (
    select
        p.project_id,
        p.actual_budget_eur / (p.completion_pct / 100)                        as forecast_cost,
        (p.completion_pct / 100 * p.planned_budget_eur) / p.actual_budget_eur  as cpi,
        p.actual_budget_eur / (p.completion_pct / 100) - p.planned_budget_eur  as forecast_overrun,
        p.planned_budget_eur - p.actual_budget_eur                             as money_still_to_spend
    from clean.projects p
    where p.status <> 'Not Started'
),
late_tag as (
    select
        p.project_id,
        case
            when p.status = 'Completed'   then p.actual_end_date
            when p.status = 'Not Started' then null
            else p.actual_start_date
                   + ((date '2025-10-24' - p.actual_start_date) / (p.completion_pct / 100))::int
        end as forecast_end,
        p.actual_start_date > p.planned_start_date as started_late,
        case
            when p.status = 'Not Started' then null
            when p.status = 'Completed'
                then p.actual_end_date > p.planned_end_date
            else p.actual_start_date
                   + ((date '2025-10-24' - p.actual_start_date) / (p.completion_pct / 100))::int
                 > p.planned_end_date
        end as ended_late,
        case
            when p.status = 'Not Started' then null
            when p.status = 'Completed'
                then p.actual_end_date - p.planned_end_date
            else p.actual_start_date
                   + ((date '2025-10-24' - p.actual_start_date) / (p.completion_pct / 100))::int
                 - p.planned_end_date
        end as days_late,
        case
            when p.status in ('In Progress', 'Delayed')
                then p.planned_end_date < date '2025-10-24'
            else false
        end as past_deadline
    from clean.projects p
)
select
    p.project_id,
    p.product_name,
    p.department_id,
    d.department_name,
    p.project_manager_id,
    p.city,
    p.country,
    p.latitude,
    p.longitude,
    p.status,
    p.risk_level,
    p.planned_start_date,
    p.planned_end_date,
    p.actual_start_date,
    p.actual_end_date,
    p.planned_budget_eur,
    p.actual_budget_eur,
    p.completion_pct,
    c.forecast_cost,
    c.cpi,
    c.forecast_overrun,
    c.money_still_to_spend,
    l.forecast_end,
    l.started_late,
    l.ended_late,
    l.days_late,
    l.past_deadline
from clean.projects p
left join cpi_calc c       on c.project_id    = p.project_id   -- keeps Not Started
join late_tag l            on l.project_id    = p.project_id
join clean.departments d   on d.department_id = p.department_id;


-- ---------------------------------------------------------------------
-- 2. v_milestones: 288 rows, one per milestone
--    Lateness is each MILESTONE's own (not the project's).
--    is_late is NULL when the milestone is not due yet (can't judge).
-- ---------------------------------------------------------------------
create or replace view clean.v_milestones as
select
    m.milestone_id,
    m.project_id,
    m.milestone_name,
    p.risk_level,
    d.department_name,
    row_number() over (partition by m.project_id
                       order by m.planned_completion_date)          as step,
    m.planned_completion_date,
    m.actual_completion_date,
    (m.actual_completion_date is not null
       or m.planned_completion_date < date '2025-10-24')            as is_due,
    case
        when not (m.actual_completion_date is not null
                  or m.planned_completion_date < date '2025-10-24') then null
        when m.actual_completion_date is not null
            then m.actual_completion_date > m.planned_completion_date
        else m.planned_completion_date < date '2025-10-24'
    end                                                             as is_late,
    m.actual_completion_date - m.planned_completion_date            as days_late
from clean.milestones m
join clean.projects p    on p.project_id    = m.project_id
join clean.departments d on d.department_id = p.department_id;


-- ---------------------------------------------------------------------
-- 3. Checks: every dashboard number comes straight from the views
-- ---------------------------------------------------------------------

-- 3a. v_projects -> 72 rows | 64 with CPI | 26 past deadline |
--     net forecast overrun EUR 3,100,002 | watch list EUR 8,517,000 (7)
select
    count(*)                                                    as projects,
    count(cpi)                                                  as started_projects,
    count(*) filter (where past_deadline)                       as past_deadline,
    round(sum(forecast_overrun)
          filter (where status in ('In Progress', 'Delayed')))  as net_forecast_overrun,
    sum(money_still_to_spend) filter (where risk_level = 'High'
                                        and completion_pct < 50
                                        and cpi < 1
                                        and status in ('In Progress', 'Delayed'))
                                                                as watch_list_unspent,
    count(*) filter (where risk_level = 'High'
                       and completion_pct < 50
                       and cpi < 1
                       and status in ('In Progress', 'Delayed'))
                                                                as watch_list_projects
from clean.v_projects;

-- 3b. Days late when late, by risk -> Low 126 | Medium 241 | High 530
select risk_level, round(avg(days_late), 1) as avg_days_late_when_late
from clean.v_projects
where ended_late
group by risk_level
order by case risk_level when 'Low' then 1 when 'Medium' then 2 when 'High' then 3 end;

-- 3c. v_milestones -> 288 rows | 194 due | 153 late;
--     late rate by step: 65% | 73% | 98% | 89%
select
    step,
    milestone_name,
    count(*) filter (where is_due)                                        as due,
    count(*) filter (where is_late)                                       as late,
    round(count(*) filter (where is_late) * 100.0
          / count(*) filter (where is_due), 1)                            as late_pct
from clean.v_milestones
group by step, milestone_name
order by step;
