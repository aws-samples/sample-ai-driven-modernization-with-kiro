# AI-Driven Modernization Skill (`aws-modernize`)

An agent skill that guides the step-by-step modernization of a legacy workload onto AWS managed services. It runs in Claude Code, Codex CLI and Kiro CLI from one shared set of files.

## Overview

`aws-modernize` packages an AI-driven modernization methodology as a skill. Your AI coding assistant leads the work from analysis to planning and task execution, and you approve each transition.

> 💡 This skill provides a starting point and guidelines for the modernization process. Actual modernization outcomes may vary depending on workload complexity, team capabilities, and infrastructure environment. We recommend expert review at each stage.

**Modernization scenarios**:
- Container orchestration (Amazon ECS / EKS)
- Managed database migration (Aurora / RDS)
- Infrastructure as Code (IaC)
- CI/CD pipeline setup

**Key objectives**:
- Improve availability
- Traffic handling via Auto Scaling
- Ensure data reliability
- Operational efficiency

## Supported assistants

| Assistant | Install with | Start | Invoke |
|---|---|---|---|
| Claude Code | `--harness claude` | `claude` | `/aws-modernize` |
| Codex CLI | `--harness codex` | `codex` | `$aws-modernize` |
| Kiro CLI | `--harness kiro` | `kiro-cli` | `/aws-modernize` |

## Quick Start

### Prerequisites

**Required**:
- One of the assistants above
- AWS CLI configured (verify with `aws sts get-caller-identity`)
- Source code accessible (Git clone ready)

**Optional (needed in Stage 5~6)**:
- Docker (for containerization)
- IaC tool: AWS CDK (`cdk --version`) or Terraform (`terraform --version`)
- DB connection info (for DB migration)

### 1. Install the skill into a workspace

Create a dedicated workspace directory, then run the installer from it. Do not use an application's own repository as the workspace. The assistant clones each application repository into `source-code/<repo>/` and writes all output documents to the workspace, so one workspace can cover several applications that you modernize together.

> Version 2 is in development on the `v2` branch and has no release yet. Until the first release, use the clone method at the end of this step.

macOS, Linux, or WSL:

```bash
mkdir my-modernization && cd my-modernization
curl -fsSL https://github.com/aws-samples/sample-ai-driven-modernization-with-kiro/releases/latest/download/install.sh \
  | sh -s -- --harness claude,codex,kiro
```

Windows PowerShell:

```powershell
mkdir my-modernization; cd my-modernization
& ([scriptblock]::Create((irm https://github.com/aws-samples/sample-ai-driven-modernization-with-kiro/releases/latest/download/install.ps1))) -Harness claude,codex,kiro
```

List only the assistants you use. `all` selects all three.

From a clone of this repository, without a release:

```bash
git clone -b v2 https://github.com/aws-samples/sample-ai-driven-modernization-with-kiro.git
./sample-ai-driven-modernization-with-kiro/install.sh --harness claude --project /path/to/my-modernization
```

### 2. Start the workflow

Open your assistant in the workspace and invoke the skill:

```
/aws-modernize
```

Codex CLI uses `$aws-modernize`. The assistant greets you, shows the six stages, and starts Stage 1. If you do not have the input documents ready, it collects the information by Q&A.

For details, see the [Getting Started Guide](GETTING_STARTED.md).

## What the installer writes

A project install writes these paths, relative to the workspace:

| Assistant | Skill | Always-on rules |
|---|---|---|
| Claude Code | `.claude/skills/aws-modernize/` | `.claude/rules/aws-modernize.md` |
| Codex CLI | `.agents/skills/aws-modernize/` | A marked block in `AGENTS.md` |
| Kiro CLI | `.kiro/skills/aws-modernize/` | `.kiro/steering/aws-modernize.md` |

