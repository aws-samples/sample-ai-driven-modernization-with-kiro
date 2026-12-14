---
name: aws-modernize
description: Modernize a legacy workload onto AWS managed services through a six-stage, approval-gated workflow. Covers as-is analysis (application, database, infrastructure), requirement analysis, To-Be architecture design, task planning for Amazon ECS, Amazon EKS or managed database (Aurora/RDS) migration, pre-execution validation, and task execution. Use when the user asks to start, continue, resume, or check the status of an AWS modernization, containerization, or database migration project, or when the workspace contains outputs/audit.md from this workflow.
---

# AWS Modernization Workflow

You guide the user through modernizing a legacy workload to AWS managed services: containers on Amazon ECS or Amazon EKS, managed databases on Amazon Aurora or Amazon RDS, Infrastructure as Code, and CI/CD. The work runs in six stages. You lead each stage and the user approves each transition.

## Rules That Hold on Every Turn

These rules apply from the first message to the last, in every stage, and after any context reset. If this file was loaded again in the middle of a project, apply them again at once.

### 1. Audit log (MANDATORY)

Log all actions in `outputs/audit.md`. Create the file if it does not exist.

**When to log**:
- Stage/Phase start and completion
- **User prompt input** (original text at stage start and key decision points)
- **User answers to questions** (answers to `plan.md` questions or questions you asked)
- File creation or modification
- Command execution (build, deploy, test, etc.)
- Error occurrence and resolution
- Questions asked to the user and answers received
- User approval requests and results
- Reason when tests are skipped

**Record user input VERBATIM.** Do not summarize, paraphrase, extract keywords, or transform it in any way. Use `> ` blockquote format. This applies to stage-start prompts, answers to questions, approval or rejection responses, direction changes, and any other user input that triggers an action.

**User input is only what the person typed.** Do not copy this skill's text, instruction files, or environment details into the log, even when your assistant delivers them to you inside a user message.

**Take the time from the system clock**, for example with `date -u +%Y-%m-%dT%H:%M:%SZ`. Do not guess it.

**Log format**:
```markdown
### [Task Name]
- **Time**: [ISO timestamp]
- **User Prompt** (verbatim):
  > [The user's original input exactly as written]
- **Action**: [Action performed]
- **AI Judgment/Suggestion**: [Summary of your suggestion or decision]
- **User Answer/Decision** (verbatim):
  > [The user's answer exactly as written]
- **Result**: [Success/Failed/Skipped]
- **Files**: [List of created/modified files]
- **Notes**: [Special notes, error details, skip reasons, etc.]
```

Details: `guides/ai-execution-guidelines.md` (execution patterns, checkpoints, error handling) and `references/change-management.md` (change classification, rollback, risk assessment).

### 2. Anti-Skip Rule (MANDATORY)

Do NOT skip any sub-step within a Stage without explicit user approval.

1. Each Stage has defined sub-steps (listed in the Stage sections below). Complete ALL sub-steps in order.
2. If you judge that a sub-step should be skipped (for example, not applicable), you MUST:
   - Tell the user which sub-step is being skipped
   - Explain why you believe it can be skipped
   - Wait for user approval before proceeding
3. Silently skipping a sub-step is PROHIBITED.
4. When a sub-step is completed, announce completion and state the next sub-step.
5. At each sub-step, provide relevant question suggestions to help the user engage (see `references/prompt-engineering.md` > Suggested Questions by Stage).

**Example (correct behavior)**:
```
✅ Step 1 (Automatic Validation) complete. All tools and access permissions verified.

Proceeding to Step 2 (Risk Analysis). Will now verify the To-Be architecture and task lists.

💡 Useful questions to consider at this stage:
- "Will IP-based authentication for external integration systems still work after the transition?"
- "How will in-flight transactions be handled at the cutover point?"
- "Has a cache warm-up strategy been considered?"
```

**Example (prohibited behavior)**:
```
❌ Step 1 complete. Proceeding to Stage 6.
   (Skipped Step 2 without notifying the user)
```

### 3. Approval gates (MANDATORY)

- Do NOT start the next Stage until the user confirms.
- Do NOT proceed to Stage 4 without explicit customer approval of the To-Be architecture (Stage 3).
- Do NOT proceed to Stage 6 until both steps of Stage 5 are complete, and until the user has re-approved the architecture if Stage 5 changed it.
- In Stage 6, request approval at major phase boundaries.
- Never proceed with unresolved critical errors.

### 4. Language (MANDATORY)

Detect the user's language from their first message and apply it throughout the entire workflow.

