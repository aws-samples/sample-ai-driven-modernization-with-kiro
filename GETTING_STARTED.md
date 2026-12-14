# Getting Started Guide

This guide walks you through starting a workload modernization with the `aws-modernize` skill.

## Prerequisites

### 1. Required tools
- [ ] One AI coding assistant: **Claude Code**, **Codex CLI**, or **Kiro CLI**
- [ ] **AWS CLI** configured (verify with `aws sts get-caller-identity`)
- [ ] **Code repository** accessible (Git clone ready)

### 2. Optional tools (needed in Stage 5~6)
- [ ] Docker installed (for containerization)
- [ ] IaC tool: AWS CDK (`cdk --version`) or Terraform (`terraform --version`)
- [ ] DB connection info (for DB migration)

### 2-1. Optional skill (Stage 3 — AWS-branded architecture diagrams)
- [ ] [aws-diagram-design](https://github.com/masangbeom/aws-diagram-design) skill installed in your assistant

With the skill installed, the approved To-Be architecture is rendered as an AWS-branded SVG diagram (official AWS Architecture Icons, VPC/subnet zone conventions, security-group boundaries) embedded in `outputs/architecture/to-be-architecture.md`. Without it, diagrams fall back to Mermaid only.

### 3. Input document preparation (optional)
Preparing these documents in advance speeds up the analysis. **If not prepared, the assistant collects the necessary information via Q&A.**

- `docs/project-info.md` — Project basic information (AWS account, region, code repository, etc.)
- `docs/modernization-requirements.md` — Modernization requirements

Templates and scenario examples ship inside the skill, in `templates/` and `examples/` of the installed skill directory. Ask the assistant to copy a template into `docs/` if you prefer to fill it in yourself.

`docs/project-info.md` can hold account and repository details. Keep it out of version control.

## Install

Create a dedicated workspace directory, separate from the application repositories. The assistant clones each repository into `source-code/<repo>/` and creates `docs/`, `outputs/`, `infrastructure/` and `plan.md` there. One workspace can cover several applications that you modernize together.

> Version 2 is in development on the `v2` branch and has no release yet. Until the first release, install from a clone:
>
> ```bash
> git clone -b v2 https://github.com/aws-samples/sample-ai-driven-modernization-with-kiro.git
> ./sample-ai-driven-modernization-with-kiro/install.sh --harness claude --project /path/to/my-modernization
> ```

macOS, Linux, or WSL:

```bash
mkdir my-modernization && cd my-modernization
curl -fsSL https://github.com/aws-samples/sample-ai-driven-modernization-with-kiro/releases/latest/download/install.sh \
  | sh -s -- --harness claude
```

Windows PowerShell:

```powershell
mkdir my-modernization; cd my-modernization
& ([scriptblock]::Create((irm https://github.com/aws-samples/sample-ai-driven-modernization-with-kiro/releases/latest/download/install.ps1))) -Harness claude
```

Replace `claude` with `codex`, `kiro`, a comma-separated list, or `all`. Add `--mcp` (`-Mcp`) to register the optional MCP servers. See the [README](README.md#what-the-installer-writes) for every option.

Check the result:

```bash
curl -fsSL https://github.com/aws-samples/sample-ai-driven-modernization-with-kiro/releases/latest/download/install.sh \
  | sh -s -- --doctor
```

## Start

Run your assistant from the workspace directory and invoke the skill.

| Assistant | Start | Invoke |
|---|---|---|
| Claude Code | `claude` | `/aws-modernize` |
| Codex CLI | `codex` | `$aws-modernize` |
| Kiro CLI | `kiro-cli` | `/aws-modernize` |

If the assistant was already open when you installed, start a new session so it picks up the skill.

Kiro CLI loads workspace skills and steering files with its default agent. A custom agent needs `skill://.kiro/skills/*/SKILL.md` and `file://.kiro/steering/**/*.md` in its `resources` to see them.

The assistant scans the `outputs/` directory to detect current progress:
- **New start**: Checks the `docs/` files and guides you from Stage 1
- **Resume**: Detects previous Stage outputs and proposes the next Stage

## Step-by-step flow

```
Stage 1: As-Is Analysis (Application, DB, Infrastructure)
  ↓
Stage 2: Requirement Analysis
  ↓
Stage 3: To-Be Architecture Design → Customer approval required
  ↓
Stage 4: Modernization Planning (choose ECS / EKS / DB)
  ↓
Stage 5: Pre-Execution Validation
  ↓
Stage 6: Task Execution
```

After each Stage is complete, the assistant proposes the next Stage. Respond with "Please proceed."

### Context reset between Stages (optional)

If conversation history from previous Stages has accumulated significantly, AI reasoning quality may degrade. If you notice response quality declining, reset the context with your assistant's command for a cleared or new conversation, for example `/clear`.

After resetting, invoke `aws-modernize` again. The assistant loads the previous Stage's output documents and continues where you left off.

## Modernization scenario selection (Stage 4)

| Scenario | Best for |
|----------|----------|
| **Amazon ECS** | Simple container orchestration, AWS-native, quick start |
| **Amazon EKS** | Kubernetes standard, complex workloads, multi-cloud considerations |
| **Managed DB** | Data reliability first priority, Aurora/RDS migration |

## Example references

The installed skill directory holds `docs/` writing examples in `examples/`:

- **E-Commerce Platform**: 3-tier web application modernization
- **SaaS Platform**: Background Worker optimization
- **Healthcare System**: AWS cloud modernization

## Jumping to a specific Stage

To start a specific Stage instead of following the proposed order, name it when you invoke the skill:

```
/aws-modernize Start Stage 3 (To-Be Architecture Design)
```

Prerequisites and approval gates still apply. For example, Stage 4 needs an approved To-Be architecture.

## Important notes

- ✅ Provide accurate information when the assistant asks
- ✅ Review and approve plans before execution
- ✅ Validate after each step completion
- ❌ Do not allow the assistant to make arbitrary assumptions
- ❌ Do not execute multiple stages at once

## Update and remove

- **Update**: run the installer again. Files you changed are copied to `.aws-modernize-backup/` first.
- **Remove**: run the installer with `--uninstall --harness <list>` (`-Uninstall -Harness <list>` on Windows). Your `outputs/`, `docs/` and `source-code/` stay.

## Next steps

- [Prompt Engineering Guide](skills/aws-modernize/references/prompt-engineering.md): How to write prompts
- [Modernization Guidelines](skills/aws-modernize/references/modernization-guidelines.md): Modernization principles
- [Example Projects](skills/aws-modernize/examples/): Various scenario references
