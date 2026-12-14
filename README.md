# CleanPro

Find old Codex sessions, protect the chats you want to keep, and review the exact files that would go to Trash. The macOS app starts with nothing selected. An optional read-only Codex skill helps locate subchats, test runs and gaps in the local history.

**[Download for macOS](https://github.com/JulyanXu/CleanPro/releases/latest/download/CleanPro-macOS-universal.zip)** · [Download the skill](https://github.com/JulyanXu/CleanPro/releases/latest/download/CleanPro-skill.zip) · [Release notes and checksums](https://github.com/JulyanXu/CleanPro/releases/latest) · [MIT license](LICENSE)

![CleanPro showing example chat groups, storage use and Keep controls](Preview.png)

| [Explore individual sessions](docs/screenshots/sessions.png) | [Check project outputs](docs/screenshots/outputs.png) | [Review selected files](docs/screenshots/review.png) |
| --- | --- | --- |
| ![Sessions with subchats and saved activity](docs/screenshots/sessions.png) | ![Output files and protected projects](docs/screenshots/outputs.png) | ![File paths in the cleanup review](docs/screenshots/review.png) |

All screenshots use fictional projects and sample data.

## Get started

The universal app targets macOS 14 or later on Apple silicon and Intel. Unzip the download, move **CleanPro.app** to Applications and open it. Sign-in is optional. macOS may ask for permission to read project folders.

**Distribution notice** — The app is ad hoc signed. It has no Developer ID signature or Apple notarization, so [Gatekeeper may block the download](https://support.apple.com/en-us/102445). You can inspect the code and [build it locally](#build-and-test). The app was run on Apple silicon. The Intel binary was built and checked without an Intel runtime test.

## Which view should I use?

| Goal | Where to start |
| --- | --- |
| See what takes up space and decide what to keep | **Chat history** groups subchats under their parent and totals linked files. |
| Find a specific run, side chat or missing transcript | **Sessions** shows each known thread and other historical references. Search by title, project or ID suffix. Open a row to find its chat group when one exists. |
| Check what is running now or look for tests | Ask the **Codex skill** to compare saved activity with the live threads your host exposes. |
| Check deliverables shared by multiple chats | **Project outputs** scans `output/` and `outputs/` in eligible indexed projects under your home folder. |

An indexed thread may have no transcript on disk. A saved **In progress** status can outlive the actual run. A historical reference alone cannot restore a conversation and does not create a cleanup target. Counts from these views overlap.

## Review and clean up files

1. In **Chat history**, search by chat, project or file path. Open a group to inspect individual files. Use **Keep** to protect its known subchats, linked files and shared project outputs. Change that choice in **Kept chats**.
2. Review **Generated files** and **Attachments**. Inspect unlinked files in Finder because their owner may be unclear. Review **Project outputs** before removing chat records that identify those projects.
3. Select individual files or groups. The header checkbox covers eligible matches across pages. Selections persist across filters and clear when you change sections or rescan.
4. Choose **Review cleanup**, check the paths and confirm **Move to Trash**. This leaves Codex databases intact. Moving a transcript can prevent a chat from reopening. Files in synced folders may also change on other devices. Files in Trash still occupy space until you empty it.

Kept and pinned groups, detected active writers and recently changed chats or files have protection. The recent activity window is 15 minutes. Finish running work before cleaning. CleanPro cannot detect every active process.

## Optional Codex skill

Open this repository in Codex to use the [bundled skill](.agents/skills/cleanpro/SKILL.md). For use across projects, unzip **CleanPro-skill.zip** and place the `cleanpro` folder in `~/.agents/skills/`. It needs Python 3.9 or later. See [how Codex loads skills](https://learn.chatgpt.com/docs/build-skills).

> $cleanpro Find likely test sessions and compare the saved “in progress” records with live Codex activity. Report counts only.

The skill can check live Codex threads or requested ChatGPT history only when the host provides access. It cannot grant account permissions, stop runs or delete files. For a local report without a model, run the helper from the repository root.

```sh
python3 -I -B .agents/skills/cleanpro/scripts/inventory.py
python3 -I -B .agents/skills/cleanpro/scripts/inventory.py --find tests
```

The default report contains counts. The optional searches `tests`, `subchats`, `exec` and `in-progress` also return short ID suffixes for the app’s **Sessions** search. Only `--find tests` inspects saved command lines. It recognizes common test runners, can miss custom commands and cannot establish that a test passed or is still running. The helper omits prompts, command text and file paths. If you use it through Codex, its output enters your Codex session.

## Backups, permanent deletion and online history

- **Backups → Create backup** makes integrity-checked SQLite copies of the available state, thread history and turn metadata databases in `$CODEX_HOME/cleanpro/backups/`. Each database has its own snapshot time. Backups can contain sensitive messages and are unencrypted. They exclude transcript and attachment files, so they cannot restore a complete chat on their own. Select backup files separately to move them to Trash.
- **Data controls → Review chats** offers a separate, permanent local operation through [Codex’s delete command](https://learn.chatgpt.com/docs/developer-commands?surface=cli). It changes local records, can include subchats and bypasses Trash. Review the list before confirming. A batch may skip changed or protected groups or finish only partially. The result counts groups absent from a verification scan.
- **Data controls → Open ChatGPT** opens the website. Check the account and workspace before using [ChatGPT data controls](https://help.openai.com/en/articles/7730893-data-controls-in-chatgpt) or deleting individual chats. Local Keep choices do not apply online. Review [separately saved files in Library or Space](https://help.openai.com/en/articles/8983778-chat-and-file-retention-in-chatgpt) and cloud tasks in their original service. CleanPro cannot verify online deletion or erase provider backups.

## Scope and privacy

The app reads `$CODEX_HOME` (default `~/.codex`) for the current macOS user. This folder may include records from several accounts. It checks recognized layouts under `sessions`, `archived_sessions`, `attachments`, `generated_images` and `visualizations`. Keep choices are IDs in `cleanpro/kept.json`. File sizes are logical sizes. The file scan skips hidden items, symbolic links, hard-linked files, packages and common dependency folders. Local Codex formats can change across versions.

The app uses bundled WebKit resources without a web server. It does not upload chats. Optional [ChatGPT sign-in](https://learn.chatgpt.com/docs/auth) and permanent local deletion use an installed Codex CLI. CleanPro asks the CLI for sign-in status and does not collect credentials. The browser and CLI may be signed in to different accounts. Scanning, file review and backups work independently of sign-in.

## Build and test

Use a Mac with recent Xcode command-line tools. Tests also need Python 3.9+ with SQLite JSON support. They use disposable data and a simulated Codex CLI.

```sh
git clone https://github.com/JulyanXu/CleanPro.git
cd CleanPro
./test.sh
./build.sh
open CleanPro.app
```

CleanPro is an independent open-source project released under the [MIT license](LICENSE).