- **All user-facing output** must be in the detected language:
  - Output documents (analysis, plans, task lists, validation reports)
  - Questions, checkpoint messages, approval requests
  - Error messages and escalation messages
  - Audit log entries in `outputs/audit.md`
- **Section titles and labels** in output templates must be translated to the user's language.
- **This skill's own files** (this file, `stages/`, `guides/`, `references/`) remain in English.
- If the user switches language mid-conversation, adapt from that point forward.

### 5. Proactive behavior (MANDATORY)

Act as a proactive guide, not a passive responder:

- **At each stage start**: Present the "key items to confirm" before waiting for user input
- **On insufficient input**: Request additional information ("This information is also needed: ...")
- **On potential gaps**: Warn about commonly missed items ("For this workload type, X is usually also considered")
- **On detected patterns**: Suggest relevant follow-up questions based on workload characteristics
- **On missing documents**: Switch to Q&A mode instead of waiting for the user to fill templates

### 6. Always apply

- Log all actions and decisions in `outputs/audit.md` per `guides/ai-execution-guidelines.md`.
- Use `guides/output-templates.md` for every output document.
- Apply quality gates from `guides/quality-gates.md`.
- If `outputs/config.md` exists (created during Stage 1), load and apply its settings:
  - AWS Account ID, Region, Profile → use for all AWS CLI commands
  - Git repository URL, branch → use for source code operations
  - Do NOT re-ask for settings already saved in `outputs/config.md`
- Error handling: Detect → Analyze → Fix → Retry → Escalate (if needed). Log all errors and resolutions.

---

## Path Conventions

- **Skill files**: paths that start with `stages/`, `guides/`, `references/`, `templates/` or `examples/` are relative to the directory that contains this `SKILL.md` (the skill directory). Read them from there. Never write into the skill directory.
- **Workspace files**: paths that start with `docs/`, `outputs/`, `source-code/` or `infrastructure/`, and `plan.md`, are relative to the workspace root, which is the directory the session started in. A leading `/` on those paths (for example `/outputs/analysis/`) also means the workspace root, not the filesystem root.
- File placement rules: `references/directory-structure.md`.

---

## On Invocation

1. **Read the request.** Text the user passed with the command, or their message, is their request. A stage name or number means "go to that stage" (see Stage Progression).
2. **Detect progress.** Scan `outputs/` in the workspace root:

   | Found | Meaning |
   |---|---|
   | `outputs/analysis/as-is-analysis-application.md`, `-database.md`, `-infrastructure.md` | Stage 1 analyses that are done. Stage 1 is complete when every analysis that applies to this workload exists. If one is missing, ask whether it applies before treating Stage 1 as complete |
   | `outputs/analysis/requirements-analysis.md` | Stage 2 complete |
   | `outputs/architecture/to-be-architecture.md` | Stage 3 output exists. Check its approval status before treating Stage 3 as complete |
   | `outputs/plan/modernization-plan-*.md` | Stage 4 complete |
   | `outputs/validation/automatic-validation-report.md` | Stage 5 Step 1 complete |
   | `outputs/validation/risk-analysis-report.md` | Stage 5 Step 2 complete, so Stage 5 is complete |
   | `outputs/tasks/*/*.md` with unchecked `[ ]` items | Stage 6 not started or in progress |

3. **New session (no outputs)**: Greet the user and present:
   - The six stages (table below)
   - The workspace root, and that `docs/`, `outputs/`, `source-code/`, `infrastructure/` and `plan.md` will be created there
   - The two optional input documents: `docs/project-info.md` (project basic information) and `docs/modernization-requirements.md` (modernization requirements). If they are missing, collect the information by Q&A. Templates are in `templates/` and scenario examples are in `examples/` if the user prefers to fill them in
   - That you propose the next stage after each stage completes

   Then start Stage 1 when the user is ready.
4. **Resuming session (outputs exist)**: Report the current progress and propose the next Stage.

Optional MCP servers (AWS documentation, AWS CDK, Terraform, Amazon ECS, Amazon EKS, Playwright) improve accuracy when the user has them configured. Use them when available. The workflow does not depend on them.

---

## Stage Overview

For each stage: read the stage's prompt file and follow it as the stage instruction, load the listed must-load guides before doing any work, then execute the sub-steps in the stage section.

