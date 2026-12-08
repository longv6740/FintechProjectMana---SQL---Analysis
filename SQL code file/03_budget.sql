-- =====================================================================
-- 03_budget.sql
-- Part 3: CFO - "Which projects should I worry about?
--                 And don't just show me who spent the most."
--
-- Key metric: CPI (Cost Performance Index)
--   CPI = (completion % x planned budget) / actual spent
--       = value of the work done per EUR 1 spent
--   CPI < 1 -> spending faster than delivering
-- Forecast cost = actual spent / completion %  (if the current rate continues)
--
-- Rules from the audit: money at project level only; Not Started projects
-- excluded (EUR 0 spent -> division by zero). Round only for display.
-- =====================================================================


-- ---------------------------------------------------------------------
-- Q1. Naive view vs fair view
-- ---------------------------------------------------------------------

-- Q1a. Naive: highest % of budget spent -> 9 of 10 are Completed
select project_id,
       status,
       completion_pct,
       round(actual_budget_eur / planned_budget_eur, 2) as spent_pct,
       round((completion_pct / 100 * planned_budget_eur) / actual_budget_eur, 2) as cpi
from clean.projects
where status <> 'Not Started'
order by actual_budget_eur / planned_budget_eur desc
limit 10;

-- Q1b. Fair: lowest CPI -> 6 of 10 Delayed, plus early projects
--      (P059, P022) that have spent only ~25%
select project_id,
       status,
       completion_pct,
       round(actual_budget_eur / planned_budget_eur, 2) as spent_pct,
       round((completion_pct / 100 * planned_budget_eur) / actual_budget_eur, 2) as cpi
from clean.projects
where status <> 'Not Started'
order by (completion_pct / 100 * planned_budget_eur) / actual_budget_eur asc
limit 10;

-- Q1c. Projects on both lists -> only P017
(select project_id from clean.projects where status <> 'Not Started'
 order by actual_budget_eur / planned_budget_eur desc limit 10)
intersect
(select project_id from clean.projects where status <> 'Not Started'
 order by (completion_pct / 100 * planned_budget_eur) / actual_budget_eur asc limit 10);


-- ---------------------------------------------------------------------
-- Q2. Finished projects: actual vs planned (facts, not estimates)
-- ---------------------------------------------------------------------

-- Q2a. Per project
select project_id,
       risk_level,
       planned_budget_eur,
       actual_budget_eur,
       actual_budget_eur - planned_budget_eur as overrun_eur,
       round((actual_budget_eur / planned_budget_eur - 1) * 100, 2) as overrun_pct
from clean.projects
where status = 'Completed'
order by overrun_eur desc;

-- Q2b. Summary -> 8 of 10 over; EUR 634k gross, EUR 560k net, ~4.5%
select count(*) as completed_projects,
       count(*) filter (where actual_budget_eur > planned_budget_eur) as over_budget,
       sum(actual_budget_eur - planned_budget_eur)
           filter (where actual_budget_eur > planned_budget_eur)       as gross_overrun_eur,
       sum(actual_budget_eur - planned_budget_eur)                     as net_overrun_eur,
       round((sum(actual_budget_eur) / sum(planned_budget_eur) - 1) * 100, 1) as net_overrun_pct
from clean.projects
where status = 'Completed';


-- ---------------------------------------------------------------------
-- Q3. Do Delayed projects have worse CPI?
--     -> Delayed: all 10 below 1, avg 0.88; others avg 0.97-0.98
--     (CPI not rounded in the CTE: rounding first hid 3 projects < 1)
-- ---------------------------------------------------------------------
with cpi_calc as (
    select project_id,
           status,
           (completion_pct / 100 * planned_budget_eur) / actual_budget_eur as cpi
    from clean.projects
    where status <> 'Not Started'
)
select status,
       count(*)                         as projects,
       round(avg(cpi), 2)               as avg_cpi,
       round(min(cpi), 2)               as min_cpi,
       count(*) filter (where cpi < 1)  as cpi_below_1
from cpi_calc
group by status
order by avg_cpi;


-- ---------------------------------------------------------------------
-- Q4. Forecast overrun in EUR, if the current spending rate continues
-- ---------------------------------------------------------------------

-- Q4a. Top 5 -> P070, P022, P013, P060, P064 (EUR 1.58M together)
with forecast as (
    select project_id,
           status,
           risk_level,
           completion_pct,
           planned_budget_eur,
           actual_budget_eur / (completion_pct / 100)                        as forecast_cost,
           actual_budget_eur / (completion_pct / 100) - planned_budget_eur   as forecast_overrun
    from clean.projects
    where status in ('In Progress', 'Delayed')
),
ranked as (
    select *, rank() over (order by forecast_overrun desc) as rnk
    from forecast
)
select rnk,
       project_id,
       status,
       risk_level,
       completion_pct,
       round(forecast_cost)    as forecast_cost,
       round(forecast_overrun) as forecast_overrun
from ranked
where rnk <= 5
order by rnk;

-- Q4b. Portfolio total -> 36 of 54 heading over;
--      EUR 4.41M gross, EUR 3.10M net on EUR 79.6M planned (~3.9%)
with forecast as (
    select planned_budget_eur,
           actual_budget_eur / (completion_pct / 100) - planned_budget_eur as forecast_overrun
    from clean.projects
    where status in ('In Progress', 'Delayed')
)
select count(*)                                                     as running_projects,
       count(*) filter (where forecast_overrun > 0)                 as heading_over_budget,
       round(sum(forecast_overrun) filter (where forecast_overrun > 0)) as gross_overrun,
       round(sum(forecast_overrun))                                 as net_overrun,
       sum(planned_budget_eur)                                      as total_planned,
       round(sum(forecast_overrun) / sum(planned_budget_eur) * 100, 1) as net_overrun_pct
from forecast;


-- ---------------------------------------------------------------------
-- Q5. Watch list: High risk + under 50% complete + CPI < 1
-- ---------------------------------------------------------------------
with cpi_calc as (
    select project_id,
           status,
           risk_level,
           completion_pct,
           planned_budget_eur,
           actual_budget_eur,
           (completion_pct / 100 * planned_budget_eur) / actual_budget_eur  as cpi,
           actual_budget_eur / (completion_pct / 100) - planned_budget_eur  as forecast_overrun,
           planned_budget_eur - actual_budget_eur                           as money_left
    from clean.projects
    where status in ('In Progress', 'Delayed')
),
watch_list as (
    select *
    from cpi_calc
    where risk_level = 'High'
      and completion_pct < 50
      and cpi < 1
)

-- Q5a. The 7 projects (P046 shows 1.00 only because of rounding: ~0.995)
select project_id,
       status,
       completion_pct,
       round(cpi, 2)           as cpi,
       round(forecast_overrun) as forecast_overrun,
       money_left
from watch_list
order by forecast_overrun desc;

-- Q5b. Totals, calculated AFTER filtering
--      -> 7 projects, EUR 8.5M still to spend, ~EUR 0.8M forecast overrun
with cpi_calc as (
    select risk_level,
           completion_pct,
           (completion_pct / 100 * planned_budget_eur) / actual_budget_eur  as cpi,
           actual_budget_eur / (completion_pct / 100) - planned_budget_eur  as forecast_overrun,
           planned_budget_eur - actual_budget_eur                           as money_left
    from clean.projects
    where status in ('In Progress', 'Delayed')
)
select count(*)                 as watch_list_projects,
       sum(money_left)          as money_left_eur,
       round(sum(forecast_overrun)) as forecast_overrun_eur
from cpi_calc
where risk_level = 'High'
  and completion_pct < 50
  and cpi < 1;
