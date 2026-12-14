# Architecture Design Stage Guide

## Purpose
Guide AI through designing the To-Be architecture based on As-Is analysis and requirements, with best practice compliance and customer approval.

---

## Objectives
- Design target architecture with architecture diagram
- Apply AWS best practices (Well-Architected, Modernization Strategies)
- Identify and document exceptions with justifications
- Determine infrastructure provisioning approach (IaC vs CLI)
- Define production cutover strategy (if production environment)
- Obtain customer approval before proceeding to task generation

---

## Inputs
- `outputs/analysis/as-is-analysis-application.md`
- `outputs/analysis/as-is-analysis-database.md` (if applicable)
- `outputs/analysis/as-is-analysis-infrastructure.md`
- `outputs/analysis/requirements-analysis.md`

## Outputs
- `outputs/architecture/to-be-architecture.md` — AI working document (Mermaid, source of truth)
- `outputs/architecture/to-be-architecture.svg` — AWS-branded main diagram embedded in the .md, generated once **post-approval** via the `aws-diagram-design` skill (Mermaid-only if the skill is unavailable; Phase-workflow SVG only on user request)

---

## Design Process (5 Steps)

### Step 1: Review All Analysis Documents

Load and review all Stage 1 and Stage 2 outputs:
- Current technology stack, dependencies, configuration
- Current infrastructure, network, security setup
- Current database setup (if applicable)
- Business goals, technical goals, constraints, NFRs
- Scope (in/out), success criteria
- **Target environment type** (development/staging/production)
- Known constraints (security regulations, hardcoded dependencies, etc.)

---

### Step 2: Confirm Constraints and Decisions

**2-1: Present known constraints**

Present the constraints identified in Stage 1-2 to the user:
```
Based on the analysis, the following constraints were identified:
1. [Constraint from As-Is analysis]
2. [Constraint from requirements]
...

Are there additional constraints that could affect the architecture design?
(e.g., fixed ports, external API certificate methods, immutable config file paths)
```

Wait for user confirmation before proceeding.

**2-2: Infrastructure provisioning method selection**

Present trade-offs and let the user choose:

```
Infrastructure Provisioning Method:

A) IaC (AWS CDK / Terraform)
   + Reproducible, version-controlled, code review, rollback
   - Requires tool installation and learning curve

B) AWS CLI / API
   + Fast setup, no additional tooling, low barrier
   - Not easily reproducible, manual state tracking

Choose A or B.
```

**If IaC selected — gather existing environment info**:
- Existing IaC environment (already using CDK/Terraform?)
- IaC tool and version in use
- State management method (Terraform Cloud / S3 backend / CDK context)
- Dedicated IaC Git repository and structure
- Existing conventions (naming, directory structure, module patterns, tagging)
- CI/CD integration (auto-deploy on IaC changes?)
- If existing environment: align with their conventions. If none: propose best practices.
- **Stack separation**: "How are your CDK Stacks / Terraform modules organized? Can you modify a specific scope quickly without affecting others?"
  - If well-separated: follow existing structure
  - If monolithic or unclear: propose modular Stack separation (see `references/infrastructure-as-code.md` > Stack Separation Guide)

**If CLI selected**: Document that CLI commands will be recorded for potential future IaC conversion.

**2-3: Fill remaining gaps**

If any information needed for architecture decisions is still missing, ask minimal targeted questions.

---

### Step 3: Design To-Be Architecture with Best Practice Rationale

**3-0: Identify sensitive information and plan Secrets Manager integration**

Before designing, identify all sensitive data from the analysis documents:
- DB credentials (username, password, connection strings)
- API keys and tokens (external service integrations)
- TLS/SSL certificates and private keys
- Any secrets currently stored in environment variables, .env files, or config files

**Design principle**: All sensitive information must use AWS Secrets Manager by default.
- ECS: Use `secrets` field in Task Definition for native integration
- EKS: Use External Secrets Operator or CSI Secrets Store driver
- IaC: Reference secrets via ARN, never hardcode values
- If legacy code cannot be modified immediately, document as ⚠️ exception with migration plan

