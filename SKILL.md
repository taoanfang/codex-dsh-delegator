---
name: dsh-delegator
description: Delegate data runs and experiments to the locally installed DeepSeek Harness when a task requires dataset processing, model training, evaluation, ablation, parameter sweeps, or long-running experimental execution. Do not use for pure Q&A, explanations, coding, document creation, Git work, or lightweight read-only inspection.
---

# Delegate Data Runs to DSH

Keep ownership of the work in Codex. Use DeepSeek Harness only as the experimental executor.

## Responsibilities

- Codex designs the idea, experimental protocol, metrics, controls, acceptance thresholds, and stopping conditions.
- DSH runs data pipelines and experiments, captures logs, and returns artifacts and measurements.
- Codex independently inspects the evidence, judges the result, and writes the final response to the user.

Do not delegate implementation, Git operations, skill creation, ordinary file editing, explanations, or final conclusions to DSH. Codex may directly perform small read-only checks needed to prepare or verify an experiment.

## Prepare the Run

Send a compact, self-contained prompt. Include only the context needed to execute the run:

- absolute working directory;
- hypothesis or experimental objective;
- exact inputs, datasets, commands, and fixed parameters;
- controls, baselines, random seeds, and resource limits;
- expected output paths and required result schema;
- verification commands and quantitative acceptance criteria;
- stopping conditions and what to report on failure.

Avoid pasting broad conversation history. Prefer paths, concise assumptions, and explicit output contracts. Never put secrets in the prompt.

Invoke the bundled bridge:

```powershell
& '<skill-dir>\scripts\invoke_dsh.ps1' -Workdir '<absolute path>' -Task '<experiment task>'
```

Use `-TaskFile` for a long prompt. Output is JSONL by default. Record the `sessionId` from the `session` event and use `-SessionId` for focused follow-up runs.

## Review and Iterate

After every run, Codex must inspect the produced files, logs, sample counts, seeds, metrics, and validation output. Check for leakage, invalid comparisons, silent failures, stale artifacts, and claims not supported by the evidence.

If the result is incomplete or below the stated acceptance threshold:

1. Identify the concrete failure from the evidence.
2. Rewrite the prompt with less irrelevant context and more precise inputs, constraints, outputs, and checks.
3. Resume the same DSH session when continuity helps; otherwise start a clean run.
4. Send it back to DSH and repeat until the acceptance criteria pass or the stopping condition is reached.

Do not silently take over the experimental execution. Do not present DSH output as validated fact before independent review.

## Safety Boundary

This skill does not grant additional authority. Destructive actions, paid resources, publication, uploads, or other externally consequential operations still require the user's explicit authorization. Scope DSH filesystem access to the experiment workspace and only add directories that the run genuinely needs.
