# 💳 Fintech Project Management Analysis

A European fintech company builds payment products (e-wallets, tap-to-pay, payment APIs) and runs many projects at once. Some finish late, some go over budget. This project uses the company's project data to find out **what is going wrong and what managers should change**.

Each part answers a request from a manager, in their own words. For every request I follow the same five steps: **understand** the decision, **plan** the questions, **query**, state the **insight**, and **recommend** (including what the data can't prove).

**Tools:** PostgreSQL + DBeaver (all data work) · Tableau Public (dashboard)

📊 **[View the interactive dashboard on Tableau Public](https://public.tableau.com/app/profile/vu.hoang.long/viz/FintechProjectPortfolio/Dashboard1)**

---

## 🎯 Executive summary

**The portfolio is late almost everywhere, and the cause is the plans, not the teams.** About 3 in 4 projects finish late regardless of department, manager or how they start. Regulatory Approval is late 98% of the time, and 26 projects are already past their deadline while only 10 are labelled "Delayed". Running projects are heading for a **€3.1M net overrun**.

**Top 3 recommendations for the CEO** (ranked by money at stake and how soon they can be acted on):

| # | Recommendation | Why (evidence) | Size |
|---|---|---|---|
| 1 | **Review the 7 watch-list projects before releasing more of their budget**, and track CPI monthly so new ones are caught early | High risk, under 50% done, already spending faster than delivering (CPI < 1) | **€8.5M** still unspent |
| 2 | **Re-plan Regulatory Approval and High-risk projects with realistic buffers**, set from past actuals instead of targets | Regulatory Approval late **98%** of the time; High-risk projects that slip run **4× later** (530 vs 126 days) yet get the shortest schedules | Every project passes this step; 18 High-risk projects |
| 3 | **Rebalance workload toward Compliance & Risk, Finance and Customer Support**: short term, managers watch for overload in these teams; longer term, move capacity after checking it | They log **3.3–3.7× more hours per person** than Engineering (509–569 vs 154) | 33 of 120 employees have no recorded tasks |

Recommendation 3 needs validation first: "no tasks" may mean work that isn't tracked, not idle capacity (see Part 6).

---

## 📊 Progress

| Part | Who's asking | Topic | Status |
|---|---|---|---|
| 1 | *(me)* | Set up the database and import the data | ✅ Done |
| 2 | Data Engineering Lead | Check the data and clean it | ✅ Done |
| 3 | CFO | Budget: which projects waste money? | ✅ Done |
| 4 | Head of PMO | Delays: where do they come from? | ✅ Done |
| 5 | VP Engineering | People: seniors or juniors? | ✅ Done |
| 6 | COO | Teams and locations: where to rebalance? | ✅ Done |
| 7 | Chief Risk Officer | Do our risk ratings mean anything? | ✅ Done |
| 8 | CEO | Tableau dashboard + final recommendations | ✅ Done |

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

A separate flags file (country flag image links) came with the challenge for decorating a map. It wasn't used: the dashboard deliberately shows no location view, because locations are too small to compare (Part 6).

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

## Part 4 · Delays: where do they come from? ✅

> **Head of PMO:** *"Our launches keep slipping, and we only find out when it's too late. Where do delays come from? Could we have seen them coming?"*

📄 [`SQL/04_delays.sql`](SQL/04_delays.sql)

**Understand:** the PMO wants to know which step causes delays and whether there is an early warning, so they can act before a launch slips rather than after.

**Plan:**
1. Which milestone is late most often, and by how many days?
2. Do milestones follow a fixed order, and does lateness pass from one to the next?
3. At their current pace, which running projects will miss their deadline?
4. Does a late start, or a late first milestone, predict a late project?

**Method:** lateness is measured **from dates, never from the status label** (Part 2 found past-due milestones still labelled "On Track"). "Today" is 24 Oct 2025. A milestone only counts if it is **due** (completed, or its planned date has passed), because one with a future deadline can't be judged yet.
**Schedule forecast** = actual start + (days so far ÷ completion %), the finish date if the current pace continues.

### Findings

**1. Regulatory Approval is late almost every time.**

| Milestone (in order) | Due | Late rate | Avg days late* |
|---|---|---|---|
| 1 · Requirements & Scoping | 62 | 65% | 7.3 |
| 2 · MVP Ready | 52 | 73% | 7.6 |
| 3 · **Regulatory Approval** | 44 | **98%** (43 of 44) | 12.8 |
| 4 · General Availability | 36 | 89% | 13.2 |

\*Completed late milestones only. Open past-due ones aren't counted yet, so the real figures are likely worse.

Later milestones are late **more often and for longer**. The fair denominator matters: dividing by all 72 projects (including deadlines still in the future) made General Availability look like the *most* reliable step, which is the opposite of the truth.

**2. Delays come from the plans, not just a domino effect.** All 72 projects follow the same order (Requirements → MVP → Regulatory → GA). After a late step, the next one is late 88% of the time, but even after an **on-time** step it's late **77%** of the time. Each step is planned too tightly on its own.

**3. 40 of 54 running projects are on pace to miss their deadline.**

| Status | Projects | Already past deadline | Forecast late | Avg days late |
|---|---|---|---|---|
| Delayed | 10 | **10** | 10 | ~582 |
| In Progress | 44 | **16** | 30 | ~157 |

**26 projects are already past their planned end date, but only 10 are labelled "Delayed".** The status label hides 16 late projects. Delayed projects are effectively stalled: P055 was planned for 153 days, has run 530, and is 47% done.

**4. There is no reliable early warning.**

| Early sign | Late rate if sign absent | Late rate if sign present |
|---|---|---|
| Project started late | 77% (n=13) | 73% (n=51) |
| First milestone late | 73% (n=22) | 78% (n=40) |

Neither sign separates late projects from on-time ones. **About 3 in 4 projects end late no matter how they begin.**

### Insight
Delays aren't caused by a bad start or one slipped step. **The deadlines themselves are unrealistic**, above all for Regulatory Approval, and the status labels hide how many projects are already late.

### Recommendations
1. **Re-plan Regulatory Approval with realistic buffers.** It's late 98% of the time, by about two weeks, and it depends on an outside regulator the team can't speed up.
2. **Set deadlines from past actuals, not targets.** With ~3 in 4 projects late regardless of how they start, the planning method is the root problem.
3. **Flag "late" automatically from dates.** 16 "In Progress" projects are already past their deadline; a date-based rule would surface them without waiting for someone to update the status.

### Limitations
- The schedule forecast assumes the current pace continues and relies on the reported `completion_pct`. It's less reliable for early projects (e.g. P034 at 25%).
- Group sizes for the early-sign tests are small (13 and 22 in the "on time" groups), so small differences can't be trusted.
- The data shows *where* delays happen, not *why*. Reasons (regulator response time, scope changes) aren't recorded.

---

## Part 5 · People: should we hire seniors or juniors? ✅

> **VP Engineering:** *"I have budget for new hires. Should I hire seniors or juniors? Seniors cost almost twice as much per hour. Are they worth it?"*

📄 [`SQL/05_people.sql`](SQL/05_people.sql)

**Understand:** the VP is deciding the hiring mix. "Worth it" means the cost of **finished work**, not the hourly rate.

**Plan:**
1. How many employees, and at what hourly rate, per experience level?
2. What does a finished task cost per level (hours × rate)?
3. Is that fair: do some levels get bigger tasks?
4. Who estimates better (actual vs planned hours)?

**Method:**
- **Cost of a task** = actual hours × that person's hourly rate. Tasks belong to one person; a project's completion % and budget don't (and Part 2 showed the budget is mostly non-labour costs).
- **Cost per planned hour** = total cost ÷ total planned hours, the cost of delivering one hour of planned work, fair even when task sizes differ.
- **Completed tasks only:** an unfinished task hasn't used all its hours yet.

### Findings

**1. A senior costs 2.6× a junior per hour.**

| Level | Employees | Avg hourly rate |
|---|---|---|
| Junior | 21 | €32 |
| Mid | 61 | €51 |
| Senior | 38 | €83 |

For seniors to be worth it on cost, they'd need to finish the same work in **under 40%** of a junior's hours.

**2–3. They don't: seniors cost 2.3× more per unit of work.**

| Level | Completed tasks | Planned h / task | Actual h / task | Cost / task | **Cost / planned hour** |
|---|---|---|---|---|---|
| Junior | 40 | 127 | 144 | €4,712 | **€37** |
| Mid | 123 | 109 | 110 | €5,556 | €51 |
| Senior | 62 | 108 | 115 | €9,366 | **€87** |

Juniors are given the **biggest** tasks (~18% more planned hours), so cost per task is unfair to them. Even after adjusting for size, one hour of planned work costs **2.3× more** with a senior. Seniors also aren't faster than mids (115 vs 110 hours on tasks of the same size).

**4. Juniors overrun the most, but stay cheapest.**

| Level | Actual ÷ planned | Tasks over plan |
|---|---|---|
| Junior | 1.13 | **83%** |
| Mid | 1.01 | 50% |
| Senior | 1.05 | 55% |

Juniors use ~13% more hours than planned on 4 of 5 tasks. That overrun is **already included** in their €37 per planned hour, so they remain the cheapest way to deliver work. Seniors don't estimate better than mids.

### Insight
On cost of finished work, **seniors don't pay back their higher rate**: they cost 2.3× more per planned hour than juniors and aren't faster than mids. Juniors are the cheapest even though they overrun their plans most often.

### Recommendations
1. **For capacity, favour junior and mid hires.** Mids are the balance point: close to plan (1.01) at €51 per planned hour.
2. **Hire seniors for what this data can't measure**, such as architecture, mentoring, regulatory and risk-critical work, not to deliver standard tasks faster.
3. **Add a buffer of ~15% to junior task estimates**, or pair juniors with a mid for planning, since they overrun on most tasks.

### Limitations
- **Quality isn't recorded.** If senior work has fewer defects or less rework, that value is invisible here.
- **Small groups:** the junior figures rest on 40 tasks by 12 people (seniors: 62 tasks, 17 people), so a few individuals can move the averages.
- **Task assignment isn't random.** Seniors may get harder (not bigger) tasks; difficulty isn't recorded.
- The data doesn't say **who wrote each estimate**, so "estimation accuracy" may reflect the planner, not the person doing the work.
- Near-duplicate tasks (Part 2, problem 3) remain in the data and may weight some people more heavily.

---

## Part 6 · Teams and locations: where to rebalance? ✅

> **COO:** *"Some teams and locations seem overloaded while others are quiet. Where should I rebalance people and projects? And don't tell me a city is the worst if it only has one project."*

📄 [`SQL/06_teams.sql`](SQL/06_teams.sql)

**Understand:** the COO wants to move people or projects to where they're needed, so the analysis must separate real overload from small-sample noise.

**Plan:**
1. How much work does each department's staff carry, per person?
2. How evenly are projects spread across managers?
3. Do heavily loaded managers get worse results?
4. Do some departments deliver worse than others?
5. Are there enough projects per location to rank cities or countries?

**Method:** "team" is read two ways: **department** (people load) and **project manager** (project load). Load is measured **per person**, so big departments don't look busy just for being big. Performance reuses the measures from earlier parts: late rate (Part 4) and CPI (Part 3). **Every group shows its size**, and groups with fewer than 5 projects aren't ranked.

### Findings

**1. Workload per person varies almost 4× between departments.**

| Department | Employees | No tasks | Tasks / person | Hours / person |
|---|---|---|---|---|
| Compliance & Risk | 11 | 0 | 6.8 | **569** |
| Finance | 6 | 0 | 9.3 | 539 |
| Customer Support | 16 | 2 | 7.4 | 509 |
| Marketing | 15 | 4 | 5.8 | 421 |
| Data & Analytics | 19 | 10 | 4.8 | 381 |
| Product Management | 21 | 6 | 3.2 | 266 |
| Engineering | 32 | **11** | 2.9 | **154** |

**33 of 120 employees** have no tasks recorded. Counting them matters: without them, Data & Analytics looked like the most overloaded team (10 tasks per person instead of 4.8).

**2. Five managers run half of all projects.** 23 managers run 1 to 13 projects each (average 3.1). The 5 busiest run **36 of 72**, and E029 alone runs 13.

**3. Busy managers don't do worse; they do better.**

| Manager load | Started projects | Late rate | Avg CPI |
|---|---|---|---|
| 1–2 projects | 16 | **94%** | 0.95 |
| 3–5 projects | 21 | 71% | 0.97 |
| 6+ projects | 27 | **63%** | 0.97 |

This is a correlation, not a cause: a likely explanation is that **strong managers are given more projects**. Either way, the data doesn't support "overload causes delays".

**4. No department stands out on delivery.** Every department is late on **60–88%** of its projects, with CPI in a narrow **0.94–0.99** band. With only 6–12 started projects each, one project moves a department's rate by 8–17 points, so the differences are noise. Lateness is company-wide (as found in Part 4).

**5. Locations can't be ranked.** 30 cities have 1 started project, 14 have 2, and only 2 have 3. At country level, only 4 of 17 countries reach 5 projects:

| Country | Started projects | Late | Avg CPI |
|---|---|---|---|
| Spain | 6 | 6 (100%) | 1.01 |
| Romania | 5 | 5 (100%) | 0.94 |
| Belgium | 8 | 6 (75%) | 0.99 |
| Denmark | 7 | 4 (57%) | 0.96 |

Spain "100%" vs Belgium "75%" is a difference of **2 projects**, and Spain has the best CPI of the four.

### Insight
The imbalance is in **people, not results**: hours per person differ almost 4× between departments, and 33 employees have no recorded tasks, yet delivery is equally late everywhere. Heavy manager load goes with **better**, not worse, results, and locations are too small to rank.

### Recommendations
1. **Rebalance people toward Compliance & Risk, Finance and Customer Support**, starting with the 33 employees who have no recorded tasks (11 in Engineering).
2. **Don't take projects away from the busiest managers.** Their projects are late least often. Instead, study what E029 and the other 6+ managers do differently, and pair them with the managers whose projects run late.
3. **Don't make location decisions from this data.** With 1–2 projects per city, any ranking would be chance.

### Limitations
- **"No tasks" may mean "not tracked".** Some roles (e.g. support or management work) may not log tasks, so idle capacity could be overstated.
- **Hours per person cover the whole period**, not a point in time, so they show total load rather than current pressure.
- **The 6+ band is only 4 managers**; one strong manager can drive the whole result.
- Near-duplicate tasks (Part 2) remain and may inflate task counts for some departments.

---

## Part 7 · Do our risk ratings mean anything? ✅

> **Chief Risk Officer:** *"Every project gets a risk rating of Low, Medium or High at the start. Does that rating actually mean anything? If it doesn't predict trouble, I want to know."*

📄 [`SQL/07_risk.sql`](SQL/07_risk.sql)

**Understand:** the CRO needs to know whether the rating, given on day 1, is a useful early warning, and if so, for what kind of trouble.

**Plan:**
1. How many projects per risk level, and how many have started?
2. Are High-risk projects late more often?
3. Do they overspend more (CPI)?
4. When they're late, are they later?
5. Is the rating just a size label (budget, duration)?

**Method:** "trouble" is measured three ways, reusing earlier parts: **late or not** (Part 4), **CPI** (Part 3), and **days late**, actual (finished) or forecast (running) end vs planned end. Rates use **started** projects as the base, since a Not Started project can't show trouble yet.

### Findings

**1–2. The rating barely predicts *whether* a project is late.**

| Risk | Projects | Started | Late | Late rate |
|---|---|---|---|---|
| Low | 20 | 17 | 11 | 65% |
| Medium | 34 | 29 | 22 | 76% |
| High | 18 | 18 | 14 | 78% |

The direction is right, but the gap is about 2 projects at High's size. Most projects are late at every level (Part 4).

**3–4. It strongly predicts *how badly* a project goes wrong.**

| Risk | Avg CPI | CPI < 1 | **Avg days late, when late** |
|---|---|---|---|
| Low | 0.97 | 12 of 17 | **126** |
| Medium | 0.98 | 17 of 29 | **241** |
| High | **0.93** | **15 of 18** | **530** |

Days late roughly **double at each step**: late High-risk projects run about **4× later** than Low-risk ones, and High has the worst CPI. The status split confirms it: **8 of 10 Completed projects are Low risk, and 8 of 10 Delayed projects are High risk.**

**5. The rating isn't a size label.**

| Risk | Avg planned budget | Avg planned duration |
|---|---|---|
| Low | €1.30M | 210 days |
| Medium | €1.54M | 209 days |
| High | €1.51M | **194 days** |

High-risk projects aren't bigger than Medium ones, and they get the **shortest** schedules.

### Insight
The risk rating **does mean something, but not what a yes/no view suggests**: it doesn't separate late from on-time projects, but it strongly predicts **severity**. High-risk projects that slip run about 4× later than Low-risk ones and overspend most, yet they're planned with the least time.

### Recommendations
1. **Keep the rating, and use it to set buffers.** Give High-risk projects longer schedules and contingency budget, instead of the shortest plans.
2. **Watch High-risk projects for severity, not just status.** Track forecast days late and CPI monthly (the Part 3 watch list is all High risk).
3. **Don't read Low risk as "safe".** Low-risk projects are still late 65% of the time, and P002 (Low) had the second-largest budget overrun.

### Limitations
- **Small groups:** 17–29 started projects per level, and a few stalled projects drive the High-risk days-late average.
- **Running projects use forecasts**, which assume the current pace continues (Part 4).
- **The rating method isn't documented**, so we can't tell *why* it works; the raters may already see signs (team, scope, regulator) that the data doesn't record.

---

## Part 8 · CEO dashboard and recommendations ✅

> **CEO:** *"I don't have time to read seven reports. Give me one dashboard I can look at, and tell me the three things we should do first."*

📄 [`SQL/08_views.sql`](SQL/08_views.sql) · 📊 [Dashboard on Tableau Public](https://public.tableau.com/app/profile/vu.hoang.long/viz/FintechProjectPortfolio/Dashboard1)

**Understand:** the CEO needs the few numbers that change decisions, the evidence behind them, and the projects to act on, on one screen.

**Method:**
- **Two SQL views** hold every measure already calculated, so Tableau only filters and sums:
  - `clean.v_projects`: one row per project (72) with CPI, forecast cost and overrun, forecast end, days late, `ended_late`, `past_deadline`
  - `clean.v_milestones`: one row per milestone (288) with step order, `is_due`, `is_late` (NULL when not due yet), days late
- Tableau Public can't connect to PostgreSQL, so both views are exported to CSV in `/tableau`. The two sources are kept **separate**, not joined: one project has 4 milestones, so a join would repeat every project 4 times and inflate every € figure.
- **Every dashboard number is checked against the views in SQL** (section 3 of `08_views.sql`).

**The dashboard reads top to bottom: how bad → why → where to act.**

| Row | Content | Numbers |
|---|---|---|
| KPIs | Net forecast overrun · Projects past deadline · Watch-list budget unspent | **€3.1M** · **26** (only 10 labelled Delayed) · **€8.5M** on 7 projects |
| Why | Days late when late, by risk · Late rate by milestone | 126 / 241 / **530** days · 65% / 73% / **98%** / 89% |
| Act | CPI vs completion (scatter, filled dots = watch list) · Watch-list table | 7 projects, P032 first (€228K forecast overrun) |

**Design choices:**
- Chart titles state the **finding**, not the metric (e.g. *"Regulatory Approval is late 98% of the time"*).
- One colour language: Low grey, Medium blue, **High red**, used in both the risk chart and the scatter.
- **No location ranking:** Part 6 showed cities have only 1–2 projects each, so a country or city ranking would mislead.

**Recommendations:** see the [Executive summary](#-executive-summary) at the top.

### Limitations
- The data is **generated** (Part 2): copied tasks, a perfectly even 3 projects per product, and money that doesn't match hours. The methods transfer to real data; the specific numbers shouldn't be treated as real.
- Forecasts assume each project keeps its current pace and rely on the reported completion %.
- "Today" is fixed at **24 Oct 2025**, the latest date in the data. With live data, the views would use the current date.

---

## ▶️ How to rebuild

1. Create the database once: `CREATE DATABASE fintech_pm;`
2. Run sections 1–2 of `00_setup_and_import.sql` (schemas and raw tables).
3. Import each CSV with DBeaver: right-click the table → *Import Data* → CSV. On the mapping screen, every column must say **existing**. Tick *Truncate target table before load*.
4. Run section 4 (checks): the row counts must match and the NULL-ID counts must be 0.
5. Run `01_audit.sql` (read-only checks), then `02_cleaning.sql` as a whole file (Option+X in DBeaver).
6. Run the analysis files (`03_budget.sql` … `07_risk.sql`) in any order. They only read from `clean`.
7. Run `08_views.sql`, then export `clean.v_projects` and `clean.v_milestones` to CSV (DBeaver: right-click the view → *Export Data* → CSV) into `/tableau`, and refresh the Tableau data sources.

---

## 📁 Repo structure

```
fintech-project-analysis/
├── README.md
├── tableau/               ← view exports used by the dashboard
│   ├── v_projects.csv
│   └── v_milestones.csv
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
    ├── 03_budget.sql
    ├── 04_delays.sql
    ├── 05_people.sql
    ├── 06_teams.sql
    ├── 07_risk.sql
    └── 08_views.sql
```