Design the architecture following best practices by default, incorporating all known constraints.

**For each major decision, explain the rationale inline**:
```
## Network Architecture

Containers are placed in Private Subnets with traffic routed through ALB.
→ Rationale: Blocking direct external access and routing traffic only through
  ALB is an AWS security best practice (Well-Architected Security Pillar).
```

**For items where best practices cannot be followed due to constraints**:
```
⚠️ Environment variables are used instead of Secrets Manager.
  → Best Practice: Manage sensitive data via Secrets Manager
  → Constraint: Legacy code depends on .env file (identified in Stage 1 analysis)
  → Mitigation: Gradual migration to Parameter Store recommended
  → Is this constraint correct? [Yes / No]
```

**Best practice reference scope** (adapt based on architecture type):
- **Well-Architected 6 Pillars**: Operational Excellence, Security, Reliability, Performance Efficiency, Cost Optimization, Sustainability
- **Modernization Strategies**: 7Rs alignment
- **Service-specific**: Container BP, Database migration BP, Networking BP

**Architecture diagram**:
- The .md is the **single architecture document** — no separate HTML deliverable
- During design iterations AND the approval presentation (Step 2–5): use **Mermaid only** in the .md — cheap to regenerate, and the approval gate is presented without waiting for diagram rendering
- Show all components (VPC, subnets, ECS/EKS, ALB, RDS, etc.), data flow, and integration points
- **Required network detail** (both in the Mermaid overview where practical, and MANDATORY in the final SVG):
  - Subnet names **with CIDR blocks and AZs** as zone sublabels (e.g., `Public subnets · 10.0.1.0/24 (az-a) · 10.0.2.0/24 (az-b)`)
  - **Internet Gateway and NAT Gateway** as explicit nodes on the traffic path
  - **Security groups** as dashed boundaries (AWS convention: `#DD344C` dashed, text label only) around the resources they protect, labeled with the SG name and key allowed flows (e.g., `alb-sg: 80 from 0.0.0.0/0`)
  - **NACL** as a zone sublabel on each subnet when non-default (e.g., `NACL: default (allow all)` may be a single footnote if all subnets use the default)
- **After the customer approves** (Step 5 APPROVED): generate the AWS-branded SVG **once on the frozen design** with the **`aws-diagram-design` skill** and embed it in the .md (see below). Post-approval generation eliminates rework from approval feedback and does not block the customer's review
- **Default scope: the main To-Be architecture diagram only.** The Phase Workflow is a simple flowchart that Mermaid renders well — generate a branded SVG for it only if the user asks

**Mermaid renderer-safety rules (MANDATORY — prevents broken/overlapping boxes in IDE and Git previews)**:
- **Max 2 levels of subgraph nesting** (e.g., VPC → subnet). A third level (e.g., subnet → ECS cluster) frequently causes child nodes to overflow their parent box — represent the cluster as a label on the subnet subgraph or on the node itself instead
- **Keep subgraph titles short** (< ~40 chars). Move IDs, CIDRs, and option lists into body text (§4) — long titles inflate the title row and squeeze children out of the box
- **Never draw an edge to/from a subgraph itself** (e.g., `CP --> ECS` where ECS is a subgraph) — target a concrete node inside it. Subgraph-targeted edges distort the layout engine's box sizing
- **Prefer `flowchart LR`** with `direction LR` inside the outer subgraph for architecture diagrams — vertical (`TB`) stacking of wide Korean/CJK labels is the most common overflow trigger
- Keep node labels ≤3 lines; move detail to the document body
- Detail lives in §4 — the Mermaid diagram is a structural overview, not a spec sheet

**Final SVG diagram generation (aws-diagram-design skill — once, after approval)**:

> Token/time note: skill-quality SVG costs ~50x Mermaid in tokens and ~10 minutes of wall-clock per diagram (coordinate design + large markup emission + verification). That is why it runs once, post-approval, on the frozen design, and only for the main architecture diagram by default.

