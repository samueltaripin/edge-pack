# Edge Pack

[![License](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)

Edge Pack is a set of modular platform software packages that installs key
functionality for your operating system, including graphics, media, edge AI,
networking, and manageability. Install Edge Pack with the interactive
text-based installer (TUI), the installer CLI, or the native APT package
management process.

Edge Packs are grouped into technical domain areas so you can install the
capabilities needed for a particular system or workload.

<p align="center">
	<a href="https://docs.openedgeplatform.intel.com/dev/platform-software/edge-pack/index.html">
		<img src="https://img.shields.io/badge/Launch%20Web%20UI-0068B5?style=for-the-badge&labelColor=0068B5" alt="Launch the Edge Pack Web UI" />
	</a>
</p>

>📌 **Note:** 
> Edge Pack is currently available as a technical preview for evaluation purposes, we do not
> recommend this early version for use in production environments.


## What Edge Pack Provides

- **Base profiles** — the validated core package set for a given platform and OS, forming the required foundation before any add-on can be installed
- **Add-on profiles** — optional package groups layered on top of a base profile, each enabling a specific Intel platform capability
- **Platform and OS validation** — every profile and add-on is validated against specific hardware models, Ubuntu versions, and kernels, so only combinations Intel has tested are offered
- **Compatibility checks** — conflicting or unsupported combinations are flagged before anything is installed

### Base Profiles

| Profile         | Name                    | Description                                   |
|-----------------|-------------------------|-----------------------------------------------|
| `intel-edge-base-standard` | Intel Edge Base Profile | Enables core Intel graphics/media packages, including the platform-enablement Dynamic Kernel Module Support driver and AI Compute Runtime engine for Ubuntu LTS |
| `intel-edge-base-realtime` | Intel Edge Base Realtime Profile | Enables core base funtionality with realtime features for Ubuntu26.04 LTS |

### Add-on Profiles

| Profile | Name | Description |
|-----------------|---------------|---------------------------------------------------------|
| `intel-edge-media-ffmpeg` | FFmpeg | FFmpeg multimedia framework with Intel GPU support |
| `intel-edge-media-gst` | GStreamer | GStreamer multimedia framework with Intel GPU support |
| `intel-edge-npu` | NPU | Enables Intel's Neural Processing Unit (NPU) technology on edge platforms. |
| `intel-edge-manageability` | Manageability | Enables Intel® vPro® manageability on edge platforms. |
| `intel-edge-ipu` | IPU | Enables Intel's Image Processing Unit (IPU) technology on Edge platforms. |
| `intel-edge-tsn` | TSN | Enables Intel's Time-Sensitive Networking (TSN) technology on Edge platforms. |


## Supported Platforms

| Ecosystem | Support |
|---|---|
| Platform | Intel Panther Lake (PTL), Intel Wildcat Lake (WCL) |
| Linux Distro | Fresh Ubuntu 24.04.5.1 (Desktop), Ubuntu 26.04.1 (Desktop) |
| Kernel | Ubuntu Kernel 7.0+ generic |

Currently, Edge Pack supports fresh Ubuntu Desktop LTS 24.04.5.1 (Noble) and LTS 26.04.1 (Resolute) installations,
deployed on Intel® Core™ Ultra Series 3 (formerly codenamed as Panther Lake) and
Intel® Core™ Series 3.
See [system requirements](./get-started/system-requirements.md) for more details.

### Supported SKUs

| Platform | Supported SKUs (CPU model) |
|---|---|
| Intel Panther Lake (PTL) | 315, 322, 325, 325H, 332, 335, 336H, 338H, 345H, 355, 355H, 356H, 358H, 360, 365, 366H, 368H, 375H, 386H, 388H |
| Intel Wildcat Lake (WCL) | 304, 305, 310, 320, 330, 350 |

## Getting Started

Choose the target system and installation method in the
[interactive installation selector](docs/user-guide/get-started.md).
It generates commands for the selected Ubuntu release, installation method,
profile, and add-ons directly from the same manifest used by the installer.

Three installation methods are available:

| Method | Best for | Guide |
| --- | --- | --- |
| TUI installer | Guided, interactive installations | [Install with the TUI](docs/user-guide/get-started/install-tui.md) |
| Installer CLI | Automation with installer compatibility checks | [Install with the installer CLI](docs/user-guide/get-started/install-cli.md) |
| APT | Native package management and provisioning workflows | [Install with APT](docs/user-guide/get-started/install-apt.md) |

The TUI installer is recommended for most users. It detects the platform and OS,
then guides you through profile selection, add-ons, a summary, and installation
progress.

Public installations use <https://apt.repos.intel.com/edgepack/> and the
[public GitHub releases](https://github.com/open-edge-platform/edge-pack/releases).

See the [Get Started guide](docs/user-guide/get-started.md) for a comparison of the
methods and the [system requirements](docs/user-guide/get-started/system-requirements.md).
To convert a supported Ubuntu Desktop installation to a console-only system, see the
[headless Ubuntu guide](docs/user-guide/ubuntu-desktop-remove-display.md).

The following video demonstrates the Edge Pack TUI installer workflow:

https://github.com/user-attachments/assets/ef562165-f427-434d-a472-1244b3e430f6

## Test in a Virtual Machine with Claude Code or GitHub Copilot CLI

You can try Edge Pack in a disposable Ubuntu 26.04 VM and roll it back between
tests instead of re-flashing the device.

> 📌 **Note:** The VM tests the software installation only. No GPU, NPU, IPU, TSN,
> or vPro hardware is passed through. Do a final validation on a freshly
> installed supported device.

### Prerequisites

- An x86_64 Linux host with virtualization enabled (`/dev/kvm` exists)
- `sudo` access, network access, and Python 3 with PyYAML (`python3-yaml`)
- Capacity for a VM with 4 vCPUs, 8 GB RAM, and up to 80 GB of disk
- A Claude Code account or a GitHub Copilot subscription

Run all host commands from the repository root.

### Step 1: Create the VM

```bash
bash edgepack-skills/skills/edgepack-vm/scripts/vm-agent.sh up
```

The first run downloads several GB, installs the host and guest packages, and may
ask for your `sudo` password. On an unsupported host CPU, it makes the VM report
a supported one (`--spoof-cpu`), which does not validate platform support.

When the VM is ready, you get a shell inside it. Type `exit` to return to the
host; the VM keeps running.

### Step 2: Install an agent in the VM

Choose one, or run both commands to install both:

```bash
bash edgepack-skills/skills/edgepack-vm/scripts/vm-agent.sh prepare claude
bash edgepack-skills/skills/edgepack-vm/scripts/vm-agent.sh prepare copilot
```

### Step 3: Launch the agent

```bash
bash edgepack-skills/skills/edgepack-vm/scripts/vm-agent.sh connect claude
# or
bash edgepack-skills/skills/edgepack-vm/scripts/vm-agent.sh connect copilot
```

Sign in on the first launch:

- **Claude Code:** open the URL it shows and paste the code back.
- **Copilot CLI:** run `/login`, then enter the one-time code at the URL shown.

### Step 4: Use the Edge Pack skills

You are now in the agent inside the VM, with the repository at `~/edge-pack`.
For example, ask:

```text
Is this system supported by Edge Pack?
```

See the [Edge Pack AI Skills guide](README-AI-SKILLS.md) for the available skills
and prompts.

### Reset or stop the VM

Exit the agent, then run these on the host:

```bash
# Restore the clean VM and copy the current repository into it
bash edgepack-skills/skills/edgepack-vm/scripts/vm-agent.sh up --reset

# Shut down the VM
bash edgepack-skills/skills/edgepack-vm/scripts/vm-agent.sh up --stop
```

A reset opens a VM shell again (type `exit` to leave it) and removes the agents
and their sign-ins, so repeat steps 2 and 3.

If you already use an agent in this repository on the host, you can instead ask it
to "set up the Edge Pack test VM"; see the
[`edgepack-vm` skill](edgepack-skills/skills/edgepack-vm/SKILL.md).

## Verify the Edge Pack Skills

The [`edgepack-verify` skill](edgepack-skills/skills/edgepack-verify/SKILL.md)
runs the evals of the other Edge Pack skills inside the test VM with Claude Code
and GitHub Copilot CLI, then reports which ones failed. It needs the
[VM prerequisites](#prerequisites) above.

> 📌 **Note:** Verification resets the test VM. Unsaved work in it is lost.

### Step 1: Build the VM

Do this once per machine, from the repository root:

```bash
bash edgepack-skills/skills/edgepack-vm/scripts/vm-agent.sh up
```

When the VM shell opens, type `exit`.

### Step 2: Export the agent tokens

For GitHub Copilot, create a fine-grained personal access token:

1. Open [GitHub's fine-grained token settings](https://github.com/settings/personal-access-tokens/new).
2. Name the token, choose an expiration, and enable **Copilot Requests** under
	**Account permissions**.
3. Generate the token. In the host terminal, enter it when prompted:

	```bash
	read -rs -p "GitHub token: " COPILOT_GITHUB_TOKEN; echo
	export COPILOT_GITHUB_TOKEN
	```

The token is not displayed while you enter it. For Claude Code, obtain a token
with `claude setup-token` and export it in the same terminal:

```bash
read -rs -p "Claude token: " CLAUDE_CODE_OAUTH_TOKEN; echo
export CLAUDE_CODE_OAUTH_TOKEN
```

Set only one to test only that agent; the other is reported as skipped. Run the
next step in the same terminal so it inherits the token. The tokens are not saved
in the VM. Do not commit them or paste them into a chat.

### Step 3: Run the verification

In the same terminal, start your agent from the repository root:

```bash
claude   # or: copilot
```

Then ask:

```text
verify edge pack skill
```

You can also run it without an agent on the host:

```bash
python3 edgepack-skills/skills/edgepack-verify/scripts/verify.py
```

By default, this tests both agents when their tokens are set. To test only
GitHub Copilot CLI, run:

```bash
python3 edgepack-skills/skills/edgepack-verify/scripts/verify.py --agent copilot
```

Use `--agent claude` to test only Claude Code, or add `--skill edgepack-detect`
to test one skill.

### Step 4: Read the report

The report and a log for each case are saved under
`~/.local/share/edgepack-vm/verify/<timestamp>/`.

| Result | Meaning |
|---|---|
| PASS | The skill behaved as its eval expects |
| FAIL | The skill did not behave as expected |
| ERROR | The agent or VM did not run, so the skill was not judged |
| UNGRADED | State checks passed, but the assertions could not be graded |
| SKIPPED | Not tested |

Cases that need other hardware or simulated conditions are skipped. A passing run
does not validate GPU, NPU, IPU, TSN, or vPro hardware, and does not validate
platform support when the CPU name is spoofed.

## Contribute

Read the [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines on submitting issues and pull requests.
See [Maintaining the Installation Selector](docs/edgepack-installer-files/README.md)
when changing installation metadata or the Web UI.

## Community and Support

For support, submit your bug report and feature request to [Github Issues](https://github.com/open-edge-platform/edge-pack/issues).

## License Information

Edge Pack is licensed under the [MIT License](LICENSE.txt).