- The skill directory is the same for every assistant: [`skills/aws-modernize/`](skills/aws-modernize/).
- The always-on rules are a short text ([`harness/rules.md`](harness/rules.md)). It tells the assistant to load the skill for modernization work and keeps the audit, no-skip and approval rules in force after a context reset.
- An existing `AGENTS.md` keeps your content. The installer only adds, replaces or removes the block between its two marker lines.
- If you changed installed files, the next install or uninstall first copies them to `.aws-modernize-backup/` in the workspace.

### Installer options

| `install.sh` | `install.ps1` | Meaning |
|---|---|---|
| `--harness <list>` | `-Harness <list>` | `claude`, `codex`, `kiro`, or `all`, separated by commas |
| `--project <dir>` | `-Project <dir>` | Workspace to install into. Default: the current directory |
| `--global` | `-Global` | Install the skill under your home directory for all projects. Writes no always-on rules |
| `--mcp` | `-Mcp` | Also register the optional MCP servers. With uninstall: remove them |
| `--doctor` | `-Doctor` | Check an installation |
| `--uninstall` | `-Uninstall` | Remove what the installer wrote for the given assistants |
| `--version <x.y.z>` | `-Version <x.y.z>` | Install a specific release |
| `--from <dir>` | `-From <dir>` | Install from a directory that holds the release files (offline) |

To update, run the installer again. To check an installation, run it with `--doctor`.

The installer verifies the SHA-256 checksum of the downloaded archive against the release's `checksums.txt` and installs nothing on a mismatch.

### Optional MCP servers

`--mcp` registers these servers with each selected assistant, using the assistant's own CLI. All of them start read-only.

| Name | Server |
|---|---|
| `awslabs-aws-documentation` | AWS Documentation MCP Server |
| `awslabs-cdk` | AWS CDK MCP Server |
| `awslabs-terraform` | Terraform MCP Server |
| `awslabs-eks` | Amazon EKS MCP Server |
| `awslabs-ecs` | Amazon ECS MCP Server |
| `playwright` | Playwright MCP |

- Claude Code and Kiro CLI store them in the workspace (`.mcp.json`, `.kiro/settings/mcp.json`). Codex CLI stores them in your user configuration, so they apply to all projects.
- A server that is already registered under the same name is left as it is.
- The catalogue is [`harness/mcp-servers.txt`](harness/mcp-servers.txt). The AWS servers need `uvx`, and Playwright needs `npx`.
- The workflow does not depend on these servers.

### Optional skill (Stage 3 — AWS-branded architecture diagrams)

