-- =====================================================================
-- 07_risk.sql
-- Part 7: Chief Risk Officer - "Every project gets a risk rating of Low,
--          Medium or High at the start. Does that rating actually mean
--          anything? If it doesn't predict trouble, I want to know."
--
-- "Trouble" is measured three ways, reusing earlier parts:
--   late       : ended_late (Part 4)
--   cost       : CPI (Part 3)
--   severity   : days late = actual end - planned end (Completed)
--                           = forecast finish - planned end (running)
-- Not Started projects get NULL outcomes explicitly (they also have
-- completion_pct = 0, which would otherwise divide by zero).
-- =====================================================================


-- ---------------------------------------------------------------------
-- Q1 + Q2. Group sizes and late rate (late / STARTED, not / total)
--     -> Low 20 (17 started) 65% | Medium 34 (29) 76% | High 18 (18) 78%
--        The rating barely separates "late or not".
-- ---------------------------------------------------------------------
with late_tag as (
    select
        p.project_id,
        case
            when p.status = 'Not Started' then null
            when p.status = 'Completed'
                then p.actual_end_date > p.planned_end_date
            else p.actual_start_date
                   + ((date '2025-10-24' - p.actual_start_date) / (p.completion_pct / 100))::int
                 > p.planned_end_date
        end as ended_late
    from clean.projects p
)
select
    p.risk_level,
    count(*)                                             as total_projects,
    count(*) filter (where p.status <> 'Not Started')    as started_projects,
    count(*) filter (where l.ended_late)                 as late_projects,
    round(count(*) filter (where l.ended_late) * 100.0
          / count(*) filter (where p.status <> 'Not Started'), 2) as late_pct
from clean.projects p
join late_tag l on l.project_id = p.project_id
group by p.risk_level
order by case p.risk_level when 'Low' then 1 when 'Medium' then 2 when 'High' then 3 end;


-- ---------------------------------------------------------------------
-- Q3 + Q4. Cost and severity (started projects only)
--     -> avg CPI:                  Low 0.97 | Medium 0.98 | High 0.93
--        CPI below 1:              Low 12/17 | Medium 17/29 | High 15/18
--        avg days late, when late: Low 126 | Medium 241 | High 530
--     The rating predicts HOW BADLY a project goes wrong, not WHETHER.
-- ---------------------------------------------------------------------
with outcomes as (
    select
        p.project_id,
        p.risk_level,
        (p.completion_pct / 100 * p.planned_budget_eur) / p.actual_budget_eur as cpi,
        case
            when p.status = 'Completed'
                then p.actual_end_date - p.planned_end_date
            else p.actual_start_date
                   + ((date '2025-10-24' - p.actual_start_date) / (p.completion_pct / 100))::int
                 - p.planned_end_date
        end as days_late
    from clean.projects p
    where p.status <> 'Not Started'
)
select
    risk_level,
    count(*)                                              as started_projects,
    round(avg(cpi), 2)                                    as avg_cpi,
    count(*) filter (where cpi < 1)                       as cpi_below_1,
    count(*) filter (where days_late > 0)                 as late_projects,
    round(avg(days_late) filter (where days_late > 0), 2) as avg_days_late_when_late
from outcomes
group by risk_level
order by case risk_level when 'Low' then 1 when 'Medium' then 2 when 'High' then 3 end;

--     Where do finished and stalled projects sit?
--     -> Completed: 8 Low, 2 Medium, 0 High | Delayed: 0 Low, 2 Medium, 8 High
select
    risk_level,
    count(*) filter (where status = 'Completed') as completed,
    count(*) filter (where status = 'Delayed')   as delayed
from clean.projects
group by risk_level
order by case risk_level when 'Low' then 1 when 'Medium' then 2 when 'High' then 3 end;


-- ---------------------------------------------------------------------
-- Q5. Is the rating just a size label? (all projects)
--     -> budget:   Low EUR 1.30M | Medium 1.54M | High 1.51M
--        duration: Low 210 days  | Medium 209   | High 194
--     High-risk projects are not bigger, and get the SHORTEST schedules.
-- ---------------------------------------------------------------------
select
    risk_level,
    count(*)                                                    as projects,
    round(avg(planned_budget_eur), 2)                           as avg_planned_budget,
    round(avg(planned_end_date - planned_start_date), 2)        as avg_planned_duration_days
from clean.projects
group by risk_level
order by case risk_level when 'Low' then 1 when 'Medium' then 2 when 'High' then 3 end;
