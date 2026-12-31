---
name: edgepack-vm
description: Create, reset, or connect to the disposable Ubuntu 26.04 test VM for Edge Pack, set up Claude Code or GitHub Copilot CLI inside it, and move the current session into it. Use when the user wants to test Edge Pack in a VM, run end-to-end install tests without re-flashing, or continue working with Claude or Copilot inside the VM.
version: 0.1.0
license: "MIT"
metadata:
  author: "Edge Pack Team"
  tags: [edge-pack, vm, kvm, testing, claude-code, copilot-cli]
  languages: [bash]
  data-classification: public
---

# Edge Pack test VM

`scripts/launch-vm.sh` (repo root) builds the VM. `scripts/vm-agent.sh` in this skill's directory sets up and reaches an agent inside it. Run it on the machine that hosts the VM, from the repo root.

Below, `$SKILL` is this skill's directory (`${CLAUDE_SKILL_DIR}` in Claude Code, otherwise the folder holding this file), and `AGENT` is `claude` or `copilot`. Use the one the user asked for; if they did not say, ask, suggesting the one you are.

## First, check where you are

If `hostname` prints `edgepack-vm`, you are already inside the VM. Do not run either script; continue the task here.

## 1. Create or start the VM

```bash
bash $SKILL/scripts/vm-agent.sh up
```

Always start the VM with `up`, even if it is already running, not with `launch-vm.sh` directly. On an unsupported host CPU, `up` adds `--spoof-cpu` without asking; tell the user, and report that platform support and hardware are not validated.

- If `~/.local/share/edgepack-vm/provisioned` is missing, this is the first build. It takes a long time and may ask for the sudo password, which you cannot type: give the user the command with the real absolute path to run in their own terminal. It leaves them in a shell inside the VM, so tell them to type `exit` and then let you know it finished.
- Otherwise run it yourself. It exits without opening a shell when there is no TTY.

## 2. Install the agent in the VM

```bash
bash $SKILL/scripts/vm-agent.sh prepare AGENT
```

Both agents can be installed in the same VM. Add `--use-token` only if the user asks and has exported the token:

- `claude`: `CLAUDE_CODE_OAUTH_TOKEN`, from `claude setup-token`.
- `copilot`: `COPILOT_GITHUB_TOKEN`, a fine-grained personal access token with the "Copilot Requests" permission.

The token is stored inside the VM. Never ask the user to paste a token or key into the chat, and never copy credential files from the host.

## 3. Switch to the VM

A running session cannot move itself, and you cannot take over the user's terminal. Ask which they want:

**A. Move this conversation into the VM.** Only to the same agent. The transcript, including any secrets shown in it, is copied to the VM, so confirm first.

```bash
bash $SKILL/scripts/vm-agent.sh handoff AGENT SESSION_ID
```

- Claude Code: the session ID is `${CLAUDE_SESSION_ID}`.
- Copilot CLI: ask the user to run `/session` and give you the ID. Moving sessions between machines is not officially documented, so say it may fail and offer B.
- Copilot Chat in VS Code: not possible; offer B or C.

Give the user the command it prints, then tell them to `/exit` here.

**B. Fresh session in the VM.** Give the user:

```bash
bash $SKILL/scripts/vm-agent.sh connect AGENT
```

**C. Stay in this session and drive the VM.** Run each command in the VM, not on the host:

```bash
bash $SKILL/scripts/vm-agent.sh exec 'cd ~/edge-pack && uname -r'
```

For A and B, print the commands with the real absolute path. Without `--use-token`, the user signs in on first launch: Claude shows a URL and takes a pasted code; in Copilot, run `/login` and enter the one-time code at the URL shown.

## Repeat a test

`bash $SKILL/scripts/vm-agent.sh up --reset` restores the clean snapshot and re-copies the repo. It erases the agents, their sign-ins and history from the VM, so confirm first, then run `prepare` again.

## Stop the VM

When the user wants to shut the VM down, confirm first because it ends any session open inside it, then run:

```bash
bash $SKILL/scripts/vm-agent.sh up --stop
```

The disk is kept, and `up` starts the VM again.

## Limits

No GPU, NPU, IPU, TSN or vPro hardware reaches the VM. Report those as untested.
