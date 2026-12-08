-- =====================================================================
-- 04_delays.sql
-- Part 4: Head of PMO - "Our launches keep slipping, and we only find
--          out when it's too late. Where do delays come from?
--          Could we have seen them coming?"
--
-- Rules from the audit:
--   * lateness is measured from DATES, never from the status label
--     (26 'On Track' milestones were already past due)
--   * "today" = 2025-10-24, the latest actual date in the data
--   * only judge what COULD be late: a milestone is "due" when it is
--     completed or its planned date has passed
-- =====================================================================


-- ---------------------------------------------------------------------
-- Q1. Which milestone is late most often, and by how much?
--     Late = completed after the planned date, or past due and not done.
--     Fair denominator = due milestones only (not all 72).
--     -> Requirements 65% | MVP 73% | Regulatory 98% (43 of 44) | GA 89%
--        Days late: ~7 for the first two, ~13 for the last two
--     (The naive /72 version ranked General Availability as the most
--      reliable milestone: the opposite of the truth.)
-- ---------------------------------------------------------------------
with is_late_tag as (
    select
        milestone_name,
        planned_completion_date,
        actual_completion_date,
        case
            when actual_completion_date is not null
                then actual_completion_date > planned_completion_date
            else planned_completion_date < date '2025-10-24'
        end as is_late
    from clean.milestones
)
select
    milestone_name,
    count(*) filter (where actual_completion_date is not null
                        or planned_completion_date < date '2025-10-24') as due,
    count(*) filter (where is_late) as late,
    round(count(*) filter (where is_late) * 100.0
          / count(*) filter (where actual_completion_date is not null
                                or planned_completion_date < date '2025-10-24'), 2) as late_pct,
    round(avg(actual_completion_date - planned_completion_date)
          filter (where is_late and actual_completion_date is not null), 1)     as avg_days_late
from is_late_tag
group by milestone_name
order by late_pct desc;


-- ---------------------------------------------------------------------
-- Q2a. Do all projects follow the same milestone order (by planned date)?
--      -> yes: 4 rows x 72 projects
--         Requirements & Scoping -> MVP Ready -> Regulatory Approval
--         -> General Availability
-- ---------------------------------------------------------------------
with ordered as (
    select
        m.project_id,
        m.milestone_name,
        row_number() over (partition by m.project_id
                           order by m.planned_completion_date) as step
    from clean.milestones m
)
select milestone_name, step, count(*) as projects
from ordered
group by milestone_name, step
order by step, milestone_name;


-- ---------------------------------------------------------------------
-- Q2b. Does lateness pass from one milestone to the next?
--      lag() reads whether the PREVIOUS milestone of the same project
--      was late.
--      -> after an on-time step: 77% late (30 milestones)
--         after a late step:     88% late (102 milestones)
--      Some carry-over, but most steps are late even after an on-time one.
-- ---------------------------------------------------------------------
with flagged as (
    select
        m.project_id,
        m.milestone_name,
        m.planned_completion_date,
        case
            when m.actual_completion_date is not null
                then m.actual_completion_date > m.planned_completion_date
            else m.planned_completion_date < date '2025-10-24'
        end as is_late
    from clean.milestones m
    where m.actual_completion_date is not null
       or m.planned_completion_date < date '2025-10-24'           -- due only
),
with_prev as (
    select *,
           lag(is_late) over (partition by project_id
                              order by planned_completion_date) as prev_late
    from flagged
)
select
    prev_late,
    count(*)                                                       as milestones,
    count(*) filter (where is_late)                                as late,
    round(count(*) filter (where is_late) * 100.0 / count(*), 1)   as late_pct
from with_prev
where prev_late is not null                -- first step has no previous one
group by prev_late;


-- ---------------------------------------------------------------------
-- Q3. Schedule forecast: which running projects will miss their deadline?
--     forecast total days = days so far / completion %
--     forecast finish     = actual start + forecast total days
-- ---------------------------------------------------------------------

-- Q3a. Top 5 by forecast days late
--      -> P055 980 | P054 855 | P034 828 | P064 783 | P010 671
with forecast_date as (
    select
        project_id,
        status,
        completion_pct,
        planned_end_date,
        actual_start_date
          + ((date '2025-10-24' - actual_start_date) / (completion_pct / 100))::int as forecast_finish_date
    from clean.projects
    where status in ('In Progress', 'Delayed')
)
select
    project_id,
    status,
    completion_pct,
    planned_end_date,
    forecast_finish_date,
    forecast_finish_date - planned_end_date as days_late
from forecast_date
order by days_late desc
limit 5;

-- Q3b. Summary: already past deadline (fact) vs forecast late (prediction)
--      -> Delayed:     10 projects, 10 already late, 10 forecast late, ~582 days
--         In Progress: 44 projects, 16 already late, 30 forecast late, ~157 days
--      26 projects are past their deadline today; only 10 say "Delayed".
with forecast_date as (
    select
        project_id,
        status,
        planned_end_date,
        actual_start_date
          + ((date '2025-10-24' - actual_start_date) / (completion_pct / 100))::int as forecast_finish_date
    from clean.projects
    where status in ('In Progress', 'Delayed')
)
select
    status,
    count(*)                                                          as total_projects,
    count(*) filter (where planned_end_date < date '2025-10-24')      as already_late,
    count(*) filter (where forecast_finish_date > planned_end_date)   as forecast_late,
    round(avg(forecast_finish_date - planned_end_date), 2)            as avg_days_late
from forecast_date
group by status;


-- ---------------------------------------------------------------------
-- Q4. Could we have seen it coming? Test two EARLY signs.
--     Outcome "ended late":
--       Completed -> actual end > planned end (fact)
--       running   -> forecast finish > planned end (Q3 forecast)
-- ---------------------------------------------------------------------

-- Q4a. Does a late START predict a late project?
--      -> started on time: 10 of 13 late (77%)
--         started late:    37 of 51 late (73%)   => no difference
with late_tag as (
    select
        p.project_id,
        p.actual_start_date > p.planned_start_date as started_late,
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
    started_late,
    count(*)                                                          as projects,
    count(*) filter (where ended_late)                                as ended_late,
    round(count(*) filter (where ended_late) * 100.0 / count(*), 2)   as late_pct
from late_tag
group by started_late;

-- Q4b. Does a late FIRST MILESTONE predict a late project?
--      (only projects whose first milestone was due)
--      -> first milestone on time: 16 of 22 late (73%)
--         first milestone late:    31 of 40 late (78%)  => weak signal
with first_mt as (
    select
        m.project_id,
        case
            when m.actual_completion_date is not null
                then m.actual_completion_date > m.planned_completion_date
            else m.planned_completion_date < date '2025-10-24'
        end as first_late
    from clean.milestones m
    where m.milestone_name = 'Requirements & Scoping'
      and (m.actual_completion_date is not null
           or m.planned_completion_date < date '2025-10-24')
),
late_tag as (
    select
        p.project_id,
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
    mt.first_late,
    count(*)                                                             as projects,
    count(*) filter (where lt.ended_late)                                as ended_late,
    round(count(*) filter (where lt.ended_late) * 100.0 / count(*), 2)   as late_pct
from first_mt mt
join late_tag lt on lt.project_id = mt.project_id
group by mt.first_late;