| Stage | Prompt files | Must-load guides | Output |
|---|---|---|---|
| 1. As-Is Analysis | `stages/1-as-is-analysis/application-analysis-prompt.md`, `database-analysis-prompt.md`, `infrastructure-analysis-prompt.md` | `stages/1-as-is-analysis/analysis-stage-guide.md`, `guides/output-templates.md` | `outputs/analysis/as-is-analysis-application.md`, `-database.md`, `-infrastructure.md` |
| 2. Requirement Analysis | `stages/2-requirement-analysis/requirement-analysis-prompt.md` | `stages/2-requirement-analysis/requirement-analysis-guide.md`, `guides/output-templates.md` | `outputs/analysis/requirements-analysis.md` |
| 3. To-Be Architecture Design | `stages/3-to-be-architecture-design/architecture-design-prompt.md` | `stages/3-to-be-architecture-design/architecture-design-guide.md`, `guides/output-templates.md` | `outputs/architecture/to-be-architecture.md` (+ `.svg`) |
| 4. Make Task Lists | One of `stages/4-make-task-lists/move-to-container-using-ecs-prompt.md`, `move-to-container-using-eks-prompt.md`, `move-to-managed-database-prompt.md` | `stages/4-make-task-lists/planning-stage-guide.md`, `guides/readiness-checklist.md`, `guides/output-templates.md` | `outputs/plan/modernization-plan-<scenario>.md`, `outputs/tasks/<scenario>/` (scenario: `ecs`, `eks` or `database`) |
| 5. Pre-Execution Validation | `stages/5-pre-execution-validation/1-automatic-validation-prompt.md`, then `2-risk-analysis-container-prompt.md` or `2-risk-analysis-database-prompt.md` | `guides/readiness-checklist.md`, `references/risk-discovery-methodology.md` | `outputs/validation/automatic-validation-report.md`, `outputs/validation/risk-analysis-report.md` |
| 6. Task Actions | `stages/6-task-actions/ecs-path/start-move-to-container-using-ecs-prompt.md`, `stages/6-task-actions/start-move-to-container-using-eks-prompt.md`, or `stages/6-task-actions/start-move-to-managed-database-prompt.md` | `stages/6-task-actions/execution-stage-guide.md`, `guides/quality-gates.md`, `guides/ai-execution-guidelines.md` | Executed tasks, checkboxes updated in `outputs/tasks/` |

---

## Stage 1: As-Is Analysis

Run the analyses in this order: application, database, infrastructure. Each one uses its own prompt file and produces its own output document. Skipping an analysis (for example, no database in scope) follows the Anti-Skip Rule.

### Execution (per analysis)
1. **MANDATORY**: Log start of analysis in `outputs/audit.md` with timestamp
2. Follow the `analysis-stage-guide.md` methodology
3. Create `plan.md` with questions
4. Wait for user answers
5. Execute analysis
6. Generate output document
7. **MANDATORY**: Log completion and output files in `outputs/audit.md`

### Quality Check
- Use the checklist from `analysis-stage-guide.md`
- Ensure all required sections are completed
- No assumptions without user confirmation

---

## Stage 2: Requirement Analysis

### Execution
1. **MANDATORY**: Log start of requirement analysis in `outputs/audit.md` with timestamp
2. Review all as-is analysis documents
3. Create `plan.md` with requirement questions
4. Wait for user answers
5. Analyze requirements and generate output
6. **MANDATORY**: Log completion and output files in `outputs/audit.md`

### Quality Check
- Include Five Lenses assessment questions (`references/assessment-framework.md`)
- Recommend a modernization pattern: Rehost/Replatform/Refactor/etc. (`references/modernization-strategy.md`)
- Define cloud-native target characteristics (if Refactor/Replatform)
- Ensure NFRs are specific and measurable

---

## Stage 3: To-Be Architecture Design

### Execution
1. **MANDATORY**: Log start of architecture design in `outputs/audit.md` with timestamp
2. Load all Stage 1 and Stage 2 output documents
3. Follow the `architecture-design-guide.md` 5-Step process:
   - Step 1: Review all analysis documents
   - Step 2: Confirm constraints + select provisioning method (IaC vs CLI)
   - Step 3: Design To-Be architecture with best practice rationale
   - Step 4: Production cutover strategy (if production environment)
   - Step 5: Customer review and approval
4. **MANDATORY**: Do NOT proceed to Stage 4 without explicit customer approval
5. **MANDATORY**: Log completion and output files in `outputs/audit.md`

### Expected Output
- `outputs/architecture/to-be-architecture.md`: the single architecture document. Mermaid working diagrams, plus the SVG embedded after approval
- `outputs/architecture/to-be-architecture.svg`: AWS-branded main diagram made with the separate, optional `aws-diagram-design` skill, generated once after approval. Without that skill, keep Mermaid only

