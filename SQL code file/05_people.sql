-- =====================================================================
-- 05_people.sql
-- Part 5: VP Engineering - "I have budget for new hires. Should I hire
--          seniors or juniors? Seniors cost almost twice as much per
--          hour. Are they worth it?"
--
-- Method: compare the cost of FINISHED work, not hourly rates.
--   cost of a task        = actual hours x that person's hourly rate
--   cost per planned hour = total cost / total planned hours
--                           (fair even when task sizes differ)
-- Only Completed tasks: an unfinished task hasn't used all its hours yet.
-- Money comes from task hours here, not project budgets (Part 2: the
-- budget is mostly non-labour costs).
-- =====================================================================


-- ---------------------------------------------------------------------
-- Q1. Baseline: headcount and hourly rate per level
--     -> Junior 21 / EUR 32 | Mid 61 / EUR 51 | Senior 38 / EUR 83
--        A senior costs ~2.6x a junior per hour
-- ---------------------------------------------------------------------
select
    experience_level,
    count(*)                       as total_employees,
    round(avg(hourly_rate_eur), 2) as avg_hourly_rate,
    min(hourly_rate_eur)           as min_rate,
    max(hourly_rate_eur)           as max_rate
from clean.employees
group by experience_level
order by case experience_level
             when 'Junior' then 1
             when 'Mid'    then 2
             when 'Senior' then 3
         end;


-- ---------------------------------------------------------------------
-- Q2 + Q3. Cost of finished work, with a task-size check
--     -> avg cost per task: Junior EUR 4,712 | Mid 5,556 | Senior 9,366
--        planned hours per task: Junior 127 | Mid 109 | Senior 108
--          (juniors get BIGGER tasks, so cost per task is unfair to them)
--        cost per planned hour: Junior EUR 37 | Mid 51 | Senior 87 (2.3x)
-- ---------------------------------------------------------------------
select
    e.experience_level,
    count(*)                                                        as completed_tasks,
    round(avg(t.planned_hours), 2)                                  as avg_planned_hours,
    round(avg(t.actual_hours), 2)                                   as avg_actual_hours,
    round(avg(t.actual_hours * e.hourly_rate_eur), 2)               as avg_cost_per_task,
    round(sum(t.actual_hours * e.hourly_rate_eur) / sum(t.planned_hours), 2)
                                                                    as cost_per_planned_hour
from clean.employees e
join clean.tasks t on t.employee_id = e.employee_id
where t.task_status = 'Completed'
group by e.experience_level
order by case e.experience_level
             when 'Junior' then 1
             when 'Mid'    then 2
             when 'Senior' then 3
         end;


-- ---------------------------------------------------------------------
-- Q4. Who estimates better? (Completed tasks only)
--     -> actual / planned: Junior 1.13 | Mid 1.01 | Senior 1.05
--        tasks over plan:  Junior 83%  | Mid 50%  | Senior 55%
--     Without the Completed filter, Not Started tasks (0 hours) made every
--     level look UNDER plan (0.57-0.66).
-- ---------------------------------------------------------------------
select
    e.experience_level,
    count(*)                                                              as completed_tasks,
    round(avg(t.actual_hours / t.planned_hours), 2)                       as avg_overrun_ratio,
    round(count(*) filter (where t.actual_hours > t.planned_hours) * 100.0
          / count(*), 2)                                                  as pct_tasks_over_plan
from clean.employees e
join clean.tasks t on t.employee_id = e.employee_id
where t.task_status = 'Completed'
group by e.experience_level
order by case e.experience_level
             when 'Junior' then 1
             when 'Mid'    then 2
             when 'Senior' then 3
         end;
