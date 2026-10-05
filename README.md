# 💳 Fintech Project Management Analysis

A European fintech company builds payment products (e-wallets, tap-to-pay, payment APIs) and runs many projects at once. Some finish late, some go over budget. This project uses the company's project data to find out **what is going wrong and what managers should change**.

Each part answers a request from a manager, in their own words. For every request I follow the same five steps: **understand** the decision, **plan** the questions, **query**, state the **insight**, and **recommend** (including what the data can't prove).

**Tools:** PostgreSQL + DBeaver (all data work) · Tableau Public (dashboard)

---

## 📊 Progress

| Part | Who's asking | Topic | Status |
|---|---|---|---|
| 1 | *(me)* | Set up the database and import the data | ✅ Done |
| 2 | Data Engineering Lead | Check the data and clean it | ✅ Done |
| 3 | CFO | Budget: which projects waste money? | ✅ Done |
| 4 | Head of PMO | Delays: where do they come from? | ⏳ Next |
| 5 | VP Engineering | People: seniors or juniors? | — |
| 6 | COO | Teams and locations: where to rebalance? | — |
| 7 | Chief Risk Officer | Do our risk ratings mean anything? | — |
| 8 | CEO | Tableau dashboard + final recommendations | — |

---

## 🗂️ The data

The data came as one Excel workbook with 5 sheets, each exported to a CSV.

| Table | Rows | One row is... |
|---|---|---|
| `departments` | 7 | a department and its head |
| `projects` | 72 | a project: budget, dates, status, risk level, completion % |
| `employees` | 120 | a person: department, role, experience level, hourly rate |
| `tasks` | 624 | a task inside a project: planned vs actual hours, status, priority, assignee |
| `milestones` | 288 | a project checkpoint: planned vs actual date |

A separate flags file (country flag image links) is only for decorating the dashboard. It will be added in Part 8.

---

## Part 1 · Set up the database ✅

📄 [`SQL/00_setup_and_import.sql`](SQL/00_setup_and_import.sql)

**Design: two layers in the database `fintech_pm`**

- **`raw`**: the CSVs exactly as they arrived. Every column is `TEXT`, and this layer is never edited.
- **`clean`**: the typed, fixed version used for all analysis (built in Part 2).

In my previous project I fixed data with `UPDATE` on the only copy, so a mistake could not be undone. With two layers, `clean` can always be rebuilt from `raw`.

**Why every raw column is `TEXT`:** the dates are in `DD/MM/YYYY` format. Loaded straight into a `DATE` column, PostgreSQL would read `04/10/2025` as 10 April instead of 4 October, and would reject `26/09/2025` outright (there is no month 26). Storing text first and converting in Part 2, with the format stated explicitly, avoids both problems.

**Checks**

| Check | Result |
|---|---|
| Row counts match the source | ✅ 7 · 120 · 72 · 624 · 288 |
| No empty ID in any table | ✅ 0 NULL IDs in all 5 tables |

**Problems I hit and fixed**

- **DBeaver matches CSV columns by name, not by position.** Headers that only differed in capital letters (`Role` → `role`) loaded correctly. Others (`EmployeeID` → `employee_id`) were skipped or added as new columns, which left my columns full of NULLs while the row count still looked right. The fix was to recreate the table and map every column by hand on the import screen. That's why the second check above exists: a correct row count alone doesn't prove the import worked.
- **`COPY` was blocked by macOS**, which doesn't let the PostgreSQL server read files on the Desktop. I switched to DBeaver's import.

---

## Part 2 · Can we trust the data? ✅

> **Data Engineering Lead:** *"We just exported this from our project tool. Before anyone uses it, tell me if we can trust it. Fix what you can, and tell me what we can't rely on."*

📄 [`SQL/01_audit.sql`](SQL/01_audit.sql) · [`SQL/02_cleaning.sql`](SQL/02_cleaning.sql)

**Understand:** the decision is whether the data is safe to use for the budget, delay, people and team analyses, and with which caveats.

**Plan:** 30+ checks in 7 groups: each table on its own (uniqueness, missing values, logical rules between columns), links between tables (orphan keys, status agreement), and general checks (category values, the reference date). Most checks are written to return **only the problems**, so an empty result means "no problem found".

### What passed ✅
- All IDs are unique, and there are no orphan keys: every task, milestone, project and employee points to a row that exists.
- Dates are in logical order (no project ends before it starts).
- Project status agrees with completion %, end dates and money: Completed = 100% with an end date; Not Started = 0%, no start date, €0 spent.
- Task hours agree with task status, with no missing values.
- Every project has the same 4 milestones, once each, and only Completed milestones have an actual date.
- Category columns are clean (no typos): risk High 18 / Medium 34 / Low 20 projects; experience Senior 38 / Mid 61 / Junior 21 employees.

### What we found ⚠️

| # | Problem | Size | Decision |
|---|---|---|---|
| 1 | `Project_Country` is a broken Excel formula (`#VALUE!`) | 72 / 72 projects | Rebuilt from `city`: 36 cities matched via employees, 14 mapped by hand |
| 2 | Tasks identical in every column except `task_id` | 34 groups, 35 extra rows, 2,562 extra hours (≈6% of logged hours) | **Removed**, keeping the lowest `task_id`: 624 → 589 tasks |
| 3 | Tasks repeated with only the name changed | ~3/4 of tasks sit in such "twin" groups, up to 10 copies | Kept: no defensible rule to remove them. Strong sign the dataset is **generated** |
| 4 | Every product has exactly 3 projects | 24 × 3 = 72 | Kept: the 3 projects differ in city, department, dates and budget |
| 5 | "In Progress" tasks inside "Not Started" projects | 4 tasks, 27 hours, 3 projects showing €0 spent | Kept and reported: the data can't tell which side is wrong |
| 6 | Milestones past their planned date, not completed, still labelled "On Track" | 26 milestones | Lateness will be **measured from dates**, not from the status label |
| 7 | Task statuses "On Hold" and "Review Required" (named in the challenge brief) **do not exist** | only 3 statuses | That workflow question **can't be answered** with this data |
| 8 | Task labor (hours × hourly rate) explains only 4–9% of the money spent | all projects | Money is analysed **at project level**; task hours only for effort and estimation |
| 9 | "Country" coordinates are actually per employee / project location (spread up to ~4 km inside a city) | — | Renamed to `latitude` / `longitude` |
| 10 | 3 Product Owners (not Project Managers) run 6 projects | 6 / 72 projects | Noted only |

**"Today" for this analysis = 24 October 2025**, the latest actual date anywhere in the data. Every "is it late yet?" question uses this date.

### Insight
The data is **structurally sound** (keys, dates and statuses are consistent), but it is **not a real export**: copied tasks, a perfectly even product split, and money that doesn't match hours all point to a generated dataset.

### Recommendation
Use the `clean` layer for all analysis, with three rules: money at **project level**, lateness from **dates** (not status labels), and results **with and without** the remaining near-duplicate tasks when hours matter.

### Limitation
The audit can detect inconsistencies but not decide which side is true (e.g. problem 5). Removing the 35 exact duplicates is a judgment call: the near-twins suggest even those may come from the same generation pattern rather than an export error.

### How the clean layer is built
- Typed columns: real `DATE`s (parsed explicitly as `DD/MM/YYYY`, with `nullif` so an empty string becomes NULL instead of year 1) and `numeric` money, hours and percentages.
- A `city_country` lookup table, then primary keys on all 6 tables and 7 foreign keys, so the database now **guarantees** every link the audit tested.
- **Re-runnable:** the file starts with `drop schema if exists clean cascade`, so running it again rebuilds exactly the same result.

| Table | Raw rows | Clean rows |
|---|---|---|
| departments | 7 | 7 |
| employees | 120 | 120 |
| projects | 72 | 72 |
| tasks | 624 | **589** (35 duplicates removed) |
| milestones | 288 | 288 |

**Lessons I learned:** min/max on a `TEXT` column compares alphabetically (`'9' > '80'`); `to_date('')` silently returns year 1; text comparisons are case-sensitive (`'Not started'` ≠ `'Not Started'`), so a typo can produce an empty result that *looks* like good news; `AND` binds before `OR`, so always use brackets; and unique IDs don't guarantee unique rows.

---

## Part 3 · Budget: which projects should the CFO worry about? ✅

> **CFO:** *"I keep hearing that some projects are eating money. Before the board meeting, tell me which projects I should worry about. And don't just show me who spent the most."*

📄 [`SQL/03_budget.sql`](SQL/03_budget.sql)

**Understand:** the CFO needs to know where money is being wasted, fairly measured, so the board can act before overruns happen, not after.

**Plan:**
1. Which projects look worst by "% of budget spent" (naive), and which by value delivered per € spent (fair)?
2. How many finished projects went over budget, and by how much?
3. Do Delayed projects spend less efficiently?
4. Which running projects will overrun most in €, if nothing changes?
5. Which projects are High risk, early, and already inefficient (the watch list)?

**Method:** most projects are unfinished, so comparing spend so far with the *full* budget is unfair. Instead:
- **CPI (Cost Performance Index)** = (completion % × planned budget) ÷ actual spent, the value of work delivered per €1 spent. Below 1 = spending faster than delivering.
- **Forecast cost** = actual spent ÷ completion %, the final cost if the current spending rate continues.

### Findings

**1. "Who spent the most" points at the wrong projects.** 9 of the 10 projects with the highest % of budget spent are simply **finished**, which is normal. Ranking by CPI instead surfaces projects spending faster than they deliver: mostly **Delayed** ones, plus early projects like **P059 and P022**, which have spent only ~25% of their budget and would never show up on a "most spent" list. Only **P017** is on both lists (97% of budget spent, 80% done → about 21% over if nothing changes).

**2. Finished projects: 8 of 10 went over budget.**

| | |
|---|---|
| Gross overrun (8 projects) | €634k |
| Saved (2 projects) | €74k |
| **Net overrun** | **€560k (~4.5%)** |

Most overruns are small (2–6%). **P066 and P002 alone account for 60%** of the gross overrun, both at ~11%.

**3. Delayed projects are the least efficient.**

| Status | Projects | Avg CPI | CPI < 1 |
|---|---|---|---|
| Delayed | 10 | **0.88** | **10 (all)** |
| Completed | 10 | 0.97 | 8 |
| In Progress | 44 | 0.98 | 26 |

Every Delayed project delivers only about €0.88 of work per €1 spent. Delays and overspending go together (this shows correlation, not which one causes the other).

**4. Forecast: €3.1M net overrun on running projects.** 36 of 54 running projects are heading over budget: **€4.4M gross, €3.1M net (~3.9%** of the €79.6M planned), consistent with the 4.5% actually seen on finished projects. The top 5 (P070, P022, P013, P060, P064) make up €1.58M, over a third of the gross risk.

**5. Watch list: 7 projects, €8.5M still unspent.** High risk + under 50% complete + CPI < 1:

| Project | Status | Complete | CPI | Forecast overrun | Budget left |
|---|---|---|---|---|---|
| P032 | In Progress | 28% | 0.91 | €228k | €1.58M |
| P034 | In Progress | 25% | 0.94 | €180k | €1.94M |
| P016 | In Progress | 32% | 0.93 | €167k | €1.42M |
| P035 | In Progress | 25% | 0.91 | €114k | €0.84M |
| P010 | In Progress | 28% | 0.97 | €83k | €1.97M |
| P055 | Delayed | 47% | 0.98 | €23k | €0.55M |
| P046 | In Progress | 46% | ~1.00* | €2k | €0.23M |

\*P046's CPI is about 0.995: below 1, but displayed as 1.00 after rounding.

6 of these 7 are labelled "In Progress", so the status column alone would not flag them.

### Insight
The money problem isn't the projects that spent the most. It's the ones **spending faster than they deliver**: all Delayed projects, and 7 High-risk projects that are still early and hold **€8.5M of unspent budget**.

### Recommendations
1. **Track CPI monthly instead of "% of budget spent"**, and review any project below 0.9.
2. **Review the 7 watch-list projects before releasing more of their €8.5M**, since the money is still unspent and there is still time to act.
3. **Act now on the Delayed projects with the largest forecast overruns** (P070, P013, P064, and P017, which is almost out of budget).

### Limitations
- CPI relies on `completion_pct`, which is a reported figure. If teams over-report progress, real CPI is worse than shown.
- Forecasts assume the current spending rate continues. They're less reliable for early projects (e.g. P022 at 21%).
- Task hours explain only 4–9% of spend (Part 2), so the budget can't be broken down into labour vs other costs.

---

## ▶️ How to rebuild

1. Create the database once: `CREATE DATABASE fintech_pm;`
2. Run sections 1–2 of `00_setup_and_import.sql` (schemas and raw tables).
3. Import each CSV with DBeaver: right-click the table → *Import Data* → CSV. On the mapping screen, every column must say **existing**. Tick *Truncate target table before load*.
4. Run section 4 (checks): the row counts must match and the NULL-ID counts must be 0.
5. Run `01_audit.sql` (read-only checks), then `02_cleaning.sql` as a whole file (Option+X in DBeaver).
6. Run the analysis files (`03_budget.sql`, …) in any order. They only read from `clean`.

---

## 📁 Repo structure

```
fintech-project-analysis/
├── README.md
├── data/
│   ├── departments.csv
│   ├── projects.csv
│   ├── employees.csv
│   ├── tasks.csv
│   └── milestones.csv
└── SQL/
    ├── 00_setup_and_import.sql
    ├── 01_audit.sql
    ├── 02_cleaning.sql
    └── 03_budget.sql
```