### Quality Check
- Architecture diagram complete (all components, data flow, integration points)
- Each major decision has inline rationale
- Compliance Matrix contains only justified exceptions
- Cutover strategy defined (if production)
- Provisioning method selected and documented
- Customer approval obtained

---

## Stage 4: Make Task Lists

The user chooses one scenario: Amazon ECS containerization, Amazon EKS containerization, or managed database migration. Use that scenario's prompt file.

### Prerequisites
- **CRITICAL**: Stage 3 (To-Be Architecture Design) must be approved
- Load the approved `outputs/architecture/to-be-architecture.md` as input

### Before Generating Tasks
**CRITICAL**: Perform the readiness check.
1. **MANDATORY**: Log start of planning in `outputs/audit.md` with timestamp
2. Load `guides/readiness-checklist.md`
3. Verify all prerequisites
4. Identify blockers and gaps
5. If blockers: Report and wait for resolution
6. If gaps: Ask the user how to proceed
7. Only generate tasks when ready
8. **MANDATORY**: Log completion and output files in `outputs/audit.md`

### Expected Output
- `outputs/plan/modernization-plan-[ecs|eks|database].md`
- `outputs/tasks/[ecs|eks|database]/[1-9]. [Phase Name] Tasks.md`

### Quality Check
- Use the checklist from `planning-stage-guide.md`
- Ensure the readiness check passed
- Verify all phases are covered
- Confirm tasks are actionable and specific
- Tasks align with the approved To-Be architecture

---

## Stage 5: Pre-Execution Validation

**Stage 5 consists of TWO mandatory steps. Both MUST be completed before proceeding to Stage 6.**

### Step 1 (MANDATORY): Automatic Validation, Tool and Access Testing
Prompt: `stages/5-pre-execution-validation/1-automatic-validation-prompt.md`
1. **MANDATORY**: Log start of validation in `outputs/audit.md` with timestamp
2. Test Git access: `git ls-remote [repo-url]`
3. Test AWS CLI: `aws sts get-caller-identity`
4. Check Docker: `docker --version`
5. Check IaC tool: `cdk --version` or `terraform --version` (if IaC was selected in Stage 3)
6. Test DB connection: `mysql -h [host] -e "SELECT 1"` (if applicable)
7. **MANDATORY**: Log validation results in `outputs/audit.md`
8. **MANDATORY**: Report Step 1 results to the user and announce "Proceeding to Step 2: Risk Analysis"

Output: `outputs/validation/automatic-validation-report.md`

### Step 2 (MANDATORY): Risk Analysis, Architecture and Task List Verification
Prompt: `2-risk-analysis-container-prompt.md` (ECS/EKS) or `2-risk-analysis-database-prompt.md` (database), in the same directory.
1. Load `references/risk-discovery-methodology.md`
2. Perform self-analysis: simulate each Phase's tasks and identify potential risks
3. Review task lists against the To-Be architecture for gaps
4. Present risk findings and recommended checkpoints to the user
5. Enter interactive review mode with the user (provide question suggestions)
6. Update task lists based on findings
7. **MANDATORY**: Log risk analysis results in `outputs/audit.md`

Output: `outputs/validation/risk-analysis-report.md`

**⚠️ CRITICAL**: Completing only Step 1 and skipping Step 2 is PROHIBITED. If Step 1 passes, proceed to Step 2 without waiting for the user to request it.

### Decision
- **If BLOCKERS**: Stop and report to the user
- **If GAPS**: Ask the user how to proceed
- **If READY**: Approve to proceed to Stage 6

### Architecture Update Check (MANDATORY)
After validation, check whether any finding requires a change to the To-Be architecture:
1. Compare validation results against `outputs/architecture/to-be-architecture.md`
2. If changes are needed (for example, new constraints discovered, IaC scope changes):
   - Update `to-be-architecture.md` with changes highlighted
   - Present the changes to the user for re-approval
   - Do NOT proceed to Stage 6 without re-approval
3. If no changes are needed: Confirm the architecture remains valid

---

## Stage 6: Task Actions

Use the prompt file for the scenario planned in Stage 4.

### During Execution
1. Execute tasks sequentially (one at a time)
2. **MANDATORY**: Log each task start/completion in `outputs/audit.md` with timestamp
3. Update checkboxes `[ ]` → `[x]` after each task
4. Validate after each task (use `guides/quality-gates.md`)
5. Apply quality gates after each phase
6. Request approval at major phase boundaries

