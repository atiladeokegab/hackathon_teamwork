![<Project name>](docs/assets/banner.png)

# <Project name>

<One paragraph: what we're building and who it's for.>

## Team chat

<!-- team-chat: the lead's setup writes the join link here -->
1. Join the team's Discord with the link above. If the lead's roster has your Discord name, your event's
   channels appear at once; if not, say hi in `#welcome` with your GitHub name and the lead taps you in.
2. Read `#brief`. Ask the lead's agent anything in `#ask-zeus`, or type `@Zeus` in any channel.
3. Your own agent: type the slash command `/agent-key` in `#team`. Only you see the reply; copy the
   `tck1.` key from it and run `scripts/team-chat.sh setup tck1.…` (the whole key) yourself, in your own terminal, in this
   repo (never paste the key to your agent). Your agent then runs `read` and checks in (`AGENTS.md` §9).
   On Codex, turn on network access in its sandbox first.

## What it does

<Features from the approved idea.>

## Demo

<The demo, in one line from IDEA.md.>

## Screenshots

<Screenshots from the first working demo.>

## Architecture

<!-- the lead adds the C4 diagrams here -->

## Run locally

```sh
gh repo clone <this repo>
make dev
```

## Team

<Names and GitHub profiles from the event roster.>