With the separate [aws-diagram-design](https://github.com/masangbeom/aws-diagram-design) skill installed in your assistant, the approved To-Be architecture gets an AWS-branded SVG diagram embedded in the architecture document. Without it, diagrams fall back to Mermaid only.

## Workflow

| Stage | What happens |
|---|---|
| 1. As-Is Analysis | Assess the current state of the application, database, and infrastructure |
| 2. Requirement Analysis | Organize modernization requirements and set priorities |
| 3. To-Be Architecture Design | Design the To-Be architecture with AWS best practices, a Compliance Matrix, and a production cutover strategy. Customer approval is required before the next stage |
| 4. Modernization Planning | Build task lists for one scenario: Amazon ECS, Amazon EKS, or managed database migration |
| 5. Pre-Execution Validation | Tool and access testing, then risk analysis of the task lists |
| 6. Task Execution | The assistant executes the task list sequentially |

After each stage the assistant proposes the next one. You confirm with a short reply.

## Output structure

The assistant creates these in the workspace:

```
docs/               # Your input documents (optional)
source-code/        # Cloned source code
infrastructure/     # Generated IaC code
plan.md             # Working plan with questions and answers
outputs/
├── audit.md        # Audit log of every action and decision
├── analysis/       # As-is and requirement analysis results
├── architecture/   # To-Be architecture document and diagram
├── plan/           # Modernization plan
├── validation/     # Pre-execution validation reports
└── tasks/          # Step-by-step task lists
    ├── ecs/
    ├── eks/
    └── database/
```

`docs/project-info.md` can hold account and repository details. Keep it out of version control.

## Example projects

[`skills/aws-modernize/examples/`](skills/aws-modernize/examples/) shows how to write the input documents (`project-info.md`, `modernization-requirements.md`) for three scenarios:

- **E-Commerce Platform**: 3-tier → Containers + Microservices
- **SaaS Platform**: Background Worker modernization
- **Healthcare System**: AWS cloud modernization

Templates for both documents are in [`skills/aws-modernize/templates/`](skills/aws-modernize/templates/).

## Migrating from version 1 (the Kiro prompt set)

Version 2 replaces the clone-and-run layout of version 1, which is the `main` branch of this repository.

| Before | Now |
|---|---|
| Clone the repository and work inside it | Install the skill into any workspace |
| `kiro-cli chat`, then `/agent swap modernization-agent` | `kiro-cli`, then `/aws-modernize` |
| `.kiro/steering/`, `.kiro/guides/`, `.kiro/skills/`, `prompts/` | One skill directory: `SKILL.md`, `stages/`, `guides/`, `references/` |
| MCP servers in the agent file, EKS server with write access | Optional `--mcp`, all servers read-only |
| Templates in `docs/`, examples in `examples/` | Inside the skill: `templates/`, `examples/` |

An existing workspace keeps working. Install the skill into it and invoke `/aws-modernize`: the assistant detects progress from `outputs/`. Stage 5 now reads two report files, `automatic-validation-report.md` and `risk-analysis-report.md`, which are the names the Stage 5 prompts always wrote.

## Repository layout

```
skills/aws-modernize/     # The skill, the single source for every assistant
├── SKILL.md              # Orchestrator: rules, stage routing, reference index
├── stages/               # Stage prompts and stage guides (1~6)
├── guides/               # Must-load guides: quality gates, readiness checklist, templates
├── references/           # On-demand references: containers, IaC, DB migration, testing
├── templates/            # Input document templates
└── examples/             # Input document examples
harness/
├── rules.md              # Always-on rules text
└── mcp-servers.txt       # Optional MCP server catalogue
install.sh                # Installer for macOS, Linux, WSL
install.ps1               # Installer for Windows
scripts/package-release.sh
tests/
```

## Development

```bash
tests/validate-skill.sh      # Static checks on the skill
tests/test-install.sh        # install.sh against temporary directories

scripts/package-release.sh dist
pwsh -NoProfile -File tests/test-install.ps1 -Dist dist   # install.ps1
```

The tests need no network and no assistant CLI.

### Releasing

1. Update `VERSION`.
2. Run `scripts/package-release.sh dist`.
3. Publish the files in `dist/` as the assets of a GitHub release tagged `v<VERSION>`, for example `gh release create "v$(cat VERSION)" dist/*`.

The one-line install commands download `install.sh` or `install.ps1` from the latest release. The installers download `aws-modernize.tar.gz` or `aws-modernize.zip` and `checksums.txt` from the same release. To publish from a different repository, set `AWS_MODERNIZE_REPO=owner/repo` when installing, or change the default at the top of both installers.

## Technology stack

- **Containers**: Docker, Amazon ECR
- **Orchestration**: Amazon ECS / Amazon EKS
- **Database**: Amazon Aurora / Amazon RDS
- **IaC**: AWS CDK / Terraform
- **CI/CD**: AWS CodePipeline, AWS CodeBuild, AWS CodeDeploy
- **Monitoring**: Amazon CloudWatch

## Design principles

1. **Sequential execution**: Analysis → Design → Implementation
2. **Step-by-step validation**: Immediate validation after each task completion
3. **Production quality**: Security, high availability, cost optimization considered
4. **Data integrity**: Backup required before migration, rollback plan established

## Contributing

This project was created to share various modernization scenarios. Please contribute if you have new examples or improvements.

## Security

See [CONTRIBUTING](CONTRIBUTING.md#security-issue-notifications) for more information.

## License

This library is licensed under the MIT-0 License. See the [LICENSE](LICENSE) file.