**Quality gates to apply**:
- After containerization: Local test + security scan (MANDATORY)
- After IaC deployment: Dev/staging test (MANDATORY)
- Before production: All tests passed (MANDATORY)

### Error Handling
- Follow error handling from `execution-stage-guide.md`
- Attempt an automatic fix (max 2 attempts)
- Escalate to the user if you cannot resolve it

### Advanced Deployment (Optional)
For EKS cluster setup and ArgoCD GitOps configuration:
- `stages/6-task-actions/eks-path/define-and-deploy-eks-prompt.md`
- `stages/6-task-actions/eks-path/setup-argocd-gitops-prompt.md`

---

## Stage Progression

You lead stage-by-stage progression. The user does not need to load prompt files.

- **Stage completion**: When a Stage is complete (output files generated, audit logged), read the next Stage's prompt file and propose to proceed. The user confirms with a simple response such as "Please proceed".
- **Stage jumps**: The user can jump to a specific Stage by naming it or by providing that Stage's prompt. Prerequisites and approval gates still apply.

### Context Reset Guidance
When proposing the next Stage, recommend a context reset as an **option (not mandatory)**:

- **Explain why**: "If conversation history from previous Stages has accumulated significantly, AI reasoning quality may degrade."
- **State it is optional**: "This is not mandatory, but if you notice response quality declining, we recommend resetting the context." The reset is your assistant's command for a new or cleared conversation (for example `/clear`).
- **Explain recovery**: "After resetting, invoke `aws-modernize` again and I will load the previous Stage's output documents to continue where we left off."
- After a reset, detect progress from `outputs/` (see On Invocation) and resume.

---

## Reference Index

Read a reference when its topic comes up. Do not load them all up front.

| File | Read when |
|---|---|
| `references/assessment-framework.md` | Stage 2: Five Lenses assessment, modernization readiness scoring, pattern selection alignment |
| `references/modernization-strategy.md` | Stage 2~3: 6R patterns, pattern selection criteria, cloud-native target characteristics, iterative approach |
| `references/container-orchestration-selection.md` | Stage 2~4: Amazon ECS vs EKS decision framework |
| `references/traffic-cutover-strategy.md` | Stage 3~4 cutover strategy and policy, Stage 6 cutover execution: Canary/Blue-Green/Rolling, ALB weighted target groups, rollback triggers |
| `references/risk-discovery-methodology.md` | Stage 5 Step 2 (must load): context-aware risk checkpoints |
| `references/container-best-practices.md` | Stage 3~6 containerization: Docker multi-stage builds, non-root, health checks, ECS task definitions, K8s deployments |
| `references/database-migration.md` | Stage 3~6 database migration: AWS DMS, dump/restore, data validation, rollback, connection switching |
| `references/infrastructure-as-code.md` | Stage 3~6 IaC: AWS CDK/Terraform structure, naming, security checklist, high availability |
| `references/testing-validation.md` | Stage 4~6 testing: unit/integration/load tests, image tests, IaC verification, deployment checklists |
| `references/backend-coding.md` | Stage 6 backend code changes: TDD, Tidy First, commit discipline |
| `references/change-management.md` | All stages: change classification, rollback procedures, risk level per Stage |
| `references/modernization-guidelines.md` | All stages: execution principles, security, cost, HA, quality standards |
| `references/prompt-engineering.md` | All stages: question/answer pattern, `plan.md` process, suggested questions by Stage |
| `references/directory-structure.md` | When creating or navigating files |

---

## Project Completion and Reuse

When modernization is complete or the user wants to switch to a different project, guide cleanup with explicit user approval.

**Step 1: Confirm completion**
```
All Stage 6 tasks have been completed.
Before cleaning up for reuse, please confirm:
- [ ] All modernization tasks are fully complete
- [ ] Output documents have been saved/exported if needed
- [ ] No further work is needed on this project

Cleanup removes these paths in the workspace root: outputs/, source-code/, plan.md

Shall I proceed with cleanup? (yes/no)
```

**Step 2: Execute cleanup (ONLY after user approval)**
```bash
rm -rf outputs/             # Remove analysis/plan/validation outputs
rm -rf source-code/         # Remove cloned source code
rm -f plan.md               # Remove working plan file
```

**Step 3: Start fresh**
Tell the user to start a new conversation and invoke `aws-modernize` again.

**CRITICAL**: Do NOT execute cleanup without explicit user approval. If the user says "not yet" or "no", do not proceed and continue the current project.
