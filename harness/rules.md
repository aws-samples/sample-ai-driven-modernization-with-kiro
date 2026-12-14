## AWS modernization workflow (aws-modernize)

This workspace uses the `aws-modernize` skill to modernize a workload onto AWS.

- Load the `aws-modernize` skill before you act when the user asks to start, continue, or check modernization work, or when the request concerns files under `outputs/` that this workflow created.
- While that work is in progress, these rules hold on every turn, including after a context reset:
  - Log every action, and the user's own words verbatim, in `outputs/audit.md`.
  - Do not skip a sub-step of a stage without the user's approval.
  - Do not start the next stage without the user's confirmation.
- The skill holds the full rules. If its content is no longer in your context, load the skill again.
