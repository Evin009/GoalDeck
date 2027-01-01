# GoalDeck

A macOS app and desktop widget that follows a Notion vision board and tracks your day.

GoalDeck brings your goals, daily numbers and next steps to the desktop. It counts solved NeetCode problems and GitHub commits on its own, syncs ticks back to Notion, and can ask Claude to break a goal into small daily tasks.

## Features

- **Desktop widget** in small, medium and large sizes. The next thing to do is on top. Tick it and the rest move up. Click **Water** to add a glass.
- **Rings widget** that shows the four daily wins as nested rings with icons.
- **Menu bar app** that keeps tracking after the window is closed.
- **Two-way Notion sync** for goals, steps and the Daily Progress row.
- **Automatic tracking** of new NeetCode problems and public GitHub commits.
- **Daily numbers** for calories, water and sleep.
- **Plans by Claude:** give a goal, a deadline and a time limit per day, and get phases, daily tasks and milestones. Ask for changes when life gets in the way.

## Requirements

- macOS 14 or later
- Xcode, signed in with your Apple ID, with an Apple Development certificate (a free account works)
- A Notion workspace with a board set up as described under [Using your own board](#using-your-own-board)
- [Claude Code](https://claude.com/claude-code), installed and signed in (only needed for plans)

## Install or update

```bash
git clone https://github.com/Evin009/GoalDeck.git
cd GoalDeck
bash install.sh
```

The script builds the app, copies it to `/Applications` and opens it. If it cannot find your team ID, pass it in: `bash install.sh YOUR_TEAM_ID`. Your goals are kept when you update.

To add the widget, right-click the desktop, choose **Edit Widgets** and search for **GoalDeck**.

## Setup

Do this once, in **GoalDeck > Settings**.

1. **Notion:** create a connection with an API token (read, update and insert content), add it to your board page under **••• > Connections**, and paste the token into GoalDeck.
2. **NeetCode:** choose **Open NeetCode sign-in**, sign in, then choose **Done**.
3. **GitHub:** enter your username.
4. Turn on **Start GoalDeck when I log in**. Tracking only happens while GoalDeck is running.

## Using your own board

GoalDeck was built for one particular Notion page, "Evin 2027". To use it with yours, change the four data source IDs at the top of the `Notion` struct in [`App/BoardSync.swift`](App/BoardSync.swift).

| Data source | Properties GoalDeck uses |
| --- | --- |
| Goals | `Goal` (title), `Area` (select), `Order` (number) |
| Steps | `Step` (title), `Goal` (relation), `Order` (number), `Done` (checkbox) |
| Daily Progress | `Day` (title), `Date` (date), `Month` (relation), `LeetCode`, `Commits`, `Calories`, `Water (glasses)`, `Sleep hours` (numbers) |
| Chapters | `Kind` (select, with a `2027 month` option), `Dates` (date) |

Daily targets are set in [`Shared/Board.swift`](Shared/Board.swift), and colors for each `Area` in [`SharedUI/Look.swift`](SharedUI/Look.swift).

## How it works

- GitHub commits are counted every hour, and NeetCode at 3am, 9am, 3pm and 9pm. A missed time is made up when the Mac wakes. **Sync now** counts right away.
- Goals, steps and daily numbers are read from Notion every 15 seconds while GoalDeck runs. macOS decides when the widget redraws, so it can trail the app. It looks for changes at least every half hour.
- Steps ticked in the widget or app, and logged calories, water and sleep, reach Notion within seconds.
- A higher number typed into Notion is never lowered by tracking.
- Steps with **Today** ticked in the Goal Steps database come first. Yesterday's numbers are read too, so a late check-in shows up.
- Priorities are ordered: steps chosen for today, pinned steps, then today's tasks from Claude's plans (milestones first), then the next open step of each goal. The app shows the top three and folds the rest under **Later**.

## Privacy and data

- The Notion token is stored in the macOS keychain.
- Goals are stored locally in `~/Library/Group Containers/<team ID>.com.goaldeck.shared/goals.json`.
- The NeetCode sign-in stays in the app's own web view storage.
- Asking Claude for a plan sends that goal, its current plan and its recent tasks to Claude.

## Limitations

- NeetCode has no official API. GoalDeck asks the site the same way the site's own pages do, so a site change can break tracking.
- NeetCode counts start at the first read, and only problems you had not solved before are counted.
- Only public GitHub commits are counted.

## Project structure

```
App/        Mac app: UI, Notion sync, NeetCode and GitHub tracking, planner
Widget/     WidgetKit extension
Shared/     Models, board logic and storage used by app and widget
SharedUI/   Colors and views used by app and widget
Tests/      Command line tests
```

## Tests

```bash
swiftc Shared/*.swift App/BoardSync.swift App/Planner.swift Tests/main.swift -o /tmp/goaldeck-tests
/tmp/goaldeck-tests
```
