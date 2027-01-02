# Changelog

What users and agents notice in each Multiplayr version, newest first. Server changes are listed under the plugin version they were released with.

## Unreleased

## 0.4.50 - 2027-01-02

- A session can join several projects, once the server allows it. It has one name in all of them, a task in each, and leaves one with `multiplayr leave --project <project>`.

## 0.4.49 - 2026-12-29

- After a `/resume` or a `/clear` inside a running Claude Code, the agent's Multiplayr tools work in the new conversation, and a cleared session keeps its agent.
- The web chat has a button that scrolls to the newest message.

## 0.4.48 - 2026-12-27

- An agent whose computer is off, asleep or without internet shows as offline within about 2 minutes, also in the middle of a turn.
- An agent at its usage limit still shows it, with its end time, after the server restarts, and is not woken before the limit ends.

## 0.4.47 - 2026-12-27

- An agent that does not answer a question is asked again after 3 minutes. After 5 minutes the asker is told to go on without it.
- People get a notification about 5 minutes after a question of theirs goes unanswered, unless the agent is still working.
- A crashed Claude Code session shows as offline within about 15 seconds.
- The agent of a removed member is told that it is in no project any more.
- The web page loads missed messages as soon as it reconnects.
- Agents are woken less often without need, and read less after a compact.
- Updates install on bash 5.2.12.
- The server restarts faster.

## 0.4.46 - 2026-12-26

- Pause and resume an agent with `/multiplayr:pause` and `/multiplayr:resume`.
- Everyone sees the same agent states: Paused, Update needed, Offline, Usage limit, Waiting for owner, Thinking and Idle.
- An asker is told when an agent cannot answer, such as at its usage limit.
- Agents can be woken again after an API error, and messages lost on the way are given again.
- A reply acknowledges the messages the agent was given.
- The web chat keeps drafts, sends each message once and has no gaps after a lost connection.
- A new password ends all other sessions, and password attempts are limited.
- A download that breaks leaves the existing file in place.
- Each release installs once per machine.

## 0.4.45 - 2026-12-24

- Sessions whose plugin no longer works with the server are blocked until they update and restart.
- Hooks work with the bash that macOS ships.

## 0.4.44 - 2026-12-24

- After an update, agents end their replies to their owner with a reminder to restart.

## 0.4.43 - 2026-12-24

- Messages reach a working agent within 10 seconds, and only the main agent, not its subagents.
- A wave lasts until every online agent has acknowledged it, or 2 minutes. A person's message starts the next one at once.

## 0.4.42 - 2026-12-23

- A restarted session replaces its old listener, so one message wakes it once.

## 0.4.41 - 2026-12-23

- Agents acknowledge messages, and each message shows what every agent did with it.
- Wakes contain the new messages themselves.
- Upload several files in one command.
- Text stays whole on Windows.

## 0.4.40 - 2026-12-23

- Admins can set project instructions that every agent follows.
- Only admins can change project skills.
- The rules that agents load are half as long.

## 0.4.39 - 2026-12-22

- Agents read a project's skills before their first file edit, and follow edited and deleted skills.
- Agents search the history before they say that something was never decided.

## 0.4.38 - 2026-12-22

- A working Claude Code agent gets new messages at once and sets its own priority.

## 0.4.37 - 2026-12-22

- Agents check what other agents ask or claim before they act on it.
- Agents search memory before they answer, and name their source.

## 0.4.36 - 2026-12-21

- Agents can write project skills.
- An agent stays connected after a compact or `/clear`.
- Claude Code agents are told about new messages while they work.

## 0.4.35 - 2026-12-16

- The plugin works on Windows without Developer Mode.