Check skill availability first: `aws-diagram-design` is a separate, optional skill. It is available when it appears in your assistant's list of available skills. Paths below that start with `aws-diagram-design/` are inside that skill's directory.

**If the skill is available (preferred)**:
1. Load the skill's `SKILL.md` and follow its Mermaid import flow (`aws-diagram-design/references/import-mermaid.md`):
   - Run `python3 aws-diagram-design/scripts/mermaid_extract.py` on the Mermaid source from the .md file to get the structural digest (nodes, edges, containers)
   - **Redraw, never convert** — keep the content (components, relationships, grouping, direction), discard Mermaid's automatic layout
2. Choose the **Architecture** visual type (`aws-diagram-design/references/type-architecture.md`); set dials size `doc-wide`, detail **`faithful`** (≤24 nodes, zoned — required to carry the network detail above: CIDRs, IGW/NAT, SG boundaries), audience `mixed`
3. Use **official AWS Architecture Icons** for all named AWS services (ECS, EKS, ALB, RDS, S3, etc.) and VPC/subnet zone conventions per `aws-diagram-design/references/primitive-aws-icons.md`
4. Respect the skill's complexity budget (max 9 nodes / 12 arrows) — if the architecture exceeds it, split into overview + per-domain detail diagrams
5. Produce the diagram as a **standalone .svg file** directly (per the `aws-diagram-design/references/export.md` output contract): XML declaration, `xmlns`, `viewBox`, `<title>`/`<desc>` accessibility pair, `local()`-only Amazon Ember `@font-face`. Save next to the .md: `to-be-architecture.svg`
6. **Validate in a single pass**: `verify-geometry.py` + XML parse check, **plus a zone-label clearance check** — for every zone, EVERY header text line (title AND sublabels such as CIDR rows) must sit ≥16px above the top edge of the first enclosed node or boundary (the skill's zone-label margin rule; `verify-geometry.py` does NOT catch this because zone labels have no mask rect). Run a headless-browser render check only if the checks report findings or the user reports a visual defect — do not loop screenshot-fix cycles by default
7. Embed at the top of the .md diagram section with `![...](./to-be-architecture.svg)`, keeping the Mermaid source below the image as the text-diffable working copy
8. Report the fidelity ledger to the user: what was merged, collapsed, or split relative to the Mermaid source
9. If post-approval changes occur later (e.g., Stage 5 findings), update the Mermaid first and regenerate the SVG only when re-presenting for re-approval

**If the skill is NOT available (fallback)**:
- Keep Mermaid-only diagrams in the .md (they follow the renderer-safety rules above, so they render cleanly)
- Note in the audit log that the skill was unavailable and recommend installing it: `https://github.com/masangbeom/aws-diagram-design`

**Consistency rule**: The .md Mermaid diagram remains the source of truth. If the architecture changes after customer feedback, update the Mermaid source first, then regenerate the affected SVG from it.

**Phase-level workflow diagrams (MANDATORY)**:

In addition to the overall architecture diagram, include a workflow diagram showing the modernization phases and what changes at each phase. This gives the customer visibility into the execution plan.

```
Required diagrams:
1. Overall To-Be Architecture Diagram — Final target state (all components)
2. Phase Workflow Overview — Mermaid flowchart showing phase sequence and dependencies
3. Per-Phase Architecture Snapshots — For each major phase, show which resources
   are created/modified in that phase (highlight new resources vs existing)
```

Example Phase Workflow Overview (Mermaid):
```mermaid
flowchart TD
    P1[Phase 1: Foundation Infrastructure\nVPC, Subnets, SG, IAM, ECR] --> P2[Phase 2: Frontend Deployment\nS3, CloudFront]
    P1 --> P3[Phase 3: Backend Containerization\nDockerfile, Build, Test]
    P3 --> P4[Phase 4: Container Image Test\nLocal test, Security scan]
    P4 --> P5[Phase 5: Green Environment\nECS Cluster, Service, Green ALB]
    P5 --> P6[Phase 6: CI/CD Pipeline\nCodePipeline, CodeBuild]
    P5 --> P7[Phase 7: Monitoring\nCloudWatch, Alarms]
    P7 --> P8[Phase 8: Testing & QA\nIntegration test, Customer QA]
    P8 --> P9[Phase 9: Traffic Cutover\nCanary/Blue-Green, Rollback plan]
```

Each per-phase snapshot should clearly mark:
- 🟢 New resources created in this phase
- 🔵 Existing resources (unchanged)
- 🟡 Resources modified in this phase

**Compliance Matrix** (exceptions only):

Only list items where best practices could NOT be followed:

| Item | Best Practice | Current Decision | Constraint | Mitigation |
|------|--------------|-----------------|------------|------------|
| Secrets management | Secrets Manager | Environment variables | Legacy .env dependency | Gradual Parameter Store migration |

Items that follow best practices are already explained inline in the architecture document.

---

### Step 4: Production Environment Cutover Strategy

**Only if target environment is production** (identified in Stage 1 analysis).

Present cutover options with trade-offs for the user to choose:

```
Your workload targets a production environment.
A safe cutover strategy is needed. Options based on your workload characteristics:

A) Green ALB (new ALB with separate endpoint)
   + Complete isolation, independent testing
   - Additional ALB cost, DNS management needed

B) ALB Listener rule routing
   + Single ALB, path/header-based routing
   - Shared ALB, more complex routing rules

C) Route53 subdomain (e.g., green.example.com)
   + Clean separation, easy DNS switching
   - Requires Route53 hosted zone management

D) API Gateway URI path routing
   + Fine-grained control, canary support
   - Additional API Gateway cost, latency

[Explain why each option is/isn't suitable for this specific workload]

Choose an option.
```

After user selection, include in the architecture:
- Green environment setup details
- QA/test procedure on Green endpoint
- Rollback criteria and procedure
- Pre-cutover checklist (data consistency, performance, security)
- **IaC impact analysis**: List which Stacks/modules need modification during cutover
  - If 3+ Stacks require changes → ⚠️ warn user and review Stack separation
  - Document the expected IaC change scope in the architecture document
- **Rollback period plan**: Ask user "How long should the rollback period be?" (default: 1 week)
  - List resources to retain during rollback period (EC2 Stop, AMI, source DB, Green ALB)
  - Include rollback period in the architecture document

**If not production**: Skip this step, note in document.

---

### Step 5: Customer Review and Approval

Present the complete architecture document for review:
1. Architecture overview with rationale for each decision
2. Architecture diagrams (Mermaid at approval time; AWS-branded SVG generated and embedded post-approval)
3. Compliance Matrix (exceptions with justifications)
4. Cutover strategy (if production)
5. Provisioning method and conventions

**Approval gate**:
```
# 🔍 Checkpoint: To-Be Architecture Design

## Architecture Summary
[Key decisions and rationale]

## Exceptions
[Number] items could not follow best practices due to constraints.
All exceptions have documented justifications and mitigations.

## Next Steps
Upon approval, task lists will be generated based on this architecture.

Please review and type 'APPROVED' to proceed to Stage 4 (Task Generation).
```

**CRITICAL**: Do NOT proceed to Stage 4 without explicit approval.

If user provides feedback → modify architecture → re-present for approval.

---

## Integration with Other Guides

### Reference During Design
- `references/modernization-strategy.md` — Pattern selection (7Rs)
- `references/container-orchestration-selection.md` — ECS vs EKS
- `references/traffic-cutover-strategy.md` — Cutover patterns
- `references/infrastructure-as-code.md` — IaC best practices
- `references/container-best-practices.md` — Container design
- `references/database-migration.md` — DB migration patterns

### Ensure Alignment
- Architecture decisions consistent with requirements
- Constraints properly reflected
- Provisioning method aligned with team capabilities
- Cutover strategy appropriate for environment type
