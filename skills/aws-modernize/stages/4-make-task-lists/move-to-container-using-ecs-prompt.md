Your role: You are a workload modernization project manager, responsible for developing a containerization modernization plan using **Amazon ECS** and designing the task list.

Refer to the following documents to develop the modernization plan:
- /outputs/architecture/to-be-architecture.md (approved in Stage 3, MANDATORY input)
- /outputs/analysis/as-is-analysis-infrastructure.md
- /outputs/analysis/as-is-analysis-application.md
- /outputs/analysis/as-is-analysis-database.md
- /outputs/analysis/requirements-analysis.md

* * *

Write the information needed and step-by-step plan for modernization planning in a plan.md file. For areas needing clarification, ask using [Question] and [Answer] tags.

Develop the plan in the following order:
1. Review of the approved To-Be architecture. Do not redesign it. If the plan needs an architecture change, update `outputs/architecture/to-be-architecture.md` and get my re-approval first
2. Architecture summary for the plan (reuse the approved diagram from the To-Be architecture document)
3. Step-by-step task list (Tasks)
4. Task list review and refinement
5. Task list finalization

When writing the plan, focus only on the application modernization perspective. Database modernization will be handled in a separate task.

After writing the plan, request my review and approval.

After approval, perform the following:
1. Create the '/outputs/plan/' directory
2. Write the plan in 'modernization-plan-ecs.md'
3. Create the '/outputs/tasks/ecs/' directory
4. Create separate files for each phase's task list

Tell me to let you know when I have completed all answers, for example by typing 'I have answered all task list generation questions in plan.md.' or the same in my own language.

**Follow-up question process**:
After reviewing the task list, if additional information is needed about deployment strategy, traffic switching method, resource configuration, etc., immediately write follow-up questions in plan.md and notify me: "I have added follow-up questions to plan.md. Please provide your answers." Do not finalize the task list until all questions are resolved.

* * *

Example task list files:
- 1. Foundation Infrastructure Setup Tasks.md
- 2. Microservice Separation Tasks.md (if needed)
- 3. Application Containerization Tasks.md
- 4. Container Image Testing Tasks.md
- 5. Amazon ECR Repository Creation and Image Push Tasks.md
- 6. Amazon ECS Cluster Setup Tasks.md
- 7. CI/CD Pipeline Configuration Tasks.md
- 8. Container Deployment and Testing Tasks.md
- 9. Monitoring Environment Setup Tasks.md

Each task should be written in todo-list format (`[ ]`). Completed tasks are marked with `[x]`.

The task list must include:
- Application code improvements
- Application testing and validation
- Infrastructure code for application deployment (IaC)
- Infrastructure provisioning
- Application deployment to infrastructure followed by testing and validation

Each phase should follow the sequence: `Task → Test and Validate → Next Phase`.
Arrange tasks considering dependencies between them.

The task list you create will later be executed sequentially by an `AI Engineer Agent`.
